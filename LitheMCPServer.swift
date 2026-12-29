import Darwin
import Foundation

final class LitheMCPServer: @unchecked Sendable {
    static let supportedProtocolVersions = [
        "2025-11-25",
        "2025-06-18",
        "2025-03-26",
        "2024-11-05",
    ]
    static let serverInstructions = """
    Lithe compresses, converts, and resizes local static JPG/JPEG, PNG, WebP, HEIC/HEIF, AVIF, TIFF, and BMP images using bundled native codecs (oxipng, pngquant, cjpegli, jpegtran, cwebp) and Apple ImageIO, with HDR Gain Map preservation/stripping for JPEG and HEIC. \
    Call compress_images directly in batch for ordinary compression without calling inspect_images first. \
    You decide whether format conversion is allowed (check user intent and project file references; lock format to the original format or set allowPngToJpeg: false when extensions must remain fixed; prefer default non-destructive output when context is uncertain). \
    Lithe decides whether conversion is worthwhile (format: "auto" converts opaque PNG to JPEG when allowPngToJpeg is true, and converts traditional formats JPEG/PNG/TIFF/BMP to WebP only when allowAutoWebp is true; HEIC/AVIF never auto-convert). \
    Uncompressed BMP without resize and with allowAutoWebp: false returns status "needs_format_conversion" — inform the user or convert with an explicit format ("webp", "png", "jpeg") or allowAutoWebp: true. \
    Only set inPlace: true when the user explicitly requests replacing originals. \
    When formatChanged is true, inform the user and update references only within authorized scope. \
    When reviewRecommended is true, share the original and output file paths for manual review; do not launch Lithe GUI.
    """

    private let executablePath: String?
    private let toolsDirectory: URL?
    private let sessionBaseDirectory: URL?
    private let outputLock = NSLock()
    private let stateLock = NSLock()
    private var activeTokens: [String: HeadlessCancellationToken] = [:]
    private var brokenPipe = false
    private let requestQueue = DispatchQueue(
        label: "com.lithe.mcp.requests",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let requestGroup = DispatchGroup()

    init(
        executablePath: String? = nil,
        toolsDirectory: URL? = nil,
        sessionBaseDirectory: URL? = nil
    ) {
        self.executablePath = executablePath
        self.toolsDirectory = toolsDirectory
        self.sessionBaseDirectory = sessionBaseDirectory
    }

    func run(inputFD: Int32 = STDIN_FILENO, outputFD: Int32 = STDOUT_FILENO) -> Int32 {
        Darwin.signal(SIGPIPE, SIG_IGN)
        Darwin.signal(SIGINT, SIG_IGN)
        Darwin.signal(SIGTERM, SIG_IGN)

        var signalPipe: [Int32] = [-1, -1]
        let hasSignalPipe = Darwin.pipe(&signalPipe) == 0
        if hasSignalPipe {
            let flags0 = Darwin.fcntl(signalPipe[0], F_GETFL, 0)
            if flags0 >= 0 { _ = Darwin.fcntl(signalPipe[0], F_SETFL, flags0 | O_NONBLOCK) }
            let flags1 = Darwin.fcntl(signalPipe[1], F_GETFL, 0)
            if flags1 >= 0 { _ = Darwin.fcntl(signalPipe[1], F_SETFL, flags1 | O_NONBLOCK) }
        }
        defer {
            if hasSignalPipe {
                Darwin.close(signalPipe[0])
                Darwin.close(signalPipe[1])
            }
        }

        let signalQueue = DispatchQueue(label: "com.lithe.mcp.signals")
        let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: signalQueue)
        let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: signalQueue)
        let signalFlagLock = NSLock()
        var terminatedBySignal = false
        let onSignal: () -> Void = { [weak self] in
            signalFlagLock.lock()
            terminatedBySignal = true
            signalFlagLock.unlock()
            self?.cancelAllActiveRequests()
            if hasSignalPipe {
                var byte: UInt8 = 1
                _ = Darwin.write(signalPipe[1], &byte, 1)
            }
        }
        sigintSource.setEventHandler(handler: onSignal)
        sigtermSource.setEventHandler(handler: onSignal)
        sigintSource.resume()
        sigtermSource.resume()
        defer {
            sigintSource.cancel()
            sigtermSource.cancel()
        }

        let writer: @Sendable (Data) -> Void = { [weak self] payload in
            self?.writeFrame(payload, to: outputFD)
        }

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            stateLock.lock()
            let pipeBroken = brokenPipe
            stateLock.unlock()
            signalFlagLock.lock()
            let signalled = terminatedBySignal
            signalFlagLock.unlock()
            if pipeBroken || signalled { break }

            if hasSignalPipe {
                var fds = [
                    pollfd(fd: inputFD, events: Int16(POLLIN), revents: 0),
                    pollfd(fd: signalPipe[0], events: Int16(POLLIN), revents: 0),
                ]
                let pollResult = Darwin.poll(&fds, nfds_t(fds.count), -1)
                if pollResult < 0 {
                    if errno == EINTR { continue }
                    break
                }
                if (fds[1].revents & Int16(POLLIN)) != 0 {
                    break
                }
            }

            let bytesRead = chunk.withUnsafeMutableBytes { rawBuffer in
                Darwin.read(inputFD, rawBuffer.baseAddress, rawBuffer.count)
            }
            if bytesRead > 0 {
                buffer.append(chunk, count: bytesRead)
                while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                    var line = Data(buffer[buffer.startIndex ..< newlineIndex])
                    buffer.removeSubrange(buffer.startIndex ... newlineIndex)
                    if line.last == 0x0D { line.removeLast() }
                    let trimmed = trimWhitespace(line)
                    if trimmed.isEmpty { continue }
                    dispatchIncomingMessage(trimmed, write: writer)
                }
            } else if bytesRead == 0 {
                let trimmed = trimWhitespace(buffer)
                if !trimmed.isEmpty {
                    dispatchIncomingMessage(trimmed, write: writer)
                }
                break
            } else {
                if errno == EINTR { continue }
                break
            }
        }

        requestGroup.wait()
        return 0
    }

    func handleMessageSync(_ line: Data, write: @escaping @Sendable (Data) -> Void) {
        let trimmed = trimWhitespace(line)
        guard !trimmed.isEmpty else { return }
        dispatchIncomingMessage(trimmed, write: write)
        requestGroup.wait()
    }

    func cancelAllActiveRequests() {
        stateLock.lock()
        let tokens = Array(activeTokens.values)
        stateLock.unlock()
        for token in tokens {
            token.cancel()
        }
    }

    private func dispatchIncomingMessage(
        _ messageData: Data,
        write: @escaping @Sendable (Data) -> Void
    ) {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: messageData, options: [])
        } catch {
            sendError(id: nil, code: -32700, message: "Parse error", write: write)
            return
        }
        guard let message = object as? [String: Any],
              let jsonrpc = message["jsonrpc"] as? String,
              jsonrpc == "2.0",
              let method = message["method"] as? String else {
            let id = (object as? [String: Any])?["id"]
            sendError(id: id, code: -32600, message: "Invalid Request", write: write)
            return
        }

        let hasID = message.keys.contains("id") && !(message["id"] is NSNull)
        let id = hasID ? message["id"] : nil
        let params = message["params"] as? [String: Any]

        switch method {
        case "initialize":
            guard hasID else { return }
            let requestedVersion = params?["protocolVersion"] as? String
            let negotiatedVersion = requestedVersion.flatMap {
                Self.supportedProtocolVersions.contains($0) ? $0 : nil
            } ?? Self.supportedProtocolVersions[0]
            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": [String: Any](),
                ],
                "serverInfo": [
                    "name": "lithe",
                    "version": HeadlessCompression.appVersion(executablePath: executablePath),
                ],
                "instructions": Self.serverInstructions,
            ]
            sendResult(id: id, result: result, write: write)

        case "notifications/initialized":
            return

        case "notifications/cancelled":
            if let requestID = params?["requestId"] {
                let key = requestKey(for: requestID)
                stateLock.lock()
                let token = activeTokens[key]
                stateLock.unlock()
                token?.cancel()
            }
            return

        case "ping":
            guard hasID else { return }
            sendResult(id: id, result: [String: Any](), write: write)

        case "tools/list":
            guard hasID else { return }
            sendResult(id: id, result: ["tools": Self.toolDefinitions()], write: write)

        case "tools/call":
            guard hasID else { return }
            let key = requestKey(for: id!)
            let token = HeadlessCancellationToken()
            stateLock.lock()
            activeTokens[key] = token
            stateLock.unlock()

            requestGroup.enter()
            requestQueue.async { [weak self] in
                guard let self else { return }
                defer {
                    self.stateLock.lock()
                    self.activeTokens.removeValue(forKey: key)
                    self.stateLock.unlock()
                    self.requestGroup.leave()
                }
                let result = self.executeToolCall(params: params, cancellationToken: token)
                self.sendResult(id: id, result: result, write: write)
            }

        default:
            if hasID {
                sendError(
                    id: id,
                    code: -32601,
                    message: "Method not found: \(method)",
                    write: write
                )
            }
        }
    }

    private func executeToolCall(
        params: [String: Any]?,
        cancellationToken: HeadlessCancellationToken
    ) -> [String: Any] {
        guard let name = params?["name"] as? String else {
            return toolErrorResult("Missing required tool name.")
        }
        let arguments = params?["arguments"] as? [String: Any] ?? [:]

        switch name {
        case "compress_images":
            do {
                let options = try parseCompressOptions(arguments)
                let report = try HeadlessCompression.compress(
                    options: options,
                    toolsDirectory: toolsDirectory,
                    sessionBaseDirectory: sessionBaseDirectory,
                    cancellationToken: cancellationToken
                )
                let structured = try toJSONDictionary(report)
                let text = formatCompressSummary(report)
                return [
                    "content": [["type": "text", "text": text]],
                    "structuredContent": structured,
                    "isError": report.summary.failed > 0,
                ]
            } catch {
                return toolErrorResult(error.localizedDescription)
            }

        case "inspect_images":
            do {
                let paths = try parsePaths(arguments)
                let report = try HeadlessCompression.inspect(paths: paths)
                let structured = try toJSONDictionary(report)
                let text = formatInspectSummary(report)
                return [
                    "content": [["type": "text", "text": text]],
                    "structuredContent": structured,
                    "isError": report.items.contains { $0.error != nil },
                ]
            } catch {
                return toolErrorResult(error.localizedDescription)
            }

        default:
            return toolErrorResult("Unknown tool: \(name)")
        }
    }

    private func parsePaths(_ arguments: [String: Any]) throws -> [String] {
        guard let rawPaths = arguments["paths"] as? [Any], !rawPaths.isEmpty else {
            throw HeadlessError.invalidArgument("paths 必须为非空字符串数组。")
        }
        var paths: [String] = []
        for entry in rawPaths {
            guard let path = entry as? String, !path.isEmpty else {
                throw HeadlessError.invalidArgument("paths 中的每个元素必须为非空字符串。")
            }
            paths.append(path)
        }
        return paths
    }

    private func parseCompressOptions(_ arguments: [String: Any]) throws -> HeadlessCompressOptions {
        let allowedKeys: Set<String> = [
            "paths",
            "preset",
            "quality",
            "format",
            "allowPngToJpeg",
            "allowAutoWebp",
            "preserveHdr",
            "pngColors",
            "resize",
            "outputPath",
            "outputDir",
            "inPlace",
            "overwrite",
            "dryRun",
            "recursive",
            "jobs",
        ]
        for key in arguments.keys where !allowedKeys.contains(key) {
            throw HeadlessError.invalidArgument("不支持的参数：\(key)")
        }

        let paths = try parsePaths(arguments)
        let hasPreset = arguments["preset"] != nil && !(arguments["preset"] is NSNull)
        let hasQuality = arguments["quality"] != nil && !(arguments["quality"] is NSNull)
        if hasPreset && hasQuality {
            throw HeadlessError.invalidArgument("preset 与 quality 不能同时指定。")
        }

        var quality: HeadlessQualityOption = .default
        if hasPreset {
            guard let raw = arguments["preset"] as? String,
                  let preset = QualityPreset(rawValue: raw) else {
                throw HeadlessError.invalidArgument("preset 仅支持 smaller、balanced 或 clearer。")
            }
            quality = .preset(preset)
        } else if hasQuality {
            guard let raw = parseStrictInt(arguments["quality"]),
                  let level = QualityLevel(rawValue: raw) else {
                throw HeadlessError.invalidArgument("quality 必须为 1 到 10 的整数。")
            }
            quality = .level(level)
        }

        var format: HeadlessFormatOption = .auto
        if let rawFormat = arguments["format"], !(rawFormat is NSNull) {
            guard let string = rawFormat as? String,
                  let parsed = HeadlessFormatOption(argument: string) else {
                throw HeadlessError.invalidArgument("format 仅支持 \(HeadlessFormatOption.supportedArgumentsDescription)。")
            }
            format = parsed
        }

        let allowPngToJpeg = try parseOptionalBool(arguments["allowPngToJpeg"], name: "allowPngToJpeg") ?? true
        let allowAutoWebp = try parseOptionalBool(arguments["allowAutoWebp"], name: "allowAutoWebp") ?? false
        let preserveHdr = try parseOptionalBool(arguments["preserveHdr"], name: "preserveHdr") ?? true

        var pngColors: Int?
        if let rawColors = arguments["pngColors"], !(rawColors is NSNull) {
            guard let parsed = parseStrictInt(rawColors),
                  PNGPaletteCandidatePolicy.maximumColors.contains(parsed) else {
                throw HeadlessError.invalidArgument("pngColors 仅支持 64、128、192 或 256。")
            }
            pngColors = parsed
        }

        var resize: ResizeOption?
        if let rawResize = arguments["resize"], !(rawResize is NSNull) {
            guard let dict = rawResize as? [String: Any] else {
                throw HeadlessError.invalidArgument("resize 必须为对象。")
            }
            let allowedResizeKeys: Set<String> = ["scale", "maxWidth", "maxHeight", "maxLongEdge"]
            for key in dict.keys where !allowedResizeKeys.contains(key) {
                throw HeadlessError.invalidArgument("resize 不支持参数：\(key)")
            }
            let provided = allowedResizeKeys.filter {
                dict[$0] != nil && !(dict[$0] is NSNull)
            }
            guard provided.count <= 1 else {
                throw HeadlessError.invalidArgument("resize 中 scale、maxWidth、maxHeight、maxLongEdge 只能指定一项。")
            }
            if let key = provided.first {
                guard let value = parseStrictInt(dict[key]) else {
                    throw HeadlessError.invalidArgument("resize.\(key) 必须为整数。")
                }
                switch key {
                case "scale":
                    guard (1 ... 99).contains(value) else {
                        throw HeadlessError.invalidArgument("resize.scale 必须为 1 到 99 的整数。")
                    }
                    resize = .percentage(value)
                case "maxWidth":
                    guard value >= 1 else {
                        throw HeadlessError.invalidArgument("resize.maxWidth 必须为正整数。")
                    }
                    resize = .maxWidth(value)
                case "maxHeight":
                    guard value >= 1 else {
                        throw HeadlessError.invalidArgument("resize.maxHeight 必须为正整数。")
                    }
                    resize = .maxHeight(value)
                case "maxLongEdge":
                    guard value >= 1 else {
                        throw HeadlessError.invalidArgument("resize.maxLongEdge 必须为正整数。")
                    }
                    resize = .maxLongEdge(value)
                default:
                    break
                }
            }
        }

        let outputPath = try parseOptionalString(arguments["outputPath"], name: "outputPath")
        let outputDir = try parseOptionalString(arguments["outputDir"], name: "outputDir")
        let inPlace = try parseOptionalBool(arguments["inPlace"], name: "inPlace") ?? false
        let overwrite = try parseOptionalBool(arguments["overwrite"], name: "overwrite") ?? false
        let dryRun = try parseOptionalBool(arguments["dryRun"], name: "dryRun") ?? false
        let recursive = try parseOptionalBool(arguments["recursive"], name: "recursive") ?? false
        var jobs = HeadlessCompression.defaultJobCount()
        if let rawJobs = arguments["jobs"], !(rawJobs is NSNull) {
            guard let parsed = parseStrictInt(rawJobs), parsed >= 1 else {
                throw HeadlessError.invalidArgument("jobs 必须为正整数。")
            }
            jobs = parsed
        }

        return HeadlessCompressOptions(
            paths: paths,
            quality: quality,
            format: format,
            pngColors: pngColors,
            resize: resize,
            outputPath: outputPath,
            outputDir: outputDir,
            inPlace: inPlace,
            overwrite: overwrite,
            dryRun: dryRun,
            recursive: recursive,
            jobs: jobs,
            allowAutoConvertOpaquePNGToJPEG: allowPngToJpeg,
            allowAutoConvertToWebP: allowAutoWebp,
            preserveHDRGainMap: preserveHdr
        )
    }

    private func parseStrictInt(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        let doubleValue = number.doubleValue
        guard doubleValue.isFinite, doubleValue.rounded() == doubleValue else { return nil }
        return number.intValue
    }

    private func parseOptionalString(_ value: Any?, name: String) throws -> String? {
        guard let value, !(value is NSNull) else { return nil }
        guard let string = value as? String, !string.isEmpty else {
            throw HeadlessError.invalidArgument("\(name) 必须为非空字符串。")
        }
        return string
    }

    private func parseOptionalBool(_ value: Any?, name: String) throws -> Bool? {
        guard let value, !(value is NSNull) else { return nil }
        guard let number = value as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw HeadlessError.invalidArgument("\(name) 必须为布尔值。")
        }
        return number.boolValue
    }

    private func toJSONDictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try HeadlessCompression.encodeJSON(value, prettyPrinted: false)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HeadlessError.invalidArgument("无法序列化结构化结果。")
        }
        return object
    }

    private func formatCompressSummary(_ report: HeadlessBatchReport) -> String {
        let s = report.summary
        var lines: [String] = []
        let modePrefix = report.dryRun ? "[dry-run] " : ""
        let needsConvText = s.needsFormatConversion > 0 ? "，需转换格式 \(s.needsFormatConversion)" : ""
        lines.append(
            "\(modePrefix)总计 \(s.total)：已压缩 \(s.compressed)，无明显收益 \(s.noBenefit)\(needsConvText)，失败 \(s.failed)；体积 \(s.inputBytes)B -> \(s.outputBytes)B（节省 \(s.savedBytes)B，\(String(format: "%.2f", s.savedPercent))%）。"
        )
        for item in report.results {
            let name = URL(fileURLWithPath: item.inputPath).lastPathComponent
            switch item.status {
            case "compressed":
                let destination = item.outputPath ?? "(dry-run)"
                var detail = "- \(name) -> \(destination)（\(item.inputBytes)B -> \(item.outputBytes)B，-\(String(format: "%.2f", item.savedPercent))%）"
                if item.formatChanged { detail += " [格式已变更]" }
                if item.preservesHDRGainMap {
                    detail += " [HDR 已保留]"
                } else if item.sourceHasHDRGainMap {
                    detail += " [HDR 已移除]"
                }
                if item.reviewRecommended { detail += " [建议人工核对原图与输出文件路径]" }
                lines.append(detail)
                if let notice = item.notice { lines.append("  提示：\(notice)") }
            case "no_benefit":
                lines.append("- \(name)：原图已是较优结果，未生成新文件。")
            case "needs_format_conversion":
                lines.append("- \(name)：需转换格式 — \(item.notice ?? "需要转换格式后才能压缩")")
            default:
                lines.append("- \(name)：失败 — \(item.error ?? "未知错误")")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func formatInspectSummary(_ report: HeadlessInspectReport) -> String {
        report.items.map { item in
            let name = URL(fileURLWithPath: item.path).lastPathComponent
            if let error = item.error {
                return "- \(name)：\(error)（\(item.byteCount)B）"
            }
            let size = item.pixelSize.map { "\($0.width)x\($0.height)" } ?? "unknown"
            let alpha = item.hasTransparency.map { $0 ? "含透明" : "不透明" } ?? "未知透明"
            let icc = item.hasEmbeddedICCProfile == true ? "，含 ICC" : ""
            let hdr = item.hasHDRGainMap ? "，含 HDR" : ""
            return "- \(name)：\(item.format ?? "unknown") \(size)，\(item.byteCount)B，\(alpha)\(icc)\(hdr)"
        }.joined(separator: "\n")
    }

    private func toolErrorResult(_ message: String) -> [String: Any] {
        [
            "content": [["type": "text", "text": message]],
            "isError": true,
        ]
    }

    private func sendResult(
        id: Any?,
        result: Any,
        write: (Data) -> Void
    ) {
        let message: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result,
        ]
        sendJSON(message, write: write)
    }

    private func sendError(
        id: Any?,
        code: Int,
        message: String,
        write: (Data) -> Void
    ) {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": [
                "code": code,
                "message": message,
            ],
        ]
        sendJSON(payload, write: write)
    }

    private func sendJSON(_ object: [String: Any], write: (Data) -> Void) {
        guard var data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.sortedKeys]
        ) else {
            fputs("lithe mcp: failed to serialize JSON-RPC message\n", stderr)
            return
        }
        data.append(0x0A)
        write(data)
    }

    private func writeFrame(_ data: Data, to fd: Int32) {
        outputLock.lock()
        defer { outputLock.unlock() }
        var remaining = data.count
        var offset = 0
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            while remaining > 0 {
                let written = Darwin.write(fd, base.advanced(by: offset), remaining)
                if written > 0 {
                    offset += written
                    remaining -= written
                } else if written == -1 && errno == EINTR {
                    continue
                } else {
                    if errno == EPIPE {
                        stateLock.lock()
                        brokenPipe = true
                        stateLock.unlock()
                        cancelAllActiveRequests()
                    }
                    break
                }
            }
        }
    }

    private func trimWhitespace(_ data: Data) -> Data {
        var start = data.startIndex
        var end = data.endIndex
        while start < end, data[start] == 0x20 || data[start] == 0x09 || data[start] == 0x0D {
            start += 1
        }
        while end > start, data[end - 1] == 0x20 || data[end - 1] == 0x09 || data[end - 1] == 0x0D {
            end -= 1
        }
        return data.subdata(in: start ..< end)
    }

    private func requestKey(for id: Any) -> String {
        if let string = id as? String { return "s:\(string)" }
        if let number = id as? NSNumber { return "n:\(number)" }
        return "o:\(String(describing: id))"
    }

    static func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "compress_images",
                "description": """
                Compress, convert, or resize one or more local static JPG/JPEG, PNG, WebP, HEIC/HEIF, AVIF, TIFF, or BMP images using Lithe's bundled codecs (oxipng, pngquant, cjpegli, jpegtran, cwebp) and Apple ImageIO, with HDR Gain Map preservation/stripping for JPEG and HEIC. \
                For ordinary compression, call this tool directly in batch without calling inspect_images first. \
                Format responsibility: the caller decides whether format conversion is allowed (check user intent and project references; lock format or set allowPngToJpeg: false when extensions must stay fixed; prefer default non-destructive output when context is uncertain), while Lithe decides whether conversion is worthwhile (format: "auto" converts opaque PNG to JPEG when allowPngToJpeg is true, and converts traditional formats JPEG/PNG/TIFF/BMP to WebP only when allowAutoWebp is true; HEIC/AVIF never auto-convert). \
                Uncompressed BMP returns status "needs_format_conversion" unless an explicit target format or allowAutoWebp: true (or resize) is provided. \
                Only set inPlace: true when the user explicitly wants originals replaced. \
                When formatChanged is true, inform the user and update references only within authorized scope. \
                When reviewRecommended is true, provide the original and output file paths for manual review (never launch the GUI app).
                """,
                "inputSchema": [
                    "type": "object",
                    "required": ["paths"],
                    "additionalProperties": false,
                    "properties": [
                        "paths": [
                            "type": "array",
                            "items": ["type": "string"],
                            "minItems": 1,
                            "description": "Absolute or relative paths to local static JPG/JPEG, PNG, WebP, HEIC/HEIF, AVIF, TIFF, or BMP images (or directories when recursive is true).",
                        ],
                        "preset": [
                            "type": "string",
                            "enum": ["smaller", "balanced", "clearer"],
                            "description": "Compression preset (default: balanced). Mutually exclusive with quality.",
                        ],
                        "quality": [
                            "type": "integer",
                            "minimum": 1,
                            "maximum": 10,
                            "description": "Advanced quality level 1-10. Mutually exclusive with preset.",
                        ],
                        "format": [
                            "type": "string",
                            "enum": ["auto", "jpeg", "png", "webp", "heic", "avif", "tiff", "bmp"],
                            "description": "Output format policy (default: auto). Explicit formats convert to the requested target format.",
                        ],
                        "allowPngToJpeg": [
                            "type": "boolean",
                            "default": true,
                            "description": "Allow auto-converting opaque PNG to JPEG when format is auto (default: true).",
                        ],
                        "allowAutoWebp": [
                            "type": "boolean",
                            "default": false,
                            "description": "Allow auto-converting traditional formats (JPEG/PNG/TIFF/BMP) to WebP when clearly smaller and high quality (default: false; never auto-converts HEIC/AVIF).",
                        ],
                        "preserveHdr": [
                            "type": "boolean",
                            "default": true,
                            "description": "Preserve HDR Gain Map on HDR JPEG/HEIC images (default: true). Set false to strip HDR Gain Map for smaller SDR output.",
                        ],
                        "pngColors": [
                            "type": "integer",
                            "enum": [64, 128, 192, 256],
                            "description": "Optional maximum PNG palette colors (PNG output only).",
                        ],
                        "resize": [
                            "type": "object",
                            "additionalProperties": false,
                            "description": "Optional downscaling rule (choose at most one property).",
                            "properties": [
                                "scale": ["type": "integer", "minimum": 1, "maximum": 99],
                                "maxWidth": ["type": "integer", "minimum": 1],
                                "maxHeight": ["type": "integer", "minimum": 1],
                                "maxLongEdge": ["type": "integer", "minimum": 1],
                            ],
                        ],
                        "outputPath": [
                            "type": "string",
                            "description": "Single-image explicit output file path. Cannot equal the source path; mutually exclusive with outputDir and inPlace.",
                        ],
                        "outputDir": [
                            "type": "string",
                            "description": "Output directory for results. Mutually exclusive with outputPath and inPlace.",
                        ],
                        "inPlace": [
                            "type": "boolean",
                            "default": false,
                            "description": "Replace original files atomically after verifying snapshots (default: false). Use only when explicitly requested.",
                        ],
                        "overwrite": [
                            "type": "boolean",
                            "default": false,
                            "description": "Allow overwriting existing destination files (default: false).",
                        ],
                        "dryRun": [
                            "type": "boolean",
                            "default": false,
                            "description": "Evaluate compression without writing output files (default: false).",
                        ],
                        "recursive": [
                            "type": "boolean",
                            "default": false,
                            "description": "Recursively scan directory inputs for supported static image files (.jpg/.jpeg/.png/.webp/.heic/.heif/.avif/.tif/.tiff/.bmp) (default: false).",
                        ],
                        "jobs": [
                            "type": "integer",
                            "minimum": 1,
                            "description": "Outer batch concurrency (default: min(4, max(2, CPU / 2))).",
                        ],
                    ],
                ],
            ],
            [
                "name": "inspect_images",
                "description": "Inspect metadata (format, pixel size, byte count, transparency, animated PNG, ICC profile, HDR Gain Map, orientation, DPI, JPEG chroma subsampling) for one or more local static JPG/JPEG, PNG, WebP, HEIC/HEIF, AVIF, TIFF, or BMP images on demand. Not required before ordinary compress_images calls.",
                "inputSchema": [
                    "type": "object",
                    "required": ["paths"],
                    "additionalProperties": false,
                    "properties": [
                        "paths": [
                            "type": "array",
                            "items": ["type": "string"],
                            "minItems": 1,
                            "description": "Paths to local image files to inspect.",
                        ],
                    ],
                ],
            ],
        ]
    }
}

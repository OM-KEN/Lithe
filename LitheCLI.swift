import Darwin
import Foundation

@main
enum LitheCLI {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            printMainHelp(to: stdout)
            exit(0)
        }
        let rest = Array(arguments.dropFirst())

        switch command {
        case "-h", "--help", "help":
            if let subcommand = rest.first {
                printSubcommandHelp(subcommand, to: stdout)
            } else {
                printMainHelp(to: stdout)
            }
            exit(0)
        case "compress":
            exit(runCompress(rest))
        case "inspect":
            exit(runInspect(rest))
        case "mcp":
            if rest.contains("--help") || rest.contains("-h") {
                printSubcommandHelp("mcp", to: stdout)
                exit(0)
            }
            if !rest.isEmpty {
                writeStderr("未知参数：\(rest.joined(separator: " "))\n")
                exit(2)
            }
            let server = LitheMCPServer()
            exit(server.run())
        case "version":
            exit(runVersion(rest))
        default:
            writeStderr("未知子命令：\(command)\n使用 lithe --help 查看可用命令。\n")
            exit(2)
        }
    }

    private static func runCompress(_ args: [String]) -> Int32 {
        if hasHelpFlagBeforeDoubleDash(args) {
            printSubcommandHelp("compress", to: stdout)
            return 0
        }
        let parsed: (options: HeadlessCompressOptions, json: Bool)
        do {
            parsed = try parseCompressArguments(args)
        } catch {
            writeStderr("错误：\(error.localizedDescription)\n")
            return 2
        }

        let token = HeadlessCancellationToken()
        Darwin.signal(SIGINT, SIG_IGN)
        Darwin.signal(SIGTERM, SIG_IGN)
        let signalQueue = DispatchQueue(label: "com.lithe.cli.signals")
        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: signalQueue)
        let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: signalQueue)
        sigint.setEventHandler { token.cancel() }
        sigterm.setEventHandler { token.cancel() }
        sigint.resume()
        sigterm.resume()
        defer {
            sigint.cancel()
            sigterm.cancel()
        }

        do {
            let report = try HeadlessCompression.compress(
                options: parsed.options,
                cancellationToken: token
            )
            if parsed.json {
                let data = try HeadlessCompression.encodeJSON(report, prettyPrinted: true)
                writeStdout(data)
                writeStdout(Data("\n".utf8))
            } else {
                writeStdout(formatCompressText(report))
            }
            return report.summary.failed > 0 ? 1 : 0
        } catch let error as HeadlessError {
            writeStderr("错误：\(error.localizedDescription)\n")
            switch error {
            case .invalidArgument: return 2
            case .toolsUnavailable, .cancelled: return 1
            }
        } catch {
            writeStderr("错误：\(error.localizedDescription)\n")
            return 1
        }
    }

    private static func runInspect(_ args: [String]) -> Int32 {
        if hasHelpFlagBeforeDoubleDash(args) {
            printSubcommandHelp("inspect", to: stdout)
            return 0
        }
        var paths: [String] = []
        var json = false
        var endOfOptions = false
        for arg in args {
            if !endOfOptions && arg == "--" {
                endOfOptions = true
                continue
            }
            if !endOfOptions && arg == "--json" {
                json = true
                continue
            }
            if !endOfOptions && arg.hasPrefix("-") {
                writeStderr("错误：未知参数 \(arg)\n")
                return 2
            }
            paths.append(arg)
        }
        do {
            let report = try HeadlessCompression.inspect(paths: paths)
            if json {
                let data = try HeadlessCompression.encodeJSON(report, prettyPrinted: true)
                writeStdout(data)
                writeStdout(Data("\n".utf8))
            } else {
                writeStdout(formatInspectText(report))
            }
            return report.items.contains { $0.error != nil } ? 1 : 0
        } catch let error as HeadlessError {
            writeStderr("错误：\(error.localizedDescription)\n")
            return 2
        } catch {
            writeStderr("错误：\(error.localizedDescription)\n")
            return 1
        }
    }

    private static func runVersion(_ args: [String]) -> Int32 {
        if args.contains("--help") || args.contains("-h") {
            printSubcommandHelp("version", to: stdout)
            return 0
        }
        var json = false
        for arg in args {
            if arg == "--json" {
                json = true
            } else {
                writeStderr("错误：未知参数 \(arg)\n")
                return 2
            }
        }
        let report = HeadlessCompression.versionReport()
        if json {
            do {
                let data = try HeadlessCompression.encodeJSON(report, prettyPrinted: true)
                writeStdout(data)
                writeStdout(Data("\n".utf8))
                return report.allToolsAvailable ? 0 : 1
            } catch {
                writeStderr("错误：\(error.localizedDescription)\n")
                return 1
            }
        }
        var lines: [String] = []
        lines.append("Lithe CLI \(report.version)")
        lines.append("可执行文件：\(report.executablePath)")
        lines.append("工具目录：\(report.toolsDirectory ?? "未找到")")
        let missing = report.tools.filter { !$0.available }.map(\.name)
        if missing.isEmpty {
            lines.append("内嵌工具：全部就绪（\(report.tools.map(\.name).joined(separator: ", "))）")
        } else {
            lines.append("内嵌工具：缺失 \(missing.joined(separator: ", "))")
        }
        if let aiSetup = report.aiSetupPath {
            lines.append("内置接入指南：\(aiSetup)")
        }
        if let skill = report.skillPath {
            lines.append("内置 Skill：\(skill)")
        }
        writeStdout(lines.joined(separator: "\n") + "\n")
        return report.allToolsAvailable ? 0 : 1
    }

    private static func parseCompressArguments(
        _ args: [String]
    ) throws -> (options: HeadlessCompressOptions, json: Bool) {
        var options = HeadlessCompressOptions(paths: [])
        var json = false
        var hasPreset = false
        var hasQuality = false
        var resizeCount = 0
        var endOfOptions = false

        var index = 0
        func nextValue(for flag: String) throws -> String {
            index += 1
            guard index < args.count else {
                throw HeadlessError.invalidArgument("\(flag) 缺少参数值。")
            }
            return args[index]
        }

        while index < args.count {
            let rawArg = args[index]
            if !endOfOptions && rawArg == "--" {
                endOfOptions = true
                index += 1
                continue
            }
            if endOfOptions || !rawArg.hasPrefix("-") || rawArg == "-" {
                options.paths.append(rawArg)
                index += 1
                continue
            }

            let flag: String
            let inlineValue: String?
            if rawArg.hasPrefix("--"), let eqIndex = rawArg.firstIndex(of: "=") {
                flag = String(rawArg[..<eqIndex])
                inlineValue = String(rawArg[rawArg.index(after: eqIndex)...])
            } else {
                flag = rawArg
                inlineValue = nil
            }

            func value() throws -> String {
                if let inlineValue { return inlineValue }
                return try nextValue(for: flag)
            }

            switch flag {
            case "--preset":
                guard !hasQuality else {
                    throw HeadlessError.invalidArgument("--preset 与 --quality 不能同时使用。")
                }
                let raw = try value()
                guard let preset = QualityPreset(rawValue: raw) else {
                    throw HeadlessError.invalidArgument("--preset 仅支持 smaller、balanced 或 clearer。")
                }
                options.quality = .preset(preset)
                hasPreset = true

            case "--quality":
                guard !hasPreset else {
                    throw HeadlessError.invalidArgument("--preset 与 --quality 不能同时使用。")
                }
                let raw = try value()
                guard let number = Int(raw), let level = QualityLevel(rawValue: number) else {
                    throw HeadlessError.invalidArgument("--quality 必须为 1 到 10 的整数。")
                }
                options.quality = .level(level)
                hasQuality = true

            case "--format":
                let raw = try value()
                guard let format = HeadlessFormatOption(argument: raw) else {
                    throw HeadlessError.invalidArgument("--format 仅支持 \(HeadlessFormatOption.supportedArgumentsDescription)。")
                }
                options.format = format

            case "--no-png-to-jpeg":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--no-png-to-jpeg 不接受参数值。")
                }
                options.allowAutoConvertOpaquePNGToJPEG = false

            case "--auto-webp":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--auto-webp 不接受参数值。")
                }
                options.allowAutoConvertToWebP = true

            case "--strip-hdr":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--strip-hdr 不接受参数值。")
                }
                options.preserveHDRGainMap = false

            case "--png-colors":
                let raw = try value()
                guard let count = Int(raw),
                      PNGPaletteCandidatePolicy.maximumColors.contains(count) else {
                    throw HeadlessError.invalidArgument("--png-colors 仅支持 64、128、192 或 256。")
                }
                options.pngColors = count

            case "--scale":
                resizeCount += 1
                guard resizeCount <= 1 else {
                    throw HeadlessError.invalidArgument("--scale、--max-width、--max-height 和 --max-long-edge 不能同时使用。")
                }
                let raw = try value()
                guard let percent = Int(raw), (1 ... 99).contains(percent) else {
                    throw HeadlessError.invalidArgument("--scale 必须为 1 到 99 的整数。")
                }
                options.resize = .percentage(percent)

            case "--max-width":
                resizeCount += 1
                guard resizeCount <= 1 else {
                    throw HeadlessError.invalidArgument("--scale、--max-width、--max-height 和 --max-long-edge 不能同时使用。")
                }
                let raw = try value()
                guard let width = Int(raw), width >= 1 else {
                    throw HeadlessError.invalidArgument("--max-width 必须为正整数。")
                }
                options.resize = .maxWidth(width)

            case "--max-height":
                resizeCount += 1
                guard resizeCount <= 1 else {
                    throw HeadlessError.invalidArgument("--scale、--max-width、--max-height 和 --max-long-edge 不能同时使用。")
                }
                let raw = try value()
                guard let height = Int(raw), height >= 1 else {
                    throw HeadlessError.invalidArgument("--max-height 必须为正整数。")
                }
                options.resize = .maxHeight(height)

            case "--max-long-edge":
                resizeCount += 1
                guard resizeCount <= 1 else {
                    throw HeadlessError.invalidArgument("--scale、--max-width、--max-height 和 --max-long-edge 不能同时使用。")
                }
                let raw = try value()
                guard let edge = Int(raw), edge >= 1 else {
                    throw HeadlessError.invalidArgument("--max-long-edge 必须为正整数。")
                }
                options.resize = .maxLongEdge(edge)

            case "-o", "--output":
                options.outputPath = try value()

            case "--out-dir":
                options.outputDir = try value()

            case "--in-place":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--in-place 不接受参数值。")
                }
                options.inPlace = true

            case "--overwrite":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--overwrite 不接受参数值。")
                }
                options.overwrite = true

            case "--dry-run":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--dry-run 不接受参数值。")
                }
                options.dryRun = true

            case "--recursive":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--recursive 不接受参数值。")
                }
                options.recursive = true

            case "--jobs":
                let raw = try value()
                guard let jobs = Int(raw), jobs >= 1 else {
                    throw HeadlessError.invalidArgument("--jobs 必须为正整数。")
                }
                options.jobs = jobs

            case "--json":
                guard inlineValue == nil else {
                    throw HeadlessError.invalidArgument("--json 不接受参数值。")
                }
                json = true

            default:
                throw HeadlessError.invalidArgument("未知参数：\(flag)")
            }
            index += 1
        }

        return (options, json)
    }

    private static func formatCompressText(_ report: HeadlessBatchReport) -> String {
        var lines: [String] = []
        let prefix = report.dryRun ? "[dry-run] " : ""
        for item in report.results {
            let name = URL(fileURLWithPath: item.inputPath).lastPathComponent
            switch item.status {
            case "compressed":
                let dest = item.outputPath ?? "(dry-run)"
                var line = "\(prefix)已压缩  \(name) -> \(dest)  (\(formatBytes(item.inputBytes)) -> \(formatBytes(item.outputBytes)), -\(String(format: "%.2f", item.savedPercent))%)"
                if item.preservesHDRGainMap {
                    line += " [HDR 已保留]"
                } else if item.sourceHasHDRGainMap {
                    line += " [HDR 已移除]"
                }
                if item.reviewRecommended {
                    line += " [建议人工核对原图与输出文件路径]"
                }
                lines.append(line)
                if let notice = item.notice {
                    lines.append("  提示：\(notice)")
                }
            case "no_benefit":
                lines.append("\(prefix)已跳过  \(name)  （原图已是较优结果，未生成新文件）")
            case "needs_format_conversion":
                lines.append("\(prefix)需转格式 \(name)  （\(item.notice ?? "需要转换格式后才能压缩")）")
            default:
                lines.append("\(prefix)失败    \(name)  （\(item.error ?? "未知错误")）")
            }
        }
        let s = report.summary
        if s.total != 1 || s.failed > 0 {
            let needsConvText = s.needsFormatConversion > 0 ? "，需转换格式 \(s.needsFormatConversion)" : ""
            lines.append(
                "\(prefix)总计 \(s.total)：已压缩 \(s.compressed)，无明显收益 \(s.noBenefit)\(needsConvText)，失败 \(s.failed)；总体积 \(formatBytes(s.inputBytes)) -> \(formatBytes(s.outputBytes))（节省 \(formatBytes(s.savedBytes))，\(String(format: "%.2f", s.savedPercent))%）"
            )
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }

    private static func formatInspectText(_ report: HeadlessInspectReport) -> String {
        let lines = report.items.map { item -> String in
            let name = URL(fileURLWithPath: item.path).lastPathComponent
            if let error = item.error {
                return "\(name)  错误：\(error)  (\(formatBytes(item.byteCount)))"
            }
            let size = item.pixelSize.map { "\($0.width)×\($0.height)" } ?? "未知尺寸"
            let alpha = item.hasTransparency.map { $0 ? "含透明" : "不透明" } ?? "透明未知"
            let icc = item.hasEmbeddedICCProfile == true ? "含 ICC" : "无 ICC"
            let hdr = item.hasHDRGainMap ? "  含 HDR" : ""
            let subsampling = item.jpegSubsampling.map { "，\($0)" } ?? ""
            return "\(name)  \((item.format ?? "unknown").uppercased())  \(size)  \(formatBytes(item.byteCount))  \(alpha)  \(icc)\(hdr)\(subsampling)"
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        if abs(bytes) < 1_024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1_024
        if abs(kb) < 1_024 { return String(format: "%.1f KB", kb) }
        return String(format: "%.2f MB", kb / 1_024)
    }

    private static func printMainHelp(to stream: UnsafeMutablePointer<FILE>) {
        let text = """
        用法：
          lithe compress <paths...> [options]   压缩或缩放本地静态 JPG / PNG / WebP / HEIC / AVIF / TIFF / BMP
          lithe inspect <paths...> [--json]     查看图片元数据、透明通道、ICC 与 HDR 信息
          lithe mcp                             启动标准 stdio MCP Server
          lithe version [--json]                查看版本与内嵌工具/文档路径自检
          lithe --help                          显示帮助

        退出码：
          0  全部成功（含 no_benefit 与 needs_format_conversion）
          1  存在单张或部分失败
          2  参数非法或入口路径错误

        使用 `lithe <subcommand> --help` 查看子命令参数说明。
        """
        fputs(text + "\n", stream)
    }

    private static func printSubcommandHelp(_ subcommand: String, to stream: UnsafeMutablePointer<FILE>) {
        let text: String
        switch subcommand {
        case "compress":
            text = """
            用法：
              lithe compress <paths...> [options]

            质量与格式：
              --preset <smaller|balanced|clearer>  快捷预设（默认 balanced；与 --quality 互斥）
              --quality <1-10>                     高级质量（与 --preset 互斥）
              --format <auto|jpeg|jpg|png|webp|heic|avif|tiff|bmp>
                                                   输出格式（默认 auto）
              --no-png-to-jpeg                     禁止自动将不透明 PNG 转为 JPEG
              --auto-webp                          允许传统格式（JPG/PNG/TIFF/BMP）择优自动转为 WebP
              --strip-hdr                          移除 HDR 增益图以输出 SDR（默认保留 HDR）
              --png-colors <64|128|192|256>        指定 PNG 调色板最大色数（仅用于 PNG 输出）

            尺寸缩放（互斥，仅缩小不放大）：
              --scale <1-99>                       按百分比缩放
              --max-width <px>                     限制最大宽度
              --max-height <px>                    限制最大高度
              --max-long-edge <px>                 限制最长边

            输出与安全（-o、--out-dir、--in-place 互斥）：
              -o, --output <path>                  单图指定输出路径（禁止与原图相同）
              --out-dir <dir>                      输出到指定目录
              --in-place                           显式原子替换原图（含指纹复核与撞名保护）
              --overwrite                          允许覆盖已存在的目标文件
              --dry-run                            仅评估并输出结果，不写入磁盘
              --recursive                          递归扫描目录中的受支持静态图片
              --jobs <n>                           批量并发数（默认 min(2, max(1, CPU/2))）
              --json                               向 stdout 输出标准 JSON（schemaVersion: 1）
            """
        case "inspect":
            text = """
            用法：
              lithe inspect <paths...> [--json]

            输出格式、宽高、体积、透明通道、动态 PNG、ICC 配置、HDR 增益图、方向、DPI 与 JPEG 色度采样信息。
            """
        case "mcp":
            text = """
            用法：
              lithe mcp

            通过 stdio 启动 MCP Server（newline-delimited JSON-RPC 2.0）。
            提供工具：compress_images、inspect_images。
            """
        case "version":
            text = """
            用法：
              lithe version [--json]

            输出 Lithe CLI 版本、内嵌编解码器路径可用性与内置 AI 文档路径。
            """
        default:
            printMainHelp(to: stream)
            return
        }
        fputs(text + "\n", stream)
    }

    private static func hasHelpFlagBeforeDoubleDash(_ args: [String]) -> Bool {
        for arg in args {
            if arg == "--" { return false }
            if arg == "--help" || arg == "-h" { return true }
        }
        return false
    }

    private static func writeStdout(_ string: String) {
        writeStdout(Data(string.utf8))
    }

    private static func writeStdout(_ data: Data) {
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress, rawBuffer.count > 0 else { return }
            _ = fwrite(base, 1, rawBuffer.count, stdout)
        }
        fflush(stdout)
    }

    private static func writeStderr(_ string: String) {
        fputs(string, stderr)
        fflush(stderr)
    }
}

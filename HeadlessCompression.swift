import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum HeadlessError: LocalizedError {
    case invalidArgument(String)
    case toolsUnavailable(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case let .invalidArgument(message): message
        case let .toolsUnavailable(message): message
        case .cancelled: "操作已取消"
        }
    }
}

enum HeadlessFormatOption: String, Codable, CaseIterable, Sendable {
    case auto
    case png
    case jpeg
    case webp
    case heic
    case avif
    case tiff
    case bmp

    /// Parses CLI / MCP values, accepting the common aliases `jpg`, `heif` and `tif`.
    init?(argument: String) {
        switch argument.lowercased() {
        case "jpg": self = .jpeg
        case "heif": self = .heic
        case "tif": self = .tiff
        default:
            guard let value = HeadlessFormatOption(rawValue: argument.lowercased()) else {
                return nil
            }
            self = value
        }
    }

    static let supportedArgumentsDescription = "auto、jpeg（jpg）、png、webp、heic（heif）、avif、tiff（tif）或 bmp"

    var targetFormat: LitheImageFormat? {
        switch self {
        case .auto: nil
        case .png: .png
        case .jpeg: .jpeg
        case .webp: .webp
        case .heic: .heic
        case .avif: .avif
        case .tiff: .tiff
        case .bmp: .bmp
        }
    }
}

enum HeadlessQualityOption: Equatable, Sendable {
    case preset(QualityPreset)
    case level(QualityLevel)

    static let `default`: HeadlessQualityOption = .preset(.balanced)

    var compressionQuality: CompressionQuality {
        switch self {
        case let .preset(preset): .preset(preset)
        case let .level(level): .advanced(level)
        }
    }

    var effectivePreset: QualityPreset? {
        switch self {
        case let .preset(preset): preset
        case let .level(level):
            switch level {
            case .four: .smaller
            case .six: .balanced
            case .eight: .clearer
            default: nil
            }
        }
    }

    var minimumSSIM: Double {
        compressionQuality.level.parameters.referenceSSIM
    }
}

struct HeadlessCompressOptions: Sendable {
    var paths: [String]
    var quality: HeadlessQualityOption = .default
    var format: HeadlessFormatOption = .auto
    var pngColors: Int? = nil
    var resize: ResizeOption? = nil
    var outputPath: String? = nil
    var outputDir: String? = nil
    var inPlace: Bool = false
    var overwrite: Bool = false
    var dryRun: Bool = false
    var recursive: Bool = false
    var jobs: Int = HeadlessCompression.defaultJobCount()
    var allowAutoConvertOpaquePNGToJPEG: Bool = true
    var allowAutoConvertToWebP: Bool = false
    var preserveHDRGainMap: Bool = true

    var preferences: CompressionPreferences {
        CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: allowAutoConvertOpaquePNGToJPEG,
            allowAutoConvertToWebP: allowAutoConvertToWebP,
            preserveHDRGainMap: preserveHDRGainMap
        )
    }

    /// Preferences for an explicit same-format request: never cross-converts, only HDR handling applies.
    var sameFormatPreferences: CompressionPreferences {
        CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: false,
            allowAutoConvertToWebP: false,
            preserveHDRGainMap: preserveHDRGainMap
        )
    }
}

struct HeadlessPixelSize: Codable, Equatable, Sendable {
    let width: Int
    let height: Int

    init(_ size: ImagePixelSize) {
        self.width = size.width
        self.height = size.height
    }

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

struct HeadlessBatchSummary: Codable, Equatable, Sendable {
    let total: Int
    let compressed: Int
    let noBenefit: Int
    let failed: Int
    /// Items skipped with status `needs_format_conversion` (e.g. BMP); counted in `total`, not in `failed`.
    var needsFormatConversion: Int = 0
    let formatChangedCount: Int
    let reviewRecommendedCount: Int
    let inputBytes: Int64
    let outputBytes: Int64
    let savedBytes: Int64
    let savedPercent: Double
}

struct HeadlessImageResult: Codable, Equatable, Sendable {
    let status: String
    let inputPath: String
    let outputPath: String?
    let inputFormat: String?
    let outputFormat: String?
    let formatChanged: Bool
    let replacedOriginal: Bool
    let hasTransparency: Bool?
    let originalSize: HeadlessPixelSize?
    let outputSize: HeadlessPixelSize?
    let inputBytes: Int64
    let outputBytes: Int64
    let savedBytes: Int64
    let savedPercent: Double
    let ssim: Double?
    let backend: String?
    let reviewRecommended: Bool
    let notice: String?
    let error: String?
    var sourceHasHDRGainMap: Bool = false
    var preservesHDRGainMap: Bool = false

    enum CodingKeys: String, CodingKey {
        case status
        case inputPath
        case outputPath
        case inputFormat
        case outputFormat
        case formatChanged
        case replacedOriginal
        case hasTransparency
        case originalSize
        case outputSize
        case inputBytes
        case outputBytes
        case savedBytes
        case savedPercent
        case ssim
        case backend
        case reviewRecommended
        case notice
        case error
        case sourceHasHDRGainMap
        case preservesHDRGainMap
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(inputPath, forKey: .inputPath)
        try container.encode(outputPath, forKey: .outputPath)
        try container.encode(inputFormat, forKey: .inputFormat)
        try container.encode(outputFormat, forKey: .outputFormat)
        try container.encode(formatChanged, forKey: .formatChanged)
        try container.encode(replacedOriginal, forKey: .replacedOriginal)
        try container.encode(hasTransparency, forKey: .hasTransparency)
        try container.encode(originalSize, forKey: .originalSize)
        try container.encode(outputSize, forKey: .outputSize)
        try container.encode(inputBytes, forKey: .inputBytes)
        try container.encode(outputBytes, forKey: .outputBytes)
        try container.encode(savedBytes, forKey: .savedBytes)
        try container.encode(savedPercent, forKey: .savedPercent)
        try container.encode(ssim, forKey: .ssim)
        try container.encode(backend, forKey: .backend)
        try container.encode(reviewRecommended, forKey: .reviewRecommended)
        try container.encode(notice, forKey: .notice)
        try container.encode(error, forKey: .error)
        try container.encode(sourceHasHDRGainMap, forKey: .sourceHasHDRGainMap)
        try container.encode(preservesHDRGainMap, forKey: .preservesHDRGainMap)
    }
}

struct HeadlessBatchReport: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let dryRun: Bool
    let summary: HeadlessBatchSummary
    let results: [HeadlessImageResult]
}

struct HeadlessInspectItem: Codable, Equatable, Sendable {
    let path: String
    let format: String?
    let pixelSize: HeadlessPixelSize?
    let byteCount: Int64
    let hasTransparency: Bool?
    let isAnimatedPNG: Bool
    let hasEmbeddedICCProfile: Bool?
    let orientation: Int32?
    let dpiWidth: Double?
    let dpiHeight: Double?
    let jpegSubsampling: String?
    let error: String?
    var hasHDRGainMap: Bool = false

    enum CodingKeys: String, CodingKey {
        case path
        case format
        case pixelSize
        case byteCount
        case hasTransparency
        case isAnimatedPNG
        case hasEmbeddedICCProfile
        case orientation
        case dpiWidth
        case dpiHeight
        case jpegSubsampling
        case error
        case hasHDRGainMap
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(format, forKey: .format)
        try container.encode(pixelSize, forKey: .pixelSize)
        try container.encode(byteCount, forKey: .byteCount)
        try container.encode(hasTransparency, forKey: .hasTransparency)
        try container.encode(isAnimatedPNG, forKey: .isAnimatedPNG)
        try container.encode(hasEmbeddedICCProfile, forKey: .hasEmbeddedICCProfile)
        try container.encode(orientation, forKey: .orientation)
        try container.encode(dpiWidth, forKey: .dpiWidth)
        try container.encode(dpiHeight, forKey: .dpiHeight)
        try container.encode(jpegSubsampling, forKey: .jpegSubsampling)
        try container.encode(error, forKey: .error)
        try container.encode(hasHDRGainMap, forKey: .hasHDRGainMap)
    }
}

struct HeadlessInspectReport: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let items: [HeadlessInspectItem]
}

struct HeadlessToolStatus: Codable, Equatable, Sendable {
    let name: String
    let path: String?
    let available: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case path
        case available
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(path, forKey: .path)
        try container.encode(available, forKey: .available)
    }
}

struct HeadlessVersionReport: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let version: String
    let executablePath: String
    let toolsDirectory: String?
    let allToolsAvailable: Bool
    let tools: [HeadlessToolStatus]
    let aiDirectory: String?
    let aiSetupPath: String?
    let skillPath: String?

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case version
        case executablePath
        case toolsDirectory
        case allToolsAvailable
        case tools
        case aiDirectory
        case aiSetupPath
        case skillPath
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(version, forKey: .version)
        try container.encode(executablePath, forKey: .executablePath)
        try container.encode(toolsDirectory, forKey: .toolsDirectory)
        try container.encode(allToolsAvailable, forKey: .allToolsAvailable)
        try container.encode(tools, forKey: .tools)
        try container.encode(aiDirectory, forKey: .aiDirectory)
        try container.encode(aiSetupPath, forKey: .aiSetupPath)
        try container.encode(skillPath, forKey: .skillPath)
    }
}

final class HeadlessCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var activeEngines: [ObjectIdentifier: CompressionEngine] = [:]

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func register(_ engine: CompressionEngine) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return false }
        activeEngines[ObjectIdentifier(engine)] = engine
        return true
    }

    func unregister(_ engine: CompressionEngine) {
        lock.lock()
        activeEngines.removeValue(forKey: ObjectIdentifier(engine))
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let engines = Array(activeEngines.values)
        lock.unlock()
        for engine in engines {
            engine.cancel()
        }
    }
}

enum HeadlessCompression {
    static let schemaVersion = 1
    static let fallbackVersion = "1.6.1"
    static let requiredToolNames = ["cjpegli", "cwebp", "jpegtran", "oxipng", "pngquant"]
    static let abandonedSessionGracePeriod: TimeInterval = 600
    private static let supportedExtensions: Set<String> = LitheImageFormat.supportedFileExtensions

    static func defaultJobCount(
        activeProcessorCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) -> Int {
        CompressionConcurrencyPolicy.defaultLimit(activeProcessorCount: activeProcessorCount)
    }

    static func resolvedExecutableURL(
        executablePath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        ToolRunner.resolveCLIExecutableURL(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        )
    }

    static func bundleContentsDirectory(
        executablePath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let executable = resolvedExecutableURL(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        ) else {
            return nil
        }
        let helpers = executable.deletingLastPathComponent()
        let contents = helpers.deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers",
              contents.lastPathComponent == "Contents" else {
            return nil
        }
        return contents
    }

    static func appVersion(
        executablePath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> String {
        if let contents = bundleContentsDirectory(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        ) {
            let plistURL = contents.appendingPathComponent("Info.plist")
            if let data = try? Data(contentsOf: plistURL),
               let plist = try? PropertyListSerialization.propertyList(
                   from: data,
                   format: nil
               ) as? [String: Any],
               let version = plist["CFBundleShortVersionString"] as? String,
               !version.isEmpty {
                return version
            }
        }
        return fallbackVersion
    }

    static func bundledAIDirectory(
        executablePath: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let contents = bundleContentsDirectory(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        ) else {
            return nil
        }
        let aiURL = contents
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("AI", isDirectory: true)
            .standardizedFileURL
        var isDirectory = ObjCBool(false)
        guard fileManager.fileExists(atPath: aiURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return nil
        }
        return aiURL
    }

    static func versionReport(
        executablePath: String? = nil,
        toolsDirectory: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> HeadlessVersionReport {
        let resolvedTools = toolsDirectory ?? ToolRunner.defaultCLIToolsDirectory(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        )
        let runner = ToolRunner(toolsDirectory: resolvedTools)
        let statuses = requiredToolNames.map { name -> HeadlessToolStatus in
            let url = runner.bundledTool(named: name)
            return HeadlessToolStatus(name: name, path: url?.path, available: url != nil)
        }
        let aiDir = bundledAIDirectory(
            executablePath: executablePath,
            environment: environment,
            fileManager: fileManager
        )
        let aiSetup = aiDir?.appendingPathComponent("ai-setup.md")
        let skill = aiDir?.appendingPathComponent("SKILL.md")
        return HeadlessVersionReport(
            schemaVersion: schemaVersion,
            version: appVersion(
                executablePath: executablePath,
                environment: environment,
                fileManager: fileManager
            ),
            executablePath: resolvedExecutableURL(
                executablePath: executablePath,
                environment: environment,
                fileManager: fileManager
            )?.path ?? "",
            toolsDirectory: resolvedTools?.path,
            allToolsAvailable: statuses.allSatisfy(\.available),
            tools: statuses,
            aiDirectory: aiDir?.path,
            aiSetupPath: aiSetup.flatMap { fileManager.fileExists(atPath: $0.path) ? $0.path : nil },
            skillPath: skill.flatMap { fileManager.fileExists(atPath: $0.path) ? $0.path : nil }
        )
    }

    static func inspect(
        paths: [String],
        fileManager: FileManager = .default
    ) throws -> HeadlessInspectReport {
        guard !paths.isEmpty else {
            throw HeadlessError.invalidArgument("请至少提供一个图片路径。")
        }
        if paths.count == 1 {
            return HeadlessInspectReport(
                schemaVersion: schemaVersion,
                items: [inspectSingle(path: paths[0], fileManager: fileManager)]
            )
        }
        let workerCount = min(defaultJobCount(), paths.count)
        let lock = NSLock()
        var results = Array<HeadlessInspectItem?>(repeating: nil, count: paths.count)
        var nextIndex = 0
        let group = DispatchGroup()
        let queue = DispatchQueue(
            label: "com.lithe.cli.inspect",
            qos: .userInitiated,
            attributes: .concurrent
        )
        for _ in 0 ..< workerCount {
            group.enter()
            queue.async {
                defer { group.leave() }
                while true {
                    lock.lock()
                    let index = nextIndex
                    nextIndex += 1
                    lock.unlock()
                    guard index < paths.count else { return }
                    let item = inspectSingle(path: paths[index], fileManager: fileManager)
                    lock.lock()
                    results[index] = item
                    lock.unlock()
                }
            }
        }
        group.wait()
        return HeadlessInspectReport(
            schemaVersion: schemaVersion,
            items: results.compactMap { $0 }
        )
    }

    static func compress(
        options: HeadlessCompressOptions,
        toolsDirectory: URL? = nil,
        sessionBaseDirectory: URL? = nil,
        cancellationToken: HeadlessCancellationToken = HeadlessCancellationToken(),
        fileManager: FileManager = .default
    ) throws -> HeadlessBatchReport {
        let resolvedTools = toolsDirectory ?? ToolRunner.defaultCLIToolsDirectory(
            fileManager: fileManager
        )
        let inputs = try validateAndExpandInputs(options: options, fileManager: fileManager)
        guard let resolvedTools else {
            throw HeadlessError.toolsUnavailable(
                "未找到 Lithe 内嵌压缩工具目录（Contents/Resources/Tools）；请从完整的 Lithe.app 中运行，或设置 LITHE_TOOLS_DIR。"
            )
        }

        if inputs.isEmpty {
            return makeBatchReport(results: [], dryRun: options.dryRun)
        }

        let inputKeys = Set(inputs.map { collisionKey(for: $0, fileManager: fileManager) })
        let precheck = detectPrecheckConflicts(
            inputs: inputs,
            options: options,
            inputKeys: inputKeys,
            fileManager: fileManager
        )
        let precheckConflicts = precheck.conflicts

        let baseDirectory = sessionBaseDirectory ?? SessionFileStore.cliBaseDirectory(
            fileManager: fileManager
        )
        SessionFileStore.cleanAbandonedSessions(
            fileManager: fileManager,
            baseDirectory: baseDirectory,
            requireSessionLock: true,
            minimumAge: abandonedSessionGracePeriod
        )
        let fileStore = try SessionFileStore(
            fileManager: fileManager,
            baseDirectory: baseDirectory,
            useSessionLock: true
        )
        defer { fileStore.cleanup() }

        let workerCount = min(max(1, options.jobs), inputs.count)
        let existingInputs = inputs.filter { fileManager.fileExists(atPath: $0.path) }
        if !existingInputs.isEmpty {
            try fileStore.ensureTemporaryCapacity(
                for: existingInputs,
                concurrencyWindow: workerCount
            )
        }

        let commitCoordinator = BatchCommitCoordinator(
            batchInputKeys: inputKeys,
            plannedOutputOwners: precheck.plannedOutputOwners,
            fileManager: fileManager
        )
        let resultsLock = NSLock()
        var results = Array<HeadlessImageResult?>(repeating: nil, count: inputs.count)
        var nextIndex = 0
        let group = DispatchGroup()
        let queue = DispatchQueue(
            label: "com.lithe.cli.workers",
            qos: .userInitiated,
            attributes: .concurrent
        )

        for _ in 0 ..< workerCount {
            group.enter()
            queue.async {
                defer { group.leave() }
                while true {
                    resultsLock.lock()
                    let index = nextIndex
                    nextIndex += 1
                    resultsLock.unlock()
                    guard index < inputs.count else { return }

                    let sourceURL = inputs[index]
                    let result: HeadlessImageResult
                    if let conflictMessage = precheckConflicts[index] {
                        result = failedResult(
                            inputURL: sourceURL,
                            inputBytes: fileSize(of: sourceURL, fileManager: fileManager),
                            error: conflictMessage
                        )
                    } else if cancellationToken.isCancelled {
                        result = failedResult(
                            inputURL: sourceURL,
                            inputBytes: fileSize(of: sourceURL, fileManager: fileManager),
                            error: HeadlessError.cancelled.localizedDescription
                        )
                    } else {
                        result = processSingleImage(
                            sourceURL: sourceURL,
                            options: options,
                            outerConcurrency: workerCount,
                            toolsDirectory: resolvedTools,
                            fileStore: fileStore,
                            commitCoordinator: commitCoordinator,
                            cancellationToken: cancellationToken,
                            fileManager: fileManager
                        )
                    }
                    resultsLock.lock()
                    results[index] = result
                    resultsLock.unlock()
                }
            }
        }
        group.wait()

        return makeBatchReport(
            results: results.compactMap { $0 },
            dryRun: options.dryRun
        )
    }

    static func encodeJSON<T: Encodable>(_ value: T, prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        } else {
            encoder.outputFormatting = [.sortedKeys]
        }
        return try encoder.encode(value)
    }

    static func canonicalFileURL(_ url: URL, fileManager: FileManager = .default) -> URL {
        let standardized = url.standardizedFileURL
        if fileManager.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().standardizedFileURL
        }
        var current = standardized
        var missingComponents: [String] = []
        while !fileManager.fileExists(atPath: current.path) {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            missingComponents.append(current.lastPathComponent)
            current = parent
        }
        var resolved = current.resolvingSymlinksInPath().standardizedFileURL
        for component in missingComponents.reversed() {
            resolved.appendPathComponent(component)
        }
        return resolved.standardizedFileURL
    }

    static func collisionKey(for url: URL, fileManager: FileManager = .default) -> String {
        let canonical = canonicalFileURL(url, fileManager: fileManager)
        var probe = canonical
        while !fileManager.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        let supportsCaseSensitive = (try? probe.resourceValues(
            forKeys: [.volumeSupportsCaseSensitiveNamesKey]
        ).volumeSupportsCaseSensitiveNames) ?? false
        return supportsCaseSensitive ? canonical.path : canonical.path.lowercased()
    }

    private static func validateAndExpandInputs(
        options: HeadlessCompressOptions,
        fileManager: FileManager
    ) throws -> [URL] {
        guard !options.paths.isEmpty else {
            throw HeadlessError.invalidArgument("请至少提供一个图片路径。")
        }
        guard options.jobs >= 1 else {
            throw HeadlessError.invalidArgument("--jobs 必须为正整数。")
        }
        if let pngColors = options.pngColors {
            guard PNGPaletteCandidatePolicy.maximumColors.contains(pngColors) else {
                throw HeadlessError.invalidArgument("--png-colors 仅支持 64、128、192 或 256。")
            }
            if options.format != .auto && options.format != .png {
                throw HeadlessError.invalidArgument("--png-colors 仅用于 PNG 输出，不能与 --format \(options.format.rawValue) 同时使用。")
            }
        }
        let outputModeCount = [
            options.outputPath != nil,
            options.outputDir != nil,
            options.inPlace,
        ].filter { $0 }.count
        guard outputModeCount <= 1 else {
            throw HeadlessError.invalidArgument("-o/--output、--out-dir 和 --in-place 不能同时使用。")
        }

        var expanded: [URL] = []
        var seenKeys: Set<String> = []
        for rawPath in options.paths {
            let url = URL(fileURLWithPath: rawPath).standardizedFileURL
            var isDirectory = ObjCBool(false)
            if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                guard options.recursive else {
                    throw HeadlessError.invalidArgument(
                        "输入路径是目录：\(rawPath)；如需递归扫描请添加 --recursive。"
                    )
                }
                let discovered = try scanDirectory(url, fileManager: fileManager)
                for fileURL in discovered {
                    let key = collisionKey(for: fileURL, fileManager: fileManager)
                    if seenKeys.insert(key).inserted {
                        expanded.append(fileURL)
                    }
                }
            } else {
                let key = collisionKey(for: url, fileManager: fileManager)
                if seenKeys.insert(key).inserted {
                    expanded.append(url)
                }
            }
        }

        if let outputPath = options.outputPath {
            guard expanded.count == 1, let singleInput = expanded.first else {
                throw HeadlessError.invalidArgument("-o/--output 仅支持单张图片输入。")
            }
            let outputURL = URL(fileURLWithPath: outputPath).standardizedFileURL
            var isOutputDir = ObjCBool(false)
            if fileManager.fileExists(atPath: outputURL.path, isDirectory: &isOutputDir),
               isOutputDir.boolValue {
                throw HeadlessError.invalidArgument(
                    "-o/--output 指向目录：\(outputPath)；请使用 --out-dir。"
                )
            }
            if collisionKey(for: outputURL, fileManager: fileManager)
                == collisionKey(for: singleInput, fileManager: fileManager) {
                throw HeadlessError.invalidArgument(
                    "输出路径与原图相同，已拒绝隐式原地覆盖；如需原地替换请显式使用 --in-place。"
                )
            }
        }

        if let outputDir = options.outputDir {
            let outputDirURL = URL(fileURLWithPath: outputDir, isDirectory: true).standardizedFileURL
            var isDir = ObjCBool(false)
            if fileManager.fileExists(atPath: outputDirURL.path, isDirectory: &isDir),
               !isDir.boolValue {
                throw HeadlessError.invalidArgument("--out-dir 不是目录：\(outputDir)")
            }
        }

        return expanded
    }

    private static func scanDirectory(_ directory: URL, fileManager: FileManager) throws -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw HeadlessError.invalidArgument("无法读取目录：\(directory.path)")
        }
        var files: [URL] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            guard values?.isRegularFile == true else { continue }
            if supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                files.append(fileURL.standardizedFileURL)
            }
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func detectPrecheckConflicts(
        inputs: [URL],
        options: HeadlessCompressOptions,
        inputKeys: Set<String>,
        fileManager: FileManager
    ) -> (conflicts: [Int: String], plannedOutputOwners: [String: String]) {
        var conflicts: [Int: String] = [:]
        var plannedOutputOwners: [String: String] = [:]
        guard let outputDir = options.outputDir else {
            return (conflicts, plannedOutputOwners)
        }
        let outDirURL = URL(fileURLWithPath: outputDir, isDirectory: true).standardizedFileURL
        var outputOwners: [String: [Int]] = [:]
        for (index, inputURL) in inputs.enumerated() {
            let sourceKey = collisionKey(for: inputURL, fileManager: fileManager)
            let stem = inputURL.deletingPathExtension().lastPathComponent
            let ext = inputURL.pathExtension.lowercased()
            let plannedFormats: [LitheImageFormat]
            if let target = options.format.targetFormat {
                plannedFormats = [target]
            } else if let detected = LitheImageFormat.fromFileExtension(ext) {
                if detected == .bmp && options.allowAutoConvertToWebP {
                    plannedFormats = [.webp]
                } else {
                    plannedFormats = [detected]
                }
            } else {
                plannedFormats = [.png]
            }
            for format in plannedFormats {
                let target = outDirURL
                    .appendingPathComponent(stem)
                    .appendingPathExtension(format.fileExtension)
                let targetKey = collisionKey(for: target, fileManager: fileManager)
                outputOwners[targetKey, default: []].append(index)
                plannedOutputOwners[targetKey] = sourceKey
                if inputKeys.contains(targetKey) {
                    conflicts[index] = "计划输出路径 \(target.lastPathComponent) 与本批次输入文件冲突，已拒绝覆盖并保留原图。"
                }
            }
        }
        for (targetKey, indices) in outputOwners where indices.count > 1 {
            plannedOutputOwners.removeValue(forKey: targetKey)
            for index in indices {
                conflicts[index] = "本批次多张图片计划写入同一输出路径（\(inputs[index].deletingPathExtension().lastPathComponent)），已拒绝互相覆盖并保留原图。"
            }
        }
        return (conflicts, plannedOutputOwners)
    }

    private struct EvaluationOutcome {
        let inputFormat: LitheImageFormat
        let hasTransparency: Bool
        var hasHDRGainMap: Bool = false
        let originalSize: ImagePixelSize
        let originalBytes: Int64
        let selectedCandidate: CompressionCandidate?
        let reviewRecommended: Bool
        let failureMessage: String?
        var needsFormatConversion: Bool = false
    }

    private static func processSingleImage(
        sourceURL: URL,
        options: HeadlessCompressOptions,
        outerConcurrency: Int,
        toolsDirectory: URL,
        fileStore: SessionFileStore,
        commitCoordinator: BatchCommitCoordinator,
        cancellationToken: HeadlessCancellationToken,
        fileManager: FileManager
    ) -> HeadlessImageResult {
        let inputBytes = fileSize(of: sourceURL, fileManager: fileManager)
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return failedResult(
                inputURL: sourceURL,
                inputBytes: 0,
                error: FileLifecycleError.sourceMissing(sourceURL).localizedDescription
            )
        }

        let itemID = UUID()
        defer { fileStore.removeItemDirectory(for: itemID) }
        let generation = 1
        let snapshotURL: URL
        do {
            snapshotURL = try fileStore.createSnapshot(sourceURL: sourceURL, itemID: itemID)
        } catch {
            return failedResult(
                inputURL: sourceURL,
                inputBytes: inputBytes,
                error: error.localizedDescription
            )
        }

        let runner = ToolRunner(toolsDirectory: toolsDirectory)
        let engine = CompressionEngine(toolRunner: runner, outerConcurrency: outerConcurrency)
        guard cancellationToken.register(engine) else {
            return failedResult(
                inputURL: sourceURL,
                inputBytes: inputBytes,
                error: HeadlessError.cancelled.localizedDescription
            )
        }
        defer { cancellationToken.unregister(engine) }

        let evaluation: EvaluationOutcome
        do {
            evaluation = try evaluateCandidate(
                snapshotURL: snapshotURL,
                itemID: itemID,
                generation: generation,
                options: options,
                engine: engine,
                fileStore: fileStore
            )
        } catch {
            return failedResult(
                inputURL: sourceURL,
                inputBytes: inputBytes,
                error: error.localizedDescription
            )
        }

        guard let candidate = evaluation.selectedCandidate else {
            if evaluation.needsFormatConversion {
                let notice = "\(evaluation.inputFormat.displayName) 为无压缩位图，需要转换格式后才能压缩（可使用 --format webp / --format png / --format jpeg，或添加 --auto-webp）。"
                return HeadlessImageResult(
                    status: "needs_format_conversion",
                    inputPath: sourceURL.path,
                    outputPath: nil,
                    inputFormat: evaluation.inputFormat.rawValue,
                    outputFormat: nil,
                    formatChanged: false,
                    replacedOriginal: false,
                    hasTransparency: evaluation.hasTransparency,
                    originalSize: HeadlessPixelSize(evaluation.originalSize),
                    outputSize: nil,
                    inputBytes: evaluation.originalBytes,
                    outputBytes: evaluation.originalBytes,
                    savedBytes: 0,
                    savedPercent: 0,
                    ssim: nil,
                    backend: nil,
                    reviewRecommended: false,
                    notice: notice,
                    error: nil,
                    sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                    preservesHDRGainMap: false
                )
            }
            let notice = "原图已是较优结果，未生成新文件。"
            return HeadlessImageResult(
                status: "no_benefit",
                inputPath: sourceURL.path,
                outputPath: nil,
                inputFormat: evaluation.inputFormat.rawValue,
                outputFormat: evaluation.inputFormat.rawValue,
                formatChanged: false,
                replacedOriginal: false,
                hasTransparency: evaluation.hasTransparency,
                originalSize: HeadlessPixelSize(evaluation.originalSize),
                outputSize: HeadlessPixelSize(evaluation.originalSize),
                inputBytes: evaluation.originalBytes,
                outputBytes: evaluation.originalBytes,
                savedBytes: 0,
                savedPercent: 0,
                ssim: nil,
                backend: nil,
                reviewRecommended: false,
                notice: notice,
                error: nil,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: false
            )
        }

        let formatChanged = candidate.format != evaluation.inputFormat
        let outputSize = candidate.pixelSize ?? evaluation.originalSize
        let savedBytes = evaluation.originalBytes - candidate.byteCount
        let savedPercent = computeSavedPercent(
            inputBytes: evaluation.originalBytes,
            savedBytes: savedBytes
        )
        let roundedSSIM = (candidate.ssim * 10_000).rounded() / 10_000

        if let outputPath = options.outputPath {
            let outputURL = URL(fileURLWithPath: outputPath).standardizedFileURL
            if let extensionError = validateExplicitOutputExtension(
                outputURL: outputURL,
                actualFormat: candidate.format
            ) {
                return failedResult(
                    inputURL: sourceURL,
                    inputFormat: evaluation.inputFormat.rawValue,
                    hasTransparency: evaluation.hasTransparency,
                    originalSize: evaluation.originalSize,
                    inputBytes: evaluation.originalBytes,
                    error: extensionError,
                    sourceHasHDRGainMap: evaluation.hasHDRGainMap
                )
            }
        }

        if options.dryRun {
            let notice = composeNotice(
                inputFormat: evaluation.inputFormat,
                outputFormat: candidate.format,
                requestedFormat: options.format,
                inPlace: options.inPlace,
                sourceName: sourceURL.lastPathComponent,
                outputName: plannedDisplayName(sourceURL: sourceURL, format: candidate.format, options: options),
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: candidate.preservesHDRGainMap,
                requestedPreserveHDR: options.preserveHDRGainMap,
                reviewRecommended: evaluation.reviewRecommended,
                dryRun: true
            )
            return HeadlessImageResult(
                status: "compressed",
                inputPath: sourceURL.path,
                outputPath: nil,
                inputFormat: evaluation.inputFormat.rawValue,
                outputFormat: candidate.format.rawValue,
                formatChanged: formatChanged,
                replacedOriginal: false,
                hasTransparency: evaluation.hasTransparency,
                originalSize: HeadlessPixelSize(evaluation.originalSize),
                outputSize: HeadlessPixelSize(outputSize),
                inputBytes: evaluation.originalBytes,
                outputBytes: candidate.byteCount,
                savedBytes: savedBytes,
                savedPercent: savedPercent,
                ssim: roundedSSIM,
                backend: candidate.backend.rawValue,
                reviewRecommended: evaluation.reviewRecommended,
                notice: notice,
                error: nil,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: candidate.preservesHDRGainMap
            )
        }

        if cancellationToken.isCancelled {
            return failedResult(
                inputURL: sourceURL,
                inputFormat: evaluation.inputFormat.rawValue,
                hasTransparency: evaluation.hasTransparency,
                originalSize: evaluation.originalSize,
                inputBytes: evaluation.originalBytes,
                error: HeadlessError.cancelled.localizedDescription,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap
            )
        }

        let commit = commitCoordinator.commit(
            candidateURL: candidate.url,
            snapshotURL: snapshotURL,
            sourceURL: sourceURL,
            format: candidate.format,
            formatChanged: formatChanged,
            options: options,
            fileStore: fileStore
        )

        switch commit {
        case let .success(finalURL, replacedOriginal):
            let notice = composeNotice(
                inputFormat: evaluation.inputFormat,
                outputFormat: candidate.format,
                requestedFormat: options.format,
                inPlace: options.inPlace,
                sourceName: sourceURL.lastPathComponent,
                outputName: finalURL.lastPathComponent,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: candidate.preservesHDRGainMap,
                requestedPreserveHDR: options.preserveHDRGainMap,
                reviewRecommended: evaluation.reviewRecommended,
                dryRun: false
            )
            return HeadlessImageResult(
                status: "compressed",
                inputPath: sourceURL.path,
                outputPath: finalURL.path,
                inputFormat: evaluation.inputFormat.rawValue,
                outputFormat: candidate.format.rawValue,
                formatChanged: formatChanged,
                replacedOriginal: replacedOriginal,
                hasTransparency: evaluation.hasTransparency,
                originalSize: HeadlessPixelSize(evaluation.originalSize),
                outputSize: HeadlessPixelSize(outputSize),
                inputBytes: evaluation.originalBytes,
                outputBytes: candidate.byteCount,
                savedBytes: savedBytes,
                savedPercent: savedPercent,
                ssim: roundedSSIM,
                backend: candidate.backend.rawValue,
                reviewRecommended: evaluation.reviewRecommended,
                notice: notice,
                error: nil,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: candidate.preservesHDRGainMap
            )
        case let .failure(message, preservedOutputURL):
            return HeadlessImageResult(
                status: "failed",
                inputPath: sourceURL.path,
                outputPath: preservedOutputURL?.path,
                inputFormat: evaluation.inputFormat.rawValue,
                outputFormat: preservedOutputURL != nil ? candidate.format.rawValue : nil,
                formatChanged: preservedOutputURL != nil ? formatChanged : false,
                replacedOriginal: false,
                hasTransparency: evaluation.hasTransparency,
                originalSize: HeadlessPixelSize(evaluation.originalSize),
                outputSize: preservedOutputURL != nil ? HeadlessPixelSize(outputSize) : nil,
                inputBytes: evaluation.originalBytes,
                outputBytes: evaluation.originalBytes,
                savedBytes: 0,
                savedPercent: 0,
                ssim: preservedOutputURL != nil ? roundedSSIM : nil,
                backend: preservedOutputURL != nil ? candidate.backend.rawValue : nil,
                reviewRecommended: false,
                notice: preservedOutputURL.map { "已保留新文件 \($0.lastPathComponent) 与原图。" },
                error: message,
                sourceHasHDRGainMap: evaluation.hasHDRGainMap,
                preservesHDRGainMap: preservedOutputURL != nil ? candidate.preservesHDRGainMap : false
            )
        }
    }

    private static func evaluateCandidate(
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        options: HeadlessCompressOptions,
        engine: CompressionEngine,
        fileStore: SessionFileStore
    ) throws -> EvaluationOutcome {
        let decoded = try ImageDecoder.decode(snapshotURL)
        var outcome = try evaluateCandidate(
            decoded: decoded,
            snapshotURL: snapshotURL,
            itemID: itemID,
            generation: generation,
            options: options,
            engine: engine,
            fileStore: fileStore
        )
        outcome.hasHDRGainMap = decoded.hasHDRGainMap
        return outcome
    }

    private static func evaluateCandidate(
        decoded: DecodedImage,
        snapshotURL: URL,
        itemID: UUID,
        generation: Int,
        options: HeadlessCompressOptions,
        engine: CompressionEngine,
        fileStore: SessionFileStore
    ) throws -> EvaluationOutcome {
        let originalSize = decoded.pixelSize
        let originalBytes = try fileSizeOrThrow(snapshotURL)
        let isResized = options.resize?.targetSize(for: originalSize) != nil
        let quality = options.quality.compressionQuality
        let minimumSSIM = options.quality.minimumSSIM
        let preferences = options.preferences
        let sameFormatPreferences = options.sameFormatPreferences

        if decoded.hasTransparency {
            if options.format == .jpeg {
                throw CompressionEngineError.validationFailed("透明图片不能转为 JPEG")
            }
            if options.format == .bmp {
                throw CompressionEngineError.validationFailed("透明图片不能转为 BMP")
            }
        }
        if options.pngColors != nil, decoded.format != .png {
            throw HeadlessError.invalidArgument("--png-colors 仅支持 PNG 输入。")
        }

        func engineOutcome(_ result: CompressionResult) -> EvaluationOutcome {
            EvaluationOutcome(
                inputFormat: result.inputFormat,
                hasTransparency: result.hasTransparency,
                originalSize: result.originalPixelSize ?? originalSize,
                originalBytes: result.originalByteCount,
                selectedCandidate: result.selectedCandidate,
                reviewRecommended: result.reviewRecommended,
                failureMessage: result.candidateFailureMessage,
                needsFormatConversion: result.needsFormatConversion
            )
        }

        func makeOutcome(
            _ candidate: CompressionCandidate?,
            accepts: Bool,
            review: Bool = false,
            failure: String? = nil
        ) -> EvaluationOutcome {
            EvaluationOutcome(
                inputFormat: decoded.format,
                hasTransparency: decoded.hasTransparency,
                originalSize: originalSize,
                originalBytes: originalBytes,
                selectedCandidate: accepts ? candidate : nil,
                reviewRecommended: accepts && review,
                failureMessage: failure
            )
        }

        func needsConversionOutcome() -> EvaluationOutcome {
            EvaluationOutcome(
                inputFormat: decoded.format,
                hasTransparency: decoded.hasTransparency,
                originalSize: originalSize,
                originalBytes: originalBytes,
                selectedCandidate: nil,
                reviewRecommended: false,
                failureMessage: nil,
                needsFormatConversion: true
            )
        }

        func rethrowIfCancelled(_ error: Error) throws {
            if case CompressionEngineError.cancelled = error { throw error }
            if let toolError = error as? ToolRunnerError, case .cancelled = toolError {
                throw error
            }
        }

        func recompress(_ format: LitheImageFormat) throws -> CompressionCandidate {
            try engine.recompress(
                snapshotURL: snapshotURL,
                itemID: itemID,
                generation: generation,
                format: format,
                quality: quality,
                resize: options.resize,
                preserveHDR: options.preserveHDRGainMap,
                predecoded: decoded,
                fileStore: fileStore
            )
        }

        func acceptsSameFormat(_ candidate: CompressionCandidate) -> Bool {
            isResized
                || (candidate.ssim >= minimumSSIM
                    && CompressionPolicy.hasEffectiveSaving(
                        originalBytes: originalBytes,
                        resultBytes: candidate.byteCount
                    ))
        }

        func acceptsCrossFormat(_ candidate: CompressionCandidate) -> Bool {
            ExplicitRecompressionPolicy.accepts(
                originalBytes: originalBytes,
                resultBytes: candidate.byteCount,
                isResized: isResized
            )
        }

        // Standard preset path: delegates straight to CompressionEngine.compress for exact GUI parity.
        if options.pngColors == nil, let preset = options.quality.effectivePreset {
            switch options.format {
            case .auto:
                return engineOutcome(try engine.compress(
                    snapshotURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    preset: preset,
                    resize: options.resize,
                    preferences: preferences,
                    predecoded: decoded,
                    fileStore: fileStore
                ))
            case .png where decoded.format == .png:
                let result = try engine.compress(
                    snapshotURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    preset: preset,
                    resize: options.resize,
                    preferences: sameFormatPreferences,
                    predecoded: decoded,
                    fileStore: fileStore
                )
                let pngCandidate = result.pngCandidate
                let decision = CompressionPolicy.choose(
                    inputFormat: .png,
                    hasTransparency: result.hasTransparency,
                    originalBytes: result.originalByteCount,
                    preset: preset,
                    png: pngCandidate.map {
                        CandidateFacts(format: .png, byteCount: $0.byteCount, ssim: $0.ssim)
                    },
                    jpeg: nil,
                    isResized: isResized
                )
                if case let .candidate(_, reviewRecommended) = decision, let pngCandidate {
                    return EvaluationOutcome(
                        inputFormat: result.inputFormat,
                        hasTransparency: result.hasTransparency,
                        originalSize: result.originalPixelSize ?? originalSize,
                        originalBytes: result.originalByteCount,
                        selectedCandidate: pngCandidate,
                        reviewRecommended: reviewRecommended || pngCandidate.isBelowReferenceQuality,
                        failureMessage: result.candidateFailureMessage
                    )
                }
                return EvaluationOutcome(
                    inputFormat: result.inputFormat,
                    hasTransparency: result.hasTransparency,
                    originalSize: result.originalPixelSize ?? originalSize,
                    originalBytes: result.originalByteCount,
                    selectedCandidate: nil,
                    reviewRecommended: false,
                    failureMessage: result.candidateFailureMessage
                )
            default:
                if let target = options.format.targetFormat, target == decoded.format {
                    return engineOutcome(try engine.compress(
                        snapshotURL: snapshotURL,
                        itemID: itemID,
                        generation: generation,
                        preset: preset,
                        resize: options.resize,
                        preferences: sameFormatPreferences,
                        predecoded: decoded,
                        fileStore: fileStore
                    ))
                }
            }
        }

        // Custom quality level, explicit cross-format conversion, or explicit PNG palette count.
        let pngCandidateProvider: () throws -> CompressionCandidate? = {
            if let requestedColors = options.pngColors, decoded.format == .png {
                if requestedColors == PNGPaletteCandidatePolicy.initialMaximumColors {
                    return try recompress(.png)
                }
                let paletteCandidates = try engine.preparePNGPaletteCandidates(
                    snapshotURL: snapshotURL,
                    itemID: itemID,
                    generation: generation,
                    existingCandidates: [],
                    resize: options.resize,
                    targetMaximumColors: [requestedColors],
                    predecoded: decoded,
                    fileStore: fileStore
                )
                if let matched = paletteCandidates.first(where: {
                    $0.pngPaletteMaximumColors == requestedColors
                }) {
                    return matched
                }
                throw CompressionEngineError.validationFailed("无法生成 \(requestedColors) 色 PNG 候选")
            }
            return try recompress(.png)
        }

        // PNG recompression without explicit format; may also weigh an opaque-PNG JPEG candidate.
        func automaticPNGOutcome() throws -> EvaluationOutcome {
            if decoded.hasTransparency || !preferences.allowAutoConvertOpaquePNGToJPEG {
                guard let png = try pngCandidateProvider() else {
                    return makeOutcome(nil, accepts: false)
                }
                let accepts = options.pngColors != nil ? acceptsCrossFormat(png) : acceptsSameFormat(png)
                return makeOutcome(
                    png,
                    accepts: accepts,
                    review: png.ssim < minimumSSIM || png.isBelowReferenceQuality
                )
            }

            var pngCandidate: CompressionCandidate?
            var jpegCandidate: CompressionCandidate?
            var failures: [String] = []
            do {
                pngCandidate = try pngCandidateProvider()
            } catch {
                try rethrowIfCancelled(error)
                failures.append("PNG：\(error.localizedDescription)")
            }
            do {
                jpegCandidate = try recompress(.jpeg)
            } catch {
                try rethrowIfCancelled(error)
                failures.append("JPEG：\(error.localizedDescription)")
            }
            if pngCandidate == nil && jpegCandidate == nil {
                throw CompressionEngineError.validationFailed(failures.joined(separator: "；"))
            }
            let decision = chooseForQualityLevel(
                inputFormat: .png,
                hasTransparency: false,
                originalBytes: originalBytes,
                minimumSSIM: minimumSSIM,
                allowPNGWithoutThreshold: options.pngColors != nil,
                png: pngCandidate.map {
                    CandidateFacts(format: .png, byteCount: $0.byteCount, ssim: $0.ssim)
                },
                jpeg: jpegCandidate.map {
                    CandidateFacts(format: .jpeg, byteCount: $0.byteCount, ssim: $0.ssim)
                },
                isResized: isResized
            )
            let failureMessage = failures.isEmpty ? nil : failures.joined(separator: "；")
            switch decision {
            case let .candidate(format, reviewRecommended):
                let chosen = format == .jpeg ? jpegCandidate : pngCandidate
                return makeOutcome(
                    chosen,
                    accepts: true,
                    review: reviewRecommended
                        || (format == .png && chosen?.isBelowReferenceQuality == true),
                    failure: failureMessage
                )
            case .noBenefit, .needsFormatConversion:
                return makeOutcome(nil, accepts: false, failure: failureMessage)
            }
        }

        // Optional WebP competitor for traditional formats (--auto-webp) in custom-quality mode.
        func applyAutoWebP(to native: EvaluationOutcome) throws -> EvaluationOutcome {
            guard preferences.allowAutoConvertToWebP, decoded.format.isTraditionalFormat else {
                return native
            }
            var base = native
            base.needsFormatConversion = false
            let webp: CompressionCandidate
            do {
                webp = try recompress(.webp)
            } catch {
                try rethrowIfCancelled(error)
                let message = "WebP：\(error.localizedDescription)"
                return EvaluationOutcome(
                    inputFormat: base.inputFormat,
                    hasTransparency: base.hasTransparency,
                    originalSize: base.originalSize,
                    originalBytes: base.originalBytes,
                    selectedCandidate: base.selectedCandidate,
                    reviewRecommended: base.reviewRecommended,
                    failureMessage: [base.failureMessage, message].compactMap { $0 }.joined(separator: "；"),
                    needsFormatConversion: native.needsFormatConversion && base.selectedCandidate == nil
                )
            }
            guard acceptsSameFormat(webp) else { return base }
            if let nativeCandidate = base.selectedCandidate {
                let ratio = Double(webp.byteCount) / Double(max(1, nativeCandidate.byteCount))
                guard webp.ssim >= 0.95, ratio <= 0.80 else { return base }
            }
            return EvaluationOutcome(
                inputFormat: base.inputFormat,
                hasTransparency: base.hasTransparency,
                originalSize: base.originalSize,
                originalBytes: base.originalBytes,
                selectedCandidate: webp,
                reviewRecommended: webp.ssim < minimumSSIM,
                failureMessage: base.failureMessage
            )
        }

        switch options.format {
        case .jpeg:
            let candidate = try recompress(.jpeg)
            let accepts = decoded.format == .jpeg ? acceptsSameFormat(candidate) : acceptsCrossFormat(candidate)
            return makeOutcome(candidate, accepts: accepts, review: candidate.ssim < minimumSSIM)

        case .png:
            guard let candidate = try pngCandidateProvider() else {
                return makeOutcome(nil, accepts: false)
            }
            let accepts = decoded.format != .png || options.pngColors != nil
                ? acceptsCrossFormat(candidate)
                : acceptsSameFormat(candidate)
            return makeOutcome(
                candidate,
                accepts: accepts,
                review: candidate.ssim < minimumSSIM || candidate.isBelowReferenceQuality
            )

        case .webp, .heic, .avif, .tiff, .bmp:
            guard let target = options.format.targetFormat else {
                return makeOutcome(nil, accepts: false)
            }
            if target == .bmp, decoded.format == .bmp, !isResized {
                return needsConversionOutcome()
            }
            let candidate = try recompress(target)
            let accepts = target == decoded.format ? acceptsSameFormat(candidate) : acceptsCrossFormat(candidate)
            return makeOutcome(candidate, accepts: accepts, review: candidate.ssim < minimumSSIM)

        case .auto:
            let native: EvaluationOutcome
            switch decoded.format {
            case .jpeg, .webp, .heic, .avif, .tiff:
                let candidate = try recompress(decoded.format)
                native = makeOutcome(
                    candidate,
                    accepts: acceptsSameFormat(candidate),
                    review: candidate.ssim < minimumSSIM
                )
            case .png:
                native = try automaticPNGOutcome()
            case .bmp:
                if isResized {
                    native = makeOutcome(try recompress(.bmp), accepts: true)
                } else {
                    native = needsConversionOutcome()
                }
            }
            return try applyAutoWebP(to: native)
        }
    }

    private static func chooseForQualityLevel(
        inputFormat: LitheImageFormat,
        hasTransparency: Bool,
        originalBytes: Int64,
        minimumSSIM: Double,
        allowPNGWithoutThreshold: Bool,
        png: CandidateFacts?,
        jpeg: CandidateFacts?,
        isResized: Bool
    ) -> CompressionSelection {
        if isResized {
            if let png, png.byteCount > 0 {
                if let jpeg, jpeg.byteCount > 0 {
                    let jpegRatio = Double(jpeg.byteCount) / Double(max(1, png.byteCount))
                    if jpeg.ssim >= 0.95, jpegRatio <= 0.80 {
                        return .candidate(format: .jpeg, reviewRecommended: false)
                    }
                    if jpeg.ssim >= 0.90, jpegRatio <= 0.90 {
                        return .candidate(format: .png, reviewRecommended: true)
                    }
                }
                return .candidate(format: .png, reviewRecommended: png.ssim < minimumSSIM)
            }
            if let jpeg, jpeg.byteCount > 0 {
                return .candidate(format: .jpeg, reviewRecommended: jpeg.ssim < minimumSSIM)
            }
            return .noBenefit
        }

        let acceptablePNG = png.flatMap {
            let passesQuality = allowPNGWithoutThreshold || $0.ssim >= minimumSSIM
            let passesSize = allowPNGWithoutThreshold
                ? ($0.byteCount > 0 && $0.byteCount < originalBytes)
                : CompressionPolicy.hasEffectiveSaving(
                    originalBytes: originalBytes,
                    resultBytes: $0.byteCount
                )
            return passesQuality && passesSize ? $0 : nil
        }
        let comparablePNG = png.flatMap {
            (allowPNGWithoutThreshold || $0.ssim >= minimumSSIM) ? $0 : nil
        }
        let acceptableJPEG = jpeg.flatMap {
            $0.ssim >= minimumSSIM
                && CompressionPolicy.hasEffectiveSaving(
                    originalBytes: originalBytes,
                    resultBytes: $0.byteCount
                ) ? $0 : nil
        }
        if inputFormat == .jpeg {
            guard acceptableJPEG != nil else { return .noBenefit }
            return .candidate(format: .jpeg, reviewRecommended: false)
        }
        if hasTransparency {
            guard acceptablePNG != nil else { return .noBenefit }
            return .candidate(format: .png, reviewRecommended: false)
        }
        guard let comparablePNG else { return .noBenefit }
        if let jpeg = acceptableJPEG {
            let jpegRatio = Double(jpeg.byteCount) / Double(max(1, comparablePNG.byteCount))
            if jpeg.ssim >= 0.95, jpegRatio <= 0.80 {
                return .candidate(format: .jpeg, reviewRecommended: false)
            }
            if acceptablePNG != nil, jpeg.ssim >= 0.90, jpegRatio <= 0.90 {
                return .candidate(format: .png, reviewRecommended: true)
            }
        }
        if acceptablePNG != nil {
            return .candidate(format: .png, reviewRecommended: false)
        }
        return .noBenefit
    }

    private static func inspectSingle(path: String, fileManager: FileManager) -> HeadlessInspectItem {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard fileManager.fileExists(atPath: url.path) else {
            return HeadlessInspectItem(
                path: url.path,
                format: nil,
                pixelSize: nil,
                byteCount: 0,
                hasTransparency: nil,
                isAnimatedPNG: false,
                hasEmbeddedICCProfile: nil,
                orientation: nil,
                dpiWidth: nil,
                dpiHeight: nil,
                jpegSubsampling: nil,
                error: FileLifecycleError.sourceMissing(url).localizedDescription
            )
        }
        let bytes = fileSize(of: url, fileManager: fileManager)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            let isAPNG = PNGAnimationDetector.containsAnimationControl(at: url)
            return HeadlessInspectItem(
                path: url.path,
                format: isAPNG ? LitheImageFormat.png.rawValue : nil,
                pixelSize: nil,
                byteCount: bytes,
                hasTransparency: nil,
                isAnimatedPNG: isAPNG,
                hasEmbeddedICCProfile: nil,
                orientation: nil,
                dpiWidth: nil,
                dpiHeight: nil,
                jpegSubsampling: nil,
                error: CompressionEngineError.decodeFailed.localizedDescription
            )
        }
        let type = CGImageSourceGetType(source) as String?
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        let dpiWidth = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
        let dpiHeight = (properties?[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue
        let headerSize: HeadlessPixelSize? = {
            guard let rawWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
                  let rawHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
                  rawWidth > 0, rawHeight > 0 else {
                return nil
            }
            let swapsDimensions = (5 ... 8).contains(orientation)
            return HeadlessPixelSize(
                width: swapsDimensions ? rawHeight : rawWidth,
                height: swapsDimensions ? rawWidth : rawHeight
            )
        }()

        if type == UTType.png.identifier {
            let animated = CGImageSourceGetCount(source) > 1
                || PNGAnimationDetector.containsAnimationControl(at: url)
            let hasICC = EmbeddedICCProfileDetector.containsProfile(at: url, format: .png)
            if animated {
                return HeadlessInspectItem(
                    path: url.path,
                    format: LitheImageFormat.png.rawValue,
                    pixelSize: headerSize,
                    byteCount: bytes,
                    hasTransparency: nil,
                    isAnimatedPNG: true,
                    hasEmbeddedICCProfile: hasICC,
                    orientation: orientation,
                    dpiWidth: dpiWidth,
                    dpiHeight: dpiHeight,
                    jpegSubsampling: nil,
                    error: CompressionEngineError.animatedPNG.localizedDescription,
                    hasHDRGainMap: false
                )
            }
            let decoded = try? ImageDecoder.decode(
                source: source,
                url: url,
                properties: properties,
                checkTransparency: true,
                checkPNGAnimation: false
            )
            return HeadlessInspectItem(
                path: url.path,
                format: LitheImageFormat.png.rawValue,
                pixelSize: decoded.map { HeadlessPixelSize($0.pixelSize) } ?? headerSize,
                byteCount: bytes,
                hasTransparency: decoded?.hasTransparency,
                isAnimatedPNG: false,
                hasEmbeddedICCProfile: decoded?.hasEmbeddedICCProfile ?? hasICC,
                orientation: orientation,
                dpiWidth: dpiWidth,
                dpiHeight: dpiHeight,
                jpegSubsampling: nil,
                error: decoded == nil ? CompressionEngineError.decodeFailed.localizedDescription : nil,
                hasHDRGainMap: false
            )
        }
        if type == UTType.jpeg.identifier {
            let hasICC = EmbeddedICCProfileDetector.containsProfile(at: url, format: .jpeg)
            let subsampling = JPEGChromaSubsamplingDetector.detect(at: url)?.displayName
            let hasHDR = ImageDecoder.hasHDRGainMap(in: source)
            return HeadlessInspectItem(
                path: url.path,
                format: LitheImageFormat.jpeg.rawValue,
                pixelSize: headerSize,
                byteCount: bytes,
                hasTransparency: false,
                isAnimatedPNG: false,
                hasEmbeddedICCProfile: hasICC,
                orientation: orientation,
                dpiWidth: dpiWidth,
                dpiHeight: dpiHeight,
                jpegSubsampling: subsampling,
                error: nil,
                hasHDRGainMap: hasHDR
            )
        }
        if type == UTType.bmp.identifier {
            if CGImageSourceGetCount(source) > 1 {
                return HeadlessInspectItem(
                    path: url.path,
                    format: LitheImageFormat.bmp.rawValue,
                    pixelSize: headerSize,
                    byteCount: bytes,
                    hasTransparency: nil,
                    isAnimatedPNG: false,
                    hasEmbeddedICCProfile: nil,
                    orientation: orientation,
                    dpiWidth: dpiWidth,
                    dpiHeight: dpiHeight,
                    jpegSubsampling: nil,
                    error: CompressionEngineError.animatedImage(.bmp).localizedDescription,
                    hasHDRGainMap: false
                )
            }
            guard let headerSize else {
                return HeadlessInspectItem(
                    path: url.path,
                    format: LitheImageFormat.bmp.rawValue,
                    pixelSize: nil,
                    byteCount: bytes,
                    hasTransparency: nil,
                    isAnimatedPNG: false,
                    hasEmbeddedICCProfile: nil,
                    orientation: orientation,
                    dpiWidth: dpiWidth,
                    dpiHeight: dpiHeight,
                    jpegSubsampling: nil,
                    error: CompressionEngineError.decodeFailed.localizedDescription,
                    hasHDRGainMap: false
                )
            }
            return HeadlessInspectItem(
                path: url.path,
                format: LitheImageFormat.bmp.rawValue,
                pixelSize: headerSize,
                byteCount: bytes,
                hasTransparency: false,
                isAnimatedPNG: false,
                hasEmbeddedICCProfile: properties?[kCGImagePropertyProfileName] != nil,
                orientation: orientation,
                dpiWidth: dpiWidth,
                dpiHeight: dpiHeight,
                jpegSubsampling: nil,
                error: nil,
                hasHDRGainMap: false
            )
        }

        let detectedFormat: LitheImageFormat? = switch type {
        case UTType.webP.identifier: .webp
        case UTType.heic.identifier, UTType.heif.identifier, "public.heics": .heic
        case "public.avif", "public.avis": .avif
        case UTType.tiff.identifier: .tiff
        default: nil
        }

        if let format = detectedFormat {
            do {
                let decoded = try ImageDecoder.decode(
                    source: source,
                    url: url,
                    properties: properties,
                    checkTransparency: true,
                    checkPNGAnimation: false
                )
                return HeadlessInspectItem(
                    path: url.path,
                    format: format.rawValue,
                    pixelSize: HeadlessPixelSize(decoded.pixelSize),
                    byteCount: bytes,
                    hasTransparency: decoded.hasTransparency,
                    isAnimatedPNG: false,
                    hasEmbeddedICCProfile: decoded.hasEmbeddedICCProfile,
                    orientation: orientation,
                    dpiWidth: dpiWidth,
                    dpiHeight: dpiHeight,
                    jpegSubsampling: nil,
                    error: nil,
                    hasHDRGainMap: decoded.hasHDRGainMap
                )
            } catch {
                let hasHDR = format.supportsHDRGainMap && ImageDecoder.hasHDRGainMap(in: source)
                return HeadlessInspectItem(
                    path: url.path,
                    format: format.rawValue,
                    pixelSize: headerSize,
                    byteCount: bytes,
                    hasTransparency: nil,
                    isAnimatedPNG: false,
                    hasEmbeddedICCProfile: nil,
                    orientation: orientation,
                    dpiWidth: dpiWidth,
                    dpiHeight: dpiHeight,
                    jpegSubsampling: nil,
                    error: error.localizedDescription,
                    hasHDRGainMap: hasHDR
                )
            }
        }

        return HeadlessInspectItem(
            path: url.path,
            format: type,
            pixelSize: headerSize,
            byteCount: bytes,
            hasTransparency: nil,
            isAnimatedPNG: false,
            hasEmbeddedICCProfile: nil,
            orientation: orientation,
            dpiWidth: dpiWidth,
            dpiHeight: dpiHeight,
            jpegSubsampling: nil,
            error: CompressionEngineError.unsupportedFormat.localizedDescription,
            hasHDRGainMap: false
        )
    }

    private static func validateExplicitOutputExtension(
        outputURL: URL,
        actualFormat: LitheImageFormat
    ) -> String? {
        let ext = outputURL.pathExtension.lowercased()
        switch actualFormat {
        case .png:
            guard ext == "png" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 PNG 不一致，已拒绝写入。"
            }
        case .jpeg:
            guard ext == "jpg" || ext == "jpeg" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 JPEG 不一致，已拒绝写入（如需保留 .png 后缀请使用 --format png）。"
            }
        case .webp:
            guard ext == "webp" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 WebP 不一致，已拒绝写入。"
            }
        case .heic:
            guard ext == "heic" || ext == "heif" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 HEIC 不一致，已拒绝写入。"
            }
        case .avif:
            guard ext == "avif" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 AVIF 不一致，已拒绝写入。"
            }
        case .tiff:
            guard ext == "tif" || ext == "tiff" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 TIFF 不一致，已拒绝写入。"
            }
        case .bmp:
            guard ext == "bmp" else {
                return "输出文件扩展名 .\(ext.isEmpty ? "(无)" : ext) 与实际输出格式 BMP 不一致，已拒绝写入。"
            }
        }
        return nil
    }

    private static func plannedDisplayName(
        sourceURL: URL,
        format: LitheImageFormat,
        options: HeadlessCompressOptions
    ) -> String {
        if let outputPath = options.outputPath {
            return URL(fileURLWithPath: outputPath).lastPathComponent
        }
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        if options.outputDir != nil {
            return "\(stem).\(format.fileExtension)"
        }
        if options.inPlace {
            if sourceURL.pathExtension.lowercased() == format.fileExtension
                || (format == .jpeg && sourceURL.pathExtension.lowercased() == "jpeg") {
                return sourceURL.lastPathComponent
            }
            return "\(stem).\(format.fileExtension)"
        }
        return "\(stem)-Lithed.\(format.fileExtension)"
    }

    private static func composeNotice(
        inputFormat: LitheImageFormat,
        outputFormat: LitheImageFormat,
        requestedFormat: HeadlessFormatOption,
        inPlace: Bool,
        sourceName: String,
        outputName: String,
        sourceHasHDRGainMap: Bool,
        preservesHDRGainMap: Bool,
        requestedPreserveHDR: Bool,
        reviewRecommended: Bool,
        dryRun: Bool
    ) -> String? {
        var parts: [String] = []
        if inputFormat != outputFormat {
            if inputFormat == .png, outputFormat == .jpeg, requestedFormat == .auto {
                if inPlace {
                    parts.append(
                        "不透明 PNG 已自动转为 JPEG，输出路径由 \(sourceName) 变更为 \(outputName)；如代码或文档中引用了原路径请同步更新（如需保留 .png 后缀请使用 --format png）。"
                    )
                } else {
                    parts.append(
                        "不透明 PNG 已自动转为 JPEG，输出为 \(outputName)（如需保留 PNG 格式请使用 --format png）。"
                    )
                }
            } else if outputFormat == .webp, requestedFormat == .auto {
                if inPlace {
                    parts.append(
                        "已自动将 \(inputFormat.displayName) 转为 WebP，输出路径由 \(sourceName) 变更为 \(outputName)；如代码或文档中引用了原路径请同步更新。"
                    )
                } else {
                    parts.append(
                        "已自动将 \(inputFormat.displayName) 转为 WebP，输出为 \(outputName)。"
                    )
                }
            } else if inPlace {
                parts.append(
                    "已按要求将 \(inputFormat.displayName) 转为 \(outputFormat.displayName)，输出路径由 \(sourceName) 变更为 \(outputName)；如代码或文档中引用了原路径请同步更新。"
                )
            } else {
                parts.append(
                    "已按要求将 \(inputFormat.displayName) 转为 \(outputFormat.displayName)，输出为 \(outputName)。"
                )
            }
        }
        if sourceHasHDRGainMap && !preservesHDRGainMap {
            if !requestedPreserveHDR {
                parts.append("已按要求移除 HDR 增益图（输出为 SDR）。")
            } else if !outputFormat.supportsHDRGainMap {
                parts.append("目标格式 \(outputFormat.displayName) 不支持 HDR 增益图，输出已转为 SDR。")
            }
        }
        if reviewRecommended {
            parts.append("建议人工核对原图与输出文件路径的画质差异。")
        }
        if dryRun {
            parts.append("演练模式（--dry-run），未写入磁盘。")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func failedResult(
        inputURL: URL,
        inputFormat: String? = nil,
        hasTransparency: Bool? = nil,
        originalSize: ImagePixelSize? = nil,
        inputBytes: Int64,
        error: String,
        sourceHasHDRGainMap: Bool = false
    ) -> HeadlessImageResult {
        HeadlessImageResult(
            status: "failed",
            inputPath: inputURL.path,
            outputPath: nil,
            inputFormat: inputFormat,
            outputFormat: nil,
            formatChanged: false,
            replacedOriginal: false,
            hasTransparency: hasTransparency,
            originalSize: originalSize.map(HeadlessPixelSize.init),
            outputSize: nil,
            inputBytes: inputBytes,
            outputBytes: inputBytes,
            savedBytes: 0,
            savedPercent: 0,
            ssim: nil,
            backend: nil,
            reviewRecommended: false,
            notice: nil,
            error: error,
            sourceHasHDRGainMap: sourceHasHDRGainMap,
            preservesHDRGainMap: false
        )
    }

    private static func makeBatchReport(
        results: [HeadlessImageResult],
        dryRun: Bool
    ) -> HeadlessBatchReport {
        var compressed = 0
        var noBenefit = 0
        var needsFormatConversion = 0
        var failed = 0
        var formatChangedCount = 0
        var reviewRecommendedCount = 0
        var inputBytes: Int64 = 0
        var outputBytes: Int64 = 0

        for item in results {
            switch item.status {
            case "compressed": compressed += 1
            case "no_benefit": noBenefit += 1
            case "needs_format_conversion": needsFormatConversion += 1
            default: failed += 1
            }
            if item.formatChanged { formatChangedCount += 1 }
            if item.reviewRecommended { reviewRecommendedCount += 1 }
            inputBytes += item.inputBytes
            outputBytes += item.outputBytes
        }
        let savedBytes = inputBytes - outputBytes
        let savedPercent = computeSavedPercent(inputBytes: inputBytes, savedBytes: savedBytes)
        return HeadlessBatchReport(
            schemaVersion: schemaVersion,
            dryRun: dryRun,
            summary: HeadlessBatchSummary(
                total: results.count,
                compressed: compressed,
                noBenefit: noBenefit,
                failed: failed,
                needsFormatConversion: needsFormatConversion,
                formatChangedCount: formatChangedCount,
                reviewRecommendedCount: reviewRecommendedCount,
                inputBytes: inputBytes,
                outputBytes: outputBytes,
                savedBytes: savedBytes,
                savedPercent: savedPercent
            ),
            results: results
        )
    }

    private static func computeSavedPercent(inputBytes: Int64, savedBytes: Int64) -> Double {
        guard inputBytes > 0 else { return 0 }
        return ((Double(savedBytes) / Double(inputBytes)) * 10_000).rounded() / 100
    }

    private static func fileSize(of url: URL, fileManager: FileManager) -> Int64 {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let number = attributes[.size] as? NSNumber else {
            return 0
        }
        return number.int64Value
    }

    private static func fileSizeOrThrow(_ url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw FileLifecycleError.invalidFile(url) }
        return Int64(size)
    }
}

private enum CommitOutcome {
    case success(URL, replacedOriginal: Bool)
    case failure(String, preservedOutputURL: URL?)
}

private final class BatchCommitCoordinator: @unchecked Sendable {
    private let lock = NSLock()
    private let batchInputKeys: Set<String>
    private let plannedOutputOwners: [String: String]
    private var reservedOutputKeys: Set<String> = []
    private let fileManager: FileManager

    init(
        batchInputKeys: Set<String>,
        plannedOutputOwners: [String: String],
        fileManager: FileManager
    ) {
        self.batchInputKeys = batchInputKeys
        self.plannedOutputOwners = plannedOutputOwners
        self.fileManager = fileManager
    }

    func commit(
        candidateURL: URL,
        snapshotURL: URL,
        sourceURL: URL,
        format: LitheImageFormat,
        formatChanged: Bool,
        options: HeadlessCompressOptions,
        fileStore: SessionFileStore
    ) -> CommitOutcome {
        lock.lock()
        defer { lock.unlock() }

        let sourceKey = HeadlessCompression.collisionKey(for: sourceURL, fileManager: fileManager)

        if options.inPlace {
            if !formatChanged {
                return commitInPlaceSameFormat(
                    candidateURL: candidateURL,
                    snapshotURL: snapshotURL,
                    sourceURL: sourceURL,
                    sourceKey: sourceKey,
                    fileStore: fileStore
                )
            } else {
                return commitInPlaceFormatChanged(
                    candidateURL: candidateURL,
                    snapshotURL: snapshotURL,
                    sourceURL: sourceURL,
                    sourceKey: sourceKey,
                    targetFormat: format,
                    overwrite: options.overwrite,
                    fileStore: fileStore
                )
            }
        }

        if let outputPath = options.outputPath {
            let targetURL = URL(fileURLWithPath: outputPath).standardizedFileURL
            return commitExplicitTarget(
                candidateURL: candidateURL,
                sourceURL: sourceURL,
                sourceKey: sourceKey,
                targetURL: targetURL,
                overwrite: options.overwrite,
                fileStore: fileStore
            )
        }

        if let outputDir = options.outputDir {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true).standardizedFileURL
            let targetURL = dirURL
                .appendingPathComponent(sourceURL.deletingPathExtension().lastPathComponent)
                .appendingPathExtension(format.fileExtension)
            return commitExplicitTarget(
                candidateURL: candidateURL,
                sourceURL: sourceURL,
                sourceKey: sourceKey,
                targetURL: targetURL,
                overwrite: options.overwrite,
                fileStore: fileStore
            )
        }

        // Default non-destructive mode: <stem>-Lithed[-N].<ext>
        let destinationDirectory = sourceURL.deletingLastPathComponent()
        let finalURL = OutputNaming.compressedURL(
            sourceURL: sourceURL,
            format: format,
            destinationDirectory: destinationDirectory,
            fileExists: { [fileManager, reservedOutputKeys, batchInputKeys] url in
                let key = HeadlessCompression.collisionKey(for: url, fileManager: fileManager)
                return fileManager.fileExists(atPath: url.path)
                    || reservedOutputKeys.contains(key)
                    || batchInputKeys.contains(key)
            }
        )
        let finalKey = HeadlessCompression.collisionKey(for: finalURL, fileManager: fileManager)
        do {
            try writeAtomicNewFile(
                candidateURL: candidateURL,
                targetURL: finalURL,
                permissionsFrom: sourceURL,
                fileStore: fileStore
            )
            reservedOutputKeys.insert(finalKey)
            return .success(finalURL, replacedOriginal: false)
        } catch {
            return .failure(error.localizedDescription, preservedOutputURL: nil)
        }
    }

    private func commitExplicitTarget(
        candidateURL: URL,
        sourceURL: URL,
        sourceKey: String,
        targetURL: URL,
        overwrite: Bool,
        fileStore: SessionFileStore
    ) -> CommitOutcome {
        let targetKey = HeadlessCompression.collisionKey(for: targetURL, fileManager: fileManager)
        if targetKey == sourceKey {
            return .failure(
                "输出路径与原图相同，已拒绝隐式原地覆盖；如需原地替换请显式使用 --in-place。",
                preservedOutputURL: nil
            )
        }
        if batchInputKeys.contains(targetKey) {
            return .failure(
                "目标路径 \(targetURL.lastPathComponent) 与本批次其他输入文件冲突，已拒绝覆盖并保留原图。",
                preservedOutputURL: nil
            )
        }
        if reservedOutputKeys.contains(targetKey) {
            return .failure(
                "目标路径 \(targetURL.lastPathComponent) 已被本批次其他输出占用，已拒绝互相覆盖。",
                preservedOutputURL: nil
            )
        }
        if let ownerKey = plannedOutputOwners[targetKey], ownerKey != sourceKey {
            return .failure(
                "目标路径 \(targetURL.lastPathComponent) 已被本批次其他输入预定，已拒绝互相覆盖并保留原图。",
                preservedOutputURL: nil
            )
        }
        let exists = fileManager.fileExists(atPath: targetURL.path)
        if exists && !overwrite {
            return .failure(
                "目标文件已存在：\(targetURL.lastPathComponent)（如需覆盖请使用 --overwrite）。",
                preservedOutputURL: nil
            )
        }
        do {
            if exists {
                try replaceAtomicFile(
                    candidateURL: candidateURL,
                    targetURL: targetURL,
                    permissionsFrom: sourceURL,
                    fileStore: fileStore
                )
            } else {
                try writeAtomicNewFile(
                    candidateURL: candidateURL,
                    targetURL: targetURL,
                    permissionsFrom: sourceURL,
                    fileStore: fileStore
                )
            }
            reservedOutputKeys.insert(targetKey)
            return .success(targetURL, replacedOriginal: false)
        } catch {
            return .failure(error.localizedDescription, preservedOutputURL: nil)
        }
    }

    private func commitInPlaceSameFormat(
        candidateURL: URL,
        snapshotURL: URL,
        sourceURL: URL,
        sourceKey: String,
        fileStore: SessionFileStore
    ) -> CommitOutcome {
        if reservedOutputKeys.contains(sourceKey) {
            return .failure(
                "原图路径 \(sourceURL.lastPathComponent) 已被本批次其他输出占用，已拒绝覆盖。",
                preservedOutputURL: nil
            )
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return .failure("压缩期间原图已不存在，已中止替换。", preservedOutputURL: nil)
        }
        guard let snapshotFingerprint = try? fileStore.fingerprint(of: snapshotURL),
              fileStore.contentsMatch(
                sourceURL,
                expectedByteCount: snapshotFingerprint.byteCount,
                expectedSHA256: snapshotFingerprint.sha256
              ) else {
            return .failure(
                "压缩期间原图 \(sourceURL.lastPathComponent) 已被修改，已中止原地替换并保留最新原图。",
                preservedOutputURL: nil
            )
        }
        guard let candidateFingerprint = try? fileStore.fingerprint(of: candidateURL) else {
            return .failure("临时候选文件无效，已保留原图。", preservedOutputURL: nil)
        }

        let directory = sourceURL.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".lithe-\(UUID().uuidString).tmp")
        let backupName = ".lithe-backup-\(UUID().uuidString)"
        let backupURL = directory.appendingPathComponent(backupName)
        do {
            try fileManager.copyItem(at: candidateURL, to: tempURL)
            copyPermissions(from: sourceURL, to: tempURL)
            guard fileStore.contentsMatch(
                tempURL,
                expectedByteCount: candidateFingerprint.byteCount,
                expectedSHA256: candidateFingerprint.sha256
            ) else {
                try? fileManager.removeItem(at: tempURL)
                return .failure("写入临时候选文件校验失败，已保留原图。", preservedOutputURL: nil)
            }
            _ = try fileManager.replaceItemAt(
                sourceURL,
                withItemAt: tempURL,
                backupItemName: backupName,
                options: [.withoutDeletingBackupItem]
            )
        } catch {
            try? fileManager.removeItem(at: tempURL)
            if fileManager.fileExists(atPath: backupURL.path),
               !fileManager.fileExists(atPath: sourceURL.path) {
                try? fileManager.moveItem(at: backupURL, to: sourceURL)
            }
            return .failure(error.localizedDescription, preservedOutputURL: nil)
        }

        guard fileManager.fileExists(atPath: backupURL.path) else {
            return .failure(
                "原子替换校验失败：未找到备份文件，请检查 \(sourceURL.lastPathComponent)。",
                preservedOutputURL: nil
            )
        }
        if fileStore.contentsMatch(
            backupURL,
            expectedByteCount: snapshotFingerprint.byteCount,
            expectedSHA256: snapshotFingerprint.sha256
        ) {
            try? fileManager.removeItem(at: backupURL)
            reservedOutputKeys.insert(sourceKey)
            return .success(sourceURL, replacedOriginal: true)
        }

        // Original changed right in the replaceItemAt window; restore user's newer version.
        let discarded = directory.appendingPathComponent(".lithe-discard-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: sourceURL, to: discarded)
            try fileManager.moveItem(at: backupURL, to: sourceURL)
            try? fileManager.removeItem(at: discarded)
        } catch {
            let preserved = OutputNaming.preservedURL(outputURL: sourceURL)
            try? fileManager.moveItem(at: backupURL, to: preserved)
        }
        return .failure(
            "压缩期间原图 \(sourceURL.lastPathComponent) 已被修改，已中止替换并保留用户版本。",
            preservedOutputURL: nil
        )
    }

    private func commitInPlaceFormatChanged(
        candidateURL: URL,
        snapshotURL: URL,
        sourceURL: URL,
        sourceKey: String,
        targetFormat: LitheImageFormat,
        overwrite: Bool,
        fileStore: SessionFileStore
    ) -> CommitOutcome {
        let targetURL = sourceURL
            .deletingPathExtension()
            .appendingPathExtension(targetFormat.fileExtension)
        let targetKey = HeadlessCompression.collisionKey(for: targetURL, fileManager: fileManager)

        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return .failure("压缩期间原图已不存在，已中止转换。", preservedOutputURL: nil)
        }
        guard let snapshotFingerprint = try? fileStore.fingerprint(of: snapshotURL),
              fileStore.contentsMatch(
                sourceURL,
                expectedByteCount: snapshotFingerprint.byteCount,
                expectedSHA256: snapshotFingerprint.sha256
              ) else {
            return .failure(
                "压缩期间原图 \(sourceURL.lastPathComponent) 已被修改，已中止转换并保留最新原图。",
                preservedOutputURL: nil
            )
        }
        guard let candidateFingerprint = try? fileStore.fingerprint(of: candidateURL) else {
            return .failure("临时候选文件无效，已保留原图。", preservedOutputURL: nil)
        }
        if targetKey != sourceKey, batchInputKeys.contains(targetKey) {
            return .failure(
                "转换目标 \(targetURL.lastPathComponent) 与本批次其他输入文件冲突，已保留所有原图（如需保留原格式请使用 --format png）。",
                preservedOutputURL: nil
            )
        }
        if reservedOutputKeys.contains(targetKey) {
            return .failure(
                "转换目标 \(targetURL.lastPathComponent) 已被本批次其他输出占用，已保留原图。",
                preservedOutputURL: nil
            )
        }
        let targetExists = fileManager.fileExists(atPath: targetURL.path)
        if targetExists && !overwrite {
            return .failure(
                "目标文件已存在：\(targetURL.lastPathComponent)；已保留 \(sourceURL.lastPathComponent) 与 \(targetURL.lastPathComponent) 两个文件（如需覆盖请使用 --overwrite，如需保留 .png 后缀请使用 --format png）。",
                preservedOutputURL: nil
            )
        }

        do {
            if targetExists {
                try replaceAtomicFile(
                    candidateURL: candidateURL,
                    candidateFingerprint: candidateFingerprint,
                    targetURL: targetURL,
                    permissionsFrom: sourceURL,
                    fileStore: fileStore
                )
            } else {
                try writeAtomicNewFile(
                    candidateURL: candidateURL,
                    candidateFingerprint: candidateFingerprint,
                    targetURL: targetURL,
                    permissionsFrom: sourceURL,
                    fileStore: fileStore
                )
            }
        } catch {
            return .failure(error.localizedDescription, preservedOutputURL: nil)
        }

        guard fileStore.contentsMatch(
            targetURL,
            expectedByteCount: candidateFingerprint.byteCount,
            expectedSHA256: candidateFingerprint.sha256
        ) else {
            return .failure(
                "新文件 \(targetURL.lastPathComponent) 校验失败，已保留原图 \(sourceURL.lastPathComponent)。",
                preservedOutputURL: nil
            )
        }
        reservedOutputKeys.insert(targetKey)

        // Quarantine original PNG and re-verify fingerprint before deletion.
        let quarantined = sourceURL.deletingLastPathComponent()
            .appendingPathComponent(".lithe-orig-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: sourceURL, to: quarantined)
        } catch {
            return .failure(
                "已生成 \(targetURL.lastPathComponent)，但无法校验并移除原图 \(sourceURL.lastPathComponent)，两个文件均已保留。",
                preservedOutputURL: targetURL
            )
        }
        if fileStore.contentsMatch(
            quarantined,
            expectedByteCount: snapshotFingerprint.byteCount,
            expectedSHA256: snapshotFingerprint.sha256
        ) {
            do {
                try fileManager.removeItem(at: quarantined)
                return .success(targetURL, replacedOriginal: true)
            } catch {
                try? fileManager.moveItem(at: quarantined, to: sourceURL)
                return .failure(
                    "已生成 \(targetURL.lastPathComponent)，但删除原图 \(sourceURL.lastPathComponent) 失败，两个文件均已保留。",
                    preservedOutputURL: targetURL
                )
            }
        }

        // Original was modified during compression; restore it and keep both files.
        let restoreDestination = fileManager.fileExists(atPath: sourceURL.path)
            ? OutputNaming.preservedURL(outputURL: sourceURL)
            : sourceURL
        try? fileManager.moveItem(at: quarantined, to: restoreDestination)
        return .failure(
            "压缩期间原图 \(sourceURL.lastPathComponent) 已被修改，未删除原图；新文件 \(targetURL.lastPathComponent) 与原图均已保留。",
            preservedOutputURL: targetURL
        )
    }

    private func writeAtomicNewFile(
        candidateURL: URL,
        candidateFingerprint: PublishedFingerprint? = nil,
        targetURL: URL,
        permissionsFrom sourceURL: URL,
        fileStore: SessionFileStore
    ) throws {
        try fileManager.createDirectory(
            at: targetURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let tempURL = targetURL.deletingLastPathComponent()
            .appendingPathComponent(".lithe-\(UUID().uuidString).tmp")
        try fileManager.copyItem(at: candidateURL, to: tempURL)
        copyPermissions(from: sourceURL, to: tempURL)
        let verified: Bool
        if let candidateFingerprint {
            verified = fileStore.contentsMatch(
                tempURL,
                expectedByteCount: candidateFingerprint.byteCount,
                expectedSHA256: candidateFingerprint.sha256
            )
        } else {
            verified = fileStore.contentsMatch(candidateURL, tempURL)
        }
        guard verified else {
            try? fileManager.removeItem(at: tempURL)
            throw FileLifecycleError.invalidFile(tempURL)
        }
        let renameResult = Darwin.renamex_np(tempURL.path, targetURL.path, UInt32(RENAME_EXCL))
        if renameResult == 0 { return }
        let code = errno
        if code == EEXIST {
            try? fileManager.removeItem(at: tempURL)
            throw HeadlessError.invalidArgument("目标文件已存在：\(targetURL.lastPathComponent)")
        }
        if code == ENOTSUP || code == EXDEV {
            do {
                try fileManager.moveItem(at: tempURL, to: targetURL)
                return
            } catch {
                try? fileManager.removeItem(at: tempURL)
                throw error
            }
        }
        try? fileManager.removeItem(at: tempURL)
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    private func replaceAtomicFile(
        candidateURL: URL,
        candidateFingerprint: PublishedFingerprint? = nil,
        targetURL: URL,
        permissionsFrom sourceURL: URL,
        fileStore: SessionFileStore
    ) throws {
        let directory = targetURL.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".lithe-\(UUID().uuidString).tmp")
        let backupName = ".lithe-backup-\(UUID().uuidString)"
        let backupURL = directory.appendingPathComponent(backupName)
        try fileManager.copyItem(at: candidateURL, to: tempURL)
        copyPermissions(from: sourceURL, to: tempURL)
        let verified: Bool
        if let candidateFingerprint {
            verified = fileStore.contentsMatch(
                tempURL,
                expectedByteCount: candidateFingerprint.byteCount,
                expectedSHA256: candidateFingerprint.sha256
            )
        } else {
            verified = fileStore.contentsMatch(candidateURL, tempURL)
        }
        guard verified else {
            try? fileManager.removeItem(at: tempURL)
            throw FileLifecycleError.invalidFile(tempURL)
        }
        do {
            _ = try fileManager.replaceItemAt(
                targetURL,
                withItemAt: tempURL,
                backupItemName: backupName,
                options: [.withoutDeletingBackupItem]
            )
            try? fileManager.removeItem(at: backupURL)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            if fileManager.fileExists(atPath: backupURL.path),
               !fileManager.fileExists(atPath: targetURL.path) {
                try? fileManager.moveItem(at: backupURL, to: targetURL)
            }
            throw error
        }
    }

    private func copyPermissions(from sourceURL: URL, to destinationURL: URL) {
        guard let attributes = try? fileManager.attributesOfItem(atPath: sourceURL.path),
              let permissions = attributes[.posixPermissions] as? NSNumber else {
            return
        }
        try? fileManager.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: destinationURL.path
        )
    }
}

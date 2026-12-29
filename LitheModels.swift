import Foundation

final class GenerationCommitGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generations: [UUID: Int] = [:]
    private var isCancelled = false

    func begin(itemID: UUID) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled else { return -1 }
        let next = (generations[itemID] ?? 0) + 1
        generations[itemID] = next
        return next
    }

    func isCurrent(itemID: UUID, generation: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return generations[itemID] == generation
    }

    /// The commit body runs while new generations for this gate are excluded.
    /// A stale generation never enters the body and therefore cannot publish files.
    func commitIfCurrent<T>(
        itemID: UUID,
        generation: Int,
        _ body: () throws -> T
    ) rethrows -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled, generations[itemID] == generation else { return nil }
        return try body()
    }

    func cancelAll() {
        lock.lock()
        isCancelled = true
        lock.unlock()
    }
}

final class SessionCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

enum ClipboardBatchResult: Equatable {
    case ready(URL)
    case noBenefit(URL)
    case failed
}

enum ClipboardBatchPolicy {
    static func URLs(for results: [ClipboardBatchResult]) -> [URL] {
        results.compactMap { result in
            switch result {
            case let .ready(url): url
            case let .noBenefit(url): results.count > 1 ? url : nil
            case .failed: nil
            }
        }
    }
}

enum TrashDeduplication {
    static func uniqueStandardizedURLs(_ urls: [URL]) -> [URL] {
        var seen: Set<URL> = []
        return urls.compactMap {
            let standardized = $0.standardizedFileURL
            return seen.insert(standardized).inserted ? standardized : nil
        }
    }
}

enum JPEGChromaSubsampling: String, Codable, Equatable, Sendable {
    case subsample420 = "420"
    case subsample444 = "444"

    var displayName: String {
        switch self {
        case .subsample420: "4:2:0"
        case .subsample444: "4:4:4"
        }
    }
}

enum JPEGSubsamplingPolicy {
    static func resolved(
        inputFormat: LitheImageFormat,
        sourceSubsampling: JPEGChromaSubsampling?,
        level: QualityLevel
    ) -> JPEGChromaSubsampling {
        if inputFormat == .jpeg, sourceSubsampling == .subsample420 {
            return .subsample420
        }
        switch level {
        case .one, .two, .three, .four:
            return .subsample420
        case .five, .six, .seven:
            return inputFormat == .png ? .subsample444 : .subsample420
        case .eight, .nine, .ten:
            return .subsample444
        }
    }
}

struct ImagePixelSize: Equatable, Hashable, Codable, Sendable {
    let width: Int
    let height: Int

    var isValid: Bool { width > 0 && height > 0 }
    var longestEdge: Int { max(width, height) }
    var displayText: String { "\(width) × \(height)" }
    var compactDisplayText: String { "\(width)×\(height)" }
}

enum ResizeOption: Equatable, Hashable, Codable, Sendable {
    case percentage(Int)
    case maxLongEdge(Int)
    case maxWidth(Int)
    case maxHeight(Int)

    func targetSize(for original: ImagePixelSize) -> ImagePixelSize? {
        guard original.isValid else { return nil }
        let width: Int
        let height: Int
        switch self {
        case let .percentage(percent):
            guard (1 ... 99).contains(percent) else { return nil }
            let scale = Double(percent) / 100.0
            width = max(1, Int((Double(original.width) * scale).rounded()))
            height = max(1, Int((Double(original.height) * scale).rounded()))
        case let .maxLongEdge(limit):
            guard limit >= 1, original.longestEdge > limit else { return nil }
            let scale = Double(limit) / Double(original.longestEdge)
            if original.width >= original.height {
                width = limit
                height = max(1, Int((Double(original.height) * scale).rounded()))
            } else {
                height = limit
                width = max(1, Int((Double(original.width) * scale).rounded()))
            }
        case let .maxWidth(limit):
            guard limit >= 1, original.width > limit else { return nil }
            let scale = Double(limit) / Double(original.width)
            width = limit
            height = max(1, Int((Double(original.height) * scale).rounded()))
        case let .maxHeight(limit):
            guard limit >= 1, original.height > limit else { return nil }
            let scale = Double(limit) / Double(original.height)
            height = limit
            width = max(1, Int((Double(original.width) * scale).rounded()))
        }
        guard width < original.width || height < original.height else { return nil }
        return ImagePixelSize(width: width, height: height)
    }

    var shortTitle: String {
        switch self {
        case let .percentage(percent): "\(percent)%"
        case let .maxLongEdge(limit):
            L10n.fmt("resize.short.maxLongEdge", fallback: "长边 %lld", limit)
        case let .maxWidth(limit): "\(limit)w"
        case let .maxHeight(limit): "\(limit)h"
        }
    }

    var displayName: String {
        switch self {
        case let .percentage(percent):
            L10n.fmt("resize.display.percentage", fallback: "缩放至 %lld%%", percent)
        case let .maxLongEdge(limit):
            L10n.fmt("resize.display.maxLongEdge", fallback: "长边限制 %lldpx", limit)
        case let .maxWidth(limit):
            L10n.fmt("resize.display.maxWidth", fallback: "宽度限制 %lldpx", limit)
        case let .maxHeight(limit):
            L10n.fmt("resize.display.maxHeight", fallback: "高度限制 %lldpx", limit)
        }
    }
}

enum ResizePresetKind: String, Codable, CaseIterable, Sendable {
    case percentage
    case maxWidth
    case maxHeight

    var displayName: String {
        switch self {
        case .percentage: L10n.tr("resize.kind.percentage", fallback: "百分比 (%)")
        case .maxWidth: L10n.tr("resize.kind.maxWidth", fallback: "宽度 (w)")
        case .maxHeight: L10n.tr("resize.kind.maxHeight", fallback: "高度 (h)")
        }
    }

    var unitSymbol: String {
        switch self {
        case .percentage: "%"
        case .maxWidth: "w"
        case .maxHeight: "h"
        }
    }

    var defaultValue: Int {
        switch self {
        case .percentage: 50
        case .maxWidth: 1_920
        case .maxHeight: 1_080
        }
    }

    func clampedValue(_ value: Int) -> Int {
        switch self {
        case .percentage:
            min(99, max(1, value))
        case .maxWidth, .maxHeight:
            min(20_000, max(1, value))
        }
    }
}

struct ResizePresetItem: Identifiable, Equatable, Hashable, Codable, Sendable {
    static let minimumCount = 1
    static let maximumCount = 6

    let id: UUID
    var kind: ResizePresetKind
    var value: Int

    init(id: UUID = UUID(), kind: ResizePresetKind, value: Int) {
        self.id = id
        self.kind = kind
        self.value = kind.clampedValue(value)
    }

    var clampedValue: Int { kind.clampedValue(value) }

    var option: ResizeOption {
        switch kind {
        case .percentage: .percentage(clampedValue)
        case .maxWidth: .maxWidth(clampedValue)
        case .maxHeight: .maxHeight(clampedValue)
        }
    }

    var label: String { option.shortTitle }

    static let defaults: [ResizePresetItem] = [
        ResizePresetItem(kind: .percentage, value: 75),
        ResizePresetItem(kind: .percentage, value: 50),
        ResizePresetItem(kind: .maxWidth, value: 1_920),
        ResizePresetItem(kind: .maxHeight, value: 1_080),
    ]

    static func normalized(_ items: [ResizePresetItem]) -> [ResizePresetItem] {
        let clamped = items.prefix(maximumCount).map {
            ResizePresetItem(id: $0.id, kind: $0.kind, value: $0.clampedValue)
        }
        return clamped.count >= minimumCount ? Array(clamped) : defaults
    }
}

struct ResizeReminderPreferences: Equatable, Sendable {
    static let defaultWidthThresholdPixels = 3_000
    static let defaultHeightThresholdPixels = 3_000
    static let defaultFileSizeThresholdMB = 2.0
    static let minimumDimensionThresholdPixels = 100
    static let maximumDimensionThresholdPixels = 20_000
    static let minimumFileSizeThresholdMB = 0.1
    static let maximumFileSizeThresholdMB = 500.0

    let widthEnabled: Bool
    let widthThresholdPixels: Int
    let heightEnabled: Bool
    let heightThresholdPixels: Int
    let fileSizeEnabled: Bool
    let fileSizeThresholdMB: Double

    var fileSizeThresholdBytes: Int64 {
        Int64((Self.clampedFileSizeMB(fileSizeThresholdMB) * 1_000_000).rounded())
    }

    static let `default` = ResizeReminderPreferences(
        widthEnabled: true,
        widthThresholdPixels: defaultWidthThresholdPixels,
        heightEnabled: true,
        heightThresholdPixels: defaultHeightThresholdPixels,
        fileSizeEnabled: true,
        fileSizeThresholdMB: defaultFileSizeThresholdMB
    )

    static func clampedDimension(_ value: Int) -> Int {
        min(maximumDimensionThresholdPixels, max(minimumDimensionThresholdPixels, value))
    }

    static func clampedFileSizeMB(_ value: Double) -> Double {
        guard value.isFinite else { return defaultFileSizeThresholdMB }
        let clamped = min(maximumFileSizeThresholdMB, max(minimumFileSizeThresholdMB, value))
        return (clamped * 10).rounded() / 10
    }
}

enum ResizeReminderPolicy {
    static func shouldShowDimensionReminder(
        pixelSize: ImagePixelSize?,
        resultBytes: Int64?,
        isResized: Bool,
        preferences: ResizeReminderPreferences
    ) -> Bool {
        guard !isResized, let pixelSize, pixelSize.isValid else { return false }
        if preferences.widthEnabled,
           pixelSize.width >= ResizeReminderPreferences.clampedDimension(preferences.widthThresholdPixels) {
            return true
        }
        if preferences.heightEnabled,
           pixelSize.height >= ResizeReminderPreferences.clampedDimension(preferences.heightThresholdPixels) {
            return true
        }
        if preferences.fileSizeEnabled,
           let resultBytes,
           resultBytes >= preferences.fileSizeThresholdBytes {
            return true
        }
        return false
    }
}

enum LitheImageFormat: String, Codable, CaseIterable, Sendable {
    case jpeg
    case png
    case webp
    case heic
    case avif
    case tiff
    case bmp

    static let supportedFileExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "tif", "tiff", "bmp",
    ]

    static func fromFileExtension(_ ext: String) -> LitheImageFormat? {
        switch ext.lowercased() {
        case "jpg", "jpeg": .jpeg
        case "png": .png
        case "webp": .webp
        case "heic", "heif": .heic
        case "avif": .avif
        case "tif", "tiff": .tiff
        case "bmp": .bmp
        default: nil
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .webp: "webp"
        case .heic: "heic"
        case .avif: "avif"
        case .tiff: "tiff"
        case .bmp: "bmp"
        }
    }

    var displayName: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .webp: "WebP"
        case .heic: "HEIC"
        case .avif: "AVIF"
        case .tiff: "TIFF"
        case .bmp: "BMP"
        }
    }

    var isTraditionalFormat: Bool {
        switch self {
        case .jpeg, .png, .tiff, .bmp: true
        case .webp, .heic, .avif: false
        }
    }

    var supportsLossyQualitySlider: Bool {
        switch self {
        case .jpeg, .webp, .heic, .avif: true
        case .png, .tiff, .bmp: false
        }
    }

    var supportsTransparency: Bool {
        switch self {
        case .png, .webp, .heic, .avif, .tiff: true
        case .jpeg, .bmp: false
        }
    }

    var supportsHDRGainMap: Bool {
        switch self {
        case .jpeg, .heic: true
        case .png, .webp, .avif, .tiff, .bmp: false
        }
    }

    var supportsDPIPreservation: Bool {
        self != .webp
    }

    var supportsWideGamutICC: Bool {
        self != .bmp
    }
}

struct CompressionPreferences: Equatable, Sendable {
    var allowAutoConvertOpaquePNGToJPEG: Bool
    var allowAutoConvertToWebP: Bool
    var preserveHDRGainMap: Bool

    static let `default` = CompressionPreferences(
        allowAutoConvertOpaquePNGToJPEG: true,
        allowAutoConvertToWebP: false,
        preserveHDRGainMap: true
    )

    init(
        allowAutoConvertOpaquePNGToJPEG: Bool = true,
        allowAutoConvertToWebP: Bool = false,
        preserveHDRGainMap: Bool = true
    ) {
        self.allowAutoConvertOpaquePNGToJPEG = allowAutoConvertOpaquePNGToJPEG
        self.allowAutoConvertToWebP = allowAutoConvertToWebP
        self.preserveHDRGainMap = preserveHDRGainMap
    }
}

struct QualityEncodingParameters: Equatable, Sendable {
    let jpegQualityPercent: Int
    let referenceSSIM: Double

    var jpegQuality: Double { Double(jpegQualityPercent) / 100 }
}

enum QualityLevel: Int, Codable, CaseIterable, Sendable {
    case one = 1
    case two
    case three
    case four
    case five
    case six
    case seven
    case eight
    case nine
    case ten

    var parameters: QualityEncodingParameters {
        switch self {
        case .one: .init(jpegQualityPercent: 68, referenceSSIM: 0.78)
        case .two: .init(jpegQualityPercent: 72, referenceSSIM: 0.80)
        case .three: .init(jpegQualityPercent: 76, referenceSSIM: 0.83)
        case .four: .init(jpegQualityPercent: 80, referenceSSIM: 0.85)
        case .five: .init(jpegQualityPercent: 83, referenceSSIM: 0.88)
        case .six: .init(jpegQualityPercent: 86, referenceSSIM: 0.90)
        case .seven: .init(jpegQualityPercent: 90, referenceSSIM: 0.93)
        case .eight: .init(jpegQualityPercent: 94, referenceSSIM: 0.95)
        case .nine: .init(jpegQualityPercent: 95, referenceSSIM: 0.97)
        case .ten: .init(jpegQualityPercent: 96, referenceSSIM: 0.98)
        }
    }

    var heicQualityPercent: Int {
        switch self {
        case .one: 12
        case .two: 18
        case .three: 25
        case .four: 32
        case .five: 38
        case .six: 45
        case .seven: 53
        case .eight: 62
        case .nine: 75
        case .ten: 88
        }
    }

    var avifQualityPercent: Int {
        switch self {
        case .one: 20
        case .two: 28
        case .three: 36
        case .four: 45
        case .five: 52
        case .six: 60
        case .seven: 68
        case .eight: 75
        case .nine: 82
        case .ten: 88
        }
    }

    var webpQualityPercent: Int {
        switch self {
        case .one: 35
        case .two: 43
        case .three: 50
        case .four: 58
        case .five: 66
        case .six: 74
        case .seven: 79
        case .eight: 84
        case .nine: 88
        case .ten: 92
        }
    }

    var heicQuality: Double { Double(heicQualityPercent) / 100 }
    var avifQuality: Double { Double(avifQualityPercent) / 100 }

    func imageIOQuality(for format: LitheImageFormat) -> Double {
        switch format {
        case .heic: heicQuality
        case .avif: avifQuality
        default: parameters.jpegQuality
        }
    }

    func displayQualityPercent(for format: LitheImageFormat) -> Int {
        switch format {
        case .webp: webpQualityPercent
        case .heic: heicQualityPercent
        case .avif: avifQualityPercent
        default: parameters.jpegQualityPercent
        }
    }
}

enum CompressionConcurrencyPolicy {
    static func defaultLimit(
        activeProcessorCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) -> Int {
        min(4, max(2, activeProcessorCount / 2))
    }
}

enum OxiPNGPolicy {
    static let largeImagePixelThreshold = 16_000_000

    static func postQuantizationLevel() -> Int { 2 }

    static func losslessFallbackLevel(pixelCount: Int) -> Int {
        pixelCount > largeImagePixelThreshold ? 2 : 3
    }

    static func threadCount(
        cpuCount: Int = ProcessInfo.processInfo.activeProcessorCount,
        outerConcurrency: Int = 1,
        innerParallelism: Int = 1
    ) -> Int? {
        let effectiveConcurrency = max(1, outerConcurrency) * max(1, innerParallelism)
        guard effectiveConcurrency > 1 else { return nil }
        let safeCPU = max(1, cpuCount)
        if safeCPU <= effectiveConcurrency {
            return 1
        }
        return max(2, safeCPU / effectiveConcurrency)
    }
}

enum QualityPreset: String, Codable, CaseIterable, Sendable {
    case smaller
    case balanced
    case clearer

    var displayName: String {
        switch self {
        case .smaller: L10n.tr("quality.preset.smaller", fallback: "更小")
        case .balanced: L10n.tr("quality.preset.balanced", fallback: "平衡")
        case .clearer: L10n.tr("quality.preset.clearer", fallback: "更清晰")
        }
    }

    var jpegQuality: Double {
        qualityLevel.parameters.jpegQuality
    }

    var minimumSSIM: Double {
        qualityLevel.parameters.referenceSSIM
    }

    var qualityLevel: QualityLevel {
        switch self {
        case .smaller: .four
        case .balanced: .six
        case .clearer: .eight
        }
    }

    var heicStepUpFallbackLevels: [QualityLevel] {
        switch self {
        case .smaller: [.six, .eight]
        case .balanced: [.eight, .nine]
        case .clearer: [.nine, .ten]
        }
    }
}

enum CompressionQuality: Equatable, Sendable {
    case preset(QualityPreset)
    case advanced(QualityLevel)

    static let `default`: CompressionQuality = .preset(.balanced)

    var level: QualityLevel {
        switch self {
        case let .preset(preset): preset.qualityLevel
        case let .advanced(level): level
        }
    }

    var preset: QualityPreset? {
        guard case let .preset(preset) = self else { return nil }
        return preset
    }

    var displayName: String {
        switch self {
        case let .preset(preset): preset.displayName
        case let .advanced(level):
            L10n.fmt("quality.advanced.display", fallback: "高级 · %lld/10", level.rawValue)
        }
    }
}

enum AdvancedQualityInteractionPolicy {
    static let debounceNanoseconds: UInt64 = 250_000_000

    static func shouldScheduleSettledChange(
        level: QualityLevel,
        isEditing: Bool,
        displayedQuality: CompressionQuality
    ) -> Bool {
        !isEditing && displayedQuality.level != level
    }

    static func shouldSubmit(
        level: QualityLevel,
        isEditing: Bool,
        currentQuality: CompressionQuality?
    ) -> Bool {
        !isEditing && currentQuality != .advanced(level)
    }
}

struct CompressionCandidate: Identifiable, Sendable {
    let id: UUID
    let format: LitheImageFormat
    let url: URL
    let byteCount: Int64
    let ssim: Double
    let quality: CompressionQuality
    let backend: CompressionBackend
    let pngPaletteMaximumColors: Int?
    let pixelSize: ImagePixelSize?
    let preservesHDRGainMap: Bool

    var isBelowReferenceQuality: Bool {
        switch format {
        case .png, .tiff, .bmp:
            ssim < PNGPaletteCandidatePolicy.referenceSSIM
        case .jpeg, .webp, .heic, .avif:
            ssim < quality.level.parameters.referenceSSIM
        }
    }

    init(
        id: UUID = UUID(),
        format: LitheImageFormat,
        url: URL,
        byteCount: Int64,
        ssim: Double,
        quality: CompressionQuality,
        backend: CompressionBackend = .imageIO,
        pngPaletteMaximumColors: Int? = nil,
        pixelSize: ImagePixelSize? = nil,
        preservesHDRGainMap: Bool = false
    ) {
        self.id = id
        self.format = format
        self.url = url
        self.byteCount = byteCount
        self.ssim = ssim
        self.quality = quality
        self.backend = backend
        self.pngPaletteMaximumColors = pngPaletteMaximumColors
        self.pixelSize = pixelSize
        self.preservesHDRGainMap = preservesHDRGainMap
    }

    init(
        id: UUID = UUID(),
        format: LitheImageFormat,
        url: URL,
        byteCount: Int64,
        ssim: Double,
        preset: QualityPreset,
        backend: CompressionBackend = .imageIO,
        pngPaletteMaximumColors: Int? = nil,
        pixelSize: ImagePixelSize? = nil,
        preservesHDRGainMap: Bool = false
    ) {
        self.init(
            id: id,
            format: format,
            url: url,
            byteCount: byteCount,
            ssim: ssim,
            quality: .preset(preset),
            backend: backend,
            pngPaletteMaximumColors: pngPaletteMaximumColors,
            pixelSize: pixelSize,
            preservesHDRGainMap: preservesHDRGainMap
        )
    }
}

enum CompressionBackend: String, Sendable {
    case imageIO
    case pngquant
    case cjpegli
    case jpegtran
    case cwebp
}

struct CandidateFacts: Equatable, Sendable {
    let format: LitheImageFormat
    let byteCount: Int64
    let ssim: Double
}

enum CompressionSelection: Equatable, Sendable {
    case candidate(format: LitheImageFormat, reviewRecommended: Bool)
    case noBenefit
    case needsFormatConversion
}

enum CompressionPolicy {
    static let minimumAbsoluteSaving: Int64 = 8 * 1_024
    static let largeAbsoluteSaving: Int64 = 1_024 * 1_024
    static let minimumRelativeSaving = 0.05

    static func hasEffectiveSaving(originalBytes: Int64, resultBytes: Int64) -> Bool {
        guard originalBytes > 0, resultBytes > 0, resultBytes < originalBytes else {
            return false
        }
        let saving = originalBytes - resultBytes
        let relative = Double(saving) / Double(originalBytes)
        return saving >= minimumAbsoluteSaving
            && (relative >= minimumRelativeSaving || saving >= largeAbsoluteSaving)
    }

    static func choose(
        inputFormat: LitheImageFormat,
        hasTransparency: Bool,
        originalBytes: Int64,
        preset: QualityPreset,
        png: CandidateFacts?,
        jpeg: CandidateFacts?,
        isResized: Bool = false
    ) -> CompressionSelection {
        var candidates: [LitheImageFormat: CandidateFacts] = [:]
        if let png { candidates[.png] = png }
        if let jpeg { candidates[.jpeg] = jpeg }
        return choose(
            inputFormat: inputFormat,
            hasTransparency: hasTransparency,
            originalBytes: originalBytes,
            preset: preset,
            candidates: candidates,
            preferences: .default,
            isResized: isResized
        )
    }

    static func choose(
        inputFormat: LitheImageFormat,
        hasTransparency: Bool,
        originalBytes: Int64,
        preset: QualityPreset,
        candidates: [LitheImageFormat: CandidateFacts],
        preferences: CompressionPreferences = .default,
        isResized: Bool = false
    ) -> CompressionSelection {
        if isResized {
            return chooseResized(
                inputFormat: inputFormat,
                hasTransparency: hasTransparency,
                preset: preset,
                candidates: candidates,
                preferences: preferences
            )
        }

        func isAcceptable(_ candidate: CandidateFacts?) -> CandidateFacts? {
            guard let candidate,
                  candidate.ssim >= preset.minimumSSIM,
                  hasEffectiveSaving(originalBytes: originalBytes, resultBytes: candidate.byteCount) else {
                return nil
            }
            return candidate
        }

        func passesQuality(_ candidate: CandidateFacts?) -> CandidateFacts? {
            guard let candidate, candidate.ssim >= preset.minimumSSIM else { return nil }
            return candidate
        }

        let allowWebP = preferences.allowAutoConvertToWebP && inputFormat.isTraditionalFormat

        switch inputFormat {
        case .bmp:
            if allowWebP, let acceptableWebP = isAcceptable(candidates[.webp]) {
                return .candidate(format: acceptableWebP.format, reviewRecommended: false)
            }
            return .needsFormatConversion

        case .heic, .avif, .webp:
            guard let acceptable = isAcceptable(candidates[inputFormat]) else { return .noBenefit }
            return .candidate(format: acceptable.format, reviewRecommended: false)

        case .jpeg, .tiff:
            let acceptableNative = isAcceptable(candidates[inputFormat])
            let comparableNative = passesQuality(candidates[inputFormat])
            if allowWebP, let webp = isAcceptable(candidates[.webp]) {
                let baselineBytes = comparableNative?.byteCount ?? originalBytes
                let webpRatio = Double(webp.byteCount) / Double(max(1, baselineBytes))
                if webp.ssim >= 0.95, webpRatio <= 0.80 {
                    return .candidate(format: .webp, reviewRecommended: false)
                }
                if acceptableNative != nil, webp.ssim >= 0.90, webpRatio <= 0.90 {
                    return .candidate(format: inputFormat, reviewRecommended: true)
                }
            }
            if let acceptableNative {
                return .candidate(format: acceptableNative.format, reviewRecommended: false)
            }
            return .noBenefit

        case .png:
            let acceptablePNG = isAcceptable(candidates[.png])
            let comparablePNG = passesQuality(candidates[.png])
            guard let comparablePNG else { return .noBenefit }

            var crossFormatCandidates: [CandidateFacts] = []
            if !hasTransparency,
               preferences.allowAutoConvertOpaquePNGToJPEG,
               let jpeg = isAcceptable(candidates[.jpeg]) {
                crossFormatCandidates.append(jpeg)
            }
            if allowWebP, let webp = isAcceptable(candidates[.webp]) {
                crossFormatCandidates.append(webp)
            }

            if !crossFormatCandidates.isEmpty {
                let baselineBytes = max(1, comparablePNG.byteCount)
                let clearWinners = crossFormatCandidates.filter { candidate in
                    let ratio = Double(candidate.byteCount) / Double(baselineBytes)
                    return candidate.ssim >= 0.95 && ratio <= 0.80
                }
                if let best = clearWinners.min(by: { lhs, rhs in
                    if lhs.byteCount != rhs.byteCount {
                        return lhs.byteCount < rhs.byteCount
                    }
                    return lhs.ssim > rhs.ssim
                }) {
                    return .candidate(format: best.format, reviewRecommended: false)
                }
                if acceptablePNG != nil {
                    let reviewTriggers = crossFormatCandidates.contains { candidate in
                        let ratio = Double(candidate.byteCount) / Double(baselineBytes)
                        return candidate.ssim >= 0.90 && ratio <= 0.90
                    }
                    if reviewTriggers {
                        return .candidate(format: .png, reviewRecommended: true)
                    }
                }
            }

            if let acceptablePNG {
                return .candidate(format: acceptablePNG.format, reviewRecommended: false)
            }
            return .noBenefit
        }
    }

    private static func chooseResized(
        inputFormat: LitheImageFormat,
        hasTransparency: Bool,
        preset: QualityPreset,
        candidates: [LitheImageFormat: CandidateFacts],
        preferences: CompressionPreferences
    ) -> CompressionSelection {
        func valid(_ format: LitheImageFormat) -> CandidateFacts? {
            guard let candidate = candidates[format], candidate.byteCount > 0 else { return nil }
            return candidate
        }

        let allowWebP = preferences.allowAutoConvertToWebP && inputFormat.isTraditionalFormat

        switch inputFormat {
        case .bmp:
            if allowWebP, let webp = valid(.webp) {
                return .candidate(format: .webp, reviewRecommended: webp.ssim < preset.minimumSSIM)
            }
            if let bmp = valid(.bmp) {
                return .candidate(format: .bmp, reviewRecommended: bmp.ssim < preset.minimumSSIM)
            }
            if let webp = valid(.webp) {
                return .candidate(format: .webp, reviewRecommended: webp.ssim < preset.minimumSSIM)
            }
            return .needsFormatConversion

        case .heic, .avif, .webp:
            guard let native = valid(inputFormat) else { return .noBenefit }
            return .candidate(format: inputFormat, reviewRecommended: native.ssim < preset.minimumSSIM)

        case .jpeg, .tiff:
            if let native = valid(inputFormat) {
                if allowWebP, let webp = valid(.webp) {
                    let ratio = Double(webp.byteCount) / Double(max(1, native.byteCount))
                    if webp.ssim >= 0.95, ratio <= 0.80 {
                        return .candidate(format: .webp, reviewRecommended: false)
                    }
                    if webp.ssim >= 0.90, ratio <= 0.90 {
                        return .candidate(format: inputFormat, reviewRecommended: true)
                    }
                }
                return .candidate(format: inputFormat, reviewRecommended: native.ssim < preset.minimumSSIM)
            }
            if allowWebP, let webp = valid(.webp) {
                return .candidate(format: .webp, reviewRecommended: webp.ssim < preset.minimumSSIM)
            }
            return .noBenefit

        case .png:
            var crossFormatCandidates: [CandidateFacts] = []
            if !hasTransparency,
               preferences.allowAutoConvertOpaquePNGToJPEG,
               let jpeg = valid(.jpeg) {
                crossFormatCandidates.append(jpeg)
            }
            if allowWebP, let webp = valid(.webp) {
                crossFormatCandidates.append(webp)
            }
            if let png = valid(.png) {
                let baselineBytes = max(1, png.byteCount)
                let clearWinners = crossFormatCandidates.filter { candidate in
                    let ratio = Double(candidate.byteCount) / Double(baselineBytes)
                    return candidate.ssim >= 0.95 && ratio <= 0.80
                }
                if let best = clearWinners.min(by: { lhs, rhs in
                    if lhs.byteCount != rhs.byteCount {
                        return lhs.byteCount < rhs.byteCount
                    }
                    return lhs.ssim > rhs.ssim
                }) {
                    return .candidate(format: best.format, reviewRecommended: false)
                }
                let reviewTriggers = crossFormatCandidates.contains { candidate in
                    let ratio = Double(candidate.byteCount) / Double(baselineBytes)
                    return candidate.ssim >= 0.90 && ratio <= 0.90
                }
                if reviewTriggers {
                    return .candidate(format: .png, reviewRecommended: true)
                }
                return .candidate(format: .png, reviewRecommended: png.ssim < preset.minimumSSIM)
            }
            if let fallback = crossFormatCandidates.min(by: { $0.byteCount < $1.byteCount }) {
                return .candidate(format: fallback.format, reviewRecommended: fallback.ssim < preset.minimumSSIM)
            }
            return .noBenefit
        }
    }
}

enum PNGPaletteCandidatePolicy {
    static let maximumColors = [64, 128, 192, 256]
    static let additionalPreparationOrder = [192, 128, 64]
    static let initialMaximumColors = 256
    static let referenceSSIM = 0.98

    static func effectiveCandidates(
        _ candidates: [CompressionCandidate],
        originalByteCount: Int64,
        preserving preservedCandidateID: UUID?,
        isResized: Bool = false
    ) -> [CompressionCandidate] {
        func isEligible(_ candidate: CompressionCandidate) -> Bool {
            candidate.format == .png
                && candidate.byteCount > 0
                && (isResized
                    || candidate.byteCount < originalByteCount
                    || candidate.id == preservedCandidateID)
        }

        var paletteByMaximumColors: [Int: CompressionCandidate] = [:]
        for candidate in candidates where isEligible(candidate) {
            guard let maximumColors = candidate.pngPaletteMaximumColors,
                  Self.maximumColors.contains(maximumColors) else { continue }
            if let existing = paletteByMaximumColors[maximumColors] {
                if existing.id == preservedCandidateID { continue }
                if candidate.id == preservedCandidateID || candidate.byteCount < existing.byteCount {
                    paletteByMaximumColors[maximumColors] = candidate
                }
            } else {
                paletteByMaximumColors[maximumColors] = candidate
            }
        }

        var ordered = paletteByMaximumColors.values.sorted {
            ($0.pngPaletteMaximumColors ?? 0) < ($1.pngPaletteMaximumColors ?? 0)
        }
        if let preservedCandidateID,
           let preserved = candidates.first(where: { $0.id == preservedCandidateID }),
           isEligible(preserved),
           preserved.pngPaletteMaximumColors == nil {
            ordered.append(preserved)
        }
        guard let clearest = ordered.last else { return [] }

        var retainedFromRight = [clearest]
        var previousRetained = clearest
        for candidate in ordered.dropLast().reversed() {
            if candidate.id == preservedCandidateID
                || CompressionPolicy.hasEffectiveSaving(
                    originalBytes: previousRetained.byteCount,
                    resultBytes: candidate.byteCount
                ) {
                retainedFromRight.append(candidate)
                previousRetained = candidate
            }
        }
        return retainedFromRight.reversed()
    }
}

enum ExplicitRecompressionPolicy {
    static func accepts(
        originalBytes: Int64,
        resultBytes: Int64,
        isResized: Bool = false
    ) -> Bool {
        if isResized {
            return resultBytes > 0
        }
        return originalBytes > 0 && resultBytes > 0 && resultBytes < originalBytes
    }
}

struct CompressionResult: Sendable {
    let inputFormat: LitheImageFormat
    let hasTransparency: Bool
    let hasHDRGainMap: Bool
    let preserveHDR: Bool
    let originalByteCount: Int64
    let originalPixelSize: ImagePixelSize?
    let appliedResize: ResizeOption?
    let pngCandidates: [CompressionCandidate]
    let selectedPNGCandidateID: UUID?
    let candidatesByFormat: [LitheImageFormat: CompressionCandidate]
    let selectedFormat: LitheImageFormat?
    let selection: CompressionSelection
    let reviewRecommended: Bool
    let candidateFailureMessage: String?

    init(
        inputFormat: LitheImageFormat,
        hasTransparency: Bool,
        hasHDRGainMap: Bool = false,
        preserveHDR: Bool = true,
        originalByteCount: Int64,
        originalPixelSize: ImagePixelSize? = nil,
        appliedResize: ResizeOption? = nil,
        pngCandidates: [CompressionCandidate] = [],
        selectedPNGCandidateID: UUID? = nil,
        candidatesByFormat: [LitheImageFormat: CompressionCandidate] = [:],
        jpegCandidate: CompressionCandidate? = nil,
        selectedFormat: LitheImageFormat?,
        selection: CompressionSelection? = nil,
        reviewRecommended: Bool,
        candidateFailureMessage: String?
    ) {
        self.inputFormat = inputFormat
        self.hasTransparency = hasTransparency
        self.hasHDRGainMap = hasHDRGainMap
        self.preserveHDR = preserveHDR
        self.originalByteCount = originalByteCount
        self.originalPixelSize = originalPixelSize
        self.appliedResize = appliedResize
        self.pngCandidates = pngCandidates
        self.selectedPNGCandidateID = selectedPNGCandidateID
        var merged = candidatesByFormat
        if let jpegCandidate, merged[.jpeg] == nil {
            merged[.jpeg] = jpegCandidate
        }
        if let selectedPNG = selectedPNGCandidateID.flatMap({ id in
            pngCandidates.first { $0.id == id }
        }) ?? pngCandidates.last {
            merged[.png] = selectedPNG
        }
        self.candidatesByFormat = merged
        self.selectedFormat = selectedFormat
        if let selection {
            self.selection = selection
        } else if let selectedFormat {
            self.selection = .candidate(format: selectedFormat, reviewRecommended: reviewRecommended)
        } else {
            self.selection = .noBenefit
        }
        self.reviewRecommended = reviewRecommended
        self.candidateFailureMessage = candidateFailureMessage
    }

    var pngCandidate: CompressionCandidate? {
        if let selectedPNGCandidateID,
           let matched = pngCandidates.first(where: { $0.id == selectedPNGCandidateID }) {
            return matched
        }
        return pngCandidates.last ?? candidatesByFormat[.png]
    }

    var jpegCandidate: CompressionCandidate? { candidatesByFormat[.jpeg] }
    var webpCandidate: CompressionCandidate? { candidatesByFormat[.webp] }
    var heicCandidate: CompressionCandidate? { candidatesByFormat[.heic] }
    var avifCandidate: CompressionCandidate? { candidatesByFormat[.avif] }
    var tiffCandidate: CompressionCandidate? { candidatesByFormat[.tiff] }
    var bmpCandidate: CompressionCandidate? { candidatesByFormat[.bmp] }

    func candidate(for format: LitheImageFormat) -> CompressionCandidate? {
        if format == .png {
            return pngCandidate
        }
        return candidatesByFormat[format]
    }

    var primarySourceFormatCandidate: CompressionCandidate? {
        candidate(for: inputFormat)
    }

    var selectedCandidate: CompressionCandidate? {
        selectedFormat.flatMap { candidate(for: $0) }
    }

    var needsFormatConversion: Bool {
        selection == .needsFormatConversion
    }
}

enum PNGCandidatePreparationState: Equatable, Sendable {
    case idle
    case preparing
    case ready
    case failed(String)
}

enum SessionItemStatus: Equatable, Sendable {
    case snapshotting
    case queued
    case processing
    case ready
    case noBenefit
    case needsFormatConversion
    case unsupported(String)
    case failed(String)
}

struct PublishedFingerprint: Equatable, Codable, Sendable {
    let byteCount: Int64
    let modificationTime: TimeInterval
    let sha256: String
}

struct TrashRecord: Identifiable, Sendable {
    let id: UUID
    let itemID: UUID
    let originalURL: URL
    let trashedURL: URL

    init(id: UUID = UUID(), itemID: UUID, originalURL: URL, trashedURL: URL) {
        self.id = id
        self.itemID = itemID
        self.originalURL = originalURL
        self.trashedURL = trashedURL
    }
}

enum PublishedArtifactRemovalOutcome: Equatable, Sendable {
    case removed
    case alreadyMissing
    case preservedChanged
    case failed
}

struct ZipArtifact: Identifiable, Sendable {
    let id: UUID
    let sessionURL: URL
    let publishedURL: URL
    let includedItemIDs: [UUID]
    let publishedFingerprint: PublishedFingerprint?

    init(
        id: UUID = UUID(),
        sessionURL: URL,
        publishedURL: URL,
        includedItemIDs: [UUID],
        publishedFingerprint: PublishedFingerprint? = nil
    ) {
        self.id = id
        self.sessionURL = sessionURL
        self.publishedURL = publishedURL
        self.includedItemIDs = includedItemIDs
        self.publishedFingerprint = publishedFingerprint
    }
}

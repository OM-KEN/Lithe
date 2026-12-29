import AppKit
import Foundation
import ImageIO
import Observation

enum ImageThumbnailLoader {
    nonisolated static func makeThumbnail(for url: URL, maxPixelSize: Int = 256) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}

enum LitheDefaults {
    static let autoCopyResults = "autoCopyResults"
    static let autoTrashOriginals = "autoTrashOriginals"
    static let autoTrashConfirmationSeen = "autoTrashConfirmationSeen"
    static let autoCloseInterval = "autoCloseInterval"
    static let fixedOutputDirectory = "fixedOutputDirectory"
    static let inspectorSidebarWidth = "inspectorSidebarColumnWidth"
    static let resizeReminderWidthEnabled = "resizeReminderWidthEnabled"
    static let resizeReminderWidthPixels = "resizeReminderWidthPixels"
    static let resizeReminderHeightEnabled = "resizeReminderHeightEnabled"
    static let resizeReminderHeightPixels = "resizeReminderHeightPixels"
    static let resizeReminderFileSizeEnabled = "resizeReminderFileSizeEnabled"
    static let resizeReminderFileSizeMB = "resizeReminderFileSizeMB"
    static let resizeQuickPresetsData = "resizeQuickPresetsData"
    static let finderExtensionPromptSeen = "finderExtensionPromptSeen"
    static let allowAutoConvertOpaquePNGToJPEG = "allowAutoConvertOpaquePNGToJPEG"
    static let allowAutoConvertToWebP = "allowAutoConvertToWebP"
    static let preserveHDRGainMap = "preserveHDRGainMap"

    static func register() {
        UserDefaults.standard.register(defaults: [
            autoCopyResults: true,
            autoTrashOriginals: false,
            autoCloseInterval: 10.0,
            inspectorSidebarWidth: Double(InspectorSidebarWidthPolicy.defaultWidth),
            resizeReminderWidthEnabled: true,
            resizeReminderWidthPixels: ResizeReminderPreferences.defaultWidthThresholdPixels,
            resizeReminderHeightEnabled: true,
            resizeReminderHeightPixels: ResizeReminderPreferences.defaultHeightThresholdPixels,
            resizeReminderFileSizeEnabled: true,
            resizeReminderFileSizeMB: ResizeReminderPreferences.defaultFileSizeThresholdMB,
            finderExtensionPromptSeen: false,
            allowAutoConvertOpaquePNGToJPEG: true,
            allowAutoConvertToWebP: false,
            preserveHDRGainMap: true,
            AppUpdateService.automaticRemindersKey: true,
        ])
    }

    static func compressionPreferences(
        from defaults: UserDefaults = .standard
    ) -> CompressionPreferences {
        let allowPNGToJPEG = defaults.object(forKey: allowAutoConvertOpaquePNGToJPEG) as? Bool ?? true
        let allowWebP = defaults.object(forKey: allowAutoConvertToWebP) as? Bool ?? false
        let preserveHDR = defaults.object(forKey: preserveHDRGainMap) as? Bool ?? true
        return CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: allowPNGToJPEG,
            allowAutoConvertToWebP: allowWebP,
            preserveHDRGainMap: preserveHDR
        )
    }

    static func resizeReminderPreferences(
        from defaults: UserDefaults = .standard
    ) -> ResizeReminderPreferences {
        let widthEnabled = defaults.object(forKey: resizeReminderWidthEnabled) as? Bool ?? true
        let widthValue = defaults.object(forKey: resizeReminderWidthPixels) as? Int
            ?? ResizeReminderPreferences.defaultWidthThresholdPixels
        let heightEnabled = defaults.object(forKey: resizeReminderHeightEnabled) as? Bool ?? true
        let heightValue = defaults.object(forKey: resizeReminderHeightPixels) as? Int
            ?? ResizeReminderPreferences.defaultHeightThresholdPixels
        let sizeEnabled = defaults.object(forKey: resizeReminderFileSizeEnabled) as? Bool ?? true
        let sizeValue = (defaults.object(forKey: resizeReminderFileSizeMB) as? NSNumber)?.doubleValue
            ?? ResizeReminderPreferences.defaultFileSizeThresholdMB
        return ResizeReminderPreferences(
            widthEnabled: widthEnabled,
            widthThresholdPixels: ResizeReminderPreferences.clampedDimension(widthValue),
            heightEnabled: heightEnabled,
            heightThresholdPixels: ResizeReminderPreferences.clampedDimension(heightValue),
            fileSizeEnabled: sizeEnabled,
            fileSizeThresholdMB: ResizeReminderPreferences.clampedFileSizeMB(sizeValue)
        )
    }

    private final class ResizePresetsCache: @unchecked Sendable {
        private let lock = NSLock()
        private var lastData: Data?
        private var lastPresets: [ResizePresetItem] = ResizePresetItem.defaults

        func decode(_ data: Data) -> [ResizePresetItem] {
            guard !data.isEmpty else { return ResizePresetItem.defaults }
            lock.lock()
            if lastData == data {
                let cached = lastPresets
                lock.unlock()
                return cached
            }
            lock.unlock()

            let decoded: [ResizePresetItem]
            if let parsed = try? JSONDecoder().decode([ResizePresetItem].self, from: data) {
                decoded = ResizePresetItem.normalized(parsed)
            } else {
                decoded = ResizePresetItem.defaults
            }

            lock.lock()
            lastData = data
            lastPresets = decoded
            lock.unlock()
            return decoded
        }
    }

    private static let resizePresetsCache = ResizePresetsCache()

    static func decodeResizePresets(from data: Data) -> [ResizePresetItem] {
        resizePresetsCache.decode(data)
    }

    static func encodeResizePresets(_ presets: [ResizePresetItem]) -> Data {
        let normalized = ResizePresetItem.normalized(presets)
        return (try? JSONEncoder().encode(normalized)) ?? Data()
    }

    static func loadResizePresets(from defaults: UserDefaults = .standard) -> [ResizePresetItem] {
        guard let data = defaults.data(forKey: resizeQuickPresetsData) else {
            return ResizePresetItem.defaults
        }
        return decodeResizePresets(from: data)
    }

    static func saveResizePresets(
        _ presets: [ResizePresetItem],
        to defaults: UserDefaults = .standard
    ) {
        defaults.set(encodeResizePresets(presets), forKey: resizeQuickPresetsData)
    }
}

enum InspectorSidebarWidthPolicy {
    static let defaultWidth: CGFloat = 272
    static let minWidth: CGFloat = 200
    static let maxWidth: CGFloat = 460

    static func clamped(_ width: CGFloat) -> CGFloat {
        min(maxWidth, max(minWidth, width.rounded()))
    }

    static func load(from defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.double(forKey: LitheDefaults.inspectorSidebarWidth)
        guard stored >= Double(minWidth) else { return defaultWidth }
        return clamped(CGFloat(stored))
    }

    static func save(_ width: CGFloat, to defaults: UserDefaults = .standard) {
        guard width >= minWidth else { return }
        defaults.set(Double(clamped(width)), forKey: LitheDefaults.inspectorSidebarWidth)
    }
}

enum BannerUndoAction: Equatable {
    case trash
    case zip(UUID)
}

enum SessionActivity: Hashable {
    case compressionAnimation
    case processing
    case recompressing
    case zipping
    case dragging
    case dropTarget
    case inspector
    case settings
    case updatePrompt
    case systemPanel
    case menu
    case resizePopover
    case trashing
    case undoing
    case hovering
}

enum SelectionPolicy {
    static func updatedSelection(
        current: Set<UUID>,
        clickedID: UUID,
        orderedIDs: [UUID],
        anchorID: UUID?,
        command: Bool,
        shift: Bool
    ) -> (selection: Set<UUID>, anchor: UUID?) {
        if shift,
           let anchorID,
           let anchorIndex = orderedIDs.firstIndex(of: anchorID),
           let clickedIndex = orderedIDs.firstIndex(of: clickedID) {
            let range = min(anchorIndex, clickedIndex)...max(anchorIndex, clickedIndex)
            return (Set(range.map { orderedIDs[$0] }), anchorID)
        }
        if command {
            var result = current
            if result.contains(clickedID) {
                result.remove(clickedID)
            } else {
                result.insert(clickedID)
            }
            return (result, clickedID)
        }
        return ([clickedID], clickedID)
    }
}

struct ImageDragItem: Equatable {
    let itemID: UUID
    let persistentURL: URL?
    let fallbackURL: URL
    let displayName: String
    let thumbnail: NSImage?

    init(
        itemID: UUID,
        persistentURL: URL?,
        fallbackURL: URL,
        displayName: String,
        thumbnail: NSImage? = nil
    ) {
        self.itemID = itemID
        self.persistentURL = persistentURL
        self.fallbackURL = fallbackURL
        self.displayName = displayName
        self.thumbnail = thumbnail
    }

    static func == (lhs: ImageDragItem, rhs: ImageDragItem) -> Bool {
        lhs.itemID == rhs.itemID
            && lhs.persistentURL == rhs.persistentURL
            && lhs.fallbackURL == rhs.fallbackURL
            && lhs.displayName == rhs.displayName
    }
}

enum ImageDragPreview {
    static let maxExtent: CGFloat = 96
    static let shadowPadding: CGFloat = 12

    static func fittedContentSize(
        for imageSize: NSSize,
        maxExtent: CGFloat = maxExtent
    ) -> NSSize {
        guard imageSize.width > 0, imageSize.height > 0, maxExtent > 0 else {
            return NSSize(width: maxExtent, height: maxExtent)
        }
        let scale = maxExtent / max(imageSize.width, imageSize.height)
        return NSSize(
            width: max(1, (imageSize.width * scale).rounded()),
            height: max(1, (imageSize.height * scale).rounded())
        )
    }

    static func makePreview(
        for sourceImage: NSImage,
        maxExtent: CGFloat = maxExtent
    ) -> (image: NSImage, canvasSize: NSSize) {
        let intrinsicSize: NSSize
        if let cgImage = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
           cgImage.width > 0,
           cgImage.height > 0 {
            intrinsicSize = NSSize(width: cgImage.width, height: cgImage.height)
        } else {
            intrinsicSize = sourceImage.size
        }
        let contentSize = fittedContentSize(for: intrinsicSize, maxExtent: maxExtent)
        let canvasSize = NSSize(
            width: contentSize.width + shadowPadding * 2,
            height: contentSize.height + shadowPadding * 2
        )
        let cornerRadius = min(10, min(contentSize.width, contentSize.height) * 0.22)
        let contentRect = NSRect(
            x: shadowPadding,
            y: shadowPadding,
            width: contentSize.width,
            height: contentSize.height
        )

        let rendered = NSImage(size: canvasSize, flipped: false) { _ in
            guard let context = NSGraphicsContext.current else { return false }
            let cgContext = context.cgContext
            context.imageInterpolation = .high

            cgContext.saveGState()
            cgContext.setShadow(
                offset: CGSize(width: 0, height: -2.5),
                blur: 8,
                color: NSColor.black.withAlphaComponent(0.30).cgColor
            )
            cgContext.beginTransparencyLayer(auxiliaryInfo: nil)

            let clipPath = NSBezierPath(
                roundedRect: contentRect,
                xRadius: cornerRadius,
                yRadius: cornerRadius
            )
            clipPath.addClip()
            sourceImage.draw(
                in: contentRect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]
            )

            cgContext.endTransparencyLayer()
            cgContext.restoreGState()

            let borderRect = contentRect.insetBy(dx: 0.25, dy: 0.25)
            let borderPath = NSBezierPath(
                roundedRect: borderRect,
                xRadius: max(0, cornerRadius - 0.25),
                yRadius: max(0, cornerRadius - 0.25)
            )
            borderPath.lineWidth = 0.5
            NSColor.black.withAlphaComponent(0.16).setStroke()
            borderPath.stroke()

            let innerRimRect = contentRect.insetBy(dx: 0.75, dy: 0.75)
            let innerRimPath = NSBezierPath(
                roundedRect: innerRimRect,
                xRadius: max(0, cornerRadius - 0.75),
                yRadius: max(0, cornerRadius - 0.75)
            )
            innerRimPath.lineWidth = 0.5
            NSColor.white.withAlphaComponent(0.18).setStroke()
            innerRimPath.stroke()
            return true
        }
        return (rendered, canvasSize)
    }
}

enum MarqueeSelectionPolicy {
    static func selection(
        cardFrames: [UUID: CGRect],
        selectionRect: CGRect,
        baseSelection: Set<UUID>,
        command: Bool
    ) -> Set<UUID> {
        let rectangle = selectionRect.standardized
        let intersecting = Set(cardFrames.compactMap { id, frame in
            rectangle.intersects(frame.standardized) ? id : nil
        })
        return command ? baseSelection.union(intersecting) : intersecting
    }
}

@MainActor
enum BatchResizePolicy {
    static func applicableItems(
        in items: [SessionItem],
        for option: ResizeOption?
    ) -> [SessionItem] {
        items.filter { item in
            guard item.canResize, let originalSize = item.originalPixelSize else { return false }
            if let option {
                return option.targetSize(for: originalSize) != nil
            }
            return item.isResized
        }
    }

    static func uniformOriginalSize(in items: [SessionItem]) -> ImagePixelSize? {
        guard let first = items.first?.originalPixelSize else { return nil }
        return items.allSatisfy { $0.originalPixelSize == first } ? first : nil
    }

    static func uniformCurrentSize(in items: [SessionItem]) -> ImagePixelSize? {
        guard let first = items.first?.displayedPixelSize else { return nil }
        return items.allSatisfy { $0.displayedPixelSize == first } ? first : nil
    }

    static func uniformAppliedResize(in items: [SessionItem]) -> ResizeOption? {
        guard let first = items.first?.appliedResize else { return nil }
        return items.allSatisfy { $0.appliedResize == first } ? first : nil
    }
}

enum PanelDropIntakePolicy {
    struct Classification: Equatable {
        let compressibleURLs: [URL]
        let alreadyCompressedURLs: [URL]
        let unsupportedURLs: [URL]

        var bannerMessage: String? {
            if compressibleURLs.isEmpty {
                if !alreadyCompressedURLs.isEmpty, unsupportedURLs.isEmpty {
                    return L10n.tr("drop.banner.alreadyCompressed", fallback: "图片已压缩")
                }
                if alreadyCompressedURLs.isEmpty, !unsupportedURLs.isEmpty {
                    return L10n.tr("drop.banner.unsupportedFormat", fallback: "不支持此格式")
                }
                if !alreadyCompressedURLs.isEmpty, !unsupportedURLs.isEmpty {
                    return L10n.tr("drop.banner.compressedOrUnsupported", fallback: "图片已压缩或格式不支持")
                }
                return nil
            }
            if !alreadyCompressedURLs.isEmpty, !unsupportedURLs.isEmpty {
                return L10n.fmt("drop.banner.skippedBoth", fallback: "已跳过 %lld 张已压缩图片、%lld 个不支持文件", alreadyCompressedURLs.count, unsupportedURLs.count)
            }
            if !alreadyCompressedURLs.isEmpty {
                return L10n.fmt("drop.banner.skippedCompressed", fallback: "已跳过 %lld 张已压缩图片", alreadyCompressedURLs.count)
            }
            if !unsupportedURLs.isEmpty {
                return L10n.fmt("drop.banner.skippedUnsupported", fallback: "已跳过 %lld 个不支持的文件", unsupportedURLs.count)
            }
            return nil
        }
    }

    static func classify(
        urls: [URL],
        existingPublishedURLs: Set<URL>,
        isSupportedImage: (URL) -> Bool
    ) -> Classification {
        let normalizedPublished: Set<URL> = Set(existingPublishedURLs.flatMap { url in
            let standardized = url.standardizedFileURL
            return [standardized, standardized.resolvingSymlinksInPath()]
        })
        var seen: Set<URL> = []
        var compressible: [URL] = []
        var alreadyCompressed: [URL] = []
        var unsupported: [URL] = []

        for url in urls {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized).inserted else { continue }
            guard isSupportedImage(standardized) else {
                unsupported.append(standardized)
                continue
            }
            let resolved = standardized.resolvingSymlinksInPath()
            if normalizedPublished.contains(standardized)
                || normalizedPublished.contains(resolved)
                || OutputNaming.isCompressedOutputName(standardized) {
                alreadyCompressed.append(standardized)
            } else {
                compressible.append(standardized)
            }
        }
        return Classification(
            compressibleURLs: compressible,
            alreadyCompressedURLs: alreadyCompressed,
            unsupportedURLs: unsupported
        )
    }
}

enum ResultPanelHeightPolicy {
    static let panelWidth: CGFloat = 368
    static let compactHeight: CGFloat = 280
    static let cardsPerRow = 3
    static let cardHeight: CGFloat = 118
    static let rowSpacing: CGFloat = 20
    static let gridTopPadding: CGFloat = 20
    static let gridBottomPadding: CGFloat = 20
    static let topBarHeight: CGFloat = 60
    static let bottomBarHeight: CGFloat = 62
    static let bannerExtraHeight: CGFloat = 42
    static let screenEdgeMargin: CGFloat = 12

    static func canExpand(cardCount: Int) -> Bool {
        cardCount > cardsPerRow
    }

    static func targetHeight(
        cardCount: Int,
        hasBanner: Bool,
        isScrollExpanded: Bool,
        availableHeight: CGFloat? = nil
    ) -> CGFloat {
        let bannerHeight = hasBanner ? bannerExtraHeight : 0
        let baseCompactHeight = compactHeight + bannerHeight
        guard isScrollExpanded, canExpand(cardCount: cardCount) else {
            if let availableHeight {
                let maxAllowed = max(compactHeight, floor(availableHeight - screenEdgeMargin * 2))
                return min(baseCompactHeight, maxAllowed)
            }
            return baseCompactHeight
        }
        let rows = (cardCount + cardsPerRow - 1) / cardsPerRow
        let fullRowsHeight =
            gridTopPadding
            + CGFloat(rows) * cardHeight
            + CGFloat(max(0, rows - 1)) * rowSpacing
            + gridBottomPadding
        let threeAndHalfRowsHeight =
            gridTopPadding
            + 3 * cardHeight
            + 3 * rowSpacing
            + (cardHeight * 0.48).rounded()
        let viewportHeight = rows >= 4
            ? threeAndHalfRowsHeight
            : min(fullRowsHeight, threeAndHalfRowsHeight)
        let chromeHeight = topBarHeight + bottomBarHeight + bannerHeight
        var height = max(baseCompactHeight, ceil(chromeHeight + viewportHeight))
        if let availableHeight {
            let maxAllowed = max(compactHeight, floor(availableHeight - screenEdgeMargin * 2))
            height = min(height, maxAllowed)
        }
        return height
    }

    static func resizedFrame(
        currentFrame: NSRect,
        targetHeight: CGFloat,
        visibleFrame: NSRect?
    ) -> NSRect {
        let topY = currentFrame.maxY
        var originY = topY - targetHeight
        if let visible = visibleFrame {
            let minY = visible.minY + screenEdgeMargin
            let maxY = visible.maxY - screenEdgeMargin
            if originY < minY {
                originY = min(minY, max(visible.minY, maxY - targetHeight))
            }
            if originY + targetHeight > maxY {
                originY = max(visible.minY, maxY - targetHeight)
            }
        }
        return NSRect(
            x: currentFrame.origin.x,
            y: originY,
            width: currentFrame.size.width,
            height: targetHeight
        )
    }
}

struct ResultPanelExpansionState: Equatable {
    private(set) var isExpanded = false
    private(set) var isHovered = false
    private(set) var isAnimationCoveringContent = false

    mutating func reset() {
        isExpanded = false
        isHovered = false
        isAnimationCoveringContent = false
    }

    mutating func setHovered(_ hovered: Bool, cardCount: Int) {
        isHovered = hovered
        reconcile(cardCount: cardCount)
    }

    mutating func setAnimationCoveringContent(_ covering: Bool, cardCount: Int) {
        isAnimationCoveringContent = covering
        if covering {
            isExpanded = false
        } else {
            reconcile(cardCount: cardCount)
        }
    }

    mutating func reconcile(cardCount: Int) {
        guard ResultPanelHeightPolicy.canExpand(cardCount: cardCount) else {
            isExpanded = false
            return
        }
        if isAnimationCoveringContent {
            isExpanded = false
            return
        }
        if isHovered {
            isExpanded = true
        }
    }

    var shouldUseExpandedHeight: Bool {
        isExpanded && !isAnimationCoveringContent
    }
}

enum ResultAnimationPointerFallbackPolicy {
    static func localPointIfInsidePanel(
        screenPoint: CGPoint,
        panelFrame: CGRect,
        cornerRadius: CGFloat,
        isPanelVisible: Bool,
        isAnimationCovering: Bool,
        topWindowNumberAtPoint: Int,
        panelWindowNumber: Int
    ) -> CGPoint? {
        guard isPanelVisible,
              isAnimationCovering,
              panelWindowNumber > 0,
              topWindowNumberAtPoint == panelWindowNumber,
              panelFrame.width > 0,
              panelFrame.height > 0,
              panelFrame.contains(screenPoint) else {
            return nil
        }
        let localX = screenPoint.x - panelFrame.minX
        let localY = panelFrame.maxY - screenPoint.y
        let clampedRadius = min(max(0, cornerRadius), min(panelFrame.width, panelFrame.height) * 0.5)
        let localPoint = CGPoint(x: localX, y: localY)
        guard containsPointInRoundedRect(localPoint, size: panelFrame.size, cornerRadius: clampedRadius) else {
            return nil
        }
        return localPoint
    }

    private static func containsPointInRoundedRect(
        _ point: CGPoint,
        size: CGSize,
        cornerRadius: CGFloat
    ) -> Bool {
        guard point.x >= 0, point.x <= size.width, point.y >= 0, point.y <= size.height else {
            return false
        }
        guard cornerRadius > 0 else { return true }
        let dx: CGFloat
        if point.x < cornerRadius {
            dx = cornerRadius - point.x
        } else if point.x > size.width - cornerRadius {
            dx = point.x - (size.width - cornerRadius)
        } else {
            return true
        }
        let dy: CGFloat
        if point.y < cornerRadius {
            dy = cornerRadius - point.y
        } else if point.y > size.height - cornerRadius {
            dy = point.y - (size.height - cornerRadius)
        } else {
            return true
        }
        return dx * dx + dy * dy <= cornerRadius * cornerRadius
    }
}

final class ImageFilePromiseDelegate: NSObject, NSFilePromiseProviderDelegate {
    let id = UUID()
    private let sourceURL: URL
    private let displayName: String
    private let onCompletion: (UUID) -> Void
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    init(
        sourceURL: URL,
        displayName: String,
        onCompletion: @escaping (UUID) -> Void
    ) {
        self.sourceURL = sourceURL
        self.displayName = displayName
        self.onCompletion = onCompletion
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        fileNameForType fileType: String
    ) -> String {
        displayName
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let result: Error?
        do {
            try FileManager.default.copyItem(at: sourceURL, to: url)
            result = nil
        } catch {
            result = error
        }
        completionHandler(result)
        onCompletion(id)
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        queue
    }
}

@Observable
@MainActor
final class SessionItem: Identifiable {
    let id: UUID
    let requestID: UUID
    var sourceURL: URL {
        didSet {
            guard !suppressFilePresenceRefresh else { return }
            refreshFilePresence()
        }
    }
    let automaticTrashEnabled: Bool
    var status: SessionItemStatus = .snapshotting
    var generation = 0
    var snapshotURL: URL?
    var inputFormat: LitheImageFormat?
    var hasTransparency = false
    var sourceHasHDRGainMap = false
    var preserveHDR = true
    var originalByteCount: Int64 = 0
    var originalPixelSize: ImagePixelSize?
    var outputPixelSize: ImagePixelSize?
    var appliedResize: ResizeOption?
    var pngCandidates: [CompressionCandidate] = []
    var selectedPNGCandidateID: UUID?
    var pngPreparationState: PNGCandidatePreparationState = .idle
    var pngPreparationGeneration = 0
    var candidatesByFormat: [LitheImageFormat: CompressionCandidate] = [:]
    var selectedFormat: LitheImageFormat?
    var publishedURL: URL? {
        didSet {
            guard !suppressFilePresenceRefresh else { return }
            refreshFilePresence()
        }
    }
    var publishedFingerprint: PublishedFingerprint?
    var reviewRecommended = false
    var preservedOldOutput = false
    var isRecompressing = false
    var generationFailureMessage: String?
    var trashedURL: URL?
    var thumbnail: NSImage?
    private(set) var publishedOutputExists = false
    private(set) var sourceFileExists = false
    @ObservationIgnored private var suppressFilePresenceRefresh = false

    init(
        id: UUID = UUID(),
        requestID: UUID,
        sourceURL: URL,
        automaticTrashEnabled: Bool,
        loadThumbnailSynchronously: Bool = false,
        knownSourceFileExists: Bool? = nil
    ) {
        self.id = id
        self.requestID = requestID
        self.sourceURL = sourceURL
        self.automaticTrashEnabled = automaticTrashEnabled
        self.sourceFileExists = knownSourceFileExists ?? FileManager.default.fileExists(atPath: sourceURL.path)
        if loadThumbnailSynchronously {
            thumbnail = ImageThumbnailLoader.makeThumbnail(for: sourceURL)
        }
    }

    var jpegCandidate: CompressionCandidate? {
        get { candidatesByFormat[.jpeg] }
        set { candidatesByFormat[.jpeg] = newValue }
    }

    var webpCandidate: CompressionCandidate? {
        get { candidatesByFormat[.webp] }
        set { candidatesByFormat[.webp] = newValue }
    }

    var heicCandidate: CompressionCandidate? {
        get { candidatesByFormat[.heic] }
        set { candidatesByFormat[.heic] = newValue }
    }

    var avifCandidate: CompressionCandidate? {
        get { candidatesByFormat[.avif] }
        set { candidatesByFormat[.avif] = newValue }
    }

    var tiffCandidate: CompressionCandidate? {
        get { candidatesByFormat[.tiff] }
        set { candidatesByFormat[.tiff] = newValue }
    }

    var bmpCandidate: CompressionCandidate? {
        get { candidatesByFormat[.bmp] }
        set { candidatesByFormat[.bmp] = newValue }
    }

    func candidate(for format: LitheImageFormat) -> CompressionCandidate? {
        if format == .png {
            return pngCandidate
        }
        return candidatesByFormat[format]
    }

    func setCandidate(_ candidate: CompressionCandidate) {
        if candidate.format == .png {
            if let index = pngCandidates.firstIndex(where: { $0.id == candidate.id }) {
                pngCandidates[index] = candidate
            } else {
                pngCandidates.append(candidate)
            }
            selectedPNGCandidateID = candidate.id
            candidatesByFormat[.png] = candidate
        } else {
            candidatesByFormat[candidate.format] = candidate
        }
    }

    var primarySourceFormatCandidate: CompressionCandidate? {
        guard let inputFormat else { return nil }
        return candidate(for: inputFormat)
    }

    var selectedCandidate: CompressionCandidate? {
        selectedFormat.flatMap { candidate(for: $0) }
    }

    var pngCandidate: CompressionCandidate? {
        if let selectedPNGCandidateID,
           let matched = pngCandidates.first(where: { $0.id == selectedPNGCandidateID }) {
            return matched
        }
        return pngCandidates.last ?? candidatesByFormat[.png]
    }

    var effectiveResultURL: URL? {
        switch status {
        case .ready:
            selectedCandidate?.url
        case .noBenefit:
            snapshotURL
        default:
            nil
        }
    }

    var resultByteCount: Int64? {
        switch status {
        case .ready: selectedCandidate?.byteCount
        case .noBenefit: originalByteCount
        default: nil
        }
    }

    var reductionPercent: Int? {
        guard originalByteCount > 0, let resultByteCount else { return nil }
        return Int(((Double(originalByteCount - resultByteCount) / Double(originalByteCount)) * 100).rounded())
    }

    var remainingPercent: Int? {
        guard originalByteCount > 0, let resultByteCount else { return nil }
        let rounded = Int(((Double(resultByteCount) / Double(originalByteCount)) * 100).rounded())
        if resultByteCount > 0, rounded == 0 {
            return 1
        }
        return max(0, rounded)
    }

    func refreshFilePresence() {
        let nextPublished = publishedURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let nextSource = FileManager.default.fileExists(atPath: sourceURL.path)
        _ = applyFilePresence(publishedExists: nextPublished, sourceExists: nextSource)
    }

    @discardableResult
    func applyFilePresence(publishedExists: Bool, sourceExists: Bool) -> Bool {
        var changed = false
        if publishedOutputExists != publishedExists {
            publishedOutputExists = publishedExists
            changed = true
        }
        if sourceFileExists != sourceExists {
            sourceFileExists = sourceExists
            changed = true
        }
        return changed
    }

    func setPublishedURL(_ url: URL?, knownExists: Bool) {
        suppressFilePresenceRefresh = true
        publishedURL = url
        suppressFilePresenceRefresh = false
        if publishedOutputExists != knownExists {
            publishedOutputExists = knownExists
        }
    }

    var canInspect: Bool {
        guard snapshotURL != nil else { return false }
        if status == .needsFormatConversion {
            return true
        }
        return !pngCandidates.isEmpty || !candidatesByFormat.isEmpty
    }

    var isResized: Bool { appliedResize != nil }

    var displayedPixelSize: ImagePixelSize? { outputPixelSize ?? originalPixelSize }

    var canResize: Bool {
        snapshotURL != nil
            && originalPixelSize != nil
            && !isRecompressing
            && (status == .ready || status == .noBenefit || status == .needsFormatConversion)
    }

    var canRemoveRecord: Bool {
        switch status {
        case .ready, .noBenefit, .needsFormatConversion, .unsupported, .failed: true
        case .snapshotting, .queued, .processing: false
        }
    }

    func beginGeneration() -> Int {
        generation += 1
        return generation
    }

    func beginPNGPreparation() -> Int {
        pngPreparationGeneration += 1
        return pngPreparationGeneration
    }

    @discardableResult
    func applyIfCurrent(generation expected: Int, _ update: () -> Void) -> Bool {
        guard generation == expected else { return false }
        update()
        return true
    }
}

@Observable
@MainActor
final class SessionZipItem: Identifiable {
    nonisolated let id: UUID
    let artifact: ZipArtifact
    init(artifact: ZipArtifact) {
        id = artifact.id
        self.artifact = artifact
    }
}

@Observable
@MainActor
final class SessionModel {
    var items: [SessionItem] = []
    var zipItems: [SessionZipItem] = []
    var selectedItemIDs: Set<UUID> = []
    var selectionAnchorID: UUID?
    var trashRecords: [TrashRecord] = []
    var activities: Set<SessionActivity> = []
    var bannerMessage: String?
    var bannerUndoAction: BannerUndoAction?
    var inspectorItemID: UUID?
    var visitedInspectorItemIDs: Set<UUID> = []
    var isClosing = false
    private(set) var outputPresenceRevision = 0
    private(set) var compressionCycleID: UUID?
    private var compressionItemIDs: Set<UUID> = []

    func refreshOutputPresence() {
        for item in items {
            item.refreshFilePresence()
        }
        outputPresenceRevision &+= 1
    }

    @discardableResult
    func applyBackgroundOutputPresence(
        _ updates: [(id: UUID, publishedExists: Bool, sourceExists: Bool)]
    ) -> Bool {
        var anyChanged = false
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        for update in updates {
            guard let item = byID[update.id] else { continue }
            if item.applyFilePresence(
                publishedExists: update.publishedExists,
                sourceExists: update.sourceExists
            ) {
                anyChanged = true
            }
        }
        if anyChanged {
            outputPresenceRevision &+= 1
        }
        return anyChanged
    }

    var compressionProgress: CompressionProgress {
        let batch = items.filter { compressionItemIDs.contains($0.id) }
        return CompressionProgress(
            cycleID: compressionCycleID,
            total: batch.count,
            completed: batch.filter(\.canRemoveRecord).count,
            failed: batch.filter { if case .failed = $0.status { return true }; return false }.count,
            isProcessing: activities.contains(.processing)
        )
    }

    func beginCompressionPresentation(for newItems: [SessionItem]) {
        if !activities.contains(.processing) {
            compressionCycleID = UUID()
            compressionItemIDs.removeAll()
        }
        compressionItemIDs.formUnion(newItems.map(\.id))
    }

    func suppressCompressionPresentation() {
        compressionCycleID = nil
        compressionItemIDs.removeAll()
    }

    var activeImageItems: [SessionItem] { items }

    var summaryText: String {
        let count = items.count
        let failed = items.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
        let unsupported = items.filter {
            if case .unsupported = $0.status { return true }
            return false
        }.count
        let original = items.reduce(Int64(0)) { $0 + $1.originalByteCount }
        let result = items.reduce(Int64(0)) { $0 + ($1.resultByteCount ?? $1.originalByteCount) }
        let percent = original > 0
            ? max(0, Int((Double(original - result) / Double(original) * 100).rounded()))
            : 0
        var text = L10n.fmt("session.summary", fallback: "%lld 张图片 · 共减少 %lld%%", count, percent)
        if unsupported > 0 { text += L10n.fmt("session.summary.unsupportedSuffix", fallback: " · %lld 个不支持", unsupported) }
        if failed > 0 { text += L10n.fmt("session.summary.failedSuffix", fallback: " · %lld 个失败", failed) }
        return text
    }

    var isBusy: Bool {
        !activities.isDisjoint(with: [
            .processing, .recompressing, .zipping, .trashing, .undoing, .dragging,
        ])
    }

    var shouldPauseAutoClose: Bool { !activities.isEmpty }

    var allowsResultPanelPresentation: Bool {
        !isClosing && !activities.contains(.inspector)
    }

    var inspectableItems: [SessionItem] { items.filter(\.canInspect) }

    func markInspectorItemVisited(_ id: UUID) {
        visitedInspectorItemIDs.insert(id)
    }

    func markInspectorItemReviewed(_ id: UUID) {
        guard let item = item(id: id), item.reviewRecommended else { return }
        item.reviewRecommended = false
    }

    func clearSelection() {
        selectedItemIDs.removeAll()
        selectionAnchorID = nil
    }

    func preferredInspectorItem(requestedID: UUID? = nil) -> SessionItem? {
        if let requestedID {
            return inspectableItems.first { $0.id == requestedID }
        }
        if let selected = inspectableItems.first(where: { selectedItemIDs.contains($0.id) }) {
            return selected
        }
        return inspectableItems.first(where: \.reviewRecommended) ?? inspectableItems.first
    }

    func selectAll() {
        selectedItemIDs = Set(items.map(\.id))
        selectionAnchorID = items.last?.id
    }

    func append(_ newItems: [SessionItem]) {
        items.append(contentsOf: newItems)
    }

    func removeImageRecord(id: UUID) {
        removeImageRecords(ids: [id])
    }

    func removeImageRecords(ids: Set<UUID>) {
        let removableIDs = Set(
            items
                .filter { ids.contains($0.id) && $0.canRemoveRecord }
                .map(\.id)
        )
        guard !removableIDs.isEmpty else { return }
        items.removeAll { removableIDs.contains($0.id) }
        selectedItemIDs.subtract(removableIDs)
        if let anchor = selectionAnchorID, removableIDs.contains(anchor) {
            selectionAnchorID = nil
        }
        if let inspector = inspectorItemID, removableIDs.contains(inspector) {
            inspectorItemID = nil
        }
        visitedInspectorItemIDs.subtract(removableIDs)
    }

    func removeZipRecord(id: UUID) {
        zipItems.removeAll { $0.id == id }
        if bannerUndoAction == .zip(id) {
            bannerUndoAction = nil
        }
    }

    func item(id: UUID) -> SessionItem? { items.first { $0.id == id } }

    func select(id: UUID, modifiers: NSEvent.ModifierFlags) {
        let result = SelectionPolicy.updatedSelection(
            current: selectedItemIDs,
            clickedID: id,
            orderedIDs: items.map(\.id),
            anchorID: selectionAnchorID,
            command: modifiers.contains(.command),
            shift: modifiers.contains(.shift)
        )
        selectedItemIDs = result.selection
        selectionAnchorID = result.anchor
    }

    func prepareImageDrag(id: UUID, modifiers: NSEvent.ModifierFlags) -> [ImageDragItem] {
        if !selectedItemIDs.contains(id) {
            select(id: id, modifiers: modifiers)
        }
        return items.compactMap { item in
            guard selectedItemIDs.contains(item.id),
                  let fallbackURL = item.effectiveResultURL,
                  FileManager.default.fileExists(atPath: fallbackURL.path) else {
                return nil
            }
            let persistentURL: URL?
            item.refreshFilePresence()
            switch item.status {
            case .ready:
                persistentURL = item.publishedOutputExists ? item.publishedURL : nil
            case .noBenefit:
                persistentURL = item.sourceFileExists ? item.sourceURL : nil
            default:
                persistentURL = nil
            }
            return ImageDragItem(
                itemID: item.id,
                persistentURL: persistentURL,
                fallbackURL: fallbackURL,
                displayName: item.publishedURL?.lastPathComponent
                    ?? item.sourceURL.lastPathComponent,
                thumbnail: item.thumbnail
            )
        }
    }

    func applyMarqueeSelection(_ selection: Set<UUID>) {
        selectedItemIDs = selection
        selectionAnchorID = items.last(where: { selection.contains($0.id) })?.id
    }

    var selectedItems: [SessionItem] {
        items.filter { selectedItemIDs.contains($0.id) }
    }

    func selectedResizableItems() -> [SessionItem] {
        selectedItems.filter(\.canResize)
    }

    func selectedRemovableItems() -> [SessionItem] {
        selectedItems.filter(\.canRemoveRecord)
    }

    func selectedOrAllEffectiveItems() -> [SessionItem] {
        let selected = items.filter { selectedItemIDs.contains($0.id) && $0.effectiveResultURL != nil }
        return selectedItemIDs.isEmpty ? items.filter { $0.effectiveResultURL != nil } : selected
    }

    func selectedOrAllTrashableItems() -> [SessionItem] {
        let source = selectedItemIDs.isEmpty ? items : selectedItems
        return source.filter { $0.status == .ready && $0.trashedURL == nil }
    }

    func selectedOrAllPublishedURLs() -> [URL] {
        let selected = items.compactMap { item -> URL? in
            guard selectedItemIDs.contains(item.id), item.publishedOutputExists else { return nil }
            return item.publishedURL
        }
        if !selectedItemIDs.isEmpty { return selected }
        return items.compactMap { $0.publishedOutputExists ? $0.publishedURL : nil }
    }
}

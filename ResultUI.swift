import AppKit
import Combine
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct ResultActions {
    let inspect: () -> Void
    let inspectItem: (UUID) -> Void
    let reveal: () -> Void
    let revealItem: (UUID) -> Void
    let copyItem: (UUID) -> Void
    let resizeItem: (UUID, ResizeOption?) -> Void
    let resizeItems: ([UUID], ResizeOption?) -> Void
    let zip: () -> Void
    let trashOriginals: () -> Void
    let undoBannerAction: (BannerUndoAction) -> Void
    let dismissBanner: () -> Void
    let openAbout: () -> Void
    let openSettings: () -> Void
    let close: () -> Void
    let revealURL: (URL) -> Void
    let select: (UUID, NSEvent.ModifierFlags) -> Void
    let selectAll: () -> Void
    let prepareImageDrag: (UUID, NSEvent.ModifierFlags) -> [ImageDragItem]
    let applyMarqueeSelection: (Set<UUID>) -> Void
    let dragActivity: (Bool) -> Void
    let dropTargetActivity: (Bool) -> Void
    let dropFiles: ([URL]) -> Void
    let hoverActivity: (Bool) -> Void
    let animationActivity: (Bool) -> Void
    let menuActivity: (Bool) -> Void
    let resizePopoverActivity: (Bool) -> Void
    let panelMoved: () -> Void
    let refreshOutputPresence: () -> Void
    let removeImageRecord: (UUID) -> Void
    let removeImageRecords: (Set<UUID>) -> Void
    let removeZipRecord: (UUID) -> Void
}

final class LitheResultPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class ResultHostingView: NSHostingView<ResultView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@Observable
@MainActor
private final class ResultScrollController {
    var restoreRequestID = UUID()
    var targetRestoreOffsetY: CGFloat?
    @ObservationIgnored var latestOffsetY: CGFloat = 0
}

@MainActor
private final class ResultPanelEventBridge {
    var onPointerHoverChanged: ((Bool) -> Void)?
    var onLayoutMetricsChanged: (() -> Void)?
    var onAnimationCoveringChanged: ((Bool) -> Void)?
}

@Observable
@MainActor
private final class ResultDropState {
    var isTargeted = false
    let pointerTracker = SwissPointerTracker()
    var burstID = UUID()
    var burstOrigin: CGPoint?
    var hasActiveBurst = false

    func triggerBurst(at point: CGPoint?) {
        burstOrigin = point
        burstID = UUID()
        hasActiveBurst = true
    }
}

private final class ResultDropContainerView: NSView {
    var canAcceptExternalDrop: () -> Bool = { true }
    var onDropTargetedChanged: ((Bool, CGPoint?) -> Void)?
    var onDropFiles: (([URL], CGPoint?) -> Void)?
    private var isDropTargeted = false
    private var cachedDraggingSequenceNumber: Int?
    private var cachedHasExternalFiles = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let hasFiles = !externalFileURLs(from: sender).isEmpty
        cachedDraggingSequenceNumber = sender.draggingSequenceNumber
        cachedHasExternalFiles = hasFiles
        guard canAcceptExternalDrop(), hasFiles else {
            updateDropTargeted(false, location: nil)
            return []
        }
        updateDropTargeted(true, location: swiftUILocation(for: sender))
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let hasFiles: Bool
        if cachedDraggingSequenceNumber == sender.draggingSequenceNumber {
            hasFiles = cachedHasExternalFiles
        } else {
            hasFiles = !externalFileURLs(from: sender).isEmpty
            cachedDraggingSequenceNumber = sender.draggingSequenceNumber
            cachedHasExternalFiles = hasFiles
        }
        guard canAcceptExternalDrop(), hasFiles else {
            updateDropTargeted(false, location: nil)
            return []
        }
        updateDropTargeted(true, location: swiftUILocation(for: sender))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        resetDragCache()
        updateDropTargeted(false, location: nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        resetDragCache()
        updateDropTargeted(false, location: nil)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let hasFiles = cachedDraggingSequenceNumber == sender.draggingSequenceNumber
            ? cachedHasExternalFiles
            : !externalFileURLs(from: sender).isEmpty
        return canAcceptExternalDrop() && hasFiles
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = externalFileURLs(from: sender)
        let dropPoint = swiftUILocation(for: sender)
        resetDragCache()
        updateDropTargeted(false, location: nil)
        guard canAcceptExternalDrop(), !urls.isEmpty else { return false }
        onDropFiles?(urls, dropPoint)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        resetDragCache()
        updateDropTargeted(false, location: nil)
    }

    private func resetDragCache() {
        cachedDraggingSequenceNumber = nil
        cachedHasExternalFiles = false
    }

    private func swiftUILocation(for sender: NSDraggingInfo) -> CGPoint {
        let local = convert(sender.draggingLocation, from: nil)
        let clampedX = min(max(0, local.x), bounds.width)
        let flippedY = bounds.height - local.y
        let clampedY = min(max(0, flippedY), bounds.height)
        return CGPoint(x: clampedX, y: clampedY)
    }

    private func updateDropTargeted(_ targeted: Bool, location: CGPoint?) {
        if isDropTargeted != targeted || (targeted && location != nil) {
            isDropTargeted = targeted
            onDropTargetedChanged?(targeted, location)
        }
    }

    private func externalFileURLs(from sender: NSDraggingInfo) -> [URL] {
        guard sender.draggingSource == nil else { return [] }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
        ]
        let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) as? [URL] ?? []
        return objects.filter(\.isFileURL)
    }
}

@MainActor
final class ResultPanelController: NSObject, NSWindowDelegate {
    static let contentSize = NSSize(
        width: ResultPanelHeightPolicy.panelWidth,
        height: ResultPanelHeightPolicy.compactHeight
    )
    let panel: LitheResultPanel
    private let model: SessionModel
    private let hostingView: ResultHostingView
    private let actions: ResultActions
    private let eventBridge = ResultPanelEventBridge()
    private let scrollController = ResultScrollController()
    private let dropState = ResultDropState()
    private var lastDropOrigin: CGPoint?
    private let compressionAnimation = CompressionAnimationPresentation()
    private var animationLocalPointerMonitor: Any?
    private var animationGlobalPointerMonitor: Any?
    private var sessionVisibleFrame: NSRect?
    private var expansionState = ResultPanelExpansionState()
    private var hasPreservedPresentation = false
    private var preservedScrollOffsetY: CGFloat = 0
    private var targetPanelHeight = ResultPanelHeightPolicy.compactHeight
    var visibleFrame: NSRect? { resolvedVisibleFrame() }

    private var isAnimationCoveringContent: Bool {
        compressionAnimation.isVisible && !compressionAnimation.isRevealing
    }

    init(
        model: SessionModel,
        actions: ResultActions,
        updateService: AppUpdateService? = nil
    ) {
        self.model = model
        self.actions = actions
        let resolvedUpdateService = updateService ?? .shared
        panel = LitheResultPanel(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let bridge = eventBridge
        hostingView = ResultHostingView(
            rootView: ResultView(
                model: model,
                actions: actions,
                scrollController: scrollController,
                dropState: dropState,
                compressionAnimation: compressionAnimation,
                updateService: resolvedUpdateService,
                onPointerHoverChanged: { bridge.onPointerHoverChanged?($0) },
                onLayoutMetricsChanged: { bridge.onLayoutMetricsChanged?() },
                onAnimationCoveringChanged: { bridge.onAnimationCoveringChanged?($0) }
            )
        )
        super.init()
        bridge.onPointerHoverChanged = { [weak self] hovered in
            self?.handlePointerHoverChanged(hovered)
        }
        bridge.onLayoutMetricsChanged = { [weak self] in self?.updatePanelHeight(animated: true) }
        bridge.onAnimationCoveringChanged = { [weak self] covering in
            self?.handleAnimationCoveringChanged(covering)
        }

        let bounds = NSRect(origin: .zero, size: Self.contentSize)
        let container = ResultDropContainerView(frame: bounds)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.canAcceptExternalDrop = { [weak self] in
            guard let self else { return false }
            return !self.model.isClosing && !self.model.activities.contains(.dragging)
        }
        container.onDropTargetedChanged = { [weak self] targeted, location in
            guard let self else { return }
            let stateChanged = self.dropState.isTargeted != targeted
            if stateChanged {
                self.dropState.isTargeted = targeted
            }
            self.dropState.pointerTracker.location = targeted ? location : nil
            if targeted {
                self.compressionAnimation.reveal()
                self.handleAnimationCoveringChanged(self.isAnimationCoveringContent)
            }
            if stateChanged {
                self.actions.dropTargetActivity(targeted)
            }
        }
        container.onDropFiles = { [weak self] urls, dropPoint in
            guard let self else { return }
            self.lastDropOrigin = dropPoint
            if self.panel.frame.contains(NSEvent.mouseLocation) {
                self.handlePointerHoverChanged(true)
            }
            self.actions.dropFiles(urls)
        }

        // Use frosted behind-window material for the outer card instead of a second
        // NSGlassEffectView so inner buttons stay the sole Liquid Glass layer and
        // keep their native interactive press animation.
        let backdrop = NSVisualEffectView(frame: bounds)
        backdrop.autoresizingMask = [.width, .height]
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = ResultView.cardCornerRadius
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true

        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]

        container.addSubview(backdrop)
        container.addSubview(hostingView)
        panel.contentView = container
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isFloatingPanel = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    deinit {
        if let animationLocalPointerMonitor {
            NSEvent.removeMonitor(animationLocalPointerMonitor)
        }
        if let animationGlobalPointerMonitor {
            NSEvent.removeMonitor(animationGlobalPointerMonitor)
        }
    }

    func show() {
        defer { syncAnimationPointerMonitors() }
        let wasVisible = panel.isVisible
        _ = resolvedVisibleFrame()
        if !wasVisible {
            if hasPreservedPresentation {
                hasPreservedPresentation = false
                syncCompressionAnimationBeforeDisplay()
                updatePanelHeight(animated: false)
                hostingView.layoutSubtreeIfNeeded()
                panel.orderFrontRegardless()
                restoreScrollOffset(preservedScrollOffsetY)
                return
            }
            resetToCompactHeight()
            syncCompressionAnimationBeforeDisplay()
            updatePanelHeight(animated: false)
            positionNearCopied()
            hostingView.layoutSubtreeIfNeeded()
            panel.orderFrontRegardless()
            restoreScrollOffset(0)
            return
        }
        syncCompressionAnimationBeforeDisplay()
        updatePanelHeight(animated: true)
        panel.orderFrontRegardless()
    }

    func dismissCompressionAnimation() {
        compressionAnimation.stop()
        handleAnimationCoveringChanged(false)
    }

    func triggerDropOpticalBurst() {
        dropState.triggerBurst(at: lastDropOrigin)
    }

    private func syncCompressionAnimationBeforeDisplay() {
        compressionAnimation.update(model.compressionProgress, onActivity: actions.animationActivity)
        let covering = compressionAnimation.isVisible && !compressionAnimation.isRevealing
        let cardCount = model.items.count + model.zipItems.count
        expansionState.setAnimationCoveringContent(covering, cardCount: cardCount)
    }

    func hide(preservingPresentation: Bool = false) {
        stopAnimationPointerMonitors()
        if dropState.isTargeted {
            dropState.isTargeted = false
            dropState.pointerTracker.location = nil
            actions.dropTargetActivity(false)
        }
        dropState.hasActiveBurst = false
        if preservingPresentation {
            preservedScrollOffsetY = currentScrollOffsetY()
            hasPreservedPresentation = true
            panel.orderOut(nil)
            return
        }
        hasPreservedPresentation = false
        preservedScrollOffsetY = 0
        panel.orderOut(nil)
        resetToCompactHeight()
    }

    private func currentScrollOffsetY() -> CGFloat {
        if let scrollView = findScrollView(in: hostingView) {
            return max(0, scrollView.contentView.bounds.origin.y)
        }
        return max(0, scrollController.latestOffsetY)
    }

    private func restoreScrollOffset(_ offsetY: CGFloat) {
        let clampedTarget = max(0, offsetY)
        scrollController.latestOffsetY = clampedTarget
        scrollController.targetRestoreOffsetY = clampedTarget
        scrollController.restoreRequestID = UUID()
        applyScrollOffsetToScrollView(clampedTarget)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.applyScrollOffsetToScrollView(clampedTarget)
        }
    }

    private func applyScrollOffsetToScrollView(_ offsetY: CGFloat) {
        guard let scrollView = findScrollView(in: hostingView),
              let documentView = scrollView.documentView else { return }
        scrollView.layoutSubtreeIfNeeded()
        let clipView = scrollView.contentView
        let maxOffset = max(0, documentView.bounds.height - clipView.bounds.height)
        let clampedY = min(max(0, offsetY), maxOffset)
        let origin = NSPoint(x: clipView.bounds.origin.x, y: clampedY)
        clipView.scroll(to: origin)
        scrollView.reflectScrolledClipView(clipView)
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func handlePointerHoverChanged(_ hovered: Bool) {
        let cardCount = model.items.count + model.zipItems.count
        let previous = expansionState
        expansionState.setHovered(hovered, cardCount: cardCount)
        if expansionState.shouldUseExpandedHeight != previous.shouldUseExpandedHeight {
            updatePanelHeight(animated: true)
        }
    }

    private func handleAnimationCoveringChanged(_ covering: Bool) {
        let cardCount = model.items.count + model.zipItems.count
        let previous = expansionState
        expansionState.setAnimationCoveringContent(covering, cardCount: cardCount)
        if expansionState.shouldUseExpandedHeight != previous.shouldUseExpandedHeight {
            updatePanelHeight(animated: panel.isVisible)
        }
        syncAnimationPointerMonitors()
    }

    private func syncAnimationPointerMonitors() {
        guard panel.isVisible, isAnimationCoveringContent else {
            stopAnimationPointerMonitors()
            return
        }
        guard animationLocalPointerMonitor == nil, animationGlobalPointerMonitor == nil else {
            return
        }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown]
        animationLocalPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleAnimationPointerEvent()
            return event
        }
        animationGlobalPointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAnimationPointerEvent()
            }
        }
    }

    private func stopAnimationPointerMonitors() {
        if let animationLocalPointerMonitor {
            NSEvent.removeMonitor(animationLocalPointerMonitor)
            self.animationLocalPointerMonitor = nil
        }
        if let animationGlobalPointerMonitor {
            NSEvent.removeMonitor(animationGlobalPointerMonitor)
            self.animationGlobalPointerMonitor = nil
        }
    }

    private func handleAnimationPointerEvent() {
        guard panel.isVisible, isAnimationCoveringContent else {
            stopAnimationPointerMonitors()
            return
        }
        guard panel.occlusionState.contains(.visible) else { return }
        let screenPoint = NSEvent.mouseLocation
        guard panel.frame.contains(screenPoint) else { return }
        let topWindowNumber = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
        guard let localPoint = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: screenPoint,
            panelFrame: panel.frame,
            cornerRadius: ResultView.cardCornerRadius,
            isPanelVisible: panel.isVisible,
            isAnimationCovering: isAnimationCoveringContent,
            topWindowNumberAtPoint: topWindowNumber,
            panelWindowNumber: panel.windowNumber
        ) else {
            return
        }
        compressionAnimation.pointerMoved(to: localPoint, in: panel.frame.size)
        handleAnimationCoveringChanged(isAnimationCoveringContent)
        handlePointerHoverChanged(true)
    }

    private func resetToCompactHeight() {
        expansionState.reset()
        targetPanelHeight = Self.contentSize.height
        if abs(panel.frame.height - Self.contentSize.height) > 0.5
            || abs(panel.frame.width - Self.contentSize.width) > 0.5 {
            panel.setContentSize(Self.contentSize)
        }
    }

    private func updatePanelHeight(animated: Bool) {
        let cardCount = model.items.count + model.zipItems.count
        expansionState.reconcile(cardCount: cardCount)
        let visible = panel.screen?.visibleFrame ?? resolvedVisibleFrame()
        let desiredHeight = ResultPanelHeightPolicy.targetHeight(
            cardCount: cardCount,
            hasBanner: model.bannerMessage != nil,
            isScrollExpanded: expansionState.shouldUseExpandedHeight,
            availableHeight: visible?.height
        )
        guard abs(desiredHeight - targetPanelHeight) > 0.5
            || abs(panel.frame.height - desiredHeight) > 0.5 else { return }
        targetPanelHeight = desiredHeight
        let targetFrame = ResultPanelHeightPolicy.resizedFrame(
            currentFrame: panel.frame,
            targetHeight: desiredHeight,
            visibleFrame: visible
        )
        if animated && panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                context.allowsImplicitAnimation = true
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    func refreshScreenForNewInvocation() {
        sessionVisibleFrame = (
            NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                ?? NSScreen.main
        )?.visibleFrame
    }

    func windowDidMove(_ notification: Notification) {
        actions.panelMoved()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        actions.refreshOutputPresence()
    }

    private func positionNearCopied() {
        guard let visible = resolvedVisibleFrame() else { return }
        let size = panel.frame.size
        let copiedWidth: CGFloat = 360
        let copiedReservedHeight: CGFloat = 360
        let gap: CGFloat = 16
        let topMargin: CGFloat = 12
        let copiedLeft = visible.midX - copiedWidth / 2
        let copiedRight = visible.midX + copiedWidth / 2
        let rightX = copiedRight + gap
        let leftX = copiedLeft - gap - size.width
        let y = visible.maxY - topMargin - size.height
        let origin: NSPoint
        if rightX + size.width <= visible.maxX {
            origin = NSPoint(x: rightX, y: y)
        } else if leftX >= visible.minX {
            origin = NSPoint(x: leftX, y: y)
        } else {
            let belowY = visible.maxY - topMargin - copiedReservedHeight - gap - size.height
            origin = NSPoint(
                x: min(max(visible.midX - size.width / 2, visible.minX), visible.maxX - size.width),
                y: max(visible.minY, belowY)
            )
        }
        panel.setFrameOrigin(NSPoint(
            x: min(max(origin.x, visible.minX), visible.maxX - size.width),
            y: min(max(origin.y, visible.minY), visible.maxY - size.height)
        ))
    }

    private func resolvedVisibleFrame() -> NSRect? {
        if sessionVisibleFrame == nil {
            sessionVisibleFrame = (
                NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                    ?? NSScreen.main
            )?.visibleFrame
        }
        return sessionVisibleFrame
    }
}

@MainActor
private final class ResultCardFrameStore {
    var frames: [UUID: CGRect] = [:]
}

struct ResultView: View {
    let model: SessionModel
    let actions: ResultActions
    fileprivate let scrollController: ResultScrollController
    fileprivate let dropState: ResultDropState
    let compressionAnimation: CompressionAnimationPresentation
    @ObservedObject var updateService: AppUpdateService
    var onPointerHoverChanged: (Bool) -> Void = { _ in }
    var onLayoutMetricsChanged: () -> Void = {}
    var onAnimationCoveringChanged: (Bool) -> Void = { _ in }
    @State private var cardFrameStore = ResultCardFrameStore()
    @State private var panelSize = ResultPanelController.contentSize
    @State private var pointerTracker = SwissPointerTracker()
    @State private var isContinuousHovered = false
    @State private var activeCardResizePopoverIDs: Set<UUID> = []
    @State private var isBatchResizePopoverPresented = false
    @State private var isBatchCustomResizePopoverPresented = false
    @State private var isTransitioningToBatchCustomPopover = false
    @State private var batchCustomKind: ResizePresetKind = .percentage
    @State private var batchCustomValueText = "50"
    @State private var isHeaderSummaryHovered = false
    @AppStorage(LitheDefaults.resizeReminderWidthEnabled)
    private var reminderWidthEnabled = true
    @AppStorage(LitheDefaults.resizeReminderWidthPixels)
    private var reminderWidthPixels = ResizeReminderPreferences.defaultWidthThresholdPixels
    @AppStorage(LitheDefaults.resizeReminderHeightEnabled)
    private var reminderHeightEnabled = true
    @AppStorage(LitheDefaults.resizeReminderHeightPixels)
    private var reminderHeightPixels = ResizeReminderPreferences.defaultHeightThresholdPixels
    @AppStorage(LitheDefaults.resizeReminderFileSizeEnabled)
    private var reminderFileSizeEnabled = true
    @AppStorage(LitheDefaults.resizeReminderFileSizeMB)
    private var reminderFileSizeMB = ResizeReminderPreferences.defaultFileSizeThresholdMB
    @AppStorage(LitheDefaults.resizeQuickPresetsData)
    private var resizePresetsData = Data()
    static let cardCornerRadius: CGFloat = 32

    private var reminderPreferences: ResizeReminderPreferences {
        ResizeReminderPreferences(
            widthEnabled: reminderWidthEnabled,
            widthThresholdPixels: reminderWidthPixels,
            heightEnabled: reminderHeightEnabled,
            heightThresholdPixels: reminderHeightPixels,
            fileSizeEnabled: reminderFileSizeEnabled,
            fileSizeThresholdMB: reminderFileSizeMB
        )
    }

    private var resizePresets: [ResizePresetItem] {
        LitheDefaults.decodeResizePresets(from: resizePresetsData)
    }

    private var totalCardCount: Int {
        model.items.count + model.zipItems.count
    }

    private var columns: [GridItem] {
        let count = min(3, max(1, totalCardCount))
        return Array(repeating: GridItem(.fixed(96), spacing: 20), count: count)
    }

    private var isProcessing: Bool {
        model.activities.contains(.processing)
    }

    private var isAnimationCoveringContent: Bool {
        compressionAnimation.isVisible && !compressionAnimation.isRevealing
    }

    private var selectedItems: [SessionItem] {
        model.selectedItems
    }

    private var hasSelection: Bool {
        !selectedItems.isEmpty
    }

    private var isAnySelectionResizePopoverActive: Bool {
        isBatchResizePopoverPresented
            || isBatchCustomResizePopoverPresented
            || isTransitioningToBatchCustomPopover
    }

    private var isAnyResizePopoverActive: Bool {
        !activeCardResizePopoverIDs.isEmpty || isAnySelectionResizePopoverActive
    }

    var body: some View {
        let _ = model.outputPresenceRevision
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 14)
                .background { WindowDragHandleSurface() }
                .overlay(alignment: .bottom) {
                    resultBarSeparator
                }

            GeometryReader { scrollGeometry in
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .center, spacing: 20) {
                        ForEach(model.items) { item in
                            let accessible = isAccessibleOnDisk(item)
                            ResultImageCard(
                                item: item,
                                isSelected: model.selectedItemIDs.contains(item.id),
                                pointerTracker: pointerTracker,
                                allowsScanSweep: !isAnimationCoveringContent,
                                canInspect: item.canInspect && !isProcessing,
                                canReveal: accessible,
                                canCopy: accessible,
                                canResize: item.canResize && !isProcessing,
                                showDimensionReminder: ResizeReminderPolicy.shouldShowDimensionReminder(
                                    pixelSize: item.displayedPixelSize,
                                    resultBytes: item.resultByteCount,
                                    isResized: item.isResized,
                                    preferences: reminderPreferences
                                ),
                                resizePresets: resizePresets,
                                onSelect: { actions.select(item.id, $0) },
                                onInspect: { actions.inspectItem(item.id) },
                                onReveal: { actions.revealItem(item.id) },
                                onCopy: { actions.copyItem(item.id) },
                                onResize: { actions.resizeItem(item.id, $0) },
                                onResizePopoverActivity: { active in
                                    if active {
                                        activeCardResizePopoverIDs.insert(item.id)
                                    } else {
                                        activeCardResizePopoverIDs.remove(item.id)
                                    }
                                },
                                onPrepareDrag: { actions.prepareImageDrag(item.id, $0) },
                                onDragActivity: actions.dragActivity,
                                onRemove: { actions.removeImageRecord(item.id) }
                            )
                            .reportResultCardFrame(id: item.id)
                        }
                        ForEach(model.zipItems) { zipItem in
                            ZipResultCard(
                                item: zipItem,
                                onDragActivity: actions.dragActivity,
                                onReveal: { actions.revealURL(zipItem.artifact.publishedURL) },
                                onRemove: { actions.removeZipRecord(zipItem.id) }
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, ResultPanelHeightPolicy.gridTopPadding)
                    .padding(.bottom, ResultPanelHeightPolicy.gridBottomPadding)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: scrollGeometry.size.height,
                        alignment: totalCardCount <= ResultPanelHeightPolicy.cardsPerRow ? .center : .top
                    )
                    .coordinateSpace(name: ResultGridCoordinateSpace.name)
                    .background {
                        ResultMarqueeSelectionSurface(
                            cardFrameStore: cardFrameStore,
                            currentSelection: model.selectedItemIDs,
                            onSelectionChanged: actions.applyMarqueeSelection
                        )
                    }
                    .onPreferenceChange(ResultCardFramePreferenceKey.self) { cardFrameStore.frames = $0 }
                }
                .scrollIndicators(.automatic)
                .resultScrollBehavior(scrollController: scrollController)
            }

            if let banner = model.bannerMessage {
                HStack(spacing: 6) {
                    Image(systemName: bannerIcon)
                        .font(.system(size: 12))
                        .foregroundStyle(SwissOptics.accent)
                    Text(banner)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .font(.system(size: 12))
                        .help(banner)
                    if let undoAction = model.bannerUndoAction {
                        Button(L10n.tr("common.undo", fallback: "撤销")) { actions.undoBannerAction(undoAction) }
                            .buttonStyle(.link)
                            .tint(SwissOptics.accent)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Button {
                        actions.dismissBanner()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("result.banner.dismiss", fallback: "关闭提示"))
                    .accessibilityLabel(L10n.tr("result.banner.dismiss", fallback: "关闭提示"))
                }
                .padding(.leading, 11)
                .padding(.trailing, 8)
                .padding(.vertical, 4.5)
                .swissNativeGlassCapsule()
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .background { WindowDragHandleSurface() }
            }

            toolbar
                .overlay(alignment: .top) {
                    resultBarSeparator
                }
        }
        .opacity(isAnimationCoveringContent ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: ResultPanelCoordinateSpace.name)
        .background {
            ZStack {
                SwissOptics.chassisGlaze
                SwissCursorGlint(pointerTracker: pointerTracker)
                WindowDragHandleSurface()
            }
        }
        .background {
            keyboardShortcuts
        }
        .allowsHitTesting(!compressionAnimation.blocksContent)
        .accessibilityHidden(compressionAnimation.isVisible)
        .environment(\.controlActiveState, .active)
        .clipShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
        .resultPanelSurface(cornerRadius: Self.cardCornerRadius)
        .overlay {
            ResultDropOverlay(
                dropState: dropState,
                cornerRadius: Self.cardCornerRadius
            )
            .allowsHitTesting(false)
        }
        .overlay {
            GeometryReader { geometry in
                ZStack {
                    if compressionAnimation.isVisible {
                        CompressionAnimationOverlay(presentation: compressionAnimation)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
                .onAppear { panelSize = geometry.size }
                .onChange(of: geometry.size) { _, size in panelSize = size }
            }
            .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: Self.cardCornerRadius, style: .continuous))
        .onHover { hovering in
            actions.hoverActivity(hovering)
            if hovering {
                if !isAnimationCoveringContent {
                    onPointerHoverChanged(true)
                }
            } else {
                onPointerHoverChanged(false)
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                pointerTracker.location = point
                if compressionAnimation.isVisible {
                    compressionAnimation.pointerMoved(to: point, in: panelSize)
                    onAnimationCoveringChanged(isAnimationCoveringContent)
                }
                if !isContinuousHovered {
                    isContinuousHovered = true
                    onPointerHoverChanged(true)
                }
            case .ended:
                pointerTracker.location = nil
                if compressionAnimation.isVisible {
                    compressionAnimation.pointerExited()
                }
                if isContinuousHovered {
                    isContinuousHovered = false
                    onPointerHoverChanged(false)
                }
            }
        }
        .onChange(of: model.compressionProgress, initial: true) { _, progress in
            compressionAnimation.update(progress, onActivity: actions.animationActivity)
            if let point = pointerTracker.location {
                compressionAnimation.pointerMoved(to: point, in: panelSize)
            }
            onAnimationCoveringChanged(isAnimationCoveringContent)
        }
        .onChange(of: isAnimationCoveringContent, initial: true) { _, covering in
            onAnimationCoveringChanged(covering)
        }
        .onChange(of: totalCardCount) { _, _ in
            onLayoutMetricsChanged()
        }
        .onChange(of: model.bannerMessage) { _, banner in
            if banner != nil { compressionAnimation.reveal() }
            onLayoutMetricsChanged()
        }
        .onChange(of: model.isClosing) { _, closing in
            if closing { compressionAnimation.stop() }
        }
        .onChange(of: hasSelection) { _, selected in
            if !selected {
                isBatchResizePopoverPresented = false
                isBatchCustomResizePopoverPresented = false
                isTransitioningToBatchCustomPopover = false
            }
        }
        .onChange(of: isAnyResizePopoverActive) { _, active in
            actions.resizePopoverActivity(active)
        }
        .onChange(of: isBatchCustomResizePopoverPresented) { _, presented in
            if presented {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows
                    .first(where: { $0 is LitheResultPanel })?
                    .makeKeyAndOrderFront(nil)
            }
        }
        .onDisappear {
            compressionAnimation.stop()
            isContinuousHovered = false
            activeCardResizePopoverIDs.removeAll()
            isBatchResizePopoverPresented = false
            isBatchCustomResizePopoverPresented = false
            isTransitioningToBatchCustomPopover = false
            actions.resizePopoverActivity(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            actions.menuActivity(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            actions.menuActivity(false)
        }
    }

    private var resultBarSeparator: some View {
        Rectangle()
            .fill(SwissOptics.hairline)
            .frame(height: 1)
            .allowsHitTesting(false)
    }

    private var bannerIcon: String {
        switch model.bannerUndoAction {
        case .zip: "archivebox.fill"
        case .trash: "trash"
        case nil: "info.circle.fill"
        }
    }

    private func isAccessibleOnDisk(_ item: SessionItem) -> Bool {
        switch item.status {
        case .ready:
            return item.publishedOutputExists
        case .noBenefit:
            return item.sourceFileExists
        default:
            return false
        }
    }

    private var keyboardShortcuts: some View {
        ZStack {
            Button("") {
                guard !compressionAnimation.blocksContent,
                      !isProcessing else { return }
                if selectedItems.count == 1, let selected = selectedItems.first {
                    guard selected.canInspect else { return }
                    actions.inspectItem(selected.id)
                } else {
                    guard !model.inspectableItems.isEmpty else { return }
                    actions.inspect()
                }
            }
            .keyboardShortcut(.space, modifiers: [])

            Button("") {
                guard !compressionAnimation.blocksContent else { return }
                actions.selectAll()
            }
            .keyboardShortcut("a", modifiers: .command)

            Button("") {
                guard !compressionAnimation.blocksContent else { return }
                actions.close()
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var summaryMetrics: (percentText: String, savedValueText: String, savedUnitText: String) {
        let original = model.items.reduce(Int64(0)) { $0 + $1.originalByteCount }
        let result = model.items.reduce(Int64(0)) { $0 + ($1.resultByteCount ?? $1.originalByteCount) }
        let saved = max(Int64(0), original - result)
        let ratio = original > 0 ? max(0, Double(saved) / Double(original) * 100.0) : 0
        let percentText = ratio > 0 ? String(format: "−%.1f", ratio) : "0"
        let savedDisplay: (String, String)
        if saved > 0 {
            let formatted = ByteCountFormatter.string(fromByteCount: saved, countStyle: .file)
            let parts = formatted.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                savedDisplay = ("−\(parts[0])", parts[1])
            } else {
                savedDisplay = ("−\(formatted)", "")
            }
        } else {
            savedDisplay = ("0", "B")
        }
        return (percentText, savedDisplay.0, savedDisplay.1)
    }

    private var header: some View {
        let metrics = summaryMetrics
        return ZStack {
            ZStack {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(metrics.percentText)
                        .font(SwissOptics.animationNumberFont(size: 26, weight: .semibold))
                        .foregroundStyle(SwissOptics.ink)
                    Text("%")
                        .font(.system(size: 26 * 0.54, weight: .semibold, design: .rounded))
                        .foregroundStyle(SwissOptics.accent)
                        .padding(.leading, 1)
                }
                .opacity(isHeaderSummaryHovered ? 0 : 1)

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(metrics.savedValueText)
                        .font(SwissOptics.animationNumberFont(size: 26, weight: .semibold))
                        .foregroundStyle(SwissOptics.ink)
                    if !metrics.savedUnitText.isEmpty {
                        Text(metrics.savedUnitText)
                            .font(.system(size: 26 * 0.54, weight: .semibold, design: .rounded))
                            .foregroundStyle(SwissOptics.accent)
                            .padding(.leading, 2)
                    }
                }
                .opacity(isHeaderSummaryHovered ? 1 : 0)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, 4)
            .frame(minHeight: 32, maxHeight: 32)
            .animation(.easeOut(duration: 0.14), value: isHeaderSummaryHovered)
            .overlay {
                HeaderSummaryDragHoverSurface(
                    toolTip: model.summaryText,
                    onHoverChanged: { isHeaderSummaryHovered = $0 }
                )
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.summaryText)
            .frame(maxWidth: updateService.showsUpdateIndicator ? 116 : 184, alignment: .center)

            HStack(spacing: 10) {
                ResultHeaderLogoButton(diameter: 32, action: actions.openAbout)
                    .help(L10n.tr("result.header.about", fallback: "关于 Lithe"))
                    .accessibilityLabel(L10n.tr("result.header.about", fallback: "关于 Lithe"))

                Spacer(minLength: 4)

                ResultGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        if updateService.showsUpdateIndicator {
                            headerIconButton(
                                symbol: "arrow.up",
                                help: updateIndicatorHelpText,
                                prominent: true,
                                prominentColor: SwissOptics.green,
                                action: {
                                    if updateService.usesSparkle {
                                        updateService.checkForUpdatesInteractively()
                                    } else {
                                        actions.openAbout()
                                    }
                                }
                            )
                        }
                        headerIconButton(
                            symbol: "gearshape",
                            help: L10n.tr("result.header.settings", fallback: "设置"),
                            action: actions.openSettings
                        )
                        headerIconButton(
                            symbol: "xmark",
                            help: L10n.tr("common.close", fallback: "关闭"),
                            action: actions.close
                        )
                    }
                }
            }
        }
        .frame(height: 32)
    }

    private var updateIndicatorHelpText: String {
        if let version = updateService.availableRelease?.version.description {
            return L10n.fmt("result.update.indicatorVersion", fallback: "发现新版本 %@，点击查看更新", version)
        }
        return L10n.tr("result.update.indicator", fallback: "发现新版本，点击查看更新")
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            if hasSelection {
                selectionToolbar
            } else {
                defaultToolbar
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 62)
    }

    @ViewBuilder
    private var defaultToolbar: some View {
        let packable = model.selectedOrAllEffectiveItems()
        let trashable = model.selectedOrAllTrashableItems()
        toolbarActionButton(
            title: L10n.tr("result.dock.inspect", fallback: "对照检查"),
            symbol: "rectangle.split.2x1",
            help: L10n.tr("result.dock.inspect.help", fallback: "对照检查压缩前后 (空格)"),
            variant: .primary,
            disabled: model.inspectableItems.isEmpty || isProcessing,
            action: actions.inspect
        )
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.reveal", fallback: "定位文件"),
            symbol: "folder",
            help: L10n.tr("result.dock.reveal.help", fallback: "在 Finder 中定位结果文件"),
            variant: .neutral,
            disabled: model.selectedOrAllPublishedURLs().isEmpty,
            action: actions.reveal
        )
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.zipAll", fallback: "全部打包"),
            symbol: "archivebox",
            help: L10n.tr("result.dock.zipAll.help", fallback: "将结果全部打包为 ZIP"),
            variant: .neutral,
            disabled: packable.isEmpty || packable.contains(where: \.isRecompressing),
            action: actions.zip
        )
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.trash", fallback: "删除原图"),
            symbol: "trash",
            help: L10n.tr("result.dock.trash.help", fallback: "将全部成功项的原图移到废纸篓"),
            variant: .danger,
            disabled: trashable.isEmpty,
            role: .destructive,
            action: actions.trashOriginals
        )
    }

    @ViewBuilder
    private var selectionToolbar: some View {
        let isSingle = selectedItems.count == 1
        let packable = model.selectedOrAllEffectiveItems()
        let packDisabled = packable.isEmpty || packable.contains(where: \.isRecompressing)
        let trashable = model.selectedOrAllTrashableItems()
        let resizable = model.selectedResizableItems()
        let removable = model.selectedRemovableItems()
        let selectedRecompressing = selectedItems.contains(where: \.isRecompressing)
        let resizeDisabled = resizable.isEmpty || isProcessing

        toolbarActionButton(
            title: L10n.tr("result.dock.resize", fallback: "调整尺寸"),
            symbol: "arrow.down.right.and.arrow.up.left",
            help: isSingle
                ? L10n.tr("result.dock.resize.helpSingle", fallback: "调整选中图片的尺寸")
                : L10n.tr("result.dock.resize.helpMultiple", fallback: "统一调整选中图片的尺寸"),
            variant: .neutral,
            isActive: isAnySelectionResizePopoverActive,
            badgeCount: resizeDisabled ? nil : resizable.count,
            disabled: resizeDisabled,
            action: { isBatchResizePopoverPresented = true }
        )
        .popover(isPresented: $isBatchResizePopoverPresented, arrowEdge: .top) {
            if !resizable.isEmpty {
                BatchResizePopoverView(
                    presets: resizePresets,
                    items: resizable,
                    isRecompressing: selectedRecompressing,
                    onSelect: { option in
                        isBatchResizePopoverPresented = false
                        actions.resizeItems(resizable.map(\.id), option)
                    },
                    onRequestCustom: {
                        transitionToBatchCustomResizePopover(for: resizable)
                    }
                )
            }
        }
        .background {
            Color.clear
                .popover(isPresented: $isBatchCustomResizePopoverPresented, arrowEdge: .top) {
                    if !resizable.isEmpty {
                        BatchCustomResizePopoverView(
                            items: resizable,
                            isRecompressing: selectedRecompressing,
                            customResizeKind: $batchCustomKind,
                            customResizeInput: $batchCustomValueText,
                            onApply: { option in
                                isBatchCustomResizePopoverPresented = false
                                actions.resizeItems(resizable.map(\.id), option)
                            }
                        )
                    }
                }
        }
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.zip", fallback: "打包"),
            symbol: "archivebox",
            help: isSingle
                ? L10n.tr("result.dock.zip.helpSingle", fallback: "将选中图片打包为 ZIP")
                : L10n.fmt("result.dock.zip.helpMultiple", fallback: "将选中的 %lld 张图片打包为 ZIP", packable.count),
            variant: .neutral,
            badgeCount: packDisabled ? nil : packable.count,
            disabled: packDisabled,
            action: actions.zip
        )
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.remove", fallback: "移除"),
            symbol: "xmark.circle",
            help: isSingle
                ? L10n.tr("result.dock.remove.helpSingle", fallback: "从结果中移除选中图片")
                : L10n.fmt("result.dock.remove.helpMultiple", fallback: "从结果中移除选中的 %lld 张图片", removable.count),
            variant: .neutral,
            badgeCount: removable.isEmpty ? nil : removable.count,
            disabled: removable.isEmpty,
            action: { actions.removeImageRecords(Set(removable.map(\.id))) }
        )
        dockDivider
        toolbarActionButton(
            title: L10n.tr("result.dock.trash", fallback: "删除原图"),
            symbol: "trash",
            help: isSingle
                ? L10n.tr("result.dock.trash.helpSingle", fallback: "将选中图片的原图移到废纸篓")
                : L10n.tr("result.dock.trash.helpMultiple", fallback: "将选中成功项的原图移到废纸篓"),
            variant: .danger,
            badgeCount: trashable.isEmpty ? nil : trashable.count,
            disabled: trashable.isEmpty,
            role: .destructive,
            action: actions.trashOriginals
        )
    }

    private func synchronizeBatchCustomResizeDefaults(for items: [SessionItem]) {
        if let applied = BatchResizePolicy.uniformAppliedResize(in: items) {
            switch applied {
            case let .percentage(percent):
                batchCustomKind = .percentage
                batchCustomValueText = "\(percent)"
            case let .maxWidth(width):
                batchCustomKind = .maxWidth
                batchCustomValueText = "\(width)"
            case let .maxHeight(height):
                batchCustomKind = .maxHeight
                batchCustomValueText = "\(height)"
            case let .maxLongEdge(edge):
                let uniform = BatchResizePolicy.uniformOriginalSize(in: items)
                batchCustomKind = (uniform.map { $0.width >= $0.height } ?? true) ? .maxWidth : .maxHeight
                batchCustomValueText = "\(edge)"
            }
        } else {
            batchCustomKind = .percentage
            batchCustomValueText = "50"
        }
    }

    private func transitionToBatchCustomResizePopover(for items: [SessionItem]) {
        synchronizeBatchCustomResizeDefaults(for: items)
        isTransitioningToBatchCustomPopover = true
        isBatchResizePopoverPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isBatchCustomResizePopoverPresented = true
            isTransitioningToBatchCustomPopover = false
        }
    }

    private var dockDivider: some View {
        Rectangle()
            .fill(SwissOptics.hairline)
            .frame(width: 1)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func headerIconButton(
        symbol: String,
        help: String,
        prominent: Bool = false,
        prominentColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        ResultCircularGlassButton(
            symbol: symbol,
            symbolSize: 14.5,
            diameter: 32,
            prominent: prominent,
            prominentColor: prominentColor,
            disabled: false,
            role: nil,
            action: action
        )
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder
    private func toolbarActionButton(
        title: String,
        symbol: String,
        help: String,
        variant: SwissDockVariant,
        isActive: Bool = false,
        badgeCount: Int? = nil,
        disabled: Bool = false,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: variant == .primary ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 11.5, weight: variant == .primary || isActive ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(SwissDockActionButtonStyle(variant: variant, isActive: isActive, badgeCount: badgeCount))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(badgeCount.map { "\(title) (\($0))" } ?? title)
    }

}

private struct ResultImageCard: View {
    let item: SessionItem
    let isSelected: Bool
    let pointerTracker: SwissPointerTracker
    let allowsScanSweep: Bool
    let canInspect: Bool
    let canReveal: Bool
    let canCopy: Bool
    let canResize: Bool
    let showDimensionReminder: Bool
    let resizePresets: [ResizePresetItem]
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onCopy: () -> Void
    let onResize: (ResizeOption?) -> Void
    let onResizePopoverActivity: (Bool) -> Void
    let onPrepareDrag: (NSEvent.ModifierFlags) -> [ImageDragItem]
    let onDragActivity: (Bool) -> Void
    let onRemove: () -> Void

    @State private var isHovered = false
    @State private var isResizeButtonHovered = false
    @State private var isResizePopoverPresented = false
    @State private var isCustomResizePopoverPresented = false
    @State private var isTransitioningToCustomPopover = false
    @State private var customKind: ResizePresetKind = .percentage
    @State private var customValueText = "50"

    private var isAnyResizePopoverActive: Bool {
        isResizePopoverPresented || isCustomResizePopoverPresented || isTransitioningToCustomPopover
    }

    private var showHoverState: Bool {
        isHovered || isResizeButtonHovered || isAnyResizePopoverActive
    }

    private var isCardProcessing: Bool {
        switch item.status {
        case .snapshotting, .queued, .processing:
            return true
        case .ready, .noBenefit, .needsFormatConversion, .unsupported, .failed:
            return item.isRecompressing
        }
    }

    private var hasCompletedMetrics: Bool {
        item.status == .ready || item.status == .noBenefit
    }

    private var isNormalReadyCard: Bool {
        item.status == .ready
            && !item.isRecompressing
            && item.generationFailureMessage == nil
            && item.publishedOutputExists
            && !item.reviewRecommended
    }

    private var showsTopOverlay: Bool {
        !isCardProcessing
            && hasCompletedMetrics
            && item.displayedPixelSize != nil
            && (showHoverState || item.isResized || (isNormalReadyCard && showDimensionReminder))
    }

    private var showsBottomOverlay: Bool {
        isNormalReadyCard && (item.remainingPercent != nil || item.resultByteCount != nil)
    }

    private var isStatusOverlayHiddenOnHover: Bool {
        showHoverState && item.thumbnail != nil
    }

    private var cardBorderColor: Color {
        if item.isRecompressing { return SwissOptics.accentBorder }
        if item.generationFailureMessage != nil { return SwissOptics.amberBorder }
        switch item.status {
        case .snapshotting, .queued, .processing:
            return SwissOptics.accentBorder
        case .failed:
            return SwissOptics.amberBorder
        case .noBenefit, .unsupported:
            return SwissOptics.hairline
        case .needsFormatConversion:
            return SwissOptics.amberBorder
        case .ready:
            if !item.publishedOutputExists { return SwissOptics.hairline }
            if item.reviewRecommended { return SwissOptics.amberBorder }
            return Color.primary.opacity(0.10)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                thumbnail
                if showsTopOverlay || showsBottomOverlay {
                    cardEdgeBackdrops(
                        showTop: showsTopOverlay,
                        showBottom: showsBottomOverlay,
                        height: 38
                    )
                    .allowsHitTesting(false)
                }
                specialStatus
                    .allowsHitTesting(false)
            }
            .frame(width: 96, height: 96)
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottom) {
                bottomMetricsOverlay
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(cardBorderColor, lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .overlay {
                ImageCardDragSource(
                    canInspect: canInspect,
                    inspectsOnSingleClick: item.status == .needsFormatConversion && !item.isRecompressing,
                    canReveal: canReveal,
                    canCopy: canCopy,
                    canRemove: item.canRemoveRecord,
                    canResize: canResize,
                    originalPixelSize: item.originalPixelSize,
                    appliedResize: item.appliedResize,
                    resizePresets: resizePresets,
                    previewImage: item.thumbnail,
                    onSelect: onSelect,
                    onInspect: onInspect,
                    onReveal: onReveal,
                    onCopy: onCopy,
                    onResize: onResize,
                    onOpenCustomResize: { openCustomResizePopover() },
                    onHoverChanged: { isHovered = $0 },
                    onPrepareDrag: onPrepareDrag,
                    onDragActivity: onDragActivity,
                    onRemove: onRemove
                )
            }
            .overlay(alignment: .top) {
                topDimensionOverlay
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .top)
                    .popover(isPresented: $isResizePopoverPresented, arrowEdge: .bottom) {
                        if let originalSize = item.originalPixelSize {
                            ResizePopoverView(
                                presets: resizePresets,
                                originalSize: originalSize,
                                appliedResize: item.appliedResize,
                                isRecompressing: item.isRecompressing,
                                onSelect: { option in
                                    isResizePopoverPresented = false
                                    onResize(option)
                                },
                                onRequestCustom: {
                                    transitionToCustomResizePopover()
                                }
                            )
                        }
                    }
                    .background {
                        Color.clear
                            .popover(isPresented: $isCustomResizePopoverPresented, arrowEdge: .bottom) {
                                if let originalSize = item.originalPixelSize {
                                    CustomResizePopoverView(
                                        originalSize: originalSize,
                                        currentSize: item.displayedPixelSize ?? originalSize,
                                        isRecompressing: item.isRecompressing,
                                        customResizeKind: $customKind,
                                        customResizeInput: $customValueText,
                                        onApply: { option in
                                            isCustomResizePopoverPresented = false
                                            onResize(option)
                                        }
                                    )
                                }
                            }
                    }
            }
            .frame(width: 96, height: 96)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(.easeOut(duration: 0.14), value: showHoverState)

            Text(item.publishedURL?.lastPathComponent ?? item.sourceURL.lastPathComponent)
                .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? SwissOptics.ink : SwissOptics.inkSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 96, height: 16)
                .help(item.publishedURL?.lastPathComponent ?? item.sourceURL.lastPathComponent)
        }
        .frame(width: 96)
        .background {
            if isSelected {
                SwissSelectionTile(
                    cornerRadius: 15,
                    pointerTracker: pointerTracker,
                    coordinateSpaceName: ResultPanelCoordinateSpace.name
                )
                .padding(-7)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .onChange(of: isAnyResizePopoverActive) { _, active in
            onResizePopoverActivity(active)
        }
        .onChange(of: isCustomResizePopoverPresented) { _, presented in
            if presented {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows
                    .first(where: { $0 is LitheResultPanel })?
                    .makeKeyAndOrderFront(nil)
            }
        }
        .onDisappear {
            isHovered = false
            isResizeButtonHovered = false
            isTransitioningToCustomPopover = false
            if isResizePopoverPresented || isCustomResizePopoverPresented {
                isResizePopoverPresented = false
                isCustomResizePopoverPresented = false
                onResizePopoverActivity(false)
            }
        }
    }

    private func cardEdgeBackdrops(showTop: Bool, showBottom: Bool, height: CGFloat) -> some View {
        let cardHeight: CGFloat = 96
        let edgeFraction = Double(height / cardHeight)
        let midFraction = edgeFraction * 0.48
        let maskStops: [Gradient.Stop] = {
            var stops: [Gradient.Stop] = []
            if showTop {
                stops.append(.init(color: .black, location: 0.0))
                stops.append(.init(color: .black.opacity(0.92), location: midFraction))
                stops.append(.init(color: .clear, location: edgeFraction))
            } else {
                stops.append(.init(color: .clear, location: 0.0))
            }
            if showBottom {
                stops.append(.init(color: .clear, location: 1.0 - edgeFraction))
                stops.append(.init(color: .black.opacity(0.92), location: 1.0 - midFraction))
                stops.append(.init(color: .black, location: 1.0))
            } else {
                stops.append(.init(color: .clear, location: 1.0))
            }
            return stops
        }()
        let scrimStops: [Gradient.Stop] = {
            var stops: [Gradient.Stop] = []
            if showTop {
                stops.append(.init(color: .black.opacity(0.42), location: 0.0))
                stops.append(.init(color: .black.opacity(0.22), location: edgeFraction * 0.48))
                stops.append(.init(color: .black.opacity(0.06), location: edgeFraction * 0.78))
                stops.append(.init(color: .clear, location: edgeFraction))
            } else {
                stops.append(.init(color: .clear, location: 0.0))
            }
            if showBottom {
                stops.append(.init(color: .clear, location: 1.0 - edgeFraction))
                stops.append(.init(color: .black.opacity(0.06), location: 1.0 - edgeFraction * 0.78))
                stops.append(.init(color: .black.opacity(0.22), location: 1.0 - edgeFraction * 0.48))
                stops.append(.init(color: .black.opacity(0.42), location: 1.0))
            } else {
                stops.append(.init(color: .clear, location: 1.0))
            }
            return stops
        }()

        return ZStack {
            if let image = item.thumbnail {
                Color.clear
                    .frame(width: 96, height: cardHeight)
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .blur(radius: 7, opaque: true)
                    .drawingGroup()
                    .mask {
                        LinearGradient(
                            stops: maskStops,
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            }

            LinearGradient(
                stops: scrimStops,
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: 96, height: cardHeight)
    }

    @ViewBuilder
    private var topDimensionOverlay: some View {
        if showsTopOverlay, let size = item.displayedPixelSize {
            HStack(alignment: .center, spacing: 4) {
                Text(size.compactDisplayText)
                    .font(.system(size: 10.5, weight: item.isResized ? .semibold : .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 0.5)
                    .allowsHitTesting(false)

                if (showHoverState || item.isResized), canResize, item.originalPixelSize != nil {
                    Button {
                        isResizePopoverPresented = true
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background {
                                Circle()
                                    .fill(
                                        isAnyResizePopoverActive || item.isResized
                                            ? SwissOptics.accent
                                            : isResizeButtonHovered
                                                ? Color.white.opacity(0.38)
                                                : Color.white.opacity(0.24)
                                    )
                            }
                            .overlay {
                                Circle()
                                    .stroke(.white.opacity(isResizeButtonHovered ? 0.58 : 0.40), lineWidth: 0.6)
                            }
                            .shadow(color: .black.opacity(0.30), radius: 2, y: 1)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isResizeButtonHovered = $0 }
                    .help(L10n.tr("result.dock.resize", fallback: "调整尺寸"))
                    .accessibilityLabel(L10n.tr("result.dock.resize", fallback: "调整尺寸"))
                }
            }
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
            .padding(.top, 5)
        }
    }

    @ViewBuilder
    private var bottomMetricsOverlay: some View {
        if showsBottomOverlay {
            let remaining = SwissOptics.remainingRatio(
                originalBytes: item.originalByteCount,
                resultBytes: item.resultByteCount
            )
            VStack(spacing: 3.5) {
                Group {
                    if showHoverState, let resultBytes = item.resultByteCount {
                        let sizeText = ByteCountFormatter.string(fromByteCount: resultBytes, countStyle: .file)
                        Text(sizeText)
                            .accessibilityLabel(L10n.fmt("result.card.compressedSize.a11y", fallback: "压缩后大小 %@", sizeText))
                    } else if let percent = item.remainingPercent {
                        Text("\(percent)%")
                            .accessibilityLabel(L10n.fmt("result.card.remainingPercent.a11y", fallback: "压缩后为原图的 %lld%%", percent))
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.42), radius: 1.5, y: 0.5)

                GeometryReader { barGeo in
                    let barHeight: CGFloat = 5
                    let dotSize: CGFloat = 2.5
                    let dotTrailing = (barHeight - dotSize) / 2
                    let fillWidth = max(8, barGeo.size.width * remaining)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.110, green: 0.690, blue: 0.965),
                                        Color(red: 0.549, green: 0.910, blue: 1.000),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: min(barGeo.size.width, fillWidth))
                            .overlay(alignment: .trailing) {
                                ZStack {
                                    Circle()
                                        .fill(Color(red: 0.50, green: 0.90, blue: 1.0).opacity(0.55))
                                        .frame(width: 7, height: 7)
                                        .blur(radius: 2.2)
                                    Circle()
                                        .fill(Color.white.opacity(0.96))
                                        .frame(width: dotSize, height: dotSize)
                                        .shadow(color: Color.white.opacity(0.92), radius: 2.2)
                                        .shadow(
                                            color: Color(red: 0.110, green: 0.690, blue: 0.965).opacity(0.85),
                                            radius: 4.5
                                        )
                                }
                                .frame(width: dotSize, height: dotSize)
                                .padding(.trailing, dotTrailing)
                            }
                    }
                }
                .frame(height: 5)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 5)
            .frame(maxWidth: .infinity)
        }
    }

    private func synchronizeCustomResizeDefaults() {
        guard let originalSize = item.originalPixelSize else { return }
        if let applied = item.appliedResize {
            switch applied {
            case let .percentage(percent):
                customKind = .percentage
                customValueText = "\(percent)"
            case let .maxWidth(width):
                customKind = .maxWidth
                customValueText = "\(width)"
            case let .maxHeight(height):
                customKind = .maxHeight
                customValueText = "\(height)"
            case let .maxLongEdge(edge):
                customKind = originalSize.width >= originalSize.height ? .maxWidth : .maxHeight
                customValueText = "\(edge)"
            }
        } else {
            customKind = .percentage
            customValueText = "50"
        }
    }

    private func openCustomResizePopover() {
        synchronizeCustomResizeDefaults()
        isResizePopoverPresented = false
        isCustomResizePopoverPresented = true
    }

    private func transitionToCustomResizePopover() {
        synchronizeCustomResizeDefaults()
        isTransitioningToCustomPopover = true
        isResizePopoverPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isCustomResizePopoverPresented = true
            isTransitioningToCustomPopover = false
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = item.thumbnail {
            Color.primary.opacity(0.04)
                .frame(width: 96, height: 96)
                .overlay {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        } else {
            Rectangle()
                .fill(.quaternary)
                .frame(width: 96, height: 96)
                .overlay { Image(systemName: "photo") }
        }
    }

    @ViewBuilder
    private var specialStatus: some View {
        switch item.status {
        case .snapshotting, .queued, .processing:
            if allowsScanSweep {
                SwissHorizontalScanSweep()
            }
        case .noBenefit:
            if item.isRecompressing {
                if allowsScanSweep {
                    SwissHorizontalScanSweep()
                }
            } else if item.generationFailureMessage != nil {
                statusDie(
                    code: "ERR",
                    label: L10n.tr("result.status.generationFailed", fallback: "生成失败"),
                    codeColor: SwissOptics.amber,
                    labelColor: SwissOptics.amber,
                    usesVeil: false
                )
            } else {
                statusDie(
                    code: "NO-OP",
                    label: L10n.tr("result.status.noBenefit", fallback: "无需压缩"),
                    codeColor: SwissOptics.inkTertiary,
                    labelColor: SwissOptics.inkSecondary,
                    usesVeil: true
                )
            }
        case .needsFormatConversion:
            if item.isRecompressing {
                if allowsScanSweep {
                    SwissHorizontalScanSweep()
                }
            } else {
                statusDie(
                    code: "CONV",
                    label: L10n.tr("result.status.needsFormatConversion", fallback: "需转换格式"),
                    codeColor: SwissOptics.amber,
                    labelColor: SwissOptics.amber,
                    usesVeil: true
                )
            }
        case .unsupported:
            statusDie(
                code: "N/A",
                label: L10n.tr("result.status.unsupported", fallback: "不支持"),
                codeColor: SwissOptics.inkTertiary,
                labelColor: SwissOptics.inkSecondary,
                usesVeil: true
            )
        case .failed:
            statusDie(
                code: "ERR",
                label: L10n.tr("result.status.failed", fallback: "失败"),
                codeColor: SwissOptics.amber,
                labelColor: SwissOptics.amber,
                usesVeil: false
            )
        case .ready:
            if item.generationFailureMessage != nil {
                statusDie(
                    code: "ERR",
                    label: L10n.tr("result.status.generationFailed", fallback: "生成失败"),
                    codeColor: SwissOptics.amber,
                    labelColor: SwissOptics.amber,
                    usesVeil: false
                )
            } else if item.isRecompressing {
                if allowsScanSweep {
                    SwissHorizontalScanSweep()
                }
            } else if !item.publishedOutputExists {
                statusDie(
                    code: "GONE",
                    label: L10n.tr("result.status.removed", fallback: "已移除"),
                    codeColor: SwissOptics.inkTertiary,
                    labelColor: SwissOptics.inkSecondary,
                    usesVeil: false
                )
            } else if item.reviewRecommended {
                statusDie(
                    code: "CHK",
                    label: L10n.tr("result.status.reviewRecommended", fallback: "建议检查"),
                    codeColor: SwissOptics.amber,
                    labelColor: SwissOptics.amber,
                    usesVeil: true
                )
            }
        }
    }

    private func statusDie(
        code: String,
        label: String,
        codeColor: Color,
        labelColor: Color,
        usesVeil: Bool
    ) -> some View {
        ZStack {
            if usesVeil {
                Rectangle()
                    .fill(.ultraThinMaterial)
                SwissOptics.statusVeil
            } else {
                SwissOptics.recess
            }
            VStack(spacing: 3) {
                Text(code)
                    .font(SwissOptics.monoFont(size: 11, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(codeColor)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
            }
        }
        .frame(width: 96, height: 96)
        .opacity(isStatusOverlayHiddenOnHover ? 0 : 1)
    }
}

private enum ResultPanelCoordinateSpace {
    static let name = "LitheResultPanel"
}

private enum ResultGridCoordinateSpace {
    static let name = "LitheResultGrid"
}

private struct ResultCardFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private extension View {
    func reportResultCardFrame(id: UUID) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: ResultCardFramePreferenceKey.self,
                    value: [id: proxy.frame(in: .named(ResultGridCoordinateSpace.name))]
                )
            }
        }
    }
}

private struct ResultMarqueeSelectionSurface: NSViewRepresentable {
    let cardFrameStore: ResultCardFrameStore
    let currentSelection: Set<UUID>
    let onSelectionChanged: (Set<UUID>) -> Void

    func makeNSView(context: Context) -> ResultMarqueeSelectionView {
        ResultMarqueeSelectionView()
    }

    func updateNSView(_ view: ResultMarqueeSelectionView, context: Context) {
        view.cardFrameStore = cardFrameStore
        view.currentSelection = currentSelection
        view.onSelectionChanged = onSelectionChanged
    }
}

private final class ResultMarqueeSelectionView: NSView {
    var cardFrameStore: ResultCardFrameStore?
    var currentSelection: Set<UUID> = []
    var onSelectionChanged: ((Set<UUID>) -> Void)?
    private var startPoint: NSPoint?
    private var selectionRect: NSRect?
    private var baseSelection: Set<UUID> = []
    private var commandAtStart = false

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = constrained(convert(event.locationInWindow, from: nil))
        startPoint = point
        selectionRect = NSRect(origin: point, size: .zero)
        commandAtStart = event.modifierFlags.contains(.command)
        baseSelection = commandAtStart ? currentSelection : []
        if !commandAtStart { onSelectionChanged?([]) }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startPoint else { return }
        let point = constrained(convert(event.locationInWindow, from: nil))
        let rectangle = NSRect(
            x: min(startPoint.x, point.x),
            y: min(startPoint.y, point.y),
            width: abs(point.x - startPoint.x),
            height: abs(point.y - startPoint.y)
        )
        selectionRect = rectangle
        onSelectionChanged?(MarqueeSelectionPolicy.selection(
            cardFrames: cardFrameStore?.frames ?? [:],
            selectionRect: rectangle,
            baseSelection: baseSelection,
            command: commandAtStart
        ))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        startPoint = nil
        selectionRect = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let selectionRect, selectionRect.width > 0 || selectionRect.height > 0 else { return }
        let accent = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.110, green: 0.690, blue: 0.965, alpha: 1.0)
            : NSColor(srgbRed: 0.000, green: 0.525, blue: 0.839, alpha: 1.0)
        accent.withAlphaComponent(0.15).setFill()
        selectionRect.fill()
        accent.withAlphaComponent(0.92).setStroke()
        let path = NSBezierPath(rect: selectionRect.insetBy(dx: 0.5, dy: 0.5))
        path.lineWidth = 1
        path.stroke()
    }

    private func constrained(_ point: NSPoint) -> NSPoint {
        NSPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }
}

private struct WindowDragHandleSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragHandleView {
        WindowDragHandleView()
    }

    func updateNSView(_ nsView: WindowDragHandleView, context: Context) { }
}

private final class WindowDragHandleView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

private struct HeaderSummaryDragHoverSurface: NSViewRepresentable {
    let toolTip: String
    let onHoverChanged: (Bool) -> Void

    func makeNSView(context: Context) -> HeaderSummaryDragHoverView {
        let view = HeaderSummaryDragHoverView()
        view.toolTip = toolTip
        view.onHoverChanged = onHoverChanged
        return view
    }

    func updateNSView(_ nsView: HeaderSummaryDragHoverView, context: Context) {
        if nsView.toolTip != toolTip {
            nsView.toolTip = toolTip
        }
        nsView.onHoverChanged = onHoverChanged
    }
}

private final class HeaderSummaryDragHoverView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
        syncHoverWithCurrentPointer()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            setHovered(false)
        } else {
            syncHoverWithCurrentPointer()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
        syncHoverWithCurrentPointer()
    }

    private func syncHoverWithCurrentPointer() {
        guard let window else {
            setHovered(false)
            return
        }
        let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let localPoint = convert(windowPoint, from: nil)
        setHovered(bounds.contains(localPoint))
    }

    private func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        onHoverChanged?(hovered)
    }
}

private struct ImageCardDragSource: NSViewRepresentable {
    let canInspect: Bool
    var inspectsOnSingleClick = false
    let canReveal: Bool
    let canCopy: Bool
    let canRemove: Bool
    let canResize: Bool
    let originalPixelSize: ImagePixelSize?
    let appliedResize: ResizeOption?
    let resizePresets: [ResizePresetItem]
    let previewImage: NSImage?
    let onSelect: (NSEvent.ModifierFlags) -> Void
    let onInspect: () -> Void
    let onReveal: () -> Void
    let onCopy: () -> Void
    let onResize: (ResizeOption?) -> Void
    let onOpenCustomResize: () -> Void
    let onHoverChanged: (Bool) -> Void
    let onPrepareDrag: (NSEvent.ModifierFlags) -> [ImageDragItem]
    let onDragActivity: (Bool) -> Void
    let onRemove: () -> Void

    func makeNSView(context: Context) -> ImageCardDragSourceView {
        ImageCardDragSourceView()
    }

    func updateNSView(_ view: ImageCardDragSourceView, context: Context) {
        view.canInspect = canInspect
        view.inspectsOnSingleClick = inspectsOnSingleClick
        view.canReveal = canReveal
        view.canCopy = canCopy
        view.canRemove = canRemove
        view.canResize = canResize
        view.originalPixelSize = originalPixelSize
        view.appliedResize = appliedResize
        view.resizePresets = resizePresets
        view.previewImage = previewImage
        view.onSelect = onSelect
        view.onInspect = onInspect
        view.onReveal = onReveal
        view.onCopy = onCopy
        view.onResize = onResize
        view.onOpenCustomResize = onOpenCustomResize
        view.onHoverChanged = onHoverChanged
        view.onPrepareDrag = onPrepareDrag
        view.onDragActivity = onDragActivity
        view.onRemove = onRemove
    }
}

final class ImageCardDragSourceView: NSView, NSDraggingSource {
    var canInspect = false
    var inspectsOnSingleClick = false
    var canReveal = false
    var canCopy = false
    var canRemove = false
    var canResize = false
    var originalPixelSize: ImagePixelSize?
    var appliedResize: ResizeOption?
    var resizePresets: [ResizePresetItem] = []
    var previewImage: NSImage?
    var onSelect: ((NSEvent.ModifierFlags) -> Void)?
    var onInspect: (() -> Void)?
    var onReveal: (() -> Void)?
    var onCopy: (() -> Void)?
    var onResize: ((ResizeOption?) -> Void)?
    var onOpenCustomResize: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onPrepareDrag: ((NSEvent.ModifierFlags) -> [ImageDragItem])?
    var onDragActivity: ((Bool) -> Void)?
    var onRemove: (() -> Void)?
    private var mouseDownPoint: NSPoint?
    private var mouseDownModifiers: NSEvent.ModifierFlags = []
    private var didBeginDrag = false
    private var activeOperation: ImageFileDragOperation?
    private var hoverTrackingArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            onHoverChanged?(false)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        mouseDownModifiers = event.modifierFlags
        didBeginDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard activeOperation == nil || activeOperation?.isFinished == true,
              !didBeginDrag,
              let mouseDownPoint,
              hypot(
                convert(event.locationInWindow, from: nil).x - mouseDownPoint.x,
                convert(event.locationInWindow, from: nil).y - mouseDownPoint.y
              ) >= 3,
              let entries = onPrepareDrag?(mouseDownModifiers),
              !entries.isEmpty else {
            return
        }
        didBeginDrag = true
        beginDrag(entries: entries, event: event)
    }

    override func mouseUp(with event: NSEvent) {
        if !didBeginDrag {
            if canInspect,
               event.clickCount == 2
                || (inspectsOnSingleClick && event.clickCount == 1
                    && mouseDownModifiers.intersection([.command, .shift]).isEmpty) {
                onSelect?([])
                onInspect?()
            } else {
                onSelect?(mouseDownModifiers)
            }
        }
        mouseDownPoint = nil
        didBeginDrag = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        var addedPrimary = false
        if canInspect {
            let item = NSMenuItem(
                title: L10n.tr("result.menu.inspect", fallback: "检查压缩前后"),
                action: #selector(inspectRecord),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
            addedPrimary = true
        }
        if canReveal {
            let item = NSMenuItem(
                title: L10n.tr("common.showInFinder", fallback: "在 Finder 中显示"),
                action: #selector(revealRecord),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
            addedPrimary = true
        }
        if canCopy {
            let item = NSMenuItem(
                title: L10n.tr("result.menu.copyResult", fallback: "拷贝结果"),
                action: #selector(copyRecord),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
            addedPrimary = true
        }
        if canResize, let originalSize = originalPixelSize {
            let submenu = NSMenu()
            for preset in resizePresets {
                let target = preset.option.targetSize(for: originalSize)
                let title = target.map { "\(preset.label) · \($0.compactDisplayText)" }
                    ?? L10n.fmt("resize.preset.largerThanOriginal", fallback: "%@ · 大于原尺寸", preset.label)
                let optionItem = NSMenuItem(
                    title: title,
                    action: target != nil ? #selector(applyResizePreset(_:)) : nil,
                    keyEquivalent: ""
                )
                optionItem.representedObject = preset.option
                optionItem.target = self
                optionItem.isEnabled = target != nil
                if appliedResize == preset.option {
                    optionItem.state = .on
                }
                submenu.addItem(optionItem)
            }
            if appliedResize != nil {
                submenu.addItem(.separator())
                let restoreItem = NSMenuItem(
                    title: L10n.fmt("resize.menu.restoreOriginal", fallback: "恢复原尺寸 · %@", originalSize.compactDisplayText),
                    action: #selector(restoreOriginalSize),
                    keyEquivalent: ""
                )
                restoreItem.target = self
                submenu.addItem(restoreItem)
            }
            submenu.addItem(.separator())
            let customItem = NSMenuItem(
                title: L10n.tr("resize.custom.ellipsis", fallback: "自定义…"),
                action: #selector(openCustomResize),
                keyEquivalent: ""
            )
            customItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
            customItem.target = self
            submenu.addItem(customItem)

            let resizeMenuItem = NSMenuItem(title: L10n.tr("result.dock.resize", fallback: "调整尺寸"), action: nil, keyEquivalent: "")
            resizeMenuItem.image = NSImage(
                systemSymbolName: "arrow.down.right.and.arrow.up.left",
                accessibilityDescription: nil
            )
            resizeMenuItem.submenu = submenu
            menu.addItem(resizeMenuItem)
            addedPrimary = true
        }
        if canRemove {
            if addedPrimary { menu.addItem(.separator()) }
            let item = NSMenuItem(
                title: L10n.tr("result.menu.remove", fallback: "从结果中移除"),
                action: #selector(removeRecord),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
            item.target = self
            menu.addItem(item)
        }
        return menu.items.isEmpty ? nil : menu
    }

    @objc private func inspectRecord() {
        onInspect?()
    }

    @objc private func revealRecord() {
        onReveal?()
    }

    @objc private func copyRecord() {
        onCopy?()
    }

    @objc private func applyResizePreset(_ sender: NSMenuItem) {
        guard let option = sender.representedObject as? ResizeOption else { return }
        onResize?(option)
    }

    @objc private func restoreOriginalSize() {
        onResize?(nil)
    }

    @objc private func openCustomResize() {
        onOpenCustomResize?()
    }

    @objc private func removeRecord() {
        onRemove?()
    }

    private func beginDrag(entries: [ImageDragItem], event: NSEvent) {
        let promisedCount = entries.reduce(into: 0) { count, entry in
            if entry.persistentURL == nil { count += 1 }
        }
        let operation = ImageFileDragOperation(
            promisedCount: promisedCount,
            onActivityChanged: onDragActivity ?? { _ in }
        )
        activeOperation = operation
        operation.begin()

        let maxRenderedPilePreviews = 5
        var lastPreviewFrame: NSRect?
        var draggingItems: [NSDraggingItem] = []
        draggingItems.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() {
            let writer: NSPasteboardWriting
            if let persistentURL = entry.persistentURL {
                writer = persistentURL as NSURL
            } else {
                let delegate = ImageFilePromiseDelegate(
                    sourceURL: entry.fallbackURL,
                    displayName: entry.displayName,
                    onCompletion: { [weak operation] id in
                        operation?.promiseCompleted(id: id)
                    }
                )
                operation.retain(delegate)
                let type = UTType(
                    filenameExtension: URL(fileURLWithPath: entry.displayName).pathExtension
                ) ?? .data
                writer = NSFilePromiseProvider(fileType: type.identifier, delegate: delegate)
            }
            let draggingItem = NSDraggingItem(pasteboardWriter: writer)
            let offset = CGFloat(min(index, maxRenderedPilePreviews - 1)) * 3
            if index < maxRenderedPilePreviews,
               let sourceImage = entry.thumbnail
                   ?? previewImage
                   ?? NSImage(systemSymbolName: "photo", accessibilityDescription: nil) {
                let preview = ImageDragPreview.makePreview(for: sourceImage)
                let frame = NSRect(
                    x: bounds.midX - preview.canvasSize.width / 2 + offset,
                    y: bounds.midY - preview.canvasSize.height / 2 - offset,
                    width: preview.canvasSize.width,
                    height: preview.canvasSize.height
                )
                lastPreviewFrame = frame
                draggingItem.setDraggingFrame(frame, contents: preview.image)
            } else {
                let fallbackFrame = lastPreviewFrame ?? bounds.offsetBy(dx: offset, dy: -offset)
                draggingItem.setDraggingFrame(fallbackFrame, contents: nil)
            }
            draggingItems.append(draggingItem)
        }
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = draggingItems.count > 1 ? .pile : .default
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        activeOperation?.sessionEnded(accepted: !operation.isEmpty)
        if activeOperation?.isFinished == true { activeOperation = nil }
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}

@MainActor
private final class ImageFileDragOperation {
    private let onActivityChanged: (Bool) -> Void
    private var retainedDelegates: [UUID: ImageFilePromiseDelegate] = [:]
    private var promisesRemaining: Int
    private var sessionHasEnded = false
    private var accepted = false
    private var timeout: Timer?
    private(set) var isFinished = false

    init(promisedCount: Int, onActivityChanged: @escaping (Bool) -> Void) {
        promisesRemaining = promisedCount
        self.onActivityChanged = onActivityChanged
    }

    func begin() {
        onActivityChanged(true)
        timeout = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    func retain(_ delegate: ImageFilePromiseDelegate) {
        retainedDelegates[delegate.id] = delegate
    }

    nonisolated func promiseCompleted(id: UUID) {
        Task { @MainActor in
            guard !self.isFinished else { return }
            self.retainedDelegates.removeValue(forKey: id)
            self.promisesRemaining = max(0, self.promisesRemaining - 1)
            self.finishIfReady()
        }
    }

    func sessionEnded(accepted: Bool) {
        sessionHasEnded = true
        self.accepted = accepted
        if !accepted {
            promisesRemaining = 0
            retainedDelegates.removeAll()
        }
        finishIfReady()
    }

    private func finishIfReady() {
        guard sessionHasEnded, !accepted || promisesRemaining == 0 else { return }
        finish()
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        timeout?.invalidate()
        timeout = nil
        retainedDelegates.removeAll()
        onActivityChanged(false)
    }
}

private struct ResultHeaderLogoButton: View {
    let diameter: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            LitheLogoMarkView(pointSize: diameter)
                .frame(width: diameter, height: diameter)
                .contentShape(Rectangle())
        }
        .buttonStyle(ResultHeaderLogoButtonStyle(isHovered: isHovered))
        .onHover { isHovered = $0 }
    }
}

private struct ResultHeaderLogoButtonStyle: ButtonStyle {
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : (isHovered ? 1.04 : 1.0))
            .opacity(configuration.isPressed ? 0.82 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct ResultCircularGlassButton: View {
    let symbol: String
    let symbolSize: CGFloat
    let diameter: CGFloat
    let prominent: Bool
    var prominentColor: Color? = nil
    let disabled: Bool
    let role: ButtonRole?
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var iconStyle: AnyShapeStyle {
        if disabled {
            return AnyShapeStyle(.tertiary)
        }
        if prominent {
            return AnyShapeStyle(.white)
        }
        if role == .destructive {
            return AnyShapeStyle(SwissOptics.amber)
        }
        return AnyShapeStyle(.primary)
    }

    var body: some View {
#if compiler(>=6.2)
        if #available(macOS 26, *) {
            Button(role: role, action: action) {
                ZStack {
                    if prominent && !disabled {
                        Circle()
                            .fill(
                                (prominentColor ?? Color(nsColor: .controlAccentColor))
                                    .opacity(colorScheme == .dark ? 0.56 : 0.90)
                            )
                    }
                    Image(systemName: symbol)
                        .font(.system(size: symbolSize, weight: .medium))
                        .foregroundStyle(iconStyle)
                }
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(!disabled), in: .circle)
            .opacity(disabled ? 0.55 : 1)
            .disabled(disabled)
        } else {
            fallbackButton
        }
#else
        fallbackButton
#endif
    }

    @ViewBuilder
    private var fallbackButton: some View {
        let contentDiameter = max(18, diameter - 8)
        if prominent {
            Button(role: role, action: action) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .medium))
                    .frame(width: contentDiameter, height: contentDiameter)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .resultProminentTint(prominentColor)
            .disabled(disabled)
        } else {
            Button(role: role, action: action) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .medium))
                    .frame(width: contentDiameter, height: contentDiameter)
                    .resultDestructiveTint(role == .destructive && !disabled)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .disabled(disabled)
        }
    }
}

private struct ResultGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
#if compiler(>=6.2)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
#else
        content()
#endif
    }
}

extension View {
    /// The outer card backdrop is rendered by an AppKit `NSVisualEffectView` in
    /// `ResultPanelController`; this adds a subtle crisp hairline rim around the card.
    @ViewBuilder
    fileprivate func resultPanelSurface(cornerRadius: CGFloat) -> some View {
        self.overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.16), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    fileprivate func resultDestructiveTint(_ active: Bool) -> some View {
        if active {
            self.foregroundStyle(SwissOptics.amber)
        } else {
            self
        }
    }

    @ViewBuilder
    fileprivate func resultProminentTint(_ color: Color?) -> some View {
        if let color {
            self.tint(color)
        } else {
            self
        }
    }

    @ViewBuilder
    fileprivate func resultScrollBehavior(
        scrollController: ResultScrollController
    ) -> some View {
        if #available(macOS 15, *) {
            self.modifier(
                ResultScrollStateModifier(scrollController: scrollController)
            )
        } else {
            self
        }
    }
}

@available(macOS 15, *)
private struct ResultScrollStateModifier: ViewModifier {
    let scrollController: ResultScrollController
    @State private var scrollPosition = ScrollPosition(y: 0)

    func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                scrollController.latestOffsetY = max(0, offset)
            }
            .onChange(of: scrollController.restoreRequestID) { _, _ in
                guard let target = scrollController.targetRestoreOffsetY else { return }
                scrollPosition.scrollTo(y: target)
            }
    }
}

private struct ZipResultCard: View {
    let item: SessionZipItem
    let onDragActivity: (Bool) -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void
    @State private var formattedSize: (value: String, unit: String)?

    var body: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("ARC")
                    Spacer()
                    Text("ZIP")
                }
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(SwissOptics.inkTertiary)

                Spacer()

                if let formattedSize {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(formattedSize.value)
                            .font(SwissOptics.animationNumberFont(size: 17, weight: .semibold))
                            .foregroundStyle(SwissOptics.ink)
                        Text(formattedSize.unit)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(SwissOptics.inkSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                } else {
                    Image(systemName: "archivebox.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(SwissOptics.inkSecondary)
                }

                Spacer()

                HStack(spacing: 3) {
                    Capsule()
                        .fill(SwissOptics.accent)
                        .frame(height: 5)
                    Capsule()
                        .fill(SwissOptics.accent.opacity(0.42))
                        .frame(height: 5)
                    Capsule()
                        .fill(SwissOptics.hairline)
                        .frame(height: 5)
                }
            }
            .padding(9)
            .frame(width: 96, height: 96)
            .background(
                SwissOptics.chassisRaised,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(SwissOptics.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture(count: 2, perform: onReveal)
            .contextMenu {
                Button(L10n.tr("common.showInFinder", fallback: "在 Finder 中显示"), systemImage: "folder", action: onReveal)
                Divider()
                Button(L10n.tr("result.menu.remove", fallback: "从结果中移除"), systemImage: "xmark.circle", action: onRemove)
            }
            .onDrag {
                DragActivityMonitor.shared.begin(onActivityChanged: onDragActivity)
                return FileDragProvider.make(
                    persistentURL: FileManager.default.fileExists(
                        atPath: item.artifact.publishedURL.path
                    ) ? item.artifact.publishedURL : nil,
                    fallbackURL: item.artifact.sessionURL
                ) ?? NSItemProvider()
            }
            Text(item.artifact.publishedURL.lastPathComponent)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 96, height: 16)
        }
        .frame(width: 96)
        .task(id: item.id) {
            let publishedURL = item.artifact.publishedURL
            let sessionURL = item.artifact.sessionURL
            let sizeBytes = await Task.detached(priority: .utility) { () -> Int64? in
                for url in [publishedURL, sessionURL] {
                    if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 {
                        return Int64(size)
                    }
                }
                return nil
            }.value
            guard let sizeBytes else { return }
            let formatted = ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
            let parts = formatted.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                formattedSize = (parts[0], parts[1])
            } else {
                formattedSize = (formatted, "")
            }
        }
    }
}

private struct ResultDropOverlay: View {
    let dropState: ResultDropState
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burstProgress: CGFloat = 0
    @State private var isBurstAnimating = false
    @State private var burstEndTask: Task<Void, Never>?

    private var surfaceShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var primaryInk: Color {
        colorScheme == .dark
            ? Color.white
            : Color(red: 0.071, green: 0.125, blue: 0.212) // matches CompressionAnimationOverlay #122036
    }

    private var secondaryInk: Color {
        primaryInk.opacity(colorScheme == .dark ? 0.72 : 0.64)
    }

    private var backdropGradient: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [
                    Color(red: 16.0 / 255.0, green: 23.0 / 255.0, blue: 38.0 / 255.0).opacity(0.84),
                    Color(red: 11.0 / 255.0, green: 15.0 / 255.0, blue: 26.0 / 255.0).opacity(0.90),
                ]
                : [
                    Color(red: 247.0 / 255.0, green: 250.0 / 255.0, blue: 255.0 / 255.0).opacity(0.86),
                    Color(red: 224.0 / 255.0, green: 235.0 / 255.0, blue: 247.0 / 255.0).opacity(0.92),
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

            ZStack {
                // Heavy frosted optical veil + unified SwissCursorGlint + crisp direct-on-surface typography.
                if dropState.isTargeted {
                    let dashedInset: CGFloat = 6
                    ZStack {
                        surfaceShape
                            .fill(.ultraThinMaterial)
                        surfaceShape
                            .fill(backdropGradient)

                        SwissCursorGlint(pointerTracker: dropState.pointerTracker)

                        RoundedRectangle(
                            cornerRadius: cornerRadius,
                            style: .continuous
                        )
                        .inset(by: dashedInset)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.42, green: 0.84, blue: 1.00)
                                        .opacity(colorScheme == .dark ? 0.72 : 0.68),
                                    SwissOptics.accent
                                        .opacity(colorScheme == .dark ? 0.84 : 0.78),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 6])
                        )

                        VStack(spacing: 8) {
                            LitheMenuIconView(pointSize: 34)
                                .foregroundStyle(SwissOptics.accent)
                                .shadow(
                                    color: SwissOptics.accent.opacity(colorScheme == .dark ? 0.48 : 0.24),
                                    radius: 10
                                )

                            Text(L10n.tr("result.drop.title", fallback: "松开以压缩图片"))
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(primaryInk)
                                .shadow(
                                    color: colorScheme == .dark
                                        ? Color.black.opacity(0.45)
                                        : Color.white.opacity(0.60),
                                    radius: 4,
                                    y: 1
                                )

                            Text(L10n.tr("result.drop.subtitle", fallback: "支持 JPG、PNG、WebP、HEIC、AVIF、TIFF、BMP"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(secondaryInk)
                        }
                        .padding(.horizontal, 24)
                    }
                    .clipShape(surfaceShape)
                    .transition(.opacity)
                }

                // Luminous radial dispersion burst on drop release (matched to main reveal duration 1.35s).
                if isBurstAnimating {
                    let origin = dropState.burstOrigin ?? center
                    let maxRadius = hypot(
                        max(origin.x, size.width - origin.x),
                        max(origin.y, size.height - origin.y)
                    ) * 1.18
                    DropOpticalBurstView(
                        origin: origin,
                        maxRadius: max(180, maxRadius),
                        progress: burstProgress,
                        isDark: colorScheme == .dark
                    )
                    .clipShape(surfaceShape)
                }
            }
            .animation(.easeOut(duration: 0.16), value: dropState.isTargeted)
            .onChange(of: dropState.burstID) { _, _ in
                guard dropState.hasActiveBurst else { return }
                startOpticalBurst()
            }
            .onDisappear {
                burstEndTask?.cancel()
                burstEndTask = nil
                isBurstAnimating = false
                burstProgress = 0
            }
        }
    }

    private func startOpticalBurst() {
        burstEndTask?.cancel()
        if reduceMotion {
            isBurstAnimating = true
            burstProgress = 0.45
            burstEndTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    isBurstAnimating = false
                }
                dropState.hasActiveBurst = false
            }
            return
        }
        burstProgress = 0
        isBurstAnimating = true
        // Matches CompressionAnimationPresentation reveal duration (1.35s); cubic ease-out is applied inside Canvas.
        withAnimation(.linear(duration: 1.35)) {
            burstProgress = 1
        }
        burstEndTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_390_000_000)
            guard !Task.isCancelled else { return }
            isBurstAnimating = false
            burstProgress = 0
            dropState.hasActiveBurst = false
        }
    }
}

private struct DropOpticalBurstView: View, Animatable {
    let origin: CGPoint
    let maxRadius: CGFloat
    var progress: CGFloat
    let isDark: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let rawP = max(0, min(1, Double(progress)))
            guard rawP < 0.999 else { return }

            // Same cubic ease-out curve (1 - (1 - t)^3) as CompressionAnimationPresentation reveal.
            let eased = 1.0 - pow(1.0 - rawP, 3.0)
            let fadeOut = pow(1.0 - rawP, 1.35)
            let ringRadius = max(12.0, Double(maxRadius) * (0.06 + 0.94 * eased))
            let bandHalfWidth = max(28.0, Double(maxRadius) * (0.14 + 0.22 * eased))
            let outerR = ringRadius + bandHalfWidth
            let innerNorm = max(0.0, (ringRadius - bandHalfWidth) / max(outerR, 1.0))
            let midNorm = min(0.99, ringRadius / max(outerR, 1.0))

            // 1. Expanding luminous wave ring (electric sky -> cyan -> soft ice)
            let ringOpacity = (isDark ? 0.56 : 0.44) * fadeOut
            let ringGradient = Gradient(stops: [
                .init(color: .clear, location: max(0, innerNorm)),
                .init(
                    color: Color(red: 0.039, green: 0.604, blue: 1.000).opacity(ringOpacity * 0.55),
                    location: innerNorm + (midNorm - innerNorm) * 0.45
                ),
                .init(
                    color: Color(red: 0.671, green: 0.867, blue: 0.980).opacity(ringOpacity),
                    location: midNorm
                ),
                .init(
                    color: Color(red: 0.000, green: 0.788, blue: 0.941).opacity(ringOpacity * 0.62),
                    location: min(0.995, midNorm + (1.0 - midNorm) * 0.55)
                ),
                .init(color: .clear, location: 1.0),
            ])
            let fullRect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(fullRect),
                with: .radialGradient(
                    ringGradient,
                    center: origin,
                    startRadius: 0,
                    endRadius: CGFloat(outerR)
                )
            )

            // 2. Soft incandescent core bloom that gently dissolves into mist
            let coreFade = pow(max(0.0, 1.0 - rawP * 1.30), 1.65)
            if coreFade > 0.004 {
                let coreRadius = CGFloat(max(44.0, Double(maxRadius) * (0.18 + 0.34 * eased)))
                let coreGradient = Gradient(stops: [
                    .init(
                        color: (isDark ? Color.white : Color(red: 0.78, green: 0.93, blue: 1.0))
                            .opacity((isDark ? 0.62 : 0.48) * coreFade),
                        location: 0.0
                    ),
                    .init(
                        color: Color(red: 0.039, green: 0.604, blue: 1.000)
                            .opacity((isDark ? 0.30 : 0.24) * coreFade),
                        location: 0.45
                    ),
                    .init(color: .clear, location: 1.0),
                ])
                context.fill(
                    Path(fullRect),
                    with: .radialGradient(
                        coreGradient,
                        center: origin,
                        startRadius: 0,
                        endRadius: coreRadius
                    )
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private enum FileDragProvider {
    static func make(persistentURL: URL?, fallbackURL: URL) -> NSItemProvider? {
        if let persistentURL,
           FileManager.default.fileExists(atPath: persistentURL.path) {
            return NSItemProvider(contentsOf: persistentURL)
        }
        guard FileManager.default.fileExists(atPath: fallbackURL.path) else { return nil }

        let provider = NSItemProvider()
        provider.suggestedName = fallbackURL.lastPathComponent
        let type = UTType(filenameExtension: fallbackURL.pathExtension) ?? .data
        // With no .openInPlace option, Foundation copies this representation
        // before handing it to the receiver. Session cleanup therefore cannot
        // invalidate a large Finder drop that is still being materialized.
        provider.registerFileRepresentation(
            forTypeIdentifier: type.identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            completion(fallbackURL, false, nil)
            return nil
        }
        return provider
    }
}

@MainActor
private final class DragActivityMonitor {
    static let shared = DragActivityMonitor()
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var fallback: Timer?
    private var callback: ((Bool) -> Void)?

    func begin(onActivityChanged: @escaping (Bool) -> Void) {
        finish()
        callback = onActivityChanged
        onActivityChanged(true)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.finish()
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
        fallback = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finish() }
        }
    }

    private func finish() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        fallback?.invalidate()
        fallback = nil
        callback?(false)
        callback = nil
    }
}

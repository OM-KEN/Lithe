import AppKit
import CoreImage
import ImageIO
import Observation
import SwiftUI

enum InspectorBackground: String, CaseIterable {
    case transparent
    case black
    case white

    var symbol: String {
        switch self {
        case .transparent: "square.dashed"
        case .black: "moon.fill"
        case .white: "sun.max.fill"
        }
    }

    var displayName: String {
        switch self {
        case .transparent: L10n.tr("inspector.bg.transparent", fallback: "透明")
        case .black: L10n.tr("inspector.bg.black", fallback: "黑色")
        case .white: L10n.tr("inspector.bg.white", fallback: "白色")
        }
    }
}

private enum InspectorColumnRole: Hashable {
    case source
    case candidate(LitheImageFormat)
}

private enum InspectorCandidateSlot: Identifiable {
    case candidate(CompressionCandidate)
    case loading(LitheImageFormat)

    var id: LitheImageFormat { format }

    var format: LitheImageFormat {
        switch self {
        case let .candidate(candidate): candidate.format
        case let .loading(format): format
        }
    }
}

struct InspectorActions {
    let close: () -> Void
    let previous: () -> Void
    let next: () -> Void
    let selectItem: (UUID) -> Void
    let selectCandidate: (LitheImageFormat) -> Void
    let recompress: (CompressionQuality) -> Void
    let resize: (ResizeOption?) -> Void
    let preparePNGPaletteCandidates: () -> Void
    let selectPNGCandidate: (UUID) -> Void
    let setPreserveHDR: (Bool) -> Void

    init(
        close: @escaping () -> Void,
        previous: @escaping () -> Void,
        next: @escaping () -> Void,
        selectItem: @escaping (UUID) -> Void,
        selectCandidate: @escaping (LitheImageFormat) -> Void,
        recompress: @escaping (CompressionQuality) -> Void,
        resize: @escaping (ResizeOption?) -> Void,
        preparePNGPaletteCandidates: @escaping () -> Void,
        selectPNGCandidate: @escaping (UUID) -> Void,
        setPreserveHDR: @escaping (Bool) -> Void = { _ in }
    ) {
        self.close = close
        self.previous = previous
        self.next = next
        self.selectItem = selectItem
        self.selectCandidate = selectCandidate
        self.recompress = recompress
        self.resize = resize
        self.preparePNGPaletteCandidates = preparePNGPaletteCandidates
        self.selectPNGCandidate = selectPNGCandidate
        self.setPreserveHDR = setPreserveHDR
    }
}

@MainActor
final class InspectorWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let onClose: () -> Void

    init(
        model: SessionModel,
        actions: InspectorActions,
        visibleFrame: NSRect?,
        onClose: @escaping () -> Void
    ) {
        self.onClose = onClose
        let visible = visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1200, height: 720)
        let size = NSSize(
            width: min(1320, max(1, visible.width - 48)),
            height: min(760, max(1, visible.height - 48))
        )
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.delegate = self
        window.title = L10n.tr("inspector.window.title", fallback: "检查压缩结果")
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: min(760, size.width), height: min(520, size.height))
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.collectionBehavior = [.fullScreenPrimary]
        let hostingController = NSHostingController(
            rootView: InspectorView(model: model, actions: actions)
        )
        hostingController.sizingOptions = []
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentViewController = hostingController
        window.setContentSize(size)
        let frameSize = window.frame.size
        window.setFrameOrigin(NSPoint(
            x: min(max(visible.midX - frameSize.width / 2, visible.minX), visible.maxX - frameSize.width),
            y: min(max(visible.midY - frameSize.height / 2, visible.minY), visible.maxY - frameSize.height)
        ))
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        InspectorImageCache.shared.removeAll()
        onClose()
    }
}

private struct InspectorCanvasBackdrop: NSViewRepresentable {
    let colorScheme: ColorScheme

    func makeNSView(context: Context) -> NSView {
#if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 0
            applyTint(to: glass)
            return glass
        }
#endif
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        return effect
    }

    func updateNSView(_ nsView: NSView, context: Context) {
#if compiler(>=6.2)
        if #available(macOS 26, *), let glass = nsView as? NSGlassEffectView {
            applyTint(to: glass)
        }
#endif
    }

#if compiler(>=6.2)
    @available(macOS 26, *)
    private func applyTint(to glass: NSGlassEffectView) {
        glass.tintColor = colorScheme == .dark
            ? NSColor.black.withAlphaComponent(0.18)
            : NSColor.white.withAlphaComponent(0.20)
    }
#endif
}

struct InspectorView: View {
    let model: SessionModel
    let actions: InspectorActions
    @Environment(\.colorScheme) private var colorScheme
    @State private var quality: CompressionQuality = .default
    @State private var advancedLevel = Double(QualityLevel.six.rawValue)
    @State private var isAdvancedExpanded = false
    @State private var isEditingAdvanced = false
    @State private var advancedDebounceTask: Task<Void, Never>?
    @State private var isResizeExpanded = false
    @State private var isCustomResizeExpanded = false
    @State private var customResizeKind: ResizePresetKind = .percentage
    @State private var customResizeInput = "50"
    @AppStorage(LitheDefaults.resizeQuickPresetsData)
    private var resizePresetsData = Data()
    @State private var pngCandidatePosition = 0.0
    @State private var isEditingPNGCandidate = false
    @State private var pngCandidateDebounceTask: Task<Void, Never>?
    @State private var background: InspectorBackground = .transparent
    @State private var pendingFormat: LitheImageFormat?
    @State private var lastComparedFormat: LitheImageFormat?
    @State private var viewportGroup = SynchronizedViewportGroup()
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var initialSidebarWidth: CGFloat = InspectorSidebarWidthPolicy.load()

    var body: some View {
        Group {
            if let item = currentItem {
                if canNavigateItems {
                    NavigationSplitView(columnVisibility: $columnVisibility) {
                        sidebarFileList(selectedItemID: item.id)
                    } detail: {
                        inspectorDetail(item)
                    }
                } else {
                    inspectorDetail(item)
                }
            } else {
                ContentUnavailableView(L10n.tr("inspector.empty", fallback: "没有可检查的图片"), systemImage: "photo.badge.exclamationmark")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
                    .navigationTitle(L10n.tr("inspector.window.title", fallback: "检查压缩结果"))
                    .navigationSubtitle("")
            }
        }
    }

    private func inspectorDetail(_ item: SessionItem) -> some View {
        VStack(spacing: 0) {
            comparison(item)
                .id(item.id)
            controls(item)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) {
            GeometryReader { proxy in
                Color(nsColor: .windowBackgroundColor)
                    .frame(height: proxy.safeAreaInsets.top)
                    .ignoresSafeArea(edges: .top)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor))
                            .frame(height: 1)
                    }
            }
            .allowsHitTesting(false)
        }
        .navigationTitle("")
        .navigationSubtitle("")
        .toolbar {
            inspectorToolbar(item)
        }
        .background {
            keyboardShortcuts
        }
        .onChange(of: item.id) { oldID, newID in
            model.markInspectorItemReviewed(oldID)
            model.markInspectorItemVisited(newID)
            isAdvancedExpanded = false
            isResizeExpanded = false
            isCustomResizeExpanded = false
            synchronizeQuality(from: item)
            synchronizePNGCandidate(from: item)
            pendingFormat = nil
            lastComparedFormat = nil
            viewportGroup.resetToActualSize()
            prefetchAdjacentItems(around: item)
        }
        .onChange(of: item.selectedFormat) { oldFormat, newFormat in
            if item.inputFormat == .png && !item.hasTransparency {
                if newFormat == .jpeg || newFormat == .webp {
                    lastComparedFormat = newFormat
                }
            } else if item.inputFormat == .bmp, let oldFormat, oldFormat != newFormat {
                lastComparedFormat = oldFormat
            }
            if let newFormat, !newFormat.supportsLossyQualitySlider {
                isAdvancedExpanded = false
            }
            synchronizeQuality(from: item)
            synchronizePNGCandidate(from: item)
        }
        .onChange(of: item.selectedCandidate?.id) { _, _ in
            synchronizeQuality(from: item)
            synchronizePNGCandidate(from: item)
        }
        .onChange(of: item.preserveHDR) { _, _ in
            synchronizeQuality(from: item)
        }
        .onChange(of: item.appliedResize) { _, _ in
            synchronizeQuality(from: item)
            synchronizePNGCandidate(from: item)
        }
        .onChange(of: item.pngPreparationState) { _, state in
            if state == .ready { synchronizePNGCandidate(from: item) }
        }
        .onChange(of: item.isRecompressing) { _, isRecompressing in
            if !isRecompressing { pendingFormat = nil }
        }
        .onChange(of: item.generationFailureMessage) { _, message in
            guard message != nil, !item.isRecompressing else { return }
            synchronizeQuality(from: item)
        }
        .tint(SwissOptics.accent)
        .onAppear {
            model.markInspectorItemVisited(item.id)
            synchronizeQuality(from: item)
            synchronizePNGCandidate(from: item)
            prefetchAdjacentItems(around: item)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                viewportGroup.resetToActualSize()
            }
        }
        .onDisappear {
            advancedDebounceTask?.cancel()
            pngCandidateDebounceTask?.cancel()
            InspectorImageCache.shared.cancelPrefetch()
        }
    }

    private func sidebarFileList(selectedItemID: UUID) -> some View {
        let _ = model.outputPresenceRevision
        let items = model.inspectableItems
        let selection = Binding<UUID?>(
            get: { model.inspectorItemID },
            set: { newID in
                guard let newID else { return }
                actions.selectItem(newID)
            }
        )
        return ScrollViewReader { proxy in
            List(items, selection: selection) { entry in
                let isSelected = entry.id == selectedItemID
                let isVisited = model.visitedInspectorItemIDs.contains(entry.id)
                let status = sidebarItemStatus(for: entry)
                HStack(spacing: 8) {
                    sidebarStatusIcon(status, dimmed: isVisited && !isSelected)
                        .frame(width: 18, height: 18)
                    Text(entry.sourceURL.lastPathComponent)
                        .font(.system(size: 14))
                        .foregroundStyle(
                            isSelected
                                ? AnyShapeStyle(.primary)
                                : isVisited
                                    ? AnyShapeStyle(.primary.opacity(0.68))
                                    : AnyShapeStyle(.primary)
                        )
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let appliedResize = entry.appliedResize {
                        Spacer(minLength: 4)
                        Text(appliedResize.shortTitle)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .tag(entry.id)
                .id(entry.id)
                .help(sidebarItemTooltip(entry, status: status, isVisited: isVisited))
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(
                min: InspectorSidebarWidthPolicy.minWidth,
                ideal: initialSidebarWidth,
                max: InspectorSidebarWidthPolicy.maxWidth
            )
            .background {
                InspectorSidebarWidthBridge(
                    initialWidth: initialSidebarWidth,
                    isSidebarVisible: columnVisibility != .detailOnly
                )
            }
            .onAppear {
                proxy.scrollTo(selectedItemID, anchor: .center)
            }
            .onChange(of: selectedItemID) { _, newID in
                withAnimation(.easeInOut(duration: 0.16)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }

    private enum SidebarItemStatus {
        case processing
        case failed
        case unsupported
        case noBenefit
        case needsFormatConversion
        case outputRemoved
        case reviewRecommended
        case ready

        var label: String {
            switch self {
            case .processing: L10n.tr("inspector.sidebar.processing", fallback: "正在重新压缩")
            case .failed: L10n.tr("result.status.generationFailed", fallback: "生成失败")
            case .unsupported: L10n.tr("result.status.unsupported", fallback: "不支持")
            case .noBenefit: L10n.tr("result.status.noBenefit", fallback: "无需压缩")
            case .needsFormatConversion: L10n.tr("result.status.needsFormatConversion", fallback: "需转换格式")
            case .outputRemoved: L10n.tr("inspector.sidebar.outputRemoved", fallback: "输出已移除")
            case .reviewRecommended: L10n.tr("result.status.reviewRecommended", fallback: "建议检查")
            case .ready: L10n.tr("inspector.sidebar.ready", fallback: "压缩成功")
            }
        }
    }

    private func sidebarItemStatus(for item: SessionItem) -> SidebarItemStatus {
        if item.isRecompressing {
            return .processing
        }
        if item.generationFailureMessage != nil {
            return .failed
        }
        switch item.status {
        case .snapshotting, .queued, .processing:
            return .processing
        case .failed:
            return .failed
        case .unsupported:
            return .unsupported
        case .noBenefit:
            return .noBenefit
        case .needsFormatConversion:
            return .needsFormatConversion
        case .ready:
            if !item.publishedOutputExists {
                return .outputRemoved
            }
            if item.reviewRecommended {
                return .reviewRecommended
            }
            return .ready
        }
    }

    @ViewBuilder
    private func sidebarStatusIcon(_ status: SidebarItemStatus, dimmed: Bool) -> some View {
        let opacity = dimmed ? 0.72 : 1.0
        switch status {
        case .processing:
            ProgressView()
                .controlSize(.mini)
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(SwissOptics.amber.opacity(opacity))
        case .unsupported:
            Image(systemName: "slash.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(dimmed ? AnyShapeStyle(.primary.opacity(0.52)) : AnyShapeStyle(.secondary))
        case .noBenefit:
            Image(systemName: "minus.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(dimmed ? AnyShapeStyle(.primary.opacity(0.52)) : AnyShapeStyle(.secondary))
        case .needsFormatConversion:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(SwissOptics.amber.opacity(opacity))
        case .outputRemoved:
            Image(systemName: "trash")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(dimmed ? AnyShapeStyle(.primary.opacity(0.52)) : AnyShapeStyle(.secondary))
        case .reviewRecommended:
            Image(systemName: "viewfinder")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(SwissOptics.amber.opacity(opacity))
        case .ready:
            Image(systemName: "checkmark.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(SwissOptics.green.opacity(opacity))
        }
    }

    private func sidebarItemTooltip(
        _ item: SessionItem,
        status: SidebarItemStatus,
        isVisited: Bool
    ) -> String {
        let name = item.sourceURL.lastPathComponent
        var tags = [status.label]
        if let appliedResize = item.appliedResize, let outputSize = item.outputPixelSize {
            tags.append(L10n.fmt("inspector.sidebar.resizedTag", fallback: "已缩放 %@ (%@)", outputSize.compactDisplayText, appliedResize.shortTitle))
        }
        if isVisited { tags.append(L10n.tr("inspector.sidebar.visited", fallback: "已查看")) }
        return L10n.fmt("inspector.sidebar.tooltip", fallback: "%@（%@）", name, tags.joined(separator: " · "))
    }

    private var warningBadgeForeground: Color { SwissOptics.amber }

    private var warningIconColor: Color { SwissOptics.amber }

    private var currentItem: SessionItem? {
        guard let id = model.inspectorItemID else { return nil }
        return model.item(id: id)
    }

    private var canNavigateItems: Bool {
        model.inspectableItems.count > 1
    }

    @ToolbarContentBuilder
    private func inspectorToolbar(_ item: SessionItem) -> some ToolbarContent {
        inspectorTitleToolbarItem(item)

        if item.reviewRecommended {
            ToolbarItem(placement: .automatic) {
                reviewRecommendedBadge
                    .help(L10n.tr("inspector.reviewBadge.help", fallback: "存在更小结果，建议放大对比文字、边缘与渐变"))
            }
        }

        ToolbarItem(placement: .automatic) {
            Picker(L10n.tr("inspector.bg.title", fallback: "画布背景"), selection: $background) {
                ForEach(InspectorBackground.allCases, id: \.self) { value in
                    Image(systemName: value.symbol)
                        .help(value.displayName)
                        .accessibilityLabel(value.displayName)
                        .tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 108)
            .help(L10n.tr("inspector.bg.help", fallback: "画布背景（透明 / 黑色 / 白色）"))
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                viewportGroup.zoomOut()
            } label: {
                Label(L10n.tr("inspector.zoom.out", fallback: "缩小"), systemImage: "minus.magnifyingglass")
            }
            .help(L10n.tr("inspector.zoom.out.help", fallback: "缩小 (⌘-)"))

            Button {
                viewportGroup.zoomIn()
            } label: {
                Label(L10n.tr("inspector.zoom.in", fallback: "放大"), systemImage: "plus.magnifyingglass")
            }
            .help(L10n.tr("inspector.zoom.in.help", fallback: "放大 (⌘+)"))

            Button {
                viewportGroup.resetToActualSize()
            } label: {
                Text("\(Int((viewportGroup.magnification * 100).rounded()))%")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .frame(minWidth: 42)
            }
            .help(L10n.tr("inspector.zoom.actual.help", fallback: "按实际像素显示 100% (⌘0)"))

            Button {
                viewportGroup.fit()
            } label: {
                Label(L10n.tr("inspector.zoom.fit", fallback: "适应窗口"), systemImage: "arrow.down.right.and.arrow.up.left")
            }
            .help(L10n.tr("inspector.zoom.fit.help", fallback: "适应窗口 (⌘9)"))
        }
    }

    @ToolbarContentBuilder
    private func inspectorTitleToolbarItem(_ item: SessionItem) -> some ToolbarContent {
        let titleContent = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.sourceURL.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.sourceURL.lastPathComponent)
                if let originalSize = item.originalPixelSize {
                    Text(originalSize.compactDisplayText)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .layoutPriority(1)
                        .help(L10n.fmt("inspector.title.originalSize.help", fallback: "原图尺寸 %@", originalSize.compactDisplayText))
                }
            }
            Text(positionText(item))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, canNavigateItems ? 10 : 6)
        .frame(maxWidth: 420, alignment: .leading)

        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            ToolbarItem(placement: .navigation) {
                titleContent
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) {
                titleContent
            }
        }
        #else
        ToolbarItem(placement: .navigation) {
            titleContent
        }
        #endif
    }

    @ViewBuilder
    private var reviewRecommendedBadge: some View {
        let label = HStack(spacing: 4) {
            Image(systemName: "viewfinder")
            Text(L10n.tr("result.status.reviewRecommended", fallback: "建议检查"))
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(warningBadgeForeground)
        .fixedSize()

        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            label
                .padding(.horizontal, 6)
        } else {
            label
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(.regularMaterial, in: Capsule())
        }
        #else
        label
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(.regularMaterial, in: Capsule())
        #endif
    }

    private var keyboardShortcuts: some View {
        ZStack {
            Button("") { if canNavigateItems { actions.previous() } }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("") { if canNavigateItems { actions.next() } }
                .keyboardShortcut(.downArrow, modifiers: [])
            Button("") { if canNavigateItems { actions.previous() } }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { if canNavigateItems { actions.next() } }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { viewportGroup.resetToActualSize() }
                .keyboardShortcut("0", modifiers: .command)
            Button("") { viewportGroup.fit() }
                .keyboardShortcut("9", modifiers: .command)
            Button("") { viewportGroup.zoomIn() }
                .keyboardShortcut("=", modifiers: .command)
            Button("") { viewportGroup.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)
            Button("") { actions.close() }
                .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func comparison(_ item: SessionItem) -> some View {
        let loadingFormat = item.isRecompressing ? (pendingFormat ?? activeFormat(item)) : nil
        let hasSnapshot = item.snapshotURL != nil
        let slots = visibleCandidateSlots(for: item, loadingFormat: loadingFormat)
        let syncedDisplaySize = item.originalPixelSize.map {
            NSSize(width: $0.width, height: $0.height)
        }
        let sourceDetail = byteString(item.originalByteCount)
        return HStack(spacing: 0) {
            if let snapshot = item.snapshotURL {
                comparisonColumn(
                    role: .source,
                    title: L10n.tr("inspector.column.original", fallback: "原图"),
                    detail: sourceDetail,
                    url: snapshot,
                    displaySize: syncedDisplaySize,
                    format: nil,
                    isSelected: false,
                    isHDR: item.sourceHasHDRGainMap,
                    isLoading: false,
                    loadingMessage: nil,
                    qualityWarning: nil,
                    background: background,
                    item: item
                )
            }

            if slots.isEmpty, item.inputFormat == .bmp {
                if hasSnapshot {
                    columnDivider
                }
                bmpEmptyComparisonPane(item)
            } else {
                ForEach(slots) { slot in
                    if hasSnapshot || slot.id != slots.first?.id {
                        columnDivider
                    }
                    switch slot {
                    case let .candidate(candidate):
                        let isColumnLoading = item.isRecompressing && loadingFormat == candidate.format
                        comparisonColumn(
                            role: .candidate(candidate.format),
                            title: candidate.format.displayName,
                            detail: candidateDetail(candidate, original: item.originalByteCount, isResized: item.isResized),
                            url: candidate.url,
                            displaySize: syncedDisplaySize,
                            format: candidate.format,
                            isSelected: item.selectedFormat == candidate.format,
                            isHDR: candidate.preservesHDRGainMap,
                            isLoading: isColumnLoading,
                            loadingMessage: isColumnLoading ? loadingStatusMessage(for: candidate.format, item: item, isInitialGeneration: false) : nil,
                            qualityWarning: qualityWarning(candidate),
                            background: background,
                            item: item
                        )
                    case let .loading(format):
                        loadingComparisonColumn(
                            format: format,
                            isHDR: item.sourceHasHDRGainMap && item.preserveHDR && format.supportsHDRGainMap,
                            message: loadingStatusMessage(for: format, item: item, isInitialGeneration: true)
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            switch background {
            case .transparent:
                InspectorCanvasBackdrop(colorScheme: colorScheme)
            case .black:
                Color.black
            case .white:
                Color.white
            }
        }
        .clipped()
    }

    private func availableTargetFormats(for item: SessionItem) -> [LitheImageFormat] {
        switch item.inputFormat {
        case .bmp:
            return [.webp, .png, .jpeg]
        case .png:
            return item.hasTransparency ? [.png, .webp] : [.png, .jpeg, .webp]
        case .jpeg:
            return [.jpeg, .webp]
        case .heic:
            return [.heic, .webp]
        case .avif:
            return [.avif, .webp]
        case .tiff:
            return [.tiff, .webp]
        case .webp:
            return [.webp]
        case nil:
            var formats = LitheImageFormat.allCases.filter { item.candidate(for: $0) != nil }
            if !formats.contains(.webp) {
                formats.append(.webp)
            }
            return formats
        }
    }

    private func displayedCandidate(for format: LitheImageFormat, item: SessionItem) -> CompressionCandidate? {
        if format == .png {
            return displayedPNGCandidate(item)
        }
        return item.candidate(for: format)
    }

    private func candidateSlot(
        for format: LitheImageFormat,
        item: SessionItem,
        loadingFormat: LitheImageFormat?
    ) -> InspectorCandidateSlot? {
        if let candidate = displayedCandidate(for: format, item: item) {
            return .candidate(candidate)
        }
        if loadingFormat == format {
            return .loading(format)
        }
        return nil
    }

    private func visibleCandidateSlots(
        for item: SessionItem,
        loadingFormat: LitheImageFormat?
    ) -> [InspectorCandidateSlot] {
        let orderedFormats: [LitheImageFormat] = switch item.inputFormat {
        case .bmp:
            [.webp, .png, .jpeg]
        case .png:
            item.hasTransparency ? [.png, .webp] : [.png, .jpeg, .webp]
        case .jpeg:
            [.jpeg, .webp]
        case .heic:
            [.heic, .webp]
        case .avif:
            [.avif, .webp]
        case .tiff:
            [.tiff, .webp]
        case .webp:
            [.webp]
        case nil:
            LitheImageFormat.allCases
        }

        let present = orderedFormats.compactMap { candidateSlot(for: $0, item: item, loadingFormat: loadingFormat) }
        guard present.count > 2 else { return present }

        if item.inputFormat == .png && !item.hasTransparency {
            let focused = loadingFormat ?? item.selectedFormat ?? .png
            let secondaryFormat: LitheImageFormat = switch focused {
            case .webp: .webp
            case .jpeg: .jpeg
            default: (lastComparedFormat == .webp || lastComparedFormat == .jpeg) ? lastComparedFormat! : .jpeg
            }
            let selectedFormats: [LitheImageFormat] = [.png, secondaryFormat]
            let chosen = selectedFormats.compactMap { target in
                present.first { $0.format == target }
            }
            if chosen.count == 2 {
                return chosen
            }
        }

        let primaryFormat = loadingFormat ?? item.selectedFormat ?? present[0].format
        let secondaryFormat = [lastComparedFormat, present.first(where: { $0.format != primaryFormat })?.format]
            .compactMap { $0 }
            .first { candidate in candidate != primaryFormat && present.contains(where: { $0.format == candidate }) }
        let kept = Set([primaryFormat, secondaryFormat].compactMap { $0 })
        return Array(present.filter { kept.contains($0.format) }.prefix(2))
    }

    private func selectFormat(_ format: LitheImageFormat, item: SessionItem) {
        guard !item.isRecompressing else { return }
        if item.inputFormat == .png && !item.hasTransparency, format == .jpeg || format == .webp {
            lastComparedFormat = format
        } else if item.inputFormat == .bmp, let previous = item.selectedFormat, previous != format {
            lastComparedFormat = previous
        }
        if !format.supportsLossyQualitySlider {
            isAdvancedExpanded = false
        }
        pendingFormat = format
        actions.selectCandidate(format)
    }

    private func loadingStatusMessage(
        for format: LitheImageFormat,
        item: SessionItem,
        isInitialGeneration: Bool
    ) -> String {
        if isInitialGeneration {
            if format == .webp {
                return L10n.tr("inspector.generatingWebP", fallback: "正在生成 WebP…")
            }
            if item.inputFormat == .bmp {
                return L10n.fmt("inspector.generatingFormat", fallback: "正在生成 %@…", format.displayName)
            }
        }
        return L10n.tr("inspector.recompressing", fallback: "正在重新压缩…")
    }

    private var columnDivider: some View {
        ZStack {
            switch background {
            case .transparent:
                Color.clear
            case .black:
                Color.black
            case .white:
                Color.white
            }
            switch background {
            case .transparent:
                SwissOptics.hairline
            case .black:
                SwissOptics.darkHairline
            case .white:
                SwissOptics.lightHairline
            }
        }
        .frame(width: 1)
        .allowsHitTesting(false)
    }

    private func comparisonColumn(
        role: InspectorColumnRole,
        title: String,
        detail: String,
        url: URL,
        displaySize: NSSize?,
        format: LitheImageFormat?,
        isSelected: Bool,
        isHDR: Bool,
        isLoading: Bool,
        loadingMessage: String?,
        qualityWarning: String?,
        background: InspectorBackground,
        item: SessionItem
    ) -> some View {
        let selectIfNeeded = {
            if let format, !isSelected {
                selectFormat(format, item: item)
            }
        }
        return ZStack(alignment: .top) {
            SynchronizedImageCanvas(
                itemID: item.id,
                url: url,
                displaySize: displaySize,
                background: background,
                isSelected: isSelected,
                isHDR: isHDR,
                group: viewportGroup,
                onSelect: selectIfNeeded
            )
            .id(role)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay {
                if isLoading {
                    ZStack {
                        Color.black.opacity(colorScheme == .dark ? 0.18 : 0.08)
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(loadingMessage ?? L10n.tr("inspector.recompressing", fallback: "正在重新压缩…"))
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .inspectorControlSurface(cornerRadius: 12)
                    }
                    .allowsHitTesting(false)
                }
            }

            if isSelected {
                Rectangle()
                    .fill(SwissOptics.accent)
                    .frame(height: 2)
                    .allowsHitTesting(false)
            }

            InspectorFloatingColumnPill(
                title: title,
                detail: detail,
                isSelected: isSelected,
                isSelectable: format != nil && !isSelected,
                isPanning: viewportGroup.isPanning,
                isHDR: isHDR,
                qualityWarning: qualityWarning,
                warningIconColor: warningIconColor,
                onSelect: selectIfNeeded
            )
            .padding(.top, 10)
            .padding(.horizontal, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func loadingComparisonColumn(
        format: LitheImageFormat,
        isHDR: Bool,
        message: String
    ) -> some View {
        ZStack(alignment: .top) {
            ZStack {
                Color.black.opacity(colorScheme == .dark ? 0.14 : 0.05)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(message)
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .inspectorControlSurface(cornerRadius: 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(SwissOptics.accent)
                .frame(height: 2)
                .allowsHitTesting(false)

            InspectorFloatingColumnPill(
                title: format.displayName,
                detail: message,
                isSelected: true,
                isSelectable: false,
                isPanning: viewportGroup.isPanning,
                isHDR: isHDR,
                qualityWarning: nil,
                warningIconColor: warningIconColor,
                onSelect: {}
            )
            .padding(.top, 10)
            .padding(.horizontal, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func bmpEmptyComparisonPane(_ item: SessionItem) -> some View {
        let targets: [LitheImageFormat] = [.webp, .png, .jpeg]
        return ZStack {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(SwissOptics.amberSoft)
                        .frame(width: 48, height: 48)
                        .overlay {
                            Circle()
                                .strokeBorder(SwissOptics.amberBorder, lineWidth: 1)
                        }
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(SwissOptics.amber)
                }

                VStack(spacing: 6) {
                    Text(L10n.tr("inspector.bmp.emptyTitle", fallback: "BMP 为无压缩格式，需转换格式后压缩"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(background == .black ? Color.white : (background == .white ? Color.black : Color.primary))
                        .multilineTextAlignment(.center)
                    Text(L10n.tr("inspector.bmp.emptySubtitle", fallback: "选择目标格式立即生成压缩结果并并排对比画质与体积"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(background == .black ? Color.white.opacity(0.68) : (background == .white ? Color.black.opacity(0.60) : Color.secondary))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 320)

                HStack(spacing: 10) {
                    ForEach(targets, id: \.self) { target in
                        Button {
                            selectFormat(target, item: item)
                        } label: {
                            Text(L10n.fmt("inspector.bmp.convertTo", fallback: "转为 %@", target.displayName))
                                .font(.system(size: 12.5, weight: .semibold))
                                .padding(.horizontal, 6)
                        }
                        .inspectorActionButtonStyle(prominent: target == .webp)
                        .disabled(item.isRecompressing)
                    }
                }
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func controls(_ item: SessionItem) -> some View {
        let currentFormat = activeFormat(item)
        let targetFormats = availableTargetFormats(for: item)
        let showFormatSwitcher = targetFormats.count > 1 && currentFormat != .bmp
        let showHDRControl = item.sourceHasHDRGainMap
        let usesFixedResizeWidth = currentFormat == .png || currentFormat == .tiff || showHDRControl

        return VStack(spacing: 0) {
            if !item.isRecompressing, let message = item.generationFailureMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                    Text(L10n.fmt("inspector.recompressFailed", fallback: "重新压缩失败：%@", message))
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                }
                .foregroundStyle(SwissOptics.amber)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(SwissOptics.amberSoft)
                .overlay(alignment: .top) {
                    Rectangle().fill(SwissOptics.amberBorder).frame(height: 1)
                }
            }

            HStack(spacing: 0) {
                if showFormatSwitcher {
                    formatSwitcherControl(item, formats: targetFormats)
                    inspectorDockDivider
                }

                switch currentFormat {
                case .png:
                    pngControls(item)
                case .tiff:
                    tiffControls(item)
                case .bmp:
                    bmpControls(item)
                case .jpeg, .webp, .heic, .avif, nil:
                    lossyQualityControls(item)
                }

                if showHDRControl {
                    inspectorDockDivider
                    hdrControlButton(item, activeFormat: currentFormat)
                        .frame(width: 100)
                }

                if item.originalPixelSize != nil {
                    inspectorDockDivider
                    resizeControlButton(item)
                        .frame(width: usesFixedResizeWidth ? 112 : nil)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(height: 1)
            }
        }
    }

    private func formatSwitcherControl(
        _ item: SessionItem,
        formats: [LitheImageFormat]
    ) -> some View {
        let loadingFormat = item.isRecompressing ? pendingFormat : nil
        return HStack(spacing: 2) {
            ForEach(formats, id: \.self) { format in
                let isSelected = item.selectedFormat == format
                let isGenerating = loadingFormat == format && item.candidate(for: format) == nil
                let isCached = item.candidate(for: format) != nil
                Button {
                    selectFormat(format, item: item)
                } label: {
                    HStack(spacing: 4) {
                        if isGenerating {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.72)
                        }
                        Text(format.displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(
                        isSelected
                            ? Color.white
                            : (isCached ? Color.primary : Color.primary.opacity(0.78))
                    )
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(SwissOptics.accent)
                        } else if isGenerating {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(SwissOptics.accentSoft)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(item.isRecompressing)
                .help(formatSwitcherTooltip(format: format, isSelected: isSelected, isCached: isCached))
            }
        }
        .padding(3)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(SwissOptics.recess)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(SwissOptics.hairline, lineWidth: 0.7)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
    }

    private func formatSwitcherTooltip(
        format: LitheImageFormat,
        isSelected: Bool,
        isCached: Bool
    ) -> String {
        if isSelected {
            return L10n.fmt("inspector.format.current.help", fallback: "当前已选用 %@", format.displayName)
        }
        if isCached {
            return L10n.fmt("inspector.format.switch.help", fallback: "切换为 %@ 结果", format.displayName)
        }
        return L10n.fmt("inspector.format.generate.help", fallback: "点击生成并切换为 %@", format.displayName)
    }

    private var inspectorDockDivider: some View {
        Rectangle()
            .fill(SwissOptics.hairline)
            .frame(width: 1)
            .allowsHitTesting(false)
    }

    private func presetSymbol(_ preset: QualityPreset) -> String {
        switch preset {
        case .smaller: "dial.low"
        case .balanced: "dial.medium"
        case .clearer: "dial.high"
        }
    }

    @ViewBuilder
    private func lossyQualityControls(_ item: SessionItem) -> some View {
        ForEach(QualityPreset.allCases, id: \.self) { preset in
            let isSelected = quality.preset == preset
            Button {
                isAdvancedExpanded = false
                submitQuality(.preset(preset), item: item)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: presetSymbol(preset))
                        .font(.system(size: 15.5, weight: isSelected ? .semibold : .regular))
                    Text(preset.displayName)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .buttonStyle(SwissDockActionButtonStyle(variant: .neutral, isActive: isSelected))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(item.isRecompressing)
            .help(L10n.fmt("inspector.preset.help", fallback: "切换到%@预设", preset.displayName))

            inspectorDockDivider
        }

        Button {
            advancedDebounceTask?.cancel()
            isAdvancedExpanded.toggle()
            if isAdvancedExpanded {
                advancedLevel = Double(quality.level.rawValue)
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15.5, weight: quality.preset == nil || isAdvancedExpanded ? .semibold : .regular))
                Text(quality.preset == nil ? quality.displayName : L10n.tr("inspector.advanced", fallback: "高级"))
                    .font(.system(size: 11.5, weight: quality.preset == nil || isAdvancedExpanded ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(
            SwissDockActionButtonStyle(
                variant: .neutral,
                isActive: quality.preset == nil || isAdvancedExpanded
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .help(quality.preset == nil ? quality.displayName : L10n.tr("inspector.advanced.help", fallback: "展开 1–10 级高级质量"))
        .popover(isPresented: $isAdvancedExpanded, arrowEdge: .top) {
            advancedControlsPopover(item)
        }
    }

    @ViewBuilder
    private func tiffControls(_ item: SessionItem) -> some View {
        HStack(spacing: 10) {
            if let candidate = item.tiffCandidate {
                Text(L10n.fmt("inspector.tiff.summary", fallback: "TIFF 无损（Deflate / LZW）· %@", byteString(candidate.byteCount)))
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            } else {
                Text(L10n.tr("inspector.tiff.lossless", fallback: "TIFF 无损压缩（Deflate / LZW）"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            if item.webpCandidate == nil {
                Text(L10n.tr("inspector.tiff.webpHint", fallback: "可切换为 WebP 获得更小体积"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func bmpControls(_ item: SessionItem) -> some View {
        let targets: [LitheImageFormat] = [.webp, .png, .jpeg]
        ForEach(targets, id: \.self) { target in
            Button {
                selectFormat(target, item: item)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: target == .webp ? "sparkles" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 15, weight: target == .webp ? .semibold : .regular))
                    Text(L10n.fmt("inspector.bmp.convertTo", fallback: "转为 %@", target.displayName))
                        .font(.system(size: 11.5, weight: target == .webp ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .buttonStyle(SwissDockActionButtonStyle(variant: target == .webp ? .primary : .neutral))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(item.isRecompressing)
            .help(L10n.fmt("inspector.format.generate.help", fallback: "点击生成并切换为 %@", target.displayName))

            if target != targets.last {
                inspectorDockDivider
            }
        }
    }

    private func hdrControlButton(
        _ item: SessionItem,
        activeFormat: LitheImageFormat?
    ) -> some View {
        let supportsHDR = activeFormat?.supportsHDRGainMap ?? false
        let isPreserved = item.preserveHDR
        let isStripped = supportsHDR && !isPreserved
        let labelText: String = if !supportsHDR {
            L10n.tr("inspector.hdr.sdrOutput", fallback: "仅支持 SDR")
        } else if isPreserved {
            L10n.tr("inspector.hdr.preserve", fallback: "HDR 已保留")
        } else {
            L10n.tr("inspector.hdr.stripped", fallback: "HDR 已去除")
        }
        let symbolName: String = if !supportsHDR {
            "sun.min"
        } else if isPreserved {
            "sun.max"
        } else {
            "sun.min.fill"
        }
        let tooltipText: String = if !supportsHDR {
            L10n.tr("inspector.hdr.unsupported.help", fallback: "当前格式仅支持 SDR，输出不含 HDR 增益图")
        } else if isPreserved {
            L10n.tr("inspector.hdr.preserve.help", fallback: "当前保留 HDR 增益图，点击改为去除 HDR 以减小体积")
        } else {
            L10n.tr("inspector.hdr.stripped.help", fallback: "当前已去除 HDR（输出 SDR），点击重新保留 HDR")
        }

        return Button {
            pendingFormat = activeFormat
            actions.setPreserveHDR(!item.preserveHDR)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbolName)
                    .font(.system(size: 15, weight: isStripped ? .semibold : .regular))
                Text(labelText)
                    .font(.system(size: 11.5, weight: isStripped ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
        }
        .buttonStyle(SwissDockActionButtonStyle(variant: .neutral, isActive: isStripped))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(item.isRecompressing || !supportsHDR)
        .background(Color.clear)
        .help(tooltipText)
    }

    @ViewBuilder
    private func pngControls(_ item: SessionItem) -> some View {
        switch item.pngPreparationState {
        case .idle:
            HStack(spacing: 8) {
                if let candidate = displayedPNGCandidate(item) {
                    Text(pngCandidateSummary(candidate))
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            inspectorDockDivider

            Button(action: actions.preparePNGPaletteCandidates) {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 15.5, weight: .semibold))
                    Text(L10n.tr("inspector.png.reduceMore", fallback: "进一步减小"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .buttonStyle(SwissDockActionButtonStyle(variant: .primary))
            .frame(width: 136)
            .frame(maxHeight: .infinity)
        case .preparing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(L10n.tr("inspector.png.preparing", fallback: "正在准备更小的 PNG 结果…"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .ready:
            if item.pngCandidates.count > 1 {
                HStack(spacing: 12) {
                    Text(L10n.tr("quality.preset.smaller", fallback: "更小"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    VStack(spacing: 2) {
                        SwissDialTicks(tickCount: item.pngCandidates.count)
                        Slider(
                            value: $pngCandidatePosition,
                            in: 0 ... Double(max(0, item.pngCandidates.count - 1)),
                            step: 1,
                            onEditingChanged: { editing in
                                isEditingPNGCandidate = editing
                                pngCandidateDebounceTask?.cancel()
                                if !editing { submitPNGCandidate(item: item) }
                            }
                        )
                        .tint(SwissOptics.accent)
                        .onChange(of: pngCandidatePosition) { _, _ in
                            guard !isEditingPNGCandidate else { return }
                            schedulePNGCandidateSubmission(itemID: item.id)
                        }
                    }
                    .frame(maxWidth: 260)
                    Text(L10n.tr("quality.preset.clearer", fallback: "更清晰"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if let candidate = displayedPNGCandidate(item) {
                        Divider()
                            .frame(height: 16)
                        Text(pngCandidateSummary(candidate))
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(SwissOptics.accent)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 10) {
                    if let candidate = displayedPNGCandidate(item) {
                        Text(pngCandidateSummary(candidate))
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    Text(L10n.tr("inspector.png.noSmallerPalette", fallback: "无更小且有效的调色板结果"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        case let .failed(message):
            HStack(spacing: 8) {
                if let candidate = displayedPNGCandidate(item) {
                    Text(pngCandidateSummary(candidate))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Label(L10n.fmt("inspector.png.prepareFailed", fallback: "准备失败：%@", message), systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(SwissOptics.amber)
                    .lineLimit(1)
                    .help(message)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            inspectorDockDivider

            Button(action: actions.preparePNGPaletteCandidates) {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15.5, weight: .medium))
                    Text(L10n.tr("common.retry", fallback: "重试"))
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
            }
            .buttonStyle(SwissDockActionButtonStyle(variant: .danger))
            .frame(width: 110)
            .frame(maxHeight: .infinity)
        }
    }

    private var resizePresets: [ResizePresetItem] {
        LitheDefaults.decodeResizePresets(from: resizePresetsData)
    }

    private func resizeControlButton(_ item: SessionItem) -> some View {
        let active = item.isResized || isResizeExpanded || isCustomResizeExpanded
        return Button {
            isAdvancedExpanded = false
            if isCustomResizeExpanded {
                isCustomResizeExpanded = false
            } else {
                isResizeExpanded.toggle()
            }
            if isResizeExpanded, let originalSize = item.originalPixelSize {
                synchronizeCustomResizeInput(from: item, originalSize: originalSize)
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 14.5, weight: active ? .semibold : .regular))
                Text(item.appliedResize?.shortTitle ?? L10n.tr("result.dock.resize", fallback: "调整尺寸"))
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(SwissDockActionButtonStyle(variant: .neutral, isActive: active))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(item.isRecompressing)
        .help(L10n.tr("inspector.resize.help", fallback: "调整图片尺寸并重新压缩"))
        .popover(isPresented: $isResizeExpanded, arrowEdge: .top) {
            if let originalSize = item.originalPixelSize {
                ResizePopoverView(
                    presets: resizePresets,
                    originalSize: originalSize,
                    appliedResize: item.appliedResize,
                    isRecompressing: item.isRecompressing,
                    onSelect: { option in
                        isResizeExpanded = false
                        actions.resize(option)
                    },
                    onRequestCustom: {
                        synchronizeCustomResizeInput(from: item, originalSize: originalSize)
                        isResizeExpanded = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isCustomResizeExpanded = true
                        }
                    }
                )
            }
        }
        .background {
            Color.clear
                .popover(isPresented: $isCustomResizeExpanded, arrowEdge: .top) {
                    if let originalSize = item.originalPixelSize {
                        CustomResizePopoverView(
                            originalSize: originalSize,
                            currentSize: item.displayedPixelSize ?? originalSize,
                            isRecompressing: item.isRecompressing,
                            customResizeKind: $customResizeKind,
                            customResizeInput: $customResizeInput,
                            onApply: { option in
                                isCustomResizeExpanded = false
                                actions.resize(option)
                            }
                        )
                    }
                }
        }
    }

    private func synchronizeCustomResizeInput(
        from item: SessionItem,
        originalSize: ImagePixelSize
    ) {
        if let applied = item.appliedResize {
            switch applied {
            case let .percentage(percent):
                customResizeKind = .percentage
                customResizeInput = "\(percent)"
            case let .maxWidth(width):
                customResizeKind = .maxWidth
                customResizeInput = "\(width)"
            case let .maxHeight(height):
                customResizeKind = .maxHeight
                customResizeInput = "\(height)"
            case let .maxLongEdge(edge):
                customResizeKind = originalSize.width >= originalSize.height ? .maxWidth : .maxHeight
                customResizeInput = "\(edge)"
            }
        } else {
            customResizeKind = .percentage
            customResizeInput = "50"
        }
    }

    private func advancedControlsPopover(_ item: SessionItem) -> some View {
        let level = QualityLevel(rawValue: Int(advancedLevel.rounded())) ?? .six
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.tr("inspector.advanced.title", fallback: "高级质量"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text(String(format: "%02d / 10", level.rawValue))
                    .font(SwissOptics.monoFont(size: 13, weight: .bold))
                    .foregroundStyle(SwissOptics.accent)
            }
            VStack(spacing: 2) {
                SwissDialTicks(tickCount: 10)
                Slider(
                    value: $advancedLevel,
                    in: 1 ... 10,
                    step: 1,
                    onEditingChanged: { editing in
                        isEditingAdvanced = editing
                        advancedDebounceTask?.cancel()
                        if !editing { submitAdvanced(level: currentAdvancedLevel, item: item) }
                    }
                )
                .tint(SwissOptics.accent)
                .help(L10n.tr("inspector.advanced.sliderHelp", fallback: "调整压缩质量"))
                .onChange(of: advancedLevel) { _, _ in
                    guard AdvancedQualityInteractionPolicy.shouldScheduleSettledChange(
                        level: currentAdvancedLevel,
                        isEditing: isEditingAdvanced,
                        displayedQuality: quality
                    ) else { return }
                    scheduleAdvancedSubmission(itemID: item.id)
                }
            }
            Text(parameterSummary(level: level, format: activeFormat(item)))
                .font(SwissOptics.monoFont(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(width: 310)
    }

    private func positionText(_ item: SessionItem) -> String {
        let values = model.inspectableItems
        guard let index = values.firstIndex(where: { $0.id == item.id }) else { return "" }
        return "\(index + 1) / \(values.count)"
    }

    private func activeFormat(_ item: SessionItem) -> LitheImageFormat? {
        if let selected = item.selectedFormat {
            return selected
        }
        if let primary = item.primarySourceFormatCandidate?.format {
            return primary
        }
        for format in LitheImageFormat.allCases {
            if item.candidate(for: format) != nil {
                return format
            }
        }
        return item.inputFormat
    }

    private func displayedPNGCandidate(_ item: SessionItem) -> CompressionCandidate? {
        guard activeFormat(item) == .png,
              item.pngPreparationState == .ready,
              !item.pngCandidates.isEmpty else { return item.pngCandidate }
        let index = min(
            max(0, Int(pngCandidatePosition.rounded())),
            item.pngCandidates.count - 1
        )
        return item.pngCandidates[index]
    }

    private var currentAdvancedLevel: QualityLevel {
        QualityLevel(rawValue: Int(advancedLevel.rounded())) ?? .six
    }

    private func quickPresetBinding(_ item: SessionItem) -> Binding<QualityPreset?> {
        Binding(
            get: { quality.preset },
            set: { newValue in
                guard let newValue else { return }
                isAdvancedExpanded = false
                submitQuality(.preset(newValue), item: item)
            }
        )
    }

    private func synchronizeQuality(from item: SessionItem) {
        advancedDebounceTask?.cancel()
        let currentFormat = activeFormat(item)
        let resolvedQuality: CompressionQuality
        if let currentFormat,
           currentFormat.supportsLossyQualitySlider,
           let candidate = item.candidate(for: currentFormat) {
            resolvedQuality = candidate.quality
        } else if let selected = item.selectedCandidate,
                  selected.format.supportsLossyQualitySlider {
            resolvedQuality = selected.quality
        } else {
            resolvedQuality = .default
        }
        quality = resolvedQuality
        advancedLevel = Double(resolvedQuality.level.rawValue)
    }

    private func synchronizePNGCandidate(from item: SessionItem) {
        pngCandidateDebounceTask?.cancel()
        guard !item.pngCandidates.isEmpty else {
            pngCandidatePosition = 0
            return
        }
        let selectedIndex = item.selectedPNGCandidateID.flatMap { selectedID in
            item.pngCandidates.firstIndex { $0.id == selectedID }
        } ?? (item.pngCandidates.count - 1)
        pngCandidatePosition = Double(selectedIndex)
    }

    private func submitAdvanced(level: QualityLevel, item: SessionItem) {
        guard AdvancedQualityInteractionPolicy.shouldSubmit(
            level: level,
            isEditing: isEditingAdvanced,
            currentQuality: item.selectedCandidate?.quality
        ) else {
            quality = .advanced(level)
            return
        }
        submitQuality(.advanced(level), item: item)
    }

    private func submitQuality(_ requested: CompressionQuality, item: SessionItem) {
        advancedDebounceTask?.cancel()
        if quality == requested, item.isRecompressing { return }
        quality = requested
        guard item.selectedCandidate?.quality != requested else { return }
        pendingFormat = activeFormat(item)
        actions.recompress(requested)
    }

    private func scheduleAdvancedSubmission(itemID: UUID) {
        let level = currentAdvancedLevel
        advancedDebounceTask?.cancel()
        advancedDebounceTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: AdvancedQualityInteractionPolicy.debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled,
                  let item = currentItem,
                  item.id == itemID else { return }
            submitAdvanced(level: level, item: item)
        }
    }

    private func submitPNGCandidate(item: SessionItem) {
        pngCandidateDebounceTask?.cancel()
        guard !item.pngCandidates.isEmpty else { return }
        let index = min(
            max(0, Int(pngCandidatePosition.rounded())),
            item.pngCandidates.count - 1
        )
        let candidate = item.pngCandidates[index]
        guard item.selectedFormat != .png || item.selectedPNGCandidateID != candidate.id else { return }
        pendingFormat = .png
        actions.selectPNGCandidate(candidate.id)
    }

    private func schedulePNGCandidateSubmission(itemID: UUID) {
        pngCandidateDebounceTask?.cancel()
        pngCandidateDebounceTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: AdvancedQualityInteractionPolicy.debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled,
                  let item = currentItem,
                  item.id == itemID else { return }
            submitPNGCandidate(item: item)
        }
    }

    private func qualityWarning(_ candidate: CompressionCandidate) -> String? {
        guard candidate.isBelowReferenceQuality else { return nil }
        if candidate.format == .png {
            return L10n.tr("inspector.warning.pngLowQuality", fallback: "此 PNG 结果低于质量参考，建议以 100% 大小检查文字、边缘和渐变。")
        }
        return L10n.tr("inspector.warning.lowQuality", fallback: "此结果低于当前档位的质量参考，建议以 100% 大小检查文字、边缘和渐变。")
    }

    private func prefetchAdjacentItems(around item: SessionItem) {
        let items = model.inspectableItems
        guard items.count > 1,
              let index = items.firstIndex(where: { $0.id == item.id }) else {
            InspectorImageCache.shared.cancelPrefetch()
            return
        }
        var neighborIndices: [Int] = []
        if index + 1 < items.count { neighborIndices.append(index + 1) }
        if index - 1 >= 0 { neighborIndices.append(index - 1) }

        var targets: [(url: URL, isHDR: Bool)] = []
        for neighborIndex in neighborIndices {
            let neighbor = items[neighborIndex]
            if let snapshot = neighbor.snapshotURL {
                targets.append((url: snapshot, isHDR: neighbor.sourceHasHDRGainMap))
            }
            for slot in visibleCandidateSlots(for: neighbor, loadingFormat: nil) {
                if case let .candidate(candidate) = slot {
                    targets.append((url: candidate.url, isHDR: candidate.preservesHDRGainMap))
                }
            }
        }
        InspectorImageCache.shared.prefetch(targets)
    }

    private func parameterSummary(
        level: QualityLevel,
        format: LitheImageFormat?
    ) -> String {
        InspectorParameterSummary.text(level: level, format: format)
    }

    private func candidateDetail(
        _ candidate: CompressionCandidate,
        original: Int64,
        isResized: Bool
    ) -> String {
        let reduction = original > 0
            ? Int((Double(original - candidate.byteCount) / Double(original) * 100).rounded())
            : 0
        let sizePrefix = isResized ? candidate.pixelSize.map { "\($0.compactDisplayText) · " } ?? "" : ""
        if candidate.format == .png {
            return L10n.fmt("inspector.candidate.pngDetail", fallback: "%@%@ · −%lld%% · 相似度 %@", sizePrefix, byteString(candidate.byteCount), max(0, reduction), similarityString(candidate))
        }
        if candidate.format == .tiff {
            return L10n.fmt("inspector.candidate.tiffDetail", fallback: "%@%@ · −%lld%% · 无损", sizePrefix, byteString(candidate.byteCount), max(0, reduction))
        }
        return "\(sizePrefix)\(byteString(candidate.byteCount)) · −\(max(0, reduction))% · \(candidate.quality.displayName)"
    }

    private func pngCandidateSummary(_ candidate: CompressionCandidate) -> String {
        L10n.fmt("inspector.png.summary", fallback: "%@ · 视觉相似度 %@", byteString(candidate.byteCount), similarityString(candidate))
    }

    private func similarityString(_ candidate: CompressionCandidate) -> String {
        String(format: "%.1f", candidate.ssim * 100)
    }

    private func byteString(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

private struct InspectorFloatingColumnPill: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let isSelectable: Bool
    let isPanning: Bool
    var isHDR: Bool = false
    let qualityWarning: String?
    let warningIconColor: Color
    let onSelect: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var pillOpacity: Double {
        if isPanning { return 0 }
        return isHovered ? 0.25 : 1
    }

    private var pillBackdropTint: Color {
        if isSelected {
            return colorScheme == .dark
                ? Color(red: 0.055, green: 0.145, blue: 0.215).opacity(0.80)
                : Color(red: 0.915, green: 0.968, blue: 1.000).opacity(0.88)
        }
        return colorScheme == .dark
            ? Color(red: 0.085, green: 0.098, blue: 0.122).opacity(0.72)
            : Color(red: 0.975, green: 0.980, blue: 0.988).opacity(0.84)
    }

    private var titleColor: Color {
        if isSelected {
            return colorScheme == .dark ? .white : SwissOptics.accentHoverInk
        }
        return SwissOptics.ink
    }

    private var detailColor: Color {
        if isSelected {
            return colorScheme == .dark
                ? Color(red: 0.72, green: 0.92, blue: 1.00)
                : SwissOptics.accentHoverInk.opacity(0.88)
        }
        return SwissOptics.ink.opacity(0.80)
    }

    var body: some View {
        HStack(spacing: 5) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SwissOptics.accent)
                    .accessibilityLabel(L10n.tr("inspector.pill.selected", fallback: "已选用"))
            }
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(titleColor)
                .fixedSize()
            if isHDR {
                Text("HDR")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .tracking(0.3)
                    .foregroundStyle(
                        isSelected
                            ? (colorScheme == .dark ? Color.white : SwissOptics.accentHoverInk)
                            : SwissOptics.amber
                    )
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(
                        (isSelected ? SwissOptics.accent : SwissOptics.amber)
                            .opacity(colorScheme == .dark ? 0.26 : 0.16),
                        in: Capsule()
                    )
                    .fixedSize()
                    .accessibilityLabel(L10n.tr("inspector.pill.hdr", fallback: "HDR"))
            }
            if let qualityWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(warningIconColor)
                    .help(qualityWarning)
                    .accessibilityLabel(qualityWarning)
            }
            Text("·")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(detailColor.opacity(0.6))
                .fixedSize()
            Text(detail)
                .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                .foregroundStyle(detailColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .background(pillBackdropTint, in: Capsule())
        .swissNativeGlassCapsule()
        .overlay {
            Capsule()
                .strokeBorder(
                    isSelected
                        ? SwissOptics.accent.opacity(colorScheme == .dark ? 0.72 : 0.62)
                        : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10),
                    lineWidth: isSelected ? 1 : 0.6
                )
                .allowsHitTesting(false)
        }
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.30 : 0.12),
            radius: 7,
            y: 2
        )
        .contentShape(Capsule())
        .opacity(pillOpacity)
        .allowsHitTesting(!isPanning)
        .animation(.easeOut(duration: 0.14), value: isPanning)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { isHovered = $0 }
        .onTapGesture {
            if isSelectable {
                onSelect()
            }
        }
        .help(isSelectable ? L10n.fmt("inspector.pill.selectHelp", fallback: "点击切换为 %@ 结果", title) : "")
    }
}

private struct InspectorSidebarWidthBridge: NSViewRepresentable {
    let initialWidth: CGFloat
    let isSidebarVisible: Bool

    func makeNSView(context: Context) -> InspectorSidebarWidthProbeView {
        InspectorSidebarWidthProbeView(
            initialWidth: initialWidth,
            isSidebarVisible: isSidebarVisible
        )
    }

    func updateNSView(_ nsView: InspectorSidebarWidthProbeView, context: Context) {
        nsView.isSidebarVisible = isSidebarVisible
        nsView.attachToSplitViewIfNeeded()
    }
}

@MainActor
private final class InspectorSidebarWidthProbeView: NSView {
    private let initialWidth: CGFloat
    var isSidebarVisible: Bool
    private weak var observedSplitView: NSSplitView?
    private var resizeObserver: NSObjectProtocol?
    private var saveWorkItem: DispatchWorkItem?
    private var hasAppliedInitialWidth = false
    private var isApplyingStoredWidth = false
    private var lastConfirmedWidth: CGFloat?

    init(initialWidth: CGFloat, isSidebarVisible: Bool) {
        self.initialWidth = initialWidth
        self.isSidebarVisible = isSidebarVisible
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    deinit {
        saveWorkItem?.cancel()
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            flushPendingSave()
            detachObserver()
        } else {
            attachToSplitViewIfNeeded()
        }
    }

    func attachToSplitViewIfNeeded() {
        guard window != nil else { return }
        guard let splitView = findEnclosingSidebarSplitView() else {
            DispatchQueue.main.async { [weak self] in
                self?.attachToSplitViewIfNeeded()
            }
            return
        }
        if observedSplitView !== splitView {
            detachObserver()
            observedSplitView = splitView
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSSplitView.didResizeSubviewsNotification,
                object: splitView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleSplitViewDidResize()
                }
            }
        }
        if !hasAppliedInitialWidth {
            hasAppliedInitialWidth = true
            applyInitialWidth(to: splitView)
            DispatchQueue.main.async { [weak self, weak splitView] in
                guard let self, let splitView, self.observedSplitView === splitView else { return }
                self.applyInitialWidth(to: splitView)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, weak splitView] in
                guard let self, let splitView, self.observedSplitView === splitView else { return }
                self.applyInitialWidth(to: splitView)
            }
        }
    }

    private func applyInitialWidth(to splitView: NSSplitView) {
        guard isSidebarVisible,
              let first = splitView.arrangedSubviews.first,
              !splitView.isSubviewCollapsed(first) else { return }
        let target = InspectorSidebarWidthPolicy.clamped(initialWidth)
        guard abs(first.frame.width - target) > 1 else {
            lastConfirmedWidth = first.frame.width
            return
        }
        isApplyingStoredWidth = true
        defer { isApplyingStoredWidth = false }
        splitView.setPosition(target, ofDividerAt: 0)
        lastConfirmedWidth = first.frame.width
    }

    private func handleSplitViewDidResize() {
        guard !isApplyingStoredWidth,
              isSidebarVisible,
              let splitView = observedSplitView,
              let first = splitView.arrangedSubviews.first,
              !splitView.isSubviewCollapsed(first) else { return }
        let width = first.frame.width
        guard width >= InspectorSidebarWidthPolicy.minWidth else { return }
        if let lastConfirmedWidth, abs(width - lastConfirmedWidth) < 0.5 {
            return
        }
        lastConfirmedWidth = width
        scheduleSave(width)
    }

    private func scheduleSave(_ width: CGFloat) {
        saveWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.isSidebarVisible else { return }
            InspectorSidebarWidthPolicy.save(width)
        }
        saveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: workItem)
    }

    private func flushPendingSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        if let width = lastConfirmedWidth,
           width >= InspectorSidebarWidthPolicy.minWidth,
           abs(width - initialWidth) > 1 {
            InspectorSidebarWidthPolicy.save(width)
        }
    }

    private func detachObserver() {
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
            self.resizeObserver = nil
        }
        observedSplitView = nil
    }

    private func findEnclosingSidebarSplitView() -> NSSplitView? {
        var current: NSView? = superview
        while let view = current {
            if let splitView = view as? NSSplitView,
               splitView.isVertical,
               splitView.arrangedSubviews.count >= 2 {
                return splitView
            }
            current = view.superview
        }
        return nil
    }
}

@Observable
@MainActor
final class SynchronizedViewportGroup {
    private(set) var magnification: CGFloat = 1
    private(set) var isPanning = false
    @ObservationIgnored private var canvases: [WeakCanvas] = []
    @ObservationIgnored private var isSynchronizing = false
    @ObservationIgnored private var currentState = ViewportState(magnification: 1, centerX: 0.5, centerY: 0.5)

    func setPanning(_ active: Bool) {
        if isPanning != active {
            isPanning = active
        }
    }

    func register(_ canvas: InspectorCanvasView) {
        canvases.removeAll { $0.value == nil }
        if !canvases.contains(where: { $0.value === canvas }) {
            canvases.append(WeakCanvas(value: canvas))
            apply(currentState, to: canvas)
        }
    }

    func unregister(_ canvas: InspectorCanvasView) {
        canvases.removeAll { $0.value == nil || $0.value === canvas }
    }

    func setViewport(_ proposedState: ViewportState, from source: InspectorCanvasView) {
        guard !isSynchronizing else { return }
        isSynchronizing = true
        defer { isSynchronizing = false }
        source.apply(proposedState)
        let canonicalState = source.viewportState
        currentState = canonicalState
        updateMagnification(canonicalState.magnification)
        for canvas in canvases.compactMap(\.value) where canvas !== source {
            canvas.apply(canonicalState)
        }
    }

    func didScroll(_ source: InspectorCanvasView) {
        guard !isSynchronizing else { return }
        isSynchronizing = true
        defer { isSynchronizing = false }
        let state = source.viewportState
        currentState = state
        updateMagnification(state.magnification)
        for canvas in canvases.compactMap(\.value) where canvas !== source {
            canvas.apply(state)
        }
    }

    func reapply(to canvas: InspectorCanvasView) {
        guard !isSynchronizing,
              canvases.contains(where: { $0.value === canvas }) else { return }
        apply(currentState, to: canvas)
    }

    func fit() {
        guard let first = canvases.compactMap(\.value).first else { return }
        let magnification = first.fitMagnification
        applyToAll(ViewportState(magnification: magnification, centerX: 0.5, centerY: 0.5))
    }

    func zoomIn() {
        setMagnification(currentState.magnification * 1.25)
    }

    func zoomOut() {
        setMagnification(currentState.magnification / 1.25)
    }

    func setMagnification(_ value: CGFloat) {
        let center = canvases.compactMap(\.value).first?.viewportState ?? currentState
        applyToAll(ViewportState(
            magnification: min(8, max(0.25, value)),
            centerX: center.centerX,
            centerY: center.centerY
        ))
    }

    func resetToActualSize() {
        applyToAll(ViewportState(magnification: 1, centerX: 0.5, centerY: 0.5))
    }

    private func applyToAll(_ state: ViewportState) {
        guard let first = canvases.compactMap(\.value).first else {
            currentState = state
            updateMagnification(state.magnification)
            return
        }
        isSynchronizing = true
        defer { isSynchronizing = false }
        first.apply(state)
        let canonicalState = first.viewportState
        currentState = canonicalState
        updateMagnification(canonicalState.magnification)
        for canvas in canvases.compactMap(\.value) where canvas !== first {
            canvas.apply(canonicalState)
        }
    }

    private func apply(_ state: ViewportState, to canvas: InspectorCanvasView) {
        isSynchronizing = true
        defer { isSynchronizing = false }
        canvas.apply(state)
    }

    private func updateMagnification(_ value: CGFloat) {
        if abs(magnification - value) > 0.001 {
            magnification = value
        }
    }
}

extension View {
    @ViewBuilder
    fileprivate func inspectorControlSurface(cornerRadius: CGFloat) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 0.7)
            }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 2)
    }

    @ViewBuilder
    fileprivate func inspectorActionButtonStyle(prominent: Bool) -> some View {
        if prominent {
            self
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(SwissOptics.accent)
            .controlSize(.large)
        } else {
            self
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }
}

struct ResizePopoverView: View {
    let presets: [ResizePresetItem]
    let originalSize: ImagePixelSize
    let appliedResize: ResizeOption?
    let isRecompressing: Bool
    let onSelect: (ResizeOption?) -> Void
    let onRequestCustom: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 6) {
                ForEach(presets) { preset in
                    let target = preset.option.targetSize(for: originalSize)
                    let isSelected = appliedResize == preset.option
                    Button {
                        onSelect(preset.option)
                    } label: {
                        HStack(spacing: 10) {
                            Text(preset.label)
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            Text(target?.compactDisplayText ?? L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸"))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isSelected
                                        ? AnyShapeStyle(.white.opacity(0.90))
                                        : AnyShapeStyle(.secondary)
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(ResizePresetButtonStyle(isSelected: isSelected))
                    .disabled(target == nil || isRecompressing)
                }

                if appliedResize != nil {
                    Button {
                        onSelect(nil)
                    } label: {
                        HStack(spacing: 10) {
                            Text(L10n.tr("resize.originalSize", fallback: "原尺寸"))
                                .font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            Text(originalSize.compactDisplayText)
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(ResizePresetButtonStyle(isSelected: false))
                    .disabled(isRecompressing)
                }
            }

            Divider()

            Button(action: onRequestCustom) {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                    Text(L10n.tr("resize.custom.ellipsis", fallback: "自定义…"))
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(ResizePresetButtonStyle(isSelected: false))
            .disabled(isRecompressing)
        }
        .controlSize(.regular)
        .padding(12)
        .frame(width: 248)
    }
}

struct CustomResizePopoverView: View {
    let originalSize: ImagePixelSize
    let currentSize: ImagePixelSize
    let isRecompressing: Bool
    @Binding var customResizeKind: ResizePresetKind
    @Binding var customResizeInput: String
    let onApply: (ResizeOption) -> Void

    @FocusState private var isCustomFieldFocused: Bool

    private var parsedCustomValue: Int? {
        guard let value = Int(customResizeInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0 else { return nil }
        return value
    }

    private var validCustomOption: ResizeOption? {
        guard let value = parsedCustomValue else { return nil }
        let option: ResizeOption = switch customResizeKind {
        case .percentage: .percentage(value)
        case .maxWidth: .maxWidth(value)
        case .maxHeight: .maxHeight(value)
        }
        return option.targetSize(for: originalSize) != nil ? option : nil
    }

    private var finalCustomSize: ImagePixelSize? {
        validCustomOption?.targetSize(for: originalSize)
    }

    private var trimmedCustomInput: String {
        customResizeInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.tr("resize.custom.title", fallback: "自定义尺寸"))
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Text(currentSize.compactDisplayText)
                        .foregroundStyle(.secondary)
                    Text("→")
                        .foregroundStyle(.tertiary)
                    if let finalCustomSize {
                        Text(finalCustomSize.compactDisplayText)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                    } else if parsedCustomValue != nil {
                        Text(L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸"))
                            .foregroundStyle(.secondary)
                    } else if !trimmedCustomInput.isEmpty {
                        Text(L10n.tr("resize.invalidValue", fallback: "无效数值"))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("—")
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 12))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.84)
            }

            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { customResizeKind },
                    set: { newKind in
                        customResizeKind = newKind
                        switch newKind {
                        case .percentage:
                            customResizeInput = "50"
                        case .maxWidth:
                            customResizeInput = "\(max(1, originalSize.width / 2))"
                        case .maxHeight:
                            customResizeInput = "\(max(1, originalSize.height / 2))"
                        }
                    }
                )) {
                    Text("%").tag(ResizePresetKind.percentage)
                    Text("w").tag(ResizePresetKind.maxWidth)
                    Text("h").tag(ResizePresetKind.maxHeight)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 96)

                TextField(
                    "",
                    text: $customResizeInput,
                    prompt: Text(customResizeKind == .percentage ? "50" : "1920")
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($isCustomFieldFocused)
                .onSubmit {
                    guard let option = validCustomOption else { return }
                    onApply(option)
                }

                Button(L10n.tr("common.apply", fallback: "应用")) {
                    guard let option = validCustomOption else { return }
                    onApply(option)
                }
                .buttonStyle(.borderedProminent)
                .disabled(validCustomOption == nil || isRecompressing)
            }
        }
        .controlSize(.regular)
        .padding(14)
        .frame(width: 296)
        .onAppear {
            DispatchQueue.main.async {
                isCustomFieldFocused = true
            }
        }
    }
}

struct BatchResizePopoverView: View {
    let presets: [ResizePresetItem]
    let items: [SessionItem]
    let isRecompressing: Bool
    let onSelect: (ResizeOption?) -> Void
    let onRequestCustom: () -> Void

    private var uniformOriginalSize: ImagePixelSize? {
        BatchResizePolicy.uniformOriginalSize(in: items)
    }

    private var uniformAppliedResize: ResizeOption? {
        BatchResizePolicy.uniformAppliedResize(in: items)
    }

    private var resizedCount: Int {
        BatchResizePolicy.applicableItems(in: items, for: nil).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 6) {
                ForEach(presets) { preset in
                    let applicableCount = BatchResizePolicy.applicableItems(
                        in: items,
                        for: preset.option
                    ).count
                    let isSelected = uniformAppliedResize == preset.option
                    let detailText = presetDetailText(for: preset, applicableCount: applicableCount)
                    Button {
                        onSelect(preset.option)
                    } label: {
                        HStack(spacing: 10) {
                            Text(preset.label)
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            Text(detailText)
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isSelected
                                        ? AnyShapeStyle(.white.opacity(0.90))
                                        : AnyShapeStyle(.secondary)
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(ResizePresetButtonStyle(isSelected: isSelected))
                    .disabled(applicableCount == 0 || isRecompressing)
                }

                if resizedCount > 0 {
                    Button {
                        onSelect(nil)
                    } label: {
                        HStack(spacing: 10) {
                            Text(L10n.tr("resize.originalSize", fallback: "原尺寸"))
                                .font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            Text(restoreOriginalDetailText)
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(ResizePresetButtonStyle(isSelected: false))
                    .disabled(isRecompressing)
                }
            }

            Divider()

            Button(action: onRequestCustom) {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                    Text(L10n.tr("resize.custom.ellipsis", fallback: "自定义…"))
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(ResizePresetButtonStyle(isSelected: false))
            .disabled(isRecompressing)
        }
        .controlSize(.regular)
        .padding(12)
        .frame(width: 248)
    }

    private func presetDetailText(for preset: ResizePresetItem, applicableCount: Int) -> String {
        if let uniformOriginalSize {
            return preset.option.targetSize(for: uniformOriginalSize)?.compactDisplayText ?? L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸")
        }
        if applicableCount == 0 {
            return L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸")
        }
        if applicableCount == items.count {
            return L10n.fmt("resize.batch.allCount", fallback: "全部 %lld 张", applicableCount)
        }
        return L10n.fmt("resize.batch.applicableCount", fallback: "适用 %lld/%lld 张", applicableCount, items.count)
    }

    private var restoreOriginalDetailText: String {
        if let uniformOriginalSize {
            return uniformOriginalSize.compactDisplayText
        }
        if resizedCount == items.count {
            return L10n.fmt("resize.batch.allCount", fallback: "全部 %lld 张", resizedCount)
        }
        return L10n.fmt("resize.batch.fractionCount", fallback: "%lld/%lld 张", resizedCount, items.count)
    }
}

struct BatchCustomResizePopoverView: View {
    let items: [SessionItem]
    let isRecompressing: Bool
    @Binding var customResizeKind: ResizePresetKind
    @Binding var customResizeInput: String
    let onApply: (ResizeOption) -> Void

    @FocusState private var isCustomFieldFocused: Bool

    private var uniformOriginalSize: ImagePixelSize? {
        BatchResizePolicy.uniformOriginalSize(in: items)
    }

    private var uniformCurrentSize: ImagePixelSize? {
        BatchResizePolicy.uniformCurrentSize(in: items)
    }

    private var maxOriginalWidth: Int {
        items.compactMap { $0.originalPixelSize?.width }.max() ?? 1_920
    }

    private var maxOriginalHeight: Int {
        items.compactMap { $0.originalPixelSize?.height }.max() ?? 1_080
    }

    private var parsedCustomValue: Int? {
        guard let value = Int(customResizeInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0 else { return nil }
        return value
    }

    private var candidateOption: ResizeOption? {
        guard let value = parsedCustomValue else { return nil }
        return switch customResizeKind {
        case .percentage: .percentage(value)
        case .maxWidth: .maxWidth(value)
        case .maxHeight: .maxHeight(value)
        }
    }

    private var applicableCount: Int {
        guard let option = candidateOption else { return 0 }
        return BatchResizePolicy.applicableItems(in: items, for: option).count
    }

    private var validCustomOption: ResizeOption? {
        applicableCount > 0 ? candidateOption : nil
    }

    private var trimmedCustomInput: String {
        customResizeInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.tr("resize.custom.title", fallback: "自定义尺寸"))
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 6)
                previewSummary
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }

            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { customResizeKind },
                    set: { newKind in
                        customResizeKind = newKind
                        switch newKind {
                        case .percentage:
                            customResizeInput = "50"
                        case .maxWidth:
                            customResizeInput = "\(max(1, maxOriginalWidth / 2))"
                        case .maxHeight:
                            customResizeInput = "\(max(1, maxOriginalHeight / 2))"
                        }
                    }
                )) {
                    Text("%").tag(ResizePresetKind.percentage)
                    Text("w").tag(ResizePresetKind.maxWidth)
                    Text("h").tag(ResizePresetKind.maxHeight)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 96)

                TextField(
                    "",
                    text: $customResizeInput,
                    prompt: Text(customResizeKind == .percentage ? "50" : "1920")
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($isCustomFieldFocused)
                .onSubmit {
                    guard let option = validCustomOption else { return }
                    onApply(option)
                }

                Button(L10n.tr("common.apply", fallback: "应用")) {
                    guard let option = validCustomOption else { return }
                    onApply(option)
                }
                .buttonStyle(.borderedProminent)
                .disabled(validCustomOption == nil || isRecompressing)
            }
        }
        .controlSize(.regular)
        .padding(14)
        .frame(width: 296)
        .onAppear {
            DispatchQueue.main.async {
                isCustomFieldFocused = true
            }
        }
    }

    @ViewBuilder
    private var previewSummary: some View {
        if let uniformOriginalSize, let uniformCurrentSize {
            HStack(spacing: 4) {
                Text(uniformCurrentSize.compactDisplayText)
                    .foregroundStyle(.secondary)
                Text("→")
                    .foregroundStyle(.tertiary)
                if let finalSize = validCustomOption?.targetSize(for: uniformOriginalSize) {
                    Text(finalSize.compactDisplayText)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                } else if parsedCustomValue != nil {
                    Text(L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸"))
                        .foregroundStyle(.secondary)
                } else if !trimmedCustomInput.isEmpty {
                    Text(L10n.tr("resize.invalidValue", fallback: "无效数值"))
                        .foregroundStyle(.secondary)
                } else {
                    Text("—")
                        .foregroundStyle(.tertiary)
                }
            }
        } else if validCustomOption != nil {
            Text(applicableCount == items.count
                ? L10n.fmt("resize.batch.allCount", fallback: "全部 %lld 张", applicableCount)
                : L10n.fmt("resize.batch.applicableCount", fallback: "适用 %lld/%lld 张", applicableCount, items.count))
                .fontWeight(.medium)
                .foregroundStyle(.primary)
        } else if parsedCustomValue != nil {
            Text(L10n.tr("resize.largerThanOriginal", fallback: "大于原尺寸"))
                .foregroundStyle(.secondary)
        } else if !trimmedCustomInput.isEmpty {
            Text(L10n.tr("resize.invalidValue", fallback: "无效数值"))
                .foregroundStyle(.secondary)
        } else {
            Text("—")
                .foregroundStyle(.tertiary)
        }
    }
}

private struct ResizePresetButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? .white : .primary)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.clear : Color.primary.opacity(0.11),
                        lineWidth: 0.7
                    )
            }
            .opacity(isEnabled ? 1 : 0.44)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isSelected {
            return isPressed ? SwissOptics.accent.opacity(0.84) : SwissOptics.accent
        }
        return isPressed ? Color.primary.opacity(0.12) : Color.primary.opacity(0.055)
    }
}

private struct InspectorSegmentedActionButton: NSViewRepresentable {
    let title: String
    let symbolName: String
    let isSelected: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isSelected: isSelected, action: action)
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: [title],
            trackingMode: .selectAny,
            target: context.coordinator,
            action: #selector(Coordinator.clicked(_:))
        )
        control.segmentStyle = .automatic
        control.controlSize = .large
        configure(control)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.isSelected = isSelected
        context.coordinator.action = action
        control.controlSize = .large
        configure(control)
    }

    private func configure(_ control: NSSegmentedControl) {
        control.setLabel(title, forSegment: 0)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            control.setImage(image.withSymbolConfiguration(symbolConfig), forSegment: 0)
            control.setImageScaling(.scaleProportionallyDown, forSegment: 0)
        }
        control.setSelected(isSelected, forSegment: 0)
        control.sizeToFit()
    }

    final class Coordinator: NSObject {
        var isSelected: Bool
        var action: () -> Void

        init(isSelected: Bool, action: @escaping () -> Void) {
            self.isSelected = isSelected
            self.action = action
        }

        @objc func clicked(_ sender: NSSegmentedControl) {
            sender.setSelected(isSelected, forSegment: 0)
            action()
        }
    }
}

private struct WeakCanvas {
    weak var value: InspectorCanvasView?
}

struct ViewportState {
    let magnification: CGFloat
    let centerX: CGFloat
    let centerY: CGFloat
}

struct SynchronizedImageCanvas: NSViewRepresentable {
    let itemID: UUID
    let url: URL
    let displaySize: NSSize?
    let background: InspectorBackground
    let isSelected: Bool
    var isHDR: Bool = false
    let group: SynchronizedViewportGroup
    let onSelect: () -> Void

    func makeNSView(context: Context) -> InspectorCanvasView {
        let view = InspectorCanvasView()
        view.viewportGroup = group
        view.update(
            itemID: itemID,
            url: url,
            displaySize: displaySize,
            background: background,
            isSelected: isSelected,
            isHDR: isHDR,
            onSelect: onSelect
        )
        group.register(view)
        return view
    }

    func updateNSView(_ nsView: InspectorCanvasView, context: Context) {
        nsView.viewportGroup = group
        nsView.update(
            itemID: itemID,
            url: url,
            displaySize: displaySize,
            background: background,
            isSelected: isSelected,
            isHDR: isHDR,
            onSelect: onSelect
        )
    }

    static func dismantleNSView(_ nsView: InspectorCanvasView, coordinator: ()) {
        nsView.viewportGroup?.unregister(nsView)
    }
}

final class InspectorCenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        guard let documentView else { return super.constrainBoundsRect(proposedBounds) }
        let document = documentView.frame
        var constrained = proposedBounds

        if document.width <= proposedBounds.width {
            constrained.origin.x = document.midX - proposedBounds.width / 2
        } else {
            constrained.origin.x = min(
                max(proposedBounds.origin.x, document.minX),
                document.maxX - proposedBounds.width
            )
        }
        if document.height <= proposedBounds.height {
            constrained.origin.y = document.midY - proposedBounds.height / 2
        } else {
            constrained.origin.y = min(
                max(proposedBounds.origin.y, document.minY),
                document.maxY - proposedBounds.height
            )
        }
        return constrained
    }
}

final class InspectorZoomScrollView: NSScrollView {
    var onScrollZoom: ((NSEvent) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        onScrollZoom?(event)
    }
}

final class InspectorCanvasView: NSView {
    private let scrollView = InspectorZoomScrollView()
    private let clipView = InspectorCenteringClipView()
    private let imageView = InspectorImageDocumentView()
    private var observedItemID: UUID?
    private var observedURL: URL?
    private var observedDisplaySize: NSSize?
    private var observedIsHDR = false
    private var decodeGeneration = 0
    private var backgroundMode: InspectorBackground = .transparent {
        didSet {
            if oldValue != backgroundMode {
                needsDisplay = true
            }
        }
    }
    private var panStartWindowPoint: NSPoint?
    private var panStartViewportState: ViewportState?
    private var lastViewportSize = NSSize.zero
    private var suppressViewportReporting = false
    weak var viewportGroup: SynchronizedViewportGroup?
    private var boundsObserver: NSObjectProtocol?
    private var magnifyObserver: NSObjectProtocol?

    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        scrollView.wantsLayer = true
        scrollView.clipsToBounds = true
        clipView.clipsToBounds = true
        clipView.drawsBackground = false
        scrollView.contentView = clipView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.25
        scrollView.maxMagnification = 8
        scrollView.documentView = imageView
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.onScrollZoom = { [weak self] event in
            self?.zoom(with: event)
        }
        imageView.onPanBegan = { [weak self] event in
            self?.beginPanning(with: event)
        }
        imageView.onPanChanged = { [weak self] event in
            self?.continuePanning(with: event)
        }
        imageView.onPanEnded = { [weak self] in
            self?.endPanning()
        }
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // Keep these callbacks synchronous: applying a peer viewport emits more
        // bounds notifications while the group's recursion guard is active.
        boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.suppressViewportReporting else { return }
                self.viewportGroup?.didScroll(self)
            }
        }
        magnifyObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.didEndLiveMagnifyNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.suppressViewportReporting else { return }
                self.viewportGroup?.didScroll(self)
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let boundsObserver { NotificationCenter.default.removeObserver(boundsObserver) }
        if let magnifyObserver { NotificationCenter.default.removeObserver(magnifyObserver) }
    }

    override func layout() {
        suppressViewportReporting = true
        super.layout()
        suppressViewportReporting = false
        guard lastViewportSize != bounds.size else { return }
        let wasEmpty = lastViewportSize == .zero
        lastViewportSize = bounds.size
        if wasEmpty, bounds.width > 0, bounds.height > 0 {
            if let viewportGroup {
                viewportGroup.reapply(to: self)
            } else {
                constrainViewport()
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let viewportGroup = self.viewportGroup {
                viewportGroup.reapply(to: self)
            } else {
                self.constrainViewport()
            }
        }
    }

    override func updateLayer() {
        guard let layer else { return }
        switch backgroundMode {
        case .transparent:
            layer.backgroundColor = nil
        case .black:
            layer.backgroundColor = NSColor.black.cgColor
        case .white:
            layer.backgroundColor = NSColor.white.cgColor
        }
    }

    func update(
        itemID: UUID? = nil,
        url: URL,
        displaySize: NSSize?,
        background: InspectorBackground,
        isSelected: Bool,
        isHDR: Bool = false,
        onSelect: @escaping () -> Void
    ) {
        backgroundMode = background
        imageView.isSelectedCandidate = isSelected
        imageView.onSelect = onSelect
        let hadPreviousURL = observedURL != nil
        let isSameItem = itemID != nil && observedItemID == itemID
        let urlChanged = observedURL != url
        let sizeChanged = observedDisplaySize != displaySize
        let hdrChanged = observedIsHDR != isHDR
        guard urlChanged || sizeChanged || hdrChanged || observedItemID != itemID else {
            return
        }
        observedItemID = itemID
        observedURL = url
        observedDisplaySize = displaySize
        observedIsHDR = isHDR
        suppressViewportReporting = true
        var resolvedPixelSize: NSSize?
        if urlChanged || hdrChanged {
            decodeGeneration &+= 1
            let generation = decodeGeneration
            if let cached = InspectorImageCache.shared.cachedImage(for: url, isHDR: isHDR) {
                imageView.isHDR = isHDR
                imageView.cgImage = cached
                resolvedPixelSize = NSSize(width: cached.width, height: cached.height)
            } else {
                // Retain the previous image only when recompressing the same item so updating the
                // candidate URL never flashes blank, while switching to another item clears stale pixels.
                if !(isSameItem && hadPreviousURL) {
                    imageView.isHDR = isHDR
                    imageView.cgImage = nil
                }
                if displaySize == nil, let header = ImageHeaderInspector.inspect(url) {
                    resolvedPixelSize = NSSize(
                        width: header.pixelSize.width,
                        height: header.pixelSize.height
                    )
                }
                InspectorImageCache.decodeQueue.async { [weak self] in
                    let decoded = InspectorImageCache.shared.loadImage(for: url, isHDR: isHDR)
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard let self,
                                  self.decodeGeneration == generation,
                                  self.observedURL == url,
                                  self.observedIsHDR == isHDR else { return }
                            self.imageView.isHDR = isHDR
                            self.imageView.cgImage = decoded
                            if self.observedDisplaySize == nil,
                               let decoded,
                               self.imageView.frame.size != NSSize(
                                   width: decoded.width,
                                   height: decoded.height
                               ) {
                                self.suppressViewportReporting = true
                                self.imageView.frame = NSRect(
                                    origin: .zero,
                                    size: NSSize(width: decoded.width, height: decoded.height)
                                )
                                self.suppressViewportReporting = false
                                self.needsLayout = true
                                self.viewportGroup?.reapply(to: self)
                            }
                        }
                    }
                }
            }
        }
        let targetSize = displaySize ?? resolvedPixelSize ?? imageView.imagePixelSize ?? .zero
        if imageView.frame.size != targetSize {
            imageView.frame = NSRect(origin: .zero, size: targetSize)
        }
        suppressViewportReporting = false
        needsLayout = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.viewportGroup?.reapply(to: self)
        }
    }

    var viewportState: ViewportState {
        let documentBounds = imageView.bounds
        let visible = clipView.bounds
        return ViewportState(
            magnification: scrollView.magnification,
            centerX: documentBounds.width > 0
                ? min(1, max(0, visible.midX / documentBounds.width)) : 0.5,
            centerY: documentBounds.height > 0
                ? min(1, max(0, visible.midY / documentBounds.height)) : 0.5
        )
    }

    var fitMagnification: CGFloat {
        guard imageView.bounds.width > 0, imageView.bounds.height > 0 else { return 1 }
        let content = scrollView.contentSize
        return min(
            1,
            max(0.25, min(content.width / imageView.bounds.width, content.height / imageView.bounds.height))
        )
    }

    func apply(_ state: ViewportState) {
        guard imageView.bounds.width > 0, imageView.bounds.height > 0 else { return }
        suppressViewportReporting = true
        defer { suppressViewportReporting = false }
        let magnification = min(
            scrollView.maxMagnification,
            max(scrollView.minMagnification, state.magnification)
        )
        if abs(scrollView.magnification - magnification) > 0.0001 {
            scrollView.setMagnification(magnification, centeredAt: NSPoint(
                x: imageView.bounds.midX,
                y: imageView.bounds.midY
            ))
        }
        scrollView.layoutSubtreeIfNeeded()
        var proposed = clipView.bounds
        guard proposed.width > 0, proposed.height > 0 else { return }
        proposed.origin = NSPoint(
            x: imageView.bounds.width * min(1, max(0, state.centerX)) - proposed.width / 2,
            y: imageView.bounds.height * min(1, max(0, state.centerY)) - proposed.height / 2
        )
        let constrained = clipView.constrainBoundsRect(proposed)
        clipView.scroll(to: alignedScrollOrigin(for: constrained))
        scrollView.reflectScrolledClipView(clipView)
    }

    private func zoom(with event: NSEvent) {
        guard imageView.bounds.width > 0,
              imageView.bounds.height > 0,
              event.momentumPhase.isEmpty,
              event.scrollingDeltaY != 0 else { return }
        let boundedDelta = min(20, max(-20, event.scrollingDeltaY))
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.018 : 0.12
        let target = min(
            scrollView.maxMagnification,
            max(
                scrollView.minMagnification,
                scrollView.magnification * exp(boundedDelta * sensitivity)
            )
        )
        guard abs(target - scrollView.magnification) > 0.0001 else { return }
        let visible = clipView.bounds
        let cursor = imageView.convert(event.locationInWindow, from: nil)
        let cursorIsInsideImage = imageView.bounds.contains(cursor)
        let anchor = cursorIsInsideImage
            ? cursor
            : NSPoint(x: visible.midX, y: visible.midY)
        let fractionX = cursorIsInsideImage && visible.width > 0
            ? min(1, max(0, (anchor.x - visible.minX) / visible.width))
            : 0.5
        let fractionY = cursorIsInsideImage && visible.height > 0
            ? min(1, max(0, (anchor.y - visible.minY) / visible.height))
            : 0.5
        let scale = scrollView.magnification / target
        let newVisibleSize = NSSize(
            width: visible.width * scale,
            height: visible.height * scale
        )
        let proposed = ViewportState(
            magnification: target,
            centerX: (anchor.x + (0.5 - fractionX) * newVisibleSize.width) / imageView.bounds.width,
            centerY: (anchor.y + (0.5 - fractionY) * newVisibleSize.height) / imageView.bounds.height
        )
        if let viewportGroup {
            viewportGroup.setViewport(proposed, from: self)
        } else {
            apply(proposed)
        }
    }

    private func beginPanning(with event: NSEvent) {
        panStartWindowPoint = event.locationInWindow
        panStartViewportState = viewportState
        NSCursor.closedHand.set()
    }

    private func continuePanning(with event: NSEvent) {
        guard let start = panStartWindowPoint,
              let startState = panStartViewportState,
              imageView.bounds.width > 0,
              imageView.bounds.height > 0 else { return }
        viewportGroup?.setPanning(true)
        let scale = max(startState.magnification, 0.0001)
        let deltaX = (event.locationInWindow.x - start.x) / scale
        let deltaY = (event.locationInWindow.y - start.y) / scale
        let proposed = ViewportState(
            magnification: startState.magnification,
            centerX: startState.centerX - deltaX / imageView.bounds.width,
            centerY: startState.centerY + deltaY / imageView.bounds.height
        )
        if let viewportGroup {
            viewportGroup.setViewport(proposed, from: self)
        } else {
            apply(proposed)
        }
    }

    private func endPanning() {
        panStartWindowPoint = nil
        panStartViewportState = nil
        viewportGroup?.setPanning(false)
        NSCursor.openHand.set()
    }

    private func constrainViewport() {
        guard clipView.bounds.width > 0, clipView.bounds.height > 0 else { return }
        let constrained = clipView.constrainBoundsRect(clipView.bounds)
        let aligned = alignedScrollOrigin(for: constrained)
        guard aligned != clipView.bounds.origin else { return }
        clipView.scroll(to: aligned)
        scrollView.reflectScrolledClipView(clipView)
    }

    private func alignedScrollOrigin(for constrained: NSRect) -> NSPoint {
        guard let backingScale = window?.backingScaleFactor,
              backingScale > 0,
              scrollView.magnification > 0 else {
            return constrained.origin
        }
        let pixelStep = backingScale * scrollView.magnification
        let document = imageView.frame
        func align(
            _ value: CGFloat,
            documentMin: CGFloat,
            documentMax: CGFloat,
            viewportLength: CGFloat
        ) -> CGFloat {
            let rounded = (value * pixelStep).rounded() / pixelStep
            if documentMax - documentMin <= viewportLength {
                return rounded
            }
            return min(max(rounded, documentMin), documentMax - viewportLength)
        }
        return NSPoint(
            x: align(
                constrained.origin.x,
                documentMin: document.minX,
                documentMax: document.maxX,
                viewportLength: constrained.width
            ),
            y: align(
                constrained.origin.y,
                documentMin: document.minY,
                documentMax: document.maxY,
                viewportLength: constrained.height
            )
        )
    }

    private static func decodedCGImage(_ url: URL, isHDR: Bool = false) -> CGImage? {
        InspectorImageCache.shared.loadImage(for: url, isHDR: isHDR)
    }
}

enum InspectorParameterSummary {
    static func text(
        level: QualityLevel,
        format: LitheImageFormat?
    ) -> String {
        let parameters = level.parameters
        let reference = Int((parameters.referenceSSIM * 100).rounded())
        switch format {
        case .jpeg:
            return L10n.fmt("inspector.param.jpeg", fallback: "JPEG · Jpegli Q%lld · SSIM 参考 %lld", parameters.jpegQualityPercent, reference)
        case .png:
            return L10n.fmt("inspector.param.png", fallback: "PNG · 调色板压缩 · 质量参考 %lld/100", reference)
        case .webp:
            return L10n.fmt("inspector.param.webp", fallback: "WebP · Q%lld · SSIM 参考 %lld", level.webpQualityPercent, reference)
        case .heic:
            return L10n.fmt("inspector.param.heic", fallback: "HEIC · Q%lld · SSIM 参考 %lld", level.heicQualityPercent, reference)
        case .avif:
            return L10n.fmt("inspector.param.avif", fallback: "AVIF · Q%lld · SSIM 参考 %lld", level.avifQualityPercent, reference)
        case .tiff:
            return L10n.fmt("inspector.param.tiff", fallback: "TIFF · 无损压缩 · SSIM 参考 %lld", reference)
        case .bmp:
            return L10n.fmt("inspector.param.bmp", fallback: "BMP · 无压缩", reference)
        case nil:
            return L10n.fmt("inspector.param.default", fallback: "SSIM 参考 %lld", reference)
        }
    }
}

final class InspectorImageCache: @unchecked Sendable {
    static let shared = InspectorImageCache()
    static let decodeQueue = DispatchQueue(
        label: "com.lithe.inspector.decode",
        qos: .userInitiated,
        attributes: .concurrent
    )

    static func recommendedCacheCostLimit(
        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) -> Int {
        let minLimit: UInt64 = 256 * 1_024 * 1_024
        let maxLimit: UInt64 = 1_024 * 1_024 * 1_024
        let scaled = physicalMemory / 16
        return Int(min(maxLimit, max(minLimit, scaled)))
    }

    static func isImmutableSessionURL(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard name.hasPrefix("source.") || name.hasPrefix("candidate-") else {
            return false
        }
        return url.pathComponents.contains { $0.hasPrefix("session-") }
    }

    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = InspectorImageCache.recommendedCacheCostLimit()
        cache.countLimit = 24
        return cache
    }()

    private let prefetchQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.lithe.inspector.prefetch"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    var totalCostLimit: Int { cache.totalCostLimit }

    func cachedImage(for url: URL, isHDR: Bool = false) -> CGImage? {
        guard let key = cacheKey(for: url, isHDR: isHDR) else { return nil }
        return cache.object(forKey: key)
    }

    func loadImage(for url: URL, isHDR: Bool = false) -> CGImage? {
        let key = cacheKey(for: url, isHDR: isHDR)
        if let key, let cached = cache.object(forKey: key) {
            return cached
        }
        guard let decoded = Self.decodeForDisplay(url, isHDR: isHDR) else { return nil }
        if let key {
            let cost = max(1, decoded.bytesPerRow * decoded.height)
            cache.setObject(decoded, forKey: key, cost: cost)
        }
        return decoded
    }

    func prefetch(_ entries: [(url: URL, isHDR: Bool)]) {
        prefetchQueue.cancelAllOperations()
        guard !entries.isEmpty else { return }
        let operation = BlockOperation()
        operation.qualityOfService = .utility
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let self, let operation else { return }
            for entry in entries {
                if operation.isCancelled { return }
                if self.cachedImage(for: entry.url, isHDR: entry.isHDR) != nil {
                    continue
                }
                _ = self.loadImage(for: entry.url, isHDR: entry.isHDR)
            }
        }
        prefetchQueue.addOperation(operation)
    }

    func cancelPrefetch() {
        prefetchQueue.cancelAllOperations()
    }

    func removeAll() {
        prefetchQueue.cancelAllOperations()
        cache.removeAllObjects()
    }

    func cacheKey(for url: URL, isHDR: Bool) -> NSString? {
        let mode = isHDR ? "hdr" : "sdr"
        if Self.isImmutableSessionURL(url) {
            return "\(url.path)|\(mode)" as NSString
        }
        guard let values = try? url.resourceValues(forKeys: [
            .fileSizeKey,
            .contentModificationDateKey,
        ]) else {
            return "\(url.path)|\(mode)" as NSString
        }
        let size = values.fileSize ?? 0
        let mtime = values.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0
        return "\(url.path)|\(size)|\(mtime)|\(mode)" as NSString
    }

    private static func decodeForDisplay(_ url: URL, isHDR: Bool) -> CGImage? {
        if isHDR, let hdrImage = decodeHDRForDisplay(url) {
            return hdrImage
        }
        return decodeSDRForDisplay(url)
    }

    private static func decodeSDRForDisplay(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let rawImage = CGImageSourceCreateImageAtIndex(source, 0, [
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceShouldAllowFloat: false,
              ] as CFDictionary) else {
            return nil
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientationValue = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        guard orientationValue != 1,
              let orientation = CGImagePropertyOrientation(rawValue: UInt32(orientationValue)) else {
            return rawImage
        }
        let ciImage = CIImage(cgImage: rawImage).oriented(orientation)
        let targetColorSpace: CGColorSpace = {
            if let space = DecodedImage.effectiveColorSpace(for: rawImage),
               space.model == .rgb,
               space.supportsOutput,
               let icc = space.copyICCData() as Data?, !icc.isEmpty {
                return space
            }
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }()
        return SharedCIContext.standard.createCGImage(
            ciImage,
            from: ciImage.extent,
            format: .RGBA8,
            colorSpace: targetColorSpace
        ) ?? rawImage
    }

    private static func decodeHDRForDisplay(_ url: URL) -> CGImage? {
        // Always decode both source and candidate HDR images through the same 16-bit float
        // extendedLinearDisplayP3 pipeline so left and right columns render identical EDR
        // highlights regardless of EXIF orientation or gain-map container type.
        if let ciImage = CIImage(
            contentsOf: url,
            options: [
                .expandToHDR: true,
                .applyOrientationProperty: true,
            ]
        ),
           let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) {
            if let rendered = SharedCIContext.standard.createCGImage(
                ciImage,
                from: ciImage.extent,
                format: .RGBAh,
                colorSpace: colorSpace
            ) {
                if #available(macOS 15, *),
                   ciImage.contentHeadroom > 1.0,
                   rendered.contentHeadroom <= 1.0,
                   let tagged = CGImageCreateCopyWithContentHeadroom(ciImage.contentHeadroom, rendered) {
                    return tagged
                }
                return rendered
            }
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientationValue = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        if let hdrImage = CGImageSourceCreateImageAtIndex(source, 0, [
            kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR,
            kCGImageSourceShouldAllowFloat: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary) {
            if orientationValue != 1,
               let orientation = CGImagePropertyOrientation(rawValue: UInt32(orientationValue)),
               let colorSpace = hdrImage.colorSpace ?? CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) {
                let oriented = CIImage(cgImage: hdrImage).oriented(orientation)
                if let rendered = SharedCIContext.standard.createCGImage(
                    oriented,
                    from: oriented.extent,
                    format: .RGBAh,
                    colorSpace: colorSpace
                ) {
                    if #available(macOS 15, *),
                       hdrImage.contentHeadroom > 1.0,
                       rendered.contentHeadroom <= 1.0,
                       let tagged = CGImageCreateCopyWithContentHeadroom(hdrImage.contentHeadroom, rendered) {
                        return tagged
                    }
                    return rendered
                }
            }
            return hdrImage
        }
        return nil
    }
}

final class InspectorImageDocumentView: NSView {
    var cgImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var isHDR = false {
        didSet {
            if oldValue != isHDR {
                needsDisplay = true
            }
        }
    }
    var imagePixelSize: NSSize? {
        cgImage.map { NSSize(width: $0.width, height: $0.height) }
    }
    var isSelectedCandidate = false
    var onSelect: (() -> Void)?
    var onPanBegan: ((NSEvent) -> Void)?
    var onPanChanged: ((NSEvent) -> Void)?
    var onPanEnded: (() -> Void)?
    private var mouseDownWindowPoint: NSPoint?
    private var didDrag = false

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.contents = cgImage
        layer.contentsGravity = .resize
        layer.contentsScale = window?.backingScaleFactor ?? 2
        layer.minificationFilter = .trilinear
        layer.magnificationFilter = .linear
        layer.isOpaque = false
        layer.backgroundColor = nil
        layer.allowsEdgeAntialiasing = false
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            layer.preferredDynamicRange = isHDR ? .high : .standard
        } else {
            layer.wantsExtendedDynamicRangeContent = isHDR
        }
        #else
        layer.wantsExtendedDynamicRangeContent = isHDR
        #endif
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownWindowPoint = event.locationInWindow
        didDrag = false
        onPanBegan?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        if let start = mouseDownWindowPoint {
            let dx = event.locationInWindow.x - start.x
            let dy = event.locationInWindow.y - start.y
            if hypot(dx, dy) >= 3 { didDrag = true }
        }
        guard didDrag else { return }
        onPanChanged?(event)
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag { onSelect?() }
        onPanEnded?()
        mouseDownWindowPoint = nil
        didDrag = false
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }
}

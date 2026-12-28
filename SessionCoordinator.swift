import AppKit
import Foundation

private struct InitialCompressionJob: Sendable {
    let itemID: UUID
    let requestID: UUID
    let sourceURL: URL
    let automaticTrashEnabled: Bool
    let destinationDirectory: URL?
    let preferences: CompressionPreferences
}

private struct TrashCandidate: Sendable {
    let itemID: UUID
    let sourceURL: URL
    let snapshotURL: URL
    let publishedURL: URL
    let publishedFingerprint: PublishedFingerprint
}

private struct AuditedTrashMove: Sendable {
    let itemIDs: [UUID]
    let recordItemID: UUID
    let originalURL: URL
    let trashedURL: URL
}

private struct TrashRecycleAudit: Sendable {
    let accepted: [AuditedTrashMove]
    let unresolved: [AuditedTrashMove]
    let restoredChangedFiles: Int
}

private final class BatchEngineRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var engines: [UUID: CompressionEngine] = [:]
    private var cancelledAll = false
    private var cancelledItems: Set<UUID> = []

    func register(_ engine: CompressionEngine, for itemID: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelledAll, !cancelledItems.contains(itemID) else { return false }
        engines[itemID] = engine
        return true
    }

    func unregister(itemID: UUID, engine: CompressionEngine) {
        lock.lock()
        if engines[itemID] === engine {
            engines.removeValue(forKey: itemID)
        }
        cancelledItems.remove(itemID)
        lock.unlock()
    }

    func cancel(itemID: UUID) {
        lock.lock()
        cancelledItems.insert(itemID)
        let engine = engines[itemID]
        lock.unlock()
        engine?.cancel()
    }

    func cancelAll() {
        lock.lock()
        cancelledAll = true
        let active = Array(engines.values)
        lock.unlock()
        for engine in active {
            engine.cancel()
        }
    }
}

private final class IndexedClipboardResults: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [ClipboardBatchResult?]

    init(count: Int) {
        slots = Array(repeating: nil, count: count)
    }

    func set(_ value: ClipboardBatchResult, at index: Int) {
        lock.lock()
        slots[index] = value
        lock.unlock()
    }

    func compactResults() -> [ClipboardBatchResult] {
        lock.lock()
        defer { lock.unlock() }
        return slots.compactMap { $0 }
    }
}

@MainActor
final class SessionCoordinator: @unchecked Sendable {
    let model = SessionModel()
    nonisolated let fileStore: SessionFileStore
    nonisolated let compressionEngine: CompressionEngine
    nonisolated let worker = DispatchQueue(label: "com.lithe.worker", qos: .userInitiated)
    nonisolated let generationGate = GenerationCommitGate()
    nonisolated let cancellationState = SessionCancellationState()
    private nonisolated let batchEngines = BatchEngineRegistry()
    private nonisolated let publishLock = NSLock()

    private lazy var panelController = ResultPanelController(
        model: model,
        actions: makeResultActions()
    )
    private var inspectorController: InspectorWindowController?
    private var autoCloseTimer: Timer?
    private var pendingBatchCount = 0
    private var activeRecompressionCount = 0
    private var needsClipboardRefreshAfterRecompression = false
    private var activeTrashCount = 0
    private var trashInFlightSourceURLs: Set<URL> = []
    private let onOpenSettings: (() -> Void)?
    private let onOpenAbout: (() -> Void)?

    var hasActiveSession: Bool {
        (!model.items.isEmpty || !model.zipItems.isEmpty || !model.trashRecords.isEmpty)
            && !model.isClosing
    }

    var hasInFlightWork: Bool {
        model.isBusy
    }

    init(
        fileStore: SessionFileStore? = nil,
        compressionEngine: CompressionEngine = CompressionEngine(),
        onOpenSettings: (() -> Void)? = nil,
        onOpenAbout: (() -> Void)? = nil
    ) throws {
        self.fileStore = try fileStore ?? SessionFileStore()
        self.compressionEngine = compressionEngine
        self.onOpenSettings = onOpenSettings
        self.onOpenAbout = onOpenAbout
    }

    func setSettingsWindowOpen(_ open: Bool) {
        setActivity(.settings, active: open)
    }

    func setImportantUpdateWindowOpen(_ open: Bool) {
        setActivity(.updatePrompt, active: open)
    }

    func receive(urls: [URL]) {
        guard !model.isClosing else { return }
        panelController.refreshScreenForNewInvocation()
        var seen: Set<URL> = []
        let supported = urls.compactMap { url -> URL? in
            let standardized = url.standardizedFileURL
            guard Self.isSupportedRegularImage(standardized),
                  seen.insert(standardized).inserted else { return nil }
            return standardized
        }
        guard !supported.isEmpty else {
            model.bannerMessage = L10n.tr("session.banner.supportedFormatsOnly", fallback: "仅支持本地静态 JPG、PNG、WebP、HEIC、AVIF、TIFF 和 BMP 文件")
            model.bannerUndoAction = nil
            showPanel()
            resetAutoCloseTimer()
            return
        }
        enqueueCompression(
            urls: supported,
            animateOverlay: true,
            bannerMessage: nil
        )
    }

    func receiveDropped(urls: [URL]) {
        guard !model.isClosing, !urls.isEmpty else { return }
        let existingPublishedURLs = Set(model.items.compactMap(\.publishedURL))
        let classification = PanelDropIntakePolicy.classify(
            urls: urls,
            existingPublishedURLs: existingPublishedURLs,
            isSupportedImage: Self.isSupportedRegularImage
        )
        guard !classification.compressibleURLs.isEmpty else {
            if let message = classification.bannerMessage {
                model.bannerMessage = message
                model.bannerUndoAction = nil
            }
            showPanel()
            resetAutoCloseTimer()
            return
        }
        enqueueCompression(
            urls: classification.compressibleURLs,
            animateOverlay: false,
            bannerMessage: classification.bannerMessage
        )
        panelController.triggerDropOpticalBurst()
    }

    private func enqueueCompression(
        urls: [URL],
        animateOverlay: Bool,
        bannerMessage: String?
    ) {
        do {
            try fileStore.ensureTemporaryCapacity(for: urls)
        } catch {
            model.bannerMessage = error.localizedDescription
            model.bannerUndoAction = nil
            showPanel()
            resetAutoCloseTimer()
            return
        }

        let requestID = UUID()
        let automaticTrash = UserDefaults.standard.bool(forKey: LitheDefaults.autoTrashOriginals)
        let destinationDirectory = fixedDestinationDirectory()
        let preferences = LitheDefaults.compressionPreferences()
        let newItems = urls.map {
            SessionItem(
                requestID: requestID,
                sourceURL: $0,
                automaticTrashEnabled: automaticTrash
            )
        }
        if animateOverlay {
            model.beginCompressionPresentation(for: newItems)
        } else {
            model.suppressCompressionPresentation()
            panelController.dismissCompressionAnimation()
        }
        model.append(newItems)
        model.bannerMessage = bannerMessage
        model.bannerUndoAction = nil
        pendingBatchCount += 1
        model.activities.insert(.processing)
        showPanel()
        autoCloseTimer?.invalidate()

        let jobs = newItems.map {
            InitialCompressionJob(
                itemID: $0.id,
                requestID: requestID,
                sourceURL: $0.sourceURL,
                automaticTrashEnabled: $0.automaticTrashEnabled,
                destinationDirectory: destinationDirectory,
                preferences: preferences
            )
        }
        worker.async { [weak self] in
            self?.processBatch(jobs, requestID: requestID)
        }
        let thumbnailTargets = newItems.map { ($0.id, $0.sourceURL) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for (itemID, sourceURL) in thumbnailTargets {
                guard let image = ImageThumbnailLoader.makeThumbnail(for: sourceURL) else { continue }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let item = self?.model.item(id: itemID),
                              item.thumbnail == nil else { return }
                        item.thumbnail = image
                    }
                }
            }
        }
    }

    func prepareForTermination() {
        autoCloseTimer?.invalidate()
        cancellationState.cancel()
        generationGate.cancelAll()
        batchEngines.cancelAll()
        compressionEngine.cancel()
        fileStore.cleanup()
    }

    private nonisolated func processBatch(_ jobs: [InitialCompressionJob], requestID: UUID) {
        let clipboardResults = IndexedClipboardResults(count: jobs.count)
        if jobs.count <= 1 {
            if let job = jobs.first {
                processSingleBatchJob(job, index: 0, clipboardResults: clipboardResults)
            }
        } else {
            let maxConcurrent = min(3, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
            let semaphore = DispatchSemaphore(value: maxConcurrent)
            let group = DispatchGroup()
            let concurrentQueue = DispatchQueue.global(qos: .userInitiated)
            for (index, job) in jobs.enumerated() {
                if cancellationState.isCancelled { break }
                semaphore.wait()
                if cancellationState.isCancelled {
                    semaphore.signal()
                    break
                }
                group.enter()
                concurrentQueue.async { [weak self] in
                    defer {
                        semaphore.signal()
                        group.leave()
                    }
                    self?.processSingleBatchJob(
                        job,
                        index: index,
                        clipboardResults: clipboardResults
                    )
                }
            }
            group.wait()
        }
        let finalClipboardResults = clipboardResults.compactResults()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.finishBatch(
                    requestID: requestID,
                    clipboardURLs: ClipboardBatchPolicy.URLs(for: finalClipboardResults)
                )
            }
        }
    }

    private nonisolated func processSingleBatchJob(
        _ job: InitialCompressionJob,
        index: Int,
        clipboardResults: IndexedClipboardResults
    ) {
        guard !cancellationState.isCancelled else { return }
        let generation: Int = DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                guard let item = self.model.item(id: job.itemID) else { return -1 }
                item.status = .processing
                let generation = self.generationGate.begin(itemID: job.itemID)
                item.generation = generation
                return generation
            }
        }
        guard generation >= 0 else { return }

        let jobEngine = CompressionEngine(
            toolRunner: ToolRunner(toolsDirectory: compressionEngine.toolRunner.resolvedToolsDirectory)
        )
        guard batchEngines.register(jobEngine, for: job.itemID) else { return }
        defer { batchEngines.unregister(itemID: job.itemID, engine: jobEngine) }

        do {
            let snapshot = try fileStore.createSnapshot(
                sourceURL: job.sourceURL,
                itemID: job.itemID
            )
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let item = self.model.item(id: job.itemID),
                          item.generation == generation else { return }
                    item.snapshotURL = snapshot
                }
            }
            let result = try jobEngine.compress(
                snapshotURL: snapshot,
                itemID: job.itemID,
                generation: generation,
                preset: .balanced,
                preferences: job.preferences,
                fileStore: fileStore
            )
            if let selected = result.selectedCandidate {
                guard !cancellationState.isCancelled,
                      let publication = try generationGate.commitIfCurrent(
                        itemID: job.itemID,
                        generation: generation,
                        {
                            self.publishLock.lock()
                            defer { self.publishLock.unlock() }
                            return try self.fileStore.publishInitial(
                                candidateURL: selected.url,
                                sourceURL: job.sourceURL,
                                format: selected.format,
                                fixedDestinationDirectory: job.destinationDirectory
                            )
                        }
                      ) else { return }
                clipboardResults.set(.ready(publication.0), at: index)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.applyInitialResult(
                            itemID: job.itemID,
                            generation: generation,
                            snapshot: snapshot,
                            result: result,
                            publishedURL: publication.0,
                            fingerprint: publication.1
                        )
                        if job.automaticTrashEnabled {
                            self.trashOriginals(itemIDs: [job.itemID], automatic: true)
                        }
                    }
                }
            } else if result.needsFormatConversion {
                clipboardResults.set(.noBenefit(job.sourceURL), at: index)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.applyNeedsFormatConversion(
                            itemID: job.itemID,
                            generation: generation,
                            snapshot: snapshot,
                            result: result
                        )
                    }
                }
            } else {
                clipboardResults.set(.noBenefit(job.sourceURL), at: index)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.applyNoBenefit(
                            itemID: job.itemID,
                            generation: generation,
                            snapshot: snapshot,
                            result: result
                        )
                    }
                }
            }
        } catch {
            clipboardResults.set(.failed, at: index)
            let itemStatus: SessionItemStatus
            if let engineError = error as? CompressionEngineError, engineError.isUnsupportedInput {
                itemStatus = .unsupported(engineError.localizedDescription)
            } else {
                itemStatus = .failed(error.localizedDescription)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let item = self.model.item(id: job.itemID),
                          item.generation == generation else { return }
                    item.status = itemStatus
                }
            }
        }
    }

    private func applyInitialResult(
        itemID: UUID,
        generation: Int,
        snapshot: URL,
        result: CompressionResult,
        publishedURL: URL,
        fingerprint: PublishedFingerprint
    ) {
        guard let item = model.item(id: itemID) else { return }
        item.applyIfCurrent(generation: generation) {
            item.snapshotURL = snapshot
            item.inputFormat = result.inputFormat
            item.hasTransparency = result.hasTransparency
            item.sourceHasHDRGainMap = result.hasHDRGainMap
            item.preserveHDR = result.preserveHDR
            item.originalByteCount = result.originalByteCount
            item.originalPixelSize = result.originalPixelSize
            item.outputPixelSize = result.selectedCandidate?.pixelSize ?? result.originalPixelSize
            item.appliedResize = result.appliedResize
            item.pngCandidates = result.pngCandidates
            item.selectedPNGCandidateID = result.selectedPNGCandidateID
            item.pngPreparationState = .idle
            item.candidatesByFormat = result.candidatesByFormat
            item.selectedFormat = result.selectedFormat
            item.reviewRecommended = result.reviewRecommended
            item.generationFailureMessage = result.candidateFailureMessage
            item.publishedURL = publishedURL
            item.publishedFingerprint = fingerprint
            item.status = .ready
            let thumbSource = result.selectedCandidate?.url ?? snapshot
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let image = ImageThumbnailLoader.makeThumbnail(for: thumbSource) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let current = self?.model.item(id: itemID),
                              current.generation == generation else { return }
                        current.thumbnail = image
                    }
                }
            }
        }
        showPanel()
    }

    private func applyNoBenefit(
        itemID: UUID,
        generation: Int,
        snapshot: URL,
        result: CompressionResult
    ) {
        guard let item = model.item(id: itemID) else { return }
        item.applyIfCurrent(generation: generation) {
            item.snapshotURL = snapshot
            item.inputFormat = result.inputFormat
            item.hasTransparency = result.hasTransparency
            item.sourceHasHDRGainMap = result.hasHDRGainMap
            item.preserveHDR = result.preserveHDR
            item.originalByteCount = result.originalByteCount
            item.originalPixelSize = result.originalPixelSize
            item.outputPixelSize = result.originalPixelSize
            item.appliedResize = nil
            item.pngCandidates = result.pngCandidates
            item.selectedPNGCandidateID = result.selectedPNGCandidateID
            item.pngPreparationState = .idle
            item.candidatesByFormat = result.candidatesByFormat
            item.selectedFormat = nil
            item.generationFailureMessage = result.candidateFailureMessage
            item.status = .noBenefit
        }
        showPanel()
    }

    private func applyNeedsFormatConversion(
        itemID: UUID,
        generation: Int,
        snapshot: URL,
        result: CompressionResult
    ) {
        guard let item = model.item(id: itemID) else { return }
        item.applyIfCurrent(generation: generation) {
            item.snapshotURL = snapshot
            item.inputFormat = result.inputFormat
            item.hasTransparency = result.hasTransparency
            item.sourceHasHDRGainMap = result.hasHDRGainMap
            item.preserveHDR = result.preserveHDR
            item.originalByteCount = result.originalByteCount
            item.originalPixelSize = result.originalPixelSize
            item.outputPixelSize = result.originalPixelSize
            item.appliedResize = nil
            item.pngCandidates = result.pngCandidates
            item.selectedPNGCandidateID = result.selectedPNGCandidateID
            item.pngPreparationState = .idle
            item.candidatesByFormat = result.candidatesByFormat
            item.selectedFormat = nil
            item.generationFailureMessage = result.candidateFailureMessage
            item.status = .needsFormatConversion
        }
        showPanel()
    }

    private func finishBatch(requestID: UUID, clipboardURLs: [URL]) {
        pendingBatchCount = max(0, pendingBatchCount - 1)
        if pendingBatchCount == 0 { model.activities.remove(.processing) }
        if !model.isClosing,
           UserDefaults.standard.bool(forKey: LitheDefaults.autoCopyResults),
           !clipboardURLs.isEmpty {
            LithePasteboard.write(fileURLs: clipboardURLs, requestID: requestID)
        }
        showPanel()
        resetAutoCloseTimer()
    }

    private func makeResultActions() -> ResultActions {
        ResultActions(
            inspect: { [weak self] in self?.openInspector() },
            inspectItem: { [weak self] id in self?.openInspector(for: id) },
            reveal: { [weak self] in
                guard let self else { return }
                self.model.refreshOutputPresence()
                SystemActions.reveal(self.model.selectedOrAllPublishedURLs())
                self.resetAutoCloseTimer()
            },
            revealItem: { [weak self] id in self?.revealImageRecord(id) },
            copyItem: { [weak self] id in self?.copyImageRecord(id) },
            resizeItem: { [weak self] id, option in self?.resizeItem(itemID: id, option: option) },
            resizeItems: { [weak self] ids, option in self?.resizeItems(itemIDs: ids, option: option) },
            zip: { [weak self] in self?.createZip() },
            trashOriginals: { [weak self] in self?.trashSelectedOrAllEligibleOriginals() },
            undoBannerAction: { [weak self] action in self?.performBannerUndo(action) },
            dismissBanner: { [weak self] in self?.dismissBanner() },
            openAbout: { [weak self] in
                self?.resetAutoCloseTimer()
                self?.onOpenAbout?()
            },
            openSettings: { [weak self] in
                self?.resetAutoCloseTimer()
                self?.onOpenSettings?()
            },
            close: { [weak self] in self?.requestClose() },
            revealURL: { [weak self] url in
                SystemActions.reveal([url])
                self?.resetAutoCloseTimer()
            },
            select: { [weak self] id, modifiers in
                self?.model.select(id: id, modifiers: modifiers)
                self?.resetAutoCloseTimer()
            },
            selectAll: { [weak self] in
                self?.model.selectAll()
                self?.resetAutoCloseTimer()
            },
            prepareImageDrag: { [weak self] id, modifiers in
                guard let self else { return [] }
                let items = self.model.prepareImageDrag(id: id, modifiers: modifiers)
                self.resetAutoCloseTimer()
                return items
            },
            applyMarqueeSelection: { [weak self] selection in
                self?.model.applyMarqueeSelection(selection)
                self?.resetAutoCloseTimer()
            },
            dragActivity: { [weak self] active in self?.setActivity(.dragging, active: active) },
            dropTargetActivity: { [weak self] active in self?.setActivity(.dropTarget, active: active) },
            dropFiles: { [weak self] urls in self?.receiveDropped(urls: urls) },
            hoverActivity: { [weak self] active in
                if active { self?.model.refreshOutputPresence() }
                self?.setActivity(.hovering, active: active)
            },
            animationActivity: { [weak self] active in self?.setActivity(.compressionAnimation, active: active) },
            menuActivity: { [weak self] active in self?.setActivity(.menu, active: active) },
            resizePopoverActivity: { [weak self] active in
                self?.setActivity(.resizePopover, active: active)
            },
            panelMoved: { [weak self] in self?.resetAutoCloseTimer() },
            refreshOutputPresence: { [weak self] in self?.model.refreshOutputPresence() },
            removeImageRecord: { [weak self] id in self?.removeImageRecord(id) },
            removeImageRecords: { [weak self] ids in self?.removeImageRecords(ids) },
            removeZipRecord: { [weak self] id in self?.removeZipRecord(id) }
        )
    }

    private func revealImageRecord(_ id: UUID) {
        guard let item = model.item(id: id),
              let url = accessibleURL(for: item) else { return }
        SystemActions.reveal([url])
        resetAutoCloseTimer()
    }

    private func copyImageRecord(_ id: UUID) {
        guard let item = model.item(id: id),
              let url = accessibleURL(for: item) else { return }
        LithePasteboard.write(fileURLs: [url], requestID: UUID())
        model.bannerMessage = L10n.tr("session.banner.copied", fallback: "已复制到剪贴板")
        model.bannerUndoAction = nil
        resetAutoCloseTimer()
    }

    private func accessibleURL(for item: SessionItem) -> URL? {
        item.refreshFilePresence()
        switch item.status {
        case .ready:
            return item.publishedOutputExists ? item.publishedURL : nil
        case .noBenefit, .needsFormatConversion:
            return item.sourceFileExists ? item.sourceURL : nil
        default:
            return nil
        }
    }

    private func removeImageRecord(_ id: UUID) {
        removeImageRecords([id])
    }

    private func removeImageRecords(_ ids: Set<UUID>) {
        let removableIDs = Set(
            model.items
                .filter { ids.contains($0.id) && $0.canRemoveRecord }
                .map(\.id)
        )
        guard !removableIDs.isEmpty else { return }
        for id in removableIDs {
            cancelPNGPreparation(itemID: id)
            batchEngines.cancel(itemID: id)
            compressionEngine.cancel(itemID: id)
            _ = generationGate.begin(itemID: id)
        }
        model.removeImageRecords(ids: removableIDs)
        showPanel()
        resetAutoCloseTimer()
    }

    private func removeZipRecord(_ id: UUID) {
        model.removeZipRecord(id: id)
        showPanel()
        resetAutoCloseTimer()
    }

    private func makeInspectorActions() -> InspectorActions {
        InspectorActions(
            close: { [weak self] in self?.inspectorController?.close() },
            previous: { [weak self] in self?.moveInspector(by: -1) },
            next: { [weak self] in self?.moveInspector(by: 1) },
            selectItem: { [weak self] itemID in self?.selectInspectorItem(itemID) },
            selectCandidate: { [weak self] format in self?.selectCandidate(format: format) },
            recompress: { [weak self] quality in self?.recompressCurrentItem(quality: quality) },
            resize: { [weak self] option in
                guard let self, let id = self.model.inspectorItemID else { return }
                self.resizeItem(itemID: id, option: option)
            },
            preparePNGPaletteCandidates: { [weak self] in self?.preparePNGPaletteCandidates() },
            selectPNGCandidate: { [weak self] candidateID in
                self?.publishPNGCandidate(candidateID: candidateID)
            },
            setPreserveHDR: { [weak self] preserve in self?.setPreserveHDR(preserve) }
        )
    }

    private func openInspector(for itemID: UUID? = nil) {
        guard !model.activities.contains(.processing),
              let item = model.preferredInspectorItem(requestedID: itemID) else { return }
        if itemID != nil {
            model.selectedItemIDs = [item.id]
            model.selectionAnchorID = item.id
        }
        model.inspectorItemID = item.id
        model.markInspectorItemVisited(item.id)
        model.activities.remove(.hovering)
        model.activities.insert(.inspector)
        autoCloseTimer?.invalidate()
        panelController.hide(preservingPresentation: true)
        let controller = InspectorWindowController(
            model: model,
            actions: makeInspectorActions(),
            visibleFrame: panelController.visibleFrame,
            onClose: { [weak self] in self?.inspectorDidClose() }
        )
        inspectorController = controller
        controller.show()
    }

    private func inspectorDidClose() {
        if let itemID = model.inspectorItemID {
            cancelPNGPreparation(itemID: itemID)
            model.markInspectorItemReviewed(itemID)
        }
        inspectorController = nil
        model.inspectorItemID = nil
        model.clearSelection()
        model.activities.remove(.inspector)
        guard !model.isClosing else { return }
        showPanel()
        resetAutoCloseTimer()
    }

    private func selectInspectorItem(_ itemID: UUID) {
        guard model.inspectorItemID != itemID,
              model.inspectableItems.contains(where: { $0.id == itemID }) else { return }
        if let current = model.inspectorItemID {
            cancelPNGPreparation(itemID: current)
            model.markInspectorItemReviewed(current)
        }
        model.inspectorItemID = itemID
        model.markInspectorItemVisited(itemID)
    }

    private func moveInspector(by delta: Int) {
        let values = model.inspectableItems
        guard !values.isEmpty,
              let current = model.inspectorItemID,
              let index = values.firstIndex(where: { $0.id == current }) else { return }
        let next = (index + delta + values.count) % values.count
        selectInspectorItem(values[next].id)
    }

    private func preparePNGPaletteCandidates() {
        guard let itemID = model.inspectorItemID,
              let item = model.item(id: itemID),
              let snapshotURL = item.snapshotURL,
              item.pngCandidate != nil,
              item.pngPreparationState != .preparing else { return }
        do {
            try fileStore.ensureTemporaryCapacity(for: [snapshotURL], safetyMultiplier: 5)
        } catch {
            item.pngPreparationState = .failed(error.localizedDescription)
            return
        }

        let preparationGeneration = item.beginPNGPreparation()
        let existingCandidates = item.pngCandidates
        let originalByteCount = item.originalByteCount
        let appliedResize = item.appliedResize
        item.pngPreparationState = .preparing
        autoCloseTimer?.invalidate()

        worker.async { [weak self] in
            guard let self else { return }
            do {
                let generated = try self.compressionEngine.preparePNGPaletteCandidates(
                    snapshotURL: snapshotURL,
                    itemID: itemID,
                    generation: preparationGeneration,
                    existingCandidates: existingCandidates,
                    resize: appliedResize,
                    fileStore: self.fileStore
                )
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishPNGPalettePreparation(
                            itemID: itemID,
                            generation: preparationGeneration,
                            originalByteCount: originalByteCount,
                            existingCandidates: existingCandidates,
                            generatedCandidates: generated,
                            error: nil
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishPNGPalettePreparation(
                            itemID: itemID,
                            generation: preparationGeneration,
                            originalByteCount: originalByteCount,
                            existingCandidates: existingCandidates,
                            generatedCandidates: [],
                            error: error
                        )
                    }
                }
            }
        }
    }

    private func finishPNGPalettePreparation(
        itemID: UUID,
        generation: Int,
        originalByteCount: Int64,
        existingCandidates: [CompressionCandidate],
        generatedCandidates: [CompressionCandidate],
        error: Error?
    ) {
        guard let item = model.item(id: itemID),
              item.pngPreparationGeneration == generation,
              item.pngPreparationState == .preparing else { return }
        if let error {
            if Self.isCompressionCancellation(error) {
                item.pngPreparationState = .idle
            } else {
                item.pngPreparationState = .failed(error.localizedDescription)
            }
            return
        }
        let candidates = PNGPaletteCandidatePolicy.effectiveCandidates(
            existingCandidates + generatedCandidates,
            originalByteCount: originalByteCount,
            preserving: item.selectedFormat == .png ? item.selectedPNGCandidateID : nil,
            isResized: item.isResized
        )
        if !candidates.isEmpty {
            item.pngCandidates = candidates
            if item.selectedPNGCandidateID.flatMap({ selectedID in
                candidates.first { $0.id == selectedID }
            }) == nil {
                item.selectedPNGCandidateID = candidates.last?.id
            }
        } else if item.selectedFormat != .png {
            item.pngCandidates = []
            item.selectedPNGCandidateID = nil
        }
        item.pngPreparationState = .ready
    }

    private func cancelPNGPreparation(itemID: UUID) {
        guard let item = model.item(id: itemID),
              item.pngPreparationState == .preparing else { return }
        let generation = item.pngPreparationGeneration
        _ = item.beginPNGPreparation()
        item.pngPreparationState = .idle
        compressionEngine.cancel(itemID: itemID, generation: generation)
    }

    private nonisolated static func isCompressionCancellation(_ error: Error) -> Bool {
        if case CompressionEngineError.cancelled = error { return true }
        if let toolError = error as? ToolRunnerError,
           case .cancelled = toolError { return true }
        return false
    }

    private func recompressCurrentItem(quality: CompressionQuality) {
        guard let id = model.inspectorItemID,
              let item = model.item(id: id),
              let format = item.selectedFormat
                ?? item.primarySourceFormatCandidate?.format
                ?? item.candidatesByFormat.keys.first
                ?? item.inputFormat else {
            return
        }
        recompressItem(
            itemID: id,
            format: format,
            quality: quality,
            preserveHDR: item.preserveHDR
        )
    }

    private func setPreserveHDR(_ preserve: Bool) {
        guard let id = model.inspectorItemID,
              let item = model.item(id: id),
              item.sourceHasHDRGainMap,
              item.preserveHDR != preserve else { return }
        let previousPreserveHDR = item.preserveHDR
        let quality = item.selectedCandidate?.quality ?? .default
        item.preserveHDR = preserve
        guard let activeFormat = item.selectedFormat ?? item.inputFormat,
              activeFormat.supportsHDRGainMap else {
            return
        }
        recompressItem(
            itemID: id,
            format: activeFormat,
            quality: quality,
            preserveHDR: preserve,
            fallbackPreserveHDROnFailure: previousPreserveHDR
        )
    }

    private func recompressItem(
        itemID id: UUID,
        format: LitheImageFormat,
        quality: CompressionQuality,
        preserveHDR: Bool,
        fallbackPreserveHDROnFailure: Bool? = nil
    ) {
        guard let item = model.item(id: id),
              let snapshot = item.snapshotURL else {
            return
        }
        cancelPNGPreparation(itemID: id)
        compressionEngine.cancel(itemID: id)
        let generation = generationGate.begin(itemID: id)
        guard generation >= 0 else { return }
        item.generation = generation
        item.isRecompressing = true
        item.generationFailureMessage = nil
        activeRecompressionCount += 1
        model.activities.insert(.recompressing)
        autoCloseTimer?.invalidate()
        let sourceURL = item.sourceURL
        let currentURL = item.publishedURL
        let currentFingerprint = item.publishedFingerprint
        let appliedResize = item.appliedResize
        let isResized = item.isResized
        let destination = fixedDestinationDirectory()

        worker.async { [weak self] in
            guard let self else { return }
            guard !self.cancellationState.isCancelled,
                  self.generationGate.isCurrent(itemID: id, generation: generation) else {
                self.finishStaleRecompression(itemID: id, generation: generation)
                return
            }
            do {
                let candidate = try self.compressionEngine.recompress(
                    snapshotURL: snapshot,
                    itemID: id,
                    generation: generation,
                    format: format,
                    quality: quality,
                    resize: appliedResize,
                    preserveHDR: preserveHDR,
                    fileStore: self.fileStore
                )
                guard !self.cancellationState.isCancelled else {
                    self.finishStaleRecompression(itemID: id, generation: generation)
                    return
                }
                try self.validateRecompressedCandidate(
                    candidate,
                    originalBytes: DispatchQueue.main.sync {
                        MainActor.assumeIsolated { self.model.item(id: id)?.originalByteCount ?? 0 }
                    },
                    isResized: isResized
                )
                guard let publication = try self.generationGate.commitIfCurrent(
                    itemID: id,
                    generation: generation,
                    {
                        try self.fileStore.republish(
                            candidateURL: candidate.url,
                            sourceURL: sourceURL,
                            format: format,
                            currentPublishedURL: currentURL,
                            currentFingerprint: currentFingerprint,
                            fixedDestinationDirectory: destination
                        )
                    }
                ) else {
                    self.finishStaleRecompression(itemID: id, generation: generation)
                    return
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishRecompression(
                            itemID: id,
                            generation: generation,
                            candidate: candidate,
                            publication: publication,
                            fallbackPreserveHDROnFailure: fallbackPreserveHDROnFailure,
                            error: nil
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishRecompression(
                            itemID: id,
                            generation: generation,
                            candidate: nil,
                            publication: nil,
                            fallbackPreserveHDROnFailure: fallbackPreserveHDROnFailure,
                            error: error
                        )
                    }
                }
            }
        }
    }

    private func selectCandidate(format: LitheImageFormat) {
        guard let id = model.inspectorItemID,
              let item = model.item(id: id) else { return }
        if item.selectedFormat == format, item.status == .ready {
            return
        }
        if let candidate = item.candidate(for: format),
           (!item.sourceHasHDRGainMap || !format.supportsHDRGainMap || candidate.preservesHDRGainMap == item.preserveHDR) {
            publishExistingCandidate(candidate, itemID: id)
        } else {
            let quality = item.selectedCandidate?.quality ?? .default
            recompressItem(
                itemID: id,
                format: format,
                quality: quality,
                preserveHDR: item.preserveHDR
            )
        }
    }

    private func publishPNGCandidate(candidateID: UUID) {
        guard let id = model.inspectorItemID,
              let item = model.item(id: id),
              let candidate = item.pngCandidates.first(where: { $0.id == candidateID }),
              item.selectedFormat != .png || item.selectedPNGCandidateID != candidateID else { return }
        publishExistingCandidate(candidate, itemID: id)
    }

    private func publishExistingCandidate(_ candidate: CompressionCandidate, itemID id: UUID) {
        guard let item = model.item(id: id) else { return }
        cancelPNGPreparation(itemID: id)
        compressionEngine.cancel(itemID: id)
        let generation = generationGate.begin(itemID: id)
        guard generation >= 0 else { return }
        item.generation = generation
        item.isRecompressing = true
        item.generationFailureMessage = nil
        activeRecompressionCount += 1
        model.activities.insert(.recompressing)
        let sourceURL = item.sourceURL
        let currentURL = item.publishedURL
        let currentFingerprint = item.publishedFingerprint
        let originalBytes = item.originalByteCount
        let isResized = item.isResized
        let destination = fixedDestinationDirectory()

        worker.async { [weak self] in
            guard let self else { return }
            guard !self.cancellationState.isCancelled,
                  self.generationGate.isCurrent(itemID: id, generation: generation) else {
                self.finishStaleRecompression(itemID: id, generation: generation)
                return
            }
            do {
                try self.validateManuallySelectedCandidate(
                    candidate,
                    originalBytes: originalBytes,
                    isResized: isResized
                )
                guard let publication = try self.generationGate.commitIfCurrent(
                    itemID: id,
                    generation: generation,
                    {
                        try self.fileStore.republish(
                            candidateURL: candidate.url,
                            sourceURL: sourceURL,
                            format: candidate.format,
                            currentPublishedURL: currentURL,
                            currentFingerprint: currentFingerprint,
                            fixedDestinationDirectory: destination
                        )
                    }
                ) else {
                    self.finishStaleRecompression(itemID: id, generation: generation)
                    return
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishRecompression(
                            itemID: id,
                            generation: generation,
                            candidate: candidate,
                            publication: publication,
                            error: nil
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishRecompression(
                            itemID: id,
                            generation: generation,
                            candidate: nil,
                            publication: nil,
                            error: error
                        )
                    }
                }
            }
        }
    }

    private nonisolated func validateRecompressedCandidate(
        _ candidate: CompressionCandidate,
        originalBytes: Int64,
        isResized: Bool
    ) throws {
        guard ExplicitRecompressionPolicy.accepts(
            originalBytes: originalBytes,
            resultBytes: candidate.byteCount,
            isResized: isResized
        ) else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.recompress.notSmaller", fallback: "重新压缩结果并未小于原图"))
        }
    }

    private nonisolated func validateManuallySelectedCandidate(
        _ candidate: CompressionCandidate,
        originalBytes: Int64,
        isResized: Bool
    ) throws {
        guard ExplicitRecompressionPolicy.accepts(
            originalBytes: originalBytes,
            resultBytes: candidate.byteCount,
            isResized: isResized
        ) else {
            throw CompressionEngineError.validationFailed(L10n.tr("error.selection.notSmaller", fallback: "所选结果并未小于原图"))
        }
    }

    private func resizeItems(itemIDs: [UUID], option: ResizeOption?) {
        guard !model.isClosing else { return }
        let targets = itemIDs.compactMap { model.item(id: $0) }
        let applicable = BatchResizePolicy.applicableItems(in: targets, for: option)
        guard !applicable.isEmpty else { return }
        for item in applicable {
            resizeItem(itemID: item.id, option: option)
        }
    }

    private func resizeItem(itemID id: UUID, option: ResizeOption?) {
        guard !model.isClosing,
              let item = model.item(id: id),
              let snapshot = item.snapshotURL,
              let originalSize = item.originalPixelSize else { return }
        if let option {
            guard option.targetSize(for: originalSize) != nil else { return }
        } else {
            guard item.isResized else { return }
        }

        cancelPNGPreparation(itemID: id)
        compressionEngine.cancel(itemID: id)
        let generation = generationGate.begin(itemID: id)
        guard generation >= 0 else { return }
        item.generation = generation
        item.isRecompressing = true
        item.generationFailureMessage = nil
        activeRecompressionCount += 1
        model.activities.insert(.recompressing)
        autoCloseTimer?.invalidate()

        let sourceURL = item.sourceURL
        let currentURL = item.publishedURL
        let currentFingerprint = item.publishedFingerprint
        let preset = item.selectedCandidate?.quality.preset ?? .balanced
        let destination = fixedDestinationDirectory()
        var preferences = LitheDefaults.compressionPreferences()
        preferences.preserveHDRGainMap = item.preserveHDR
        let preserveHDR = item.preserveHDR

        worker.async { [weak self] in
            guard let self else { return }
            guard !self.cancellationState.isCancelled,
                  self.generationGate.isCurrent(itemID: id, generation: generation) else {
                self.finishStaleRecompression(itemID: id, generation: generation)
                return
            }
            do {
                let result = try self.compressionEngine.compress(
                    snapshotURL: snapshot,
                    itemID: id,
                    generation: generation,
                    preset: preset,
                    resize: option,
                    preferences: preferences,
                    preserveHDR: preserveHDR,
                    fileStore: self.fileStore
                )
                guard !self.cancellationState.isCancelled else {
                    self.finishStaleRecompression(itemID: id, generation: generation)
                    return
                }
                if let selected = result.selectedCandidate {
                    guard let publication = try self.generationGate.commitIfCurrent(
                        itemID: id,
                        generation: generation,
                        { () -> (URL, PublishedFingerprint, preservedOldOutput: Bool) in
                            if currentURL != nil {
                                return try self.fileStore.republish(
                                    candidateURL: selected.url,
                                    sourceURL: sourceURL,
                                    format: selected.format,
                                    currentPublishedURL: currentURL,
                                    currentFingerprint: currentFingerprint,
                                    fixedDestinationDirectory: destination
                                )
                            }
                            let published = try self.fileStore.publishInitial(
                                candidateURL: selected.url,
                                sourceURL: sourceURL,
                                format: selected.format,
                                fixedDestinationDirectory: destination
                            )
                            return (published.0, published.1, preservedOldOutput: false)
                        }
                    ) else {
                        self.finishStaleRecompression(itemID: id, generation: generation)
                        return
                    }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            self.finishResizeRecompression(
                                itemID: id,
                                generation: generation,
                                result: result,
                                publication: publication,
                                error: nil
                            )
                        }
                    }
                } else {
                    var preservedOldOutput = false
                    guard let removalOutcome = self.generationGate.commitIfCurrent(
                        itemID: id,
                        generation: generation,
                        { () -> PublishedArtifactRemovalOutcome? in
                            guard let currentURL, let currentFingerprint else { return nil }
                            return self.fileStore.removePublishedArtifactIfUnmodified(
                                currentURL,
                                expectedFingerprint: currentFingerprint
                            )
                        }
                    ) else {
                        self.finishStaleRecompression(itemID: id, generation: generation)
                        return
                    }
                    if removalOutcome == .preservedChanged {
                        preservedOldOutput = true
                    }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            self.finishResizeNoBenefit(
                                itemID: id,
                                generation: generation,
                                result: result,
                                preservedOldOutput: preservedOldOutput
                            )
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.finishResizeRecompression(
                            itemID: id,
                            generation: generation,
                            result: nil,
                            publication: nil,
                            error: error
                        )
                    }
                }
            }
        }
    }

    private func finishResizeRecompression(
        itemID: UUID,
        generation: Int,
        result: CompressionResult?,
        publication: (URL, PublishedFingerprint, preservedOldOutput: Bool)?,
        error: Error?
    ) {
        defer {
            activeRecompressionCount = max(0, activeRecompressionCount - 1)
            if activeRecompressionCount == 0 {
                model.activities.remove(.recompressing)
                if needsClipboardRefreshAfterRecompression {
                    needsClipboardRefreshAfterRecompression = false
                    refreshClipboardAfterInspectorChange()
                }
            }
            resetAutoCloseTimer()
        }
        guard let item = model.item(id: itemID), item.generation == generation else { return }
        item.isRecompressing = false
        if let error {
            if !Self.isCompressionCancellation(error) {
                item.generationFailureMessage = error.localizedDescription
                model.bannerMessage = error.localizedDescription
                model.bannerUndoAction = nil
            }
            return
        }
        guard let result, let publication else { return }
        item.inputFormat = result.inputFormat
        item.hasTransparency = result.hasTransparency
        item.sourceHasHDRGainMap = result.hasHDRGainMap
        item.preserveHDR = result.preserveHDR
        item.originalByteCount = result.originalByteCount
        item.originalPixelSize = result.originalPixelSize ?? item.originalPixelSize
        item.appliedResize = result.appliedResize
        item.outputPixelSize = result.selectedCandidate?.pixelSize ?? item.originalPixelSize
        item.pngCandidates = result.pngCandidates
        item.selectedPNGCandidateID = result.selectedPNGCandidateID
        item.pngPreparationState = .idle
        item.candidatesByFormat = result.candidatesByFormat
        item.selectedFormat = result.selectedFormat
        item.reviewRecommended = result.reviewRecommended
        item.publishedURL = publication.0
        item.publishedFingerprint = publication.1
        item.preservedOldOutput = publication.preservedOldOutput
        item.generationFailureMessage = result.candidateFailureMessage
        item.status = .ready
        if let thumbSource = result.selectedCandidate?.url ?? item.snapshotURL {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let image = ImageThumbnailLoader.makeThumbnail(for: thumbSource) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let current = self?.model.item(id: itemID),
                              current.generation == generation else { return }
                        current.thumbnail = image
                    }
                }
            }
        }
        if publication.preservedOldOutput {
            model.bannerMessage = L10n.tr("session.banner.oldOutputPreserved", fallback: "旧输出已被修改，因此已保留")
            model.bannerUndoAction = nil
        }
        needsClipboardRefreshAfterRecompression = true
        showPanel()
    }

    private func finishResizeNoBenefit(
        itemID: UUID,
        generation: Int,
        result: CompressionResult,
        preservedOldOutput: Bool
    ) {
        defer {
            activeRecompressionCount = max(0, activeRecompressionCount - 1)
            if activeRecompressionCount == 0 {
                model.activities.remove(.recompressing)
                if needsClipboardRefreshAfterRecompression {
                    needsClipboardRefreshAfterRecompression = false
                    refreshClipboardAfterInspectorChange()
                }
            }
            resetAutoCloseTimer()
        }
        guard let item = model.item(id: itemID), item.generation == generation else { return }
        item.isRecompressing = false
        item.inputFormat = result.inputFormat
        item.hasTransparency = result.hasTransparency
        item.sourceHasHDRGainMap = result.hasHDRGainMap
        item.preserveHDR = result.preserveHDR
        item.originalByteCount = result.originalByteCount
        item.originalPixelSize = result.originalPixelSize ?? item.originalPixelSize
        item.appliedResize = nil
        item.outputPixelSize = item.originalPixelSize
        item.pngCandidates = result.pngCandidates
        item.selectedPNGCandidateID = result.selectedPNGCandidateID
        item.pngPreparationState = .idle
        item.candidatesByFormat = result.candidatesByFormat
        item.selectedFormat = nil
        item.reviewRecommended = false
        item.publishedURL = nil
        item.publishedFingerprint = nil
        item.preservedOldOutput = preservedOldOutput
        item.generationFailureMessage = result.candidateFailureMessage
        item.status = result.needsFormatConversion ? .needsFormatConversion : .noBenefit
        if let snapshot = item.snapshotURL {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let image = ImageThumbnailLoader.makeThumbnail(for: snapshot) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let current = self?.model.item(id: itemID),
                              current.generation == generation else { return }
                        current.thumbnail = image
                    }
                }
            }
        }
        if preservedOldOutput {
            model.bannerMessage = L10n.tr("session.banner.oldOutputPreserved", fallback: "旧输出已被修改，因此已保留")
            model.bannerUndoAction = nil
        }
        needsClipboardRefreshAfterRecompression = true
        showPanel()
    }

    private nonisolated func finishStaleRecompression(itemID: UUID, generation: Int) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.finishRecompression(
                    itemID: itemID,
                    generation: generation,
                    candidate: nil,
                    publication: nil,
                    error: nil
                )
            }
        }
    }

    private func finishRecompression(
        itemID: UUID,
        generation: Int,
        candidate: CompressionCandidate?,
        publication: (URL, PublishedFingerprint, preservedOldOutput: Bool)?,
        fallbackPreserveHDROnFailure: Bool? = nil,
        error: Error?
    ) {
        defer {
            activeRecompressionCount = max(0, activeRecompressionCount - 1)
            if activeRecompressionCount == 0 {
                model.activities.remove(.recompressing)
                if needsClipboardRefreshAfterRecompression {
                    needsClipboardRefreshAfterRecompression = false
                    refreshClipboardAfterInspectorChange()
                }
            }
            resetAutoCloseTimer()
        }
        guard let item = model.item(id: itemID), item.generation == generation else { return }
        item.isRecompressing = false
        if let error {
            if let fallbackPreserveHDROnFailure {
                item.preserveHDR = fallbackPreserveHDROnFailure
            }
            item.generationFailureMessage = error.localizedDescription
            model.bannerMessage = error.localizedDescription
            model.bannerUndoAction = nil
            return
        }
        guard let candidate, let publication else { return }
        item.setCandidate(candidate)
        item.selectedFormat = candidate.format
        if item.sourceHasHDRGainMap, candidate.format.supportsHDRGainMap {
            item.preserveHDR = candidate.preservesHDRGainMap
        }
        item.outputPixelSize = candidate.pixelSize ?? item.outputPixelSize
        item.publishedURL = publication.0
        item.publishedFingerprint = publication.1
        item.preservedOldOutput = publication.preservedOldOutput
        item.generationFailureMessage = nil
        item.reviewRecommended = candidate.isBelowReferenceQuality
        item.status = .ready
        let thumbSource = candidate.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let image = ImageThumbnailLoader.makeThumbnail(for: thumbSource) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let current = self?.model.item(id: itemID),
                          current.generation == generation else { return }
                    current.thumbnail = image
                }
            }
        }
        if publication.preservedOldOutput {
            model.bannerMessage = L10n.tr("session.banner.oldOutputPreserved", fallback: "旧输出已被修改，因此已保留")
            model.bannerUndoAction = nil
        }
        needsClipboardRefreshAfterRecompression = true
        showPanel()
    }

    private func refreshClipboardAfterInspectorChange() {
        guard UserDefaults.standard.bool(forKey: LitheDefaults.autoCopyResults) else { return }
        let urls = model.items.compactMap { item -> URL? in
            if item.status == .ready,
               let url = item.publishedURL,
               FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            if item.status == .noBenefit,
               FileManager.default.fileExists(atPath: item.sourceURL.path) {
                return item.sourceURL
            }
            return nil
        }
        LithePasteboard.write(fileURLs: urls, requestID: UUID())
    }

    private func createZip() {
        let values = model.selectedOrAllEffectiveItems()
        guard !values.isEmpty else { return }
        let entries = values.compactMap { item -> (URL, String)? in
            guard let url = item.effectiveResultURL else { return nil }
            let name = item.publishedURL?.lastPathComponent ?? item.sourceURL.lastPathComponent
            return (url, name)
        }
        guard !entries.isEmpty else { return }

        let directories = Set(values.map {
            ($0.publishedURL ?? $0.sourceURL).deletingLastPathComponent().standardizedFileURL
        })
        let baseName = Self.zipBaseName()
        let requestedURL: URL
        if directories.count == 1, let directory = directories.first {
            requestedURL = directory.appendingPathComponent(baseName).appendingPathExtension("zip")
        } else {
            model.activities.insert(.systemPanel)
            autoCloseTimer?.invalidate()
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(baseName).zip"
            panel.allowedContentTypes = [.zip]
            let response = panel.runModal()
            model.activities.remove(.systemPanel)
            guard response == .OK, let url = panel.url else {
                resetAutoCloseTimer()
                return
            }
            requestedURL = url
        }

        model.activities.insert(.zipping)
        autoCloseTimer?.invalidate()
        let includedIDs = values.map(\.id)
        let zipCommitID = UUID()
        let zipGeneration = generationGate.begin(itemID: zipCommitID)
        guard zipGeneration >= 0 else { return }
        let sessionURL = fileStore.rootURL
            .appendingPathComponent("archive-\(UUID().uuidString)")
            .appendingPathExtension("zip")
        worker.async { [weak self] in
            guard let self else { return }
            guard !self.cancellationState.isCancelled else { return }
            do {
                try ZipService.createZip(
                    entries: entries.map { (sourceURL: $0.0, archiveName: $0.1) },
                    sessionURL: sessionURL,
                    fileStore: self.fileStore,
                    toolRunner: self.compressionEngine.toolRunner
                )
                guard !self.cancellationState.isCancelled,
                      let published = try self.generationGate.commitIfCurrent(
                        itemID: zipCommitID,
                        generation: zipGeneration,
                        {
                            try self.fileStore.publishArtifact(
                                sourceURL: sessionURL,
                                requestedURL: requestedURL
                            )
                        }
                      ) else { return }
                let publishedFingerprint = try self.fileStore.fingerprint(of: published)
                let artifact = ZipArtifact(
                    sessionURL: sessionURL,
                    publishedURL: published,
                    includedItemIDs: includedIDs,
                    publishedFingerprint: publishedFingerprint
                )
                let packedCount = entries.count
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.model.zipItems.append(SessionZipItem(artifact: artifact))
                        self.model.activities.remove(.zipping)
                        self.model.bannerMessage = L10n.fmt("session.banner.zippedCount", fallback: "已打包 %lld 张图片", packedCount)
                        self.model.bannerUndoAction = .zip(artifact.id)
                        if UserDefaults.standard.bool(forKey: LitheDefaults.autoCopyResults) {
                            LithePasteboard.write(fileURLs: [published], requestID: UUID())
                        }
                        self.showPanel()
                        self.resetAutoCloseTimer()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.model.activities.remove(.zipping)
                        self.model.bannerMessage = L10n.fmt("session.banner.zipFailed", fallback: "ZIP 失败：%@", error.localizedDescription)
                        self.model.bannerUndoAction = nil
                        self.showPanel()
                        self.resetAutoCloseTimer()
                    }
                }
            }
        }
    }

    private func performBannerUndo(_ action: BannerUndoAction) {
        switch action {
        case .trash:
            undoTrash()
        case let .zip(artifactID):
            undoZip(artifactID: artifactID)
        }
    }

    private func dismissBanner() {
        model.bannerMessage = nil
        model.bannerUndoAction = nil
        resetAutoCloseTimer()
    }

    private func undoZip(artifactID: UUID) {
        guard !model.isClosing,
              !model.activities.contains(.undoing),
              let zipItem = model.zipItems.first(where: { $0.id == artifactID }) else { return }
        let artifact = zipItem.artifact
        guard let expectedFingerprint = artifact.publishedFingerprint else {
            model.removeZipRecord(id: artifact.id)
            model.bannerMessage = L10n.tr("session.banner.zipUnverifiable", fallback: "无法校验压缩包，已仅移除记录")
            model.bannerUndoAction = nil
            resetAutoCloseTimer()
            return
        }
        model.activities.insert(.undoing)
        autoCloseTimer?.invalidate()
        worker.async { [weak self] in
            guard let self else { return }
            let outcome = self.fileStore.removePublishedArtifactIfUnmodified(
                artifact.publishedURL,
                expectedFingerprint: expectedFingerprint
            )
            if outcome == .removed || outcome == .alreadyMissing {
                try? FileManager.default.removeItem(at: artifact.sessionURL)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.model.activities.remove(.undoing)
                    switch outcome {
                    case .removed:
                        self.model.removeZipRecord(id: artifact.id)
                        self.model.bannerMessage = L10n.tr("session.banner.zipUndone", fallback: "已撤销打包")
                        self.model.bannerUndoAction = nil
                        self.refreshClipboardAfterInspectorChange()
                    case .alreadyMissing:
                        self.model.removeZipRecord(id: artifact.id)
                        self.model.bannerMessage = L10n.tr("session.banner.zipMissing", fallback: "压缩包已不存在，已移除记录")
                        self.model.bannerUndoAction = nil
                        self.refreshClipboardAfterInspectorChange()
                    case .preservedChanged:
                        self.model.bannerMessage = L10n.tr("session.banner.zipPreservedChanged", fallback: "压缩包已被修改，已保留文件")
                        self.model.bannerUndoAction = nil
                    case .failed:
                        self.model.bannerMessage = L10n.tr("session.banner.zipUndoFailed", fallback: "撤销打包失败")
                    }
                    self.showPanel()
                    self.resetAutoCloseTimer()
                }
            }
        }
    }

    private func trashSelectedOrAllEligibleOriginals() {
        let ids = model.selectedOrAllTrashableItems().map(\.id)
        trashOriginals(itemIDs: ids, automatic: false)
    }

    private func trashOriginals(itemIDs: [UUID], automatic: Bool) {
        let candidates = itemIDs.compactMap { id -> TrashCandidate? in
            guard let item = model.item(id: id),
                  item.status == .ready,
                  item.trashedURL == nil,
                  let snapshotURL = item.snapshotURL,
                  let output = item.publishedURL,
                  let fingerprint = item.publishedFingerprint,
                  FileManager.default.fileExists(atPath: item.sourceURL.path),
                  !trashInFlightSourceURLs.contains(item.sourceURL.standardizedFileURL) else { return nil }
            return TrashCandidate(
                itemID: id,
                sourceURL: item.sourceURL,
                snapshotURL: snapshotURL,
                publishedURL: output,
                publishedFingerprint: fingerprint
            )
        }
        guard !candidates.isEmpty else {
            if !automatic {
                model.bannerMessage = L10n.tr("session.banner.noTrashable", fallback: "没有可移到废纸篓的原图")
                model.bannerUndoAction = nil
            }
            return
        }
        trashInFlightSourceURLs.formUnion(candidates.map { $0.sourceURL.standardizedFileURL })
        activeTrashCount += 1
        model.activities.insert(.trashing)
        autoCloseTimer?.invalidate()
        worker.async { [weak self] in
            guard let self else { return }
            let valid = candidates.filter {
                self.fileStore.matchesPublishedFile(
                    url: $0.publishedURL,
                    fingerprint: $0.publishedFingerprint
                ) && self.fileStore.contentsMatch($0.sourceURL, $0.snapshotURL)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard !self.cancellationState.isCancelled else { return }
                    guard !valid.isEmpty else {
                        self.completeTrashOperation(
                            count: 0,
                            skipped: candidates.count,
                            automatic: automatic,
                            completedSources: candidates.map(\.sourceURL)
                        )
                        return
                    }
                    let uniqueSources = TrashDeduplication.uniqueStandardizedURLs(valid.map(\.sourceURL))
                    SystemActions.recycle(uniqueSources) { mappings, error in
                        self.worker.async {
                            let audit = self.auditRecycledFiles(
                                mappings: mappings,
                                allCandidates: candidates,
                                initiallyValidCandidates: valid
                            )
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated {
                                    self.finishAuditedTrashOperation(
                                        audit,
                                        requestedSourceCount: uniqueSources.count,
                                        recycleError: error,
                                        automatic: automatic,
                                        completedSources: candidates.map(\.sourceURL)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private nonisolated func auditRecycledFiles(
        mappings: [URL: URL],
        allCandidates: [TrashCandidate],
        initiallyValidCandidates: [TrashCandidate]
    ) -> TrashRecycleAudit {
        let allBySource = Dictionary(grouping: allCandidates) {
            $0.sourceURL.standardizedFileURL
        }
        let validBySource = Dictionary(grouping: initiallyValidCandidates) {
            $0.sourceURL.standardizedFileURL
        }
        var accepted: [AuditedTrashMove] = []
        var unresolved: [AuditedTrashMove] = []
        var restoredChangedFiles = 0

        for (source, trashed) in mappings {
            let standardizedSource = source.standardizedFileURL
            guard let allForSource = allBySource[standardizedSource],
                  let canonical = allForSource.first,
                  let validForSource = validBySource[standardizedSource] else { continue }
            let move = AuditedTrashMove(
                itemIDs: allForSource.map(\.itemID),
                recordItemID: canonical.itemID,
                originalURL: source,
                trashedURL: trashed
            )
            let movedOriginal = validForSource.contains {
                fileStore.contentsMatch(trashed, $0.snapshotURL)
            }
            let outputStillValid = validForSource.contains {
                fileStore.matchesPublishedFile(
                    url: $0.publishedURL,
                    fingerprint: $0.publishedFingerprint
                )
            }
            if movedOriginal, outputStillValid {
                accepted.append(move)
                continue
            }

            let restoreURL = FileManager.default.fileExists(atPath: source.path)
                ? OutputNaming.restoredURL(originalURL: source)
                : source
            do {
                try FileManager.default.moveItem(at: trashed, to: restoreURL)
                restoredChangedFiles += 1
            } catch {
                unresolved.append(move)
            }
        }
        return TrashRecycleAudit(
            accepted: accepted,
            unresolved: unresolved,
            restoredChangedFiles: restoredChangedFiles
        )
    }

    private func finishAuditedTrashOperation(
        _ audit: TrashRecycleAudit,
        requestedSourceCount: Int,
        recycleError: Error?,
        automatic: Bool,
        completedSources: [URL]
    ) {
        for move in audit.accepted + audit.unresolved {
            for itemID in move.itemIDs {
                model.item(id: itemID)?.trashedURL = move.trashedURL
            }
            if !model.trashRecords.contains(where: { $0.trashedURL == move.trashedURL }) {
                model.trashRecords.append(TrashRecord(
                    itemID: move.recordItemID,
                    originalURL: move.originalURL,
                    trashedURL: move.trashedURL
                ))
            }
        }

        let acceptedCount = audit.accepted.count
        let skipped = max(0, requestedSourceCount - acceptedCount)
        let message: String?
        if !audit.unresolved.isEmpty {
            message = L10n.fmt("session.banner.trashUnresolved", fallback: "检测到文件变化；%lld 个恢复失败，可点击撤销", audit.unresolved.count)
        } else if audit.restoredChangedFiles > 0 {
            message = L10n.fmt("session.banner.trashRestoredChanged", fallback: "检测到文件变化，已安全恢复 %lld 个文件", audit.restoredChangedFiles)
        } else if let recycleError, acceptedCount == 0 {
            message = L10n.fmt("session.banner.trashFailed", fallback: "移到废纸篓失败：%@", recycleError.localizedDescription)
        } else {
            message = nil
        }
        completeTrashOperation(
            count: acceptedCount,
            skipped: skipped,
            automatic: automatic,
            completedSources: completedSources,
            message: message
        )
    }

    private func completeTrashOperation(
        count: Int,
        skipped: Int,
        automatic: Bool,
        completedSources: [URL],
        message: String? = nil
    ) {
        trashInFlightSourceURLs.subtract(completedSources.map { $0.standardizedFileURL })
        activeTrashCount = max(0, activeTrashCount - 1)
        if activeTrashCount == 0 { model.activities.remove(.trashing) }
        if let message {
            model.bannerMessage = message
            model.bannerUndoAction = model.trashRecords.isEmpty ? nil : .trash
        } else if count > 0 {
            model.bannerMessage = skipped > 0
                ? L10n.fmt("session.banner.trashedWithSkipped", fallback: "已将 %lld 个原文件移到废纸篓，跳过 %lld 个", count, skipped)
                : L10n.fmt("session.banner.trashed", fallback: "已将 %lld 个原文件移到废纸篓", count)
            model.bannerUndoAction = model.trashRecords.isEmpty ? nil : .trash
        } else if !automatic, model.bannerMessage == nil {
            model.bannerMessage = L10n.tr("session.banner.trashSkippedChanged", fallback: "原图或输出已变化，未执行操作")
            model.bannerUndoAction = nil
        }
        showPanel()
        resetAutoCloseTimer()
    }

    private func undoTrash() {
        guard !model.trashRecords.isEmpty else { return }
        var planned: [(TrashRecord, URL)] = []
        for record in model.trashRecords {
            if FileManager.default.fileExists(atPath: record.originalURL.path) {
                model.activities.insert(.systemPanel)
                let alert = NSAlert()
                alert.messageText = L10n.tr("alert.restoreConflict.title", fallback: "原位置已有同名文件")
                alert.informativeText = L10n.fmt("alert.restoreConflict.body", fallback: "是否将 %@ 恢复为新名称？", record.originalURL.lastPathComponent)
                alert.addButton(withTitle: L10n.tr("alert.restoreConflict.confirm", fallback: "恢复为新名称"))
                alert.addButton(withTitle: L10n.tr("common.cancel", fallback: "取消"))
                let response = alert.runModal()
                model.activities.remove(.systemPanel)
                guard response == .alertFirstButtonReturn else { continue }
                planned.append((record, OutputNaming.restoredURL(originalURL: record.originalURL)))
            } else {
                planned.append((record, record.originalURL))
            }
        }
        guard !planned.isEmpty else {
            resetAutoCloseTimer()
            return
        }
        model.activities.insert(.undoing)
        autoCloseTimer?.invalidate()
        let workPlan = planned
        worker.async { [weak self] in
            guard let self else { return }
            var restoredDestinations: [UUID: URL] = [:]
            var failureCount = 0
            for (record, destination) in workPlan {
                guard !self.cancellationState.isCancelled else {
                    failureCount += 1
                    continue
                }
                do {
                    try FileManager.default.moveItem(at: record.trashedURL, to: destination)
                    restoredDestinations[record.id] = destination
                } catch {
                    failureCount += 1
                }
            }
            let finalRestoredDestinations = restoredDestinations
            let finalFailureCount = failureCount
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let succeededSet = Set(finalRestoredDestinations.keys)
                    let restoredRecords = self.model.trashRecords.filter { succeededSet.contains($0.id) }
                    for record in restoredRecords {
                        guard let destination = finalRestoredDestinations[record.id] else { continue }
                        for item in self.model.items where item.trashedURL == record.trashedURL {
                            item.sourceURL = destination
                            item.trashedURL = nil
                        }
                    }
                    self.model.trashRecords.removeAll { succeededSet.contains($0.id) }
                    self.model.activities.remove(.undoing)
                    self.model.bannerMessage = finalFailureCount == 0
                        ? L10n.fmt("session.banner.restored", fallback: "已恢复 %lld 个原文件", finalRestoredDestinations.count)
                        : L10n.fmt("session.banner.restoredWithFailures", fallback: "已恢复 %lld 个，%lld 个失败", finalRestoredDestinations.count, finalFailureCount)
                    self.model.bannerUndoAction = self.model.trashRecords.isEmpty ? nil : .trash
                    self.showPanel()
                    self.resetAutoCloseTimer()
                }
            }
        }
    }

    private func requestClose() {
        if model.activities.contains(.trashing) || model.activities.contains(.undoing) {
            let alert = NSAlert()
            alert.messageText = L10n.tr("alert.fileOpInProgress.title", fallback: "文件操作正在进行")
            alert.informativeText = L10n.tr("alert.fileOpInProgress.body", fallback: "请等待废纸篓或恢复操作完成后再关闭。")
            alert.addButton(withTitle: L10n.tr("common.ok", fallback: "好"))
            alert.runModal()
            resetAutoCloseTimer()
            return
        }
        if model.isBusy {
            model.activities.insert(.systemPanel)
            let alert = NSAlert()
            alert.messageText = L10n.tr("alert.stopAndClose.title", fallback: "停止任务并关闭？")
            alert.informativeText = L10n.tr("alert.stopAndClose.body", fallback: "尚未完成的压缩或文件操作会停止。已发布的文件不会删除。")
            alert.addButton(withTitle: L10n.tr("alert.stopAndClose.confirm", fallback: "停止并关闭"))
            alert.addButton(withTitle: L10n.tr("alert.stopAndClose.cancel", fallback: "继续等待"))
            let response = alert.runModal()
            model.activities.remove(.systemPanel)
            guard response == .alertFirstButtonReturn else {
                resetAutoCloseTimer()
                return
            }
        }
        closeSession()
    }

    private func closeSession() {
        guard !model.isClosing else { return }
        model.isClosing = true
        autoCloseTimer?.invalidate()
        cancellationState.cancel()
        generationGate.cancelAll()
        compressionEngine.cancel()
        inspectorController?.close()
        panelController.hide()
        worker.async { [weak self] in
            guard let self else { return }
            self.fileStore.cleanup()
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func setActivity(_ activity: SessionActivity, active: Bool) {
        if active {
            model.activities.insert(activity)
            autoCloseTimer?.invalidate()
        } else {
            model.activities.remove(activity)
            resetAutoCloseTimer()
        }
    }

    private func resetAutoCloseTimer() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
        guard !model.shouldPauseAutoClose, !model.isClosing else { return }
        let interval = UserDefaults.standard.double(forKey: LitheDefaults.autoCloseInterval)
        guard interval > 0 else { return }
        autoCloseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.closeSession() }
        }
    }

    private func showPanel() {
        guard model.allowsResultPanelPresentation else { return }
        model.refreshOutputPresence()
        panelController.show()
    }

    private func fixedDestinationDirectory() -> URL? {
        let path = UserDefaults.standard.string(forKey: LitheDefaults.fixedOutputDirectory) ?? ""
        guard !path.isEmpty else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func isSupportedRegularImage(_ url: URL) -> Bool {
        guard LitheImageFormat.supportedFileExtensions.contains(url.pathExtension.lowercased()),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else { return false }
        return true
    }

    private static func zipBaseName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "Lithe-\(formatter.string(from: Date()))"
    }
}

import AppKit
import Combine
import CoreGraphics
import CoreImage
import Darwin
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

private func expectThrows(_ message: String, _ operation: () throws -> Void) {
    do {
        try operation()
        expect(false, message)
    } catch { }
}

private final class CapturedError: @unchecked Sendable {
    private let lock = NSLock()
    private var storedError: Error?

    func store(_ error: Error) {
        lock.lock()
        storedError = error
        lock.unlock()
    }

    func load() -> Error? {
        lock.lock()
        defer { lock.unlock() }
        return storedError
    }
}

@main
struct CoreTests {
    @MainActor
    static func main() throws {
        compressionSelectionIsConservative()
        advancedQualityMappingAndPoliciesAreExact()
        pngPaletteCandidatePolicyKeepsOnlyEffectiveResults()
        outputNamingNeverOverwrites()
        selectionAndGenerationAreDeterministic()
        try resultDragPlanAndMarqueeSelectionAreDeterministic()
        resultPercentageUsesSelectedCandidateBytes()
        resultPanelHeightExpandsOnlyWhenScrollingUpToThreeAndHalfRows()
        inspectorSidebarWidthPersistsAndClampsSafely()
        compressionAnimationPreservesTimingAndRealProgress()
        compressionPresentationTracksOnlyCurrentWork()
        inspectorTargetSelectionAndSettingsActivityWorkAsExpected()
        inspectorBackgroundChoicesAreUnified()
        inspectorViewportClampsOverscroll()
        try inspectorViewportUsesOneCanonicalCenter()
        try inspectorJPEGKeepsTwoCanvasColumnsAfterNavigation()
        try sessionModelRecordRemovalPreservesFiles()
        batchClipboardAndCommitGateAreSafe()
        try fileLifecyclePreservesChangedOutputs()
        try zipUndoRemovesOnlyUnmodifiedArtifact()
        try abandonedSessionCleanupRequiresLitheManifest()
        try pasteboardContractUsesSharedTypes()
        try imagePipelineProducesValidatedCandidates()
        try imageDecoderDistinguishesAlphaChannelFromTransparency()
        qualityMetricDetectsColorAndAlphaChanges()
        try imageDecoderNormalizesEXIFOrientation()
        try imagePipelineRejectsCorruptionAndPreservesJPEGRenderingMetadata()
        try jpegInputUsesLosslessJPEGTranBackend()
        try failingOptionalPNGToolFallsBack()
        try opaquePNGCandidateBranchesRunConcurrentlyAndReuseSnapshot()
        try normalizedToolInputIsStableAcrossRecompression()
        try dynamicPNGPalettePreparationHandlesFailuresAndCancellation()
        try compressionCancellationStopsFallbackPipeline()
        try toolRunnerDrainsLargeOutput()
        try toolRunnerPreflightCancellationDoesNotLaunch()
        try toolRunnerCancellationReapsChild()
        try toolRunnerCancellationReapsConcurrentChildren()
        toolRunnerTimesOutAndReaps()
        try zipServiceCreatesArchive()
        try jpegSubsamplingPolicyAndDetectorFollowPhaseOneStrategy()
        resizeReminderThreeTriggerMatrixAndPresetPersistenceWork()
        try imageResizeCompressionPreservesMetadataAndSnapshot()
        try headlessToolDirectoryResolvesHelperBundleRelativeToSymlink()
        try headlessToolDirectoryResolvesBareCommandViaPATH()
        try embeddedStandardSRGBICCPPNGCompressesAndResizesAcrossOpaqueAndTransparent()
        try headlessInspectReportsMetadataAndTransparency()
        try headlessCompressMatchesGUIPolicyDecisionForSameParameters()
        try headlessCompressDefaultsToNonDestructiveOutput()
        try headlessCompressRejectsImplicitInPlaceViaOutputPath()
        try headlessCompressInPlaceConvertsOpaquePNGToJPEGWithNotice()
        try headlessCompressInPlaceProtectsExistingSameStemJPEGConflict()
        try headlessCompressInPlaceAbortsWhenOriginalChangesDuringCompression()
        try headlessBatchDetectsCrossFileOutputCollisions()
        try headlessCompressLockedFormatAndTransparentPNGGuard()
        try headlessCompressDryRunDoesNotWriteFiles()
        try headlessConcurrentTasksUseIsolatedEnginesAndCancelSafely()
        try headlessSessionCleanupRespectsActiveFlockAndManifest()
        try mcpServerHandlesInitializeToolsListAndToolCallsCleanly()
        settingsAIOnboardingPromptEmbedsBundlePaths()
        finderExtensionStatusParserHandlesStatesAndDuplicates()
        appUpdateModelsParseReleasesScheduleAndNotes()
        appUpdateServiceManualAutomaticCacheAndImportantPromptWork()
        feedbackSupportGeneratesLitheEmailAndGitHubURLs()
        settingsWindowControllerRespectsInitialTabSelection()
        finderExtensionStateRetainsStatusAcrossGeneralTabSwitches()
        selectionScopedActionsAndBatchResizePolicyWorkAsExpected()
        resultPanelExpansionStateExpandsOnHoverDuringAndAfterCompression()
        resultAnimationPointerFallbackPolicyRespectsVisibilityTopWindowAndCorners()
        try inspectorCanvasUsesLayerBackedCGImageAndSkipsZeroViewportScroll()
        try displayP3JPEGPreservesICCThroughPNGNormalizedInput()
        vectorizedSSIMMatchesReferenceScalarFormula()
        try sessionItemFilePresenceCacheTracksDiskMutationsOnRefresh()
        inspectorReviewRecommendationClearsAfterInspectionAndSelectionDropsOnClear()
        imageDragPreviewPreservesAspectRatioAndIncludesShadowPadding()
        resultCardRemainingPercentAndSingleRowBannerHeightWork()
        panelDropIntakeClassifiesSupportedDuplicatesAndUnsupportedFiles()
        try finderExtensionReconcileCleansDuplicatesAndReloadsSafely()
        try sparkleConfigurationAndPostUpdateDetectionWork()
        try localizationBundlesHaveParityMatchingSpecifiersAndResolve()
        try heicAndAvifStaticCompressionPreservesAlphaAndP3()
        try webpCompressionViaCwebpPreservesAlphaAndP3AndSupportsManualConversion()
        try autoFormatConversionPreferencesControlPNGToJPEGAndWebPScope()
        try hdrJPEGAndHEICPreserveAndStripGainMap()
        try rotatedDisplayP3HDRHEICAndLowHeadroomGainMapCompressCleanly()
        try tiffLosslessCompressionAndUnsafeFormatGuards()
        try bmpNeedsFormatConversionAndManualOrAutoConversion()
        try headlessMultiFormatAndHDRAndBMPStatus()
        try displayP3PNGQuantizationPreservesWideGamutWithoutShiftAndProtectsSnapshot()
        try storeOnlyPNGEncoderPreservesPixelsAlphaICCAndDPI()
        oxiPNGAndConcurrencyPoliciesMatchSpecification()
        try zipServiceStoresCompressedImagesAndDeflatesUncompressedBMP()
        try sessionCleanupExcludesActiveLockedSessionAndEvictsNormalizedInputBudget()
        try finderExtensionStateSerializesLaunchReconcileWithAwaitStatus()
        try inspectorParameterSummaryCacheLimitAndItemSwitchBehavior()
        try headlessPNGColorsSingleBudgetAndPerItemCleanupAndBatchInspect()
        try structuralSimilarityReferenceReuseAndFastTransparencyScanMatchScalar()
        try largeBaselineJPEGSSIMMatchesProgressiveAndCompressesWithCjpegli()
        print("CoreTests: PASS")
    }

    private static func compressionAnimationPreservesTimingAndRealProgress() {
        let cycleID = UUID()
        var progress = CompressionProgress(cycleID: cycleID, total: 8, isProcessing: true)
        var fast = CompressionAnimationTimeline(startTime: 0)
        fast.update(progress, at: 0)
        progress.completed = 8
        progress.isProcessing = false
        fast.update(progress, at: 0.2)
        fast.advance(to: 0.59)
        expect(fast.finishStart == nil && !fast.hasArrived(at: 0.59), "a quick task preserves the common opening")
        fast.advance(to: 0.6)
        expect(abs((fast.arrivalTime ?? 0) - 1.08) < 0.001, "a quick task accelerates through travel without shortening diffusion")
        expect(fast.diffusionTime(at: 1.0) == 0, "fog cannot expand before the light reaches the right edge")
        expect(!fast.endingIsComplete(at: 1.80) && fast.endingIsComplete(at: 1.86), "the full ending plays even for an instant task")

        var slow = CompressionAnimationTimeline(startTime: 0)
        progress.completed = 4
        progress.isProcessing = true
        slow.update(progress, at: 0)
        var lastHead = slow.head
        for frame in 1...600 {
            slow.advance(to: Double(frame) / 60)
            expect(slow.head >= lastHead, "stalled progress never makes the light move backward")
            lastHead = slow.head
        }
        let stalledHead = slow.head
        slow.advance(to: 12)
        expect(abs(slow.head - stalledHead) < 0.001 && slow.arrivalTime == nil, "a stalled job holds its position and never invents completion")
        let entryVelocity = slow.velocity
        progress.completed = 8
        progress.isProcessing = false
        slow.update(progress, at: 12)
        slow.advance(to: 12.1)
        expect(slow.velocity >= entryVelocity, "completion accelerates from the current velocity")
        let arrival = slow.arrivalTime!
        expect(!slow.endingIsComplete(at: arrival + 0.77) && slow.endingIsComplete(at: arrival + 0.78), "slow and fast tasks share the same diffusion duration")

        var moving = CompressionAnimationTimeline(startTime: 0)
        progress.isProcessing = true
        moving.update(progress, at: 0)
        for frame in 1...48 { moving.advance(to: Double(frame) / 60) }
        let movingVelocity = moving.velocity
        expect(movingVelocity > 0.2, "the transition is exercised while the light is already moving quickly")
        progress.isProcessing = false
        moving.update(progress, at: 0.8)
        moving.advance(to: 0.81)
        expect(moving.velocity >= movingVelocity, "finishing never slows a light that already has momentum")
        let movingArrival = moving.arrivalTime!
        moving.advance(to: movingArrival)
        expect(abs(moving.head - 354.0 / 360) < 0.0001, "an accelerated ending still reaches the right edge exactly")
    }

    @MainActor
    private static func compressionPresentationTracksOnlyCurrentWork() {
        let model = SessionModel()
        let old = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-old.png"), automaticTrashEnabled: false)
        old.status = .ready
        model.append([old])
        let first = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-first.png"), automaticTrashEnabled: false)
        model.beginCompressionPresentation(for: [first])
        model.append([first])
        model.activities.insert(.processing)
        let cycleID = model.compressionCycleID
        expect(model.compressionProgress.total == 1 && model.compressionProgress.completed == 0, "old results are excluded from the current animation")
        let appended = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-appended.png"), automaticTrashEnabled: false)
        model.beginCompressionPresentation(for: [appended])
        model.append([appended])
        expect(model.compressionCycleID == cycleID && model.compressionProgress.total == 2, "overlapping requests extend the active animation")
        first.status = .noBenefit
        appended.status = .failed("test failure")
        expect(!model.compressionProgress.isFinished, "terminal items still wait for batch bookkeeping")
        model.activities.remove(.processing)
        expect(model.compressionProgress.isFinished && model.compressionProgress.failed == 1, "no-benefit and failed items count as processed without hiding failures")
        model.beginCompressionPresentation(for: [old])
        expect(model.compressionCycleID != cycleID && model.compressionProgress.total == 1, "a later invocation starts a new presentation cycle")
        model.activities.insert(.compressionAnimation)
        expect(model.shouldPauseAutoClose && !model.isBusy, "the visible ending delays auto-close without blocking result actions")
        model.activities.remove(.compressionAnimation)
        expect(!model.shouldPauseAutoClose, "finishing or revealing the animation releases auto-close")
    }

    @MainActor
    private static func inspectorTargetSelectionAndSettingsActivityWorkAsExpected() {
        let model = SessionModel()
        let first = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-1.png"), automaticTrashEnabled: false)
        let second = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-2.png"), automaticTrashEnabled: false)
        let third = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/missing-3.png"), automaticTrashEnabled: false)
        let candidate = CompressionCandidate(
            format: .jpeg,
            url: URL(fileURLWithPath: "/missing-candidate.jpg"),
            byteCount: 12_000,
            ssim: 0.96,
            preset: .balanced,
            backend: .cjpegli
        )
        for item in [first, second, third] {
            item.snapshotURL = item.sourceURL
            item.jpegCandidate = candidate
            item.selectedFormat = .jpeg
            item.status = .ready
        }
        second.reviewRecommended = true
        model.append([first, second, third])

        expect(
            model.preferredInspectorItem()?.id == second.id,
            "without selection, inspector prioritizes the first review-recommended item"
        )
        model.selectedItemIDs = [first.id]
        expect(
            model.preferredInspectorItem()?.id == first.id,
            "with selection, toolbar inspect opens the selected item"
        )
        expect(
            model.preferredInspectorItem(requestedID: third.id)?.id == third.id,
            "double-clicking a card opens that exact item even when another card is selected"
        )

        model.selectAll()
        expect(model.selectedItemIDs == [first.id, second.id, third.id], "selectAll selects every session item")
        model.activities.insert(.settings)
        expect(model.shouldPauseAutoClose && !model.isBusy, "open settings pauses auto-close without blocking session actions")
        model.activities.remove(.settings)
        expect(!model.shouldPauseAutoClose, "closing settings resumes auto-close")
    }

    @MainActor
    private static func zipUndoRemovesOnlyUnmodifiedArtifact() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheZipUndo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let store = try SessionFileStore(baseDirectory: base.appendingPathComponent("sessions", isDirectory: true))
        defer { store.cleanup() }

        let sessionZip = store.rootURL.appendingPathComponent("archive.zip")
        try Data("zip-bytes-v1".utf8).write(to: sessionZip)

        let outDir = base.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let unmodifiedURL = try store.publishArtifact(
            sourceURL: sessionZip,
            requestedURL: outDir.appendingPathComponent("Lithe-test.zip")
        )
        let unmodifiedFingerprint = try store.fingerprint(of: unmodifiedURL)
        let removedOutcome = store.removePublishedArtifactIfUnmodified(
            unmodifiedURL,
            expectedFingerprint: unmodifiedFingerprint
        )
        expect(removedOutcome == .removed, "undoing an unmodified zip removes the published archive")
        expect(!FileManager.default.fileExists(atPath: unmodifiedURL.path), "unmodified zip is deleted from disk")

        let missingOutcome = store.removePublishedArtifactIfUnmodified(
            unmodifiedURL,
            expectedFingerprint: unmodifiedFingerprint
        )
        expect(missingOutcome == .alreadyMissing, "undoing an already-missing zip reports alreadyMissing")

        let modifiedURL = try store.publishArtifact(
            sourceURL: sessionZip,
            requestedURL: outDir.appendingPathComponent("Lithe-modified.zip")
        )
        let originalFingerprint = try store.fingerprint(of: modifiedURL)
        try Data("user-edited-zip".utf8).write(to: modifiedURL)
        let preservedOutcome = store.removePublishedArtifactIfUnmodified(
            modifiedURL,
            expectedFingerprint: originalFingerprint
        )
        expect(preservedOutcome == .preservedChanged, "undoing a user-modified zip refuses to delete it")
        expect(
            (try? Data(contentsOf: modifiedURL)) == Data("user-edited-zip".utf8),
            "user-modified zip contents remain intact"
        )

        let model = SessionModel()
        let artifact = ZipArtifact(
            sessionURL: sessionZip,
            publishedURL: modifiedURL,
            includedItemIDs: [],
            publishedFingerprint: originalFingerprint
        )
        model.zipItems.append(SessionZipItem(artifact: artifact))
        model.bannerUndoAction = .zip(artifact.id)
        model.removeZipRecord(id: artifact.id)
        expect(model.bannerUndoAction == nil, "removing a zip record clears its pending banner undo action")
    }

    private static func compressionSelectionIsConservative() {
        let original: Int64 = 2_000_000
        expect(
            CompressionPolicy.choose(
                inputFormat: .png,
                hasTransparency: true,
                originalBytes: original,
                preset: .balanced,
                png: CandidateFacts(format: .png, byteCount: 1_000_000, ssim: 1),
                jpeg: CandidateFacts(format: .jpeg, byteCount: 100_000, ssim: 1)
            ) == .candidate(format: .png, reviewRecommended: false),
            "transparent PNG never selects JPEG"
        )
        expect(
            CompressionPolicy.choose(
                inputFormat: .png,
                hasTransparency: false,
                originalBytes: original,
                preset: .balanced,
                png: CandidateFacts(format: .png, byteCount: 1_000_000, ssim: 1),
                jpeg: CandidateFacts(format: .jpeg, byteCount: 700_000, ssim: 0.96)
            ) == .candidate(format: .jpeg, reviewRecommended: false),
            "high-quality JPEG wins only with at least twenty percent additional saving"
        )
        expect(
            CompressionPolicy.choose(
                inputFormat: .png,
                hasTransparency: false,
                originalBytes: original,
                preset: .balanced,
                png: CandidateFacts(format: .png, byteCount: 1_950_000, ssim: 1),
                jpeg: CandidateFacts(format: .jpeg, byteCount: 1_000_000, ssim: 0.96)
            ) == .candidate(format: .jpeg, reviewRecommended: false),
            "a quality-valid PNG baseline may prove JPEG dominance without meeting the PNG savings threshold"
        )
        expect(
            CompressionPolicy.choose(
                inputFormat: .png,
                hasTransparency: false,
                originalBytes: original,
                preset: .balanced,
                png: CandidateFacts(format: .png, byteCount: 1_000_000, ssim: 1),
                jpeg: CandidateFacts(format: .jpeg, byteCount: 880_000, ssim: 0.92)
            ) == .candidate(format: .png, reviewRecommended: true),
            "ambiguous JPEG keeps PNG and recommends review"
        )
        expect(
            CompressionPolicy.choose(
                inputFormat: .png,
                hasTransparency: false,
                originalBytes: original,
                preset: .balanced,
                png: nil,
                jpeg: CandidateFacts(format: .jpeg, byteCount: 500_000, ssim: 0.94)
            ) == .noBenefit,
            "a missing conservative PNG candidate blocks automatic JPEG publication"
        )
        expect(
            !CompressionPolicy.hasEffectiveSaving(originalBytes: 100_000, resultBytes: 95_000),
            "small absolute savings are ignored"
        )
    }

    @MainActor
    private static func advancedQualityMappingAndPoliciesAreExact() {
        let expected = [
            QualityEncodingParameters(jpegQualityPercent: 68, referenceSSIM: 0.78),
            QualityEncodingParameters(jpegQualityPercent: 72, referenceSSIM: 0.80),
            QualityEncodingParameters(jpegQualityPercent: 76, referenceSSIM: 0.83),
            QualityEncodingParameters(jpegQualityPercent: 80, referenceSSIM: 0.85),
            QualityEncodingParameters(jpegQualityPercent: 83, referenceSSIM: 0.88),
            QualityEncodingParameters(jpegQualityPercent: 86, referenceSSIM: 0.90),
            QualityEncodingParameters(jpegQualityPercent: 90, referenceSSIM: 0.93),
            QualityEncodingParameters(jpegQualityPercent: 94, referenceSSIM: 0.95),
            QualityEncodingParameters(jpegQualityPercent: 95, referenceSSIM: 0.97),
            QualityEncodingParameters(jpegQualityPercent: 96, referenceSSIM: 0.98),
        ]
        expect(
            QualityLevel.allCases.map(\.parameters) == expected,
            "all ten advanced levels use the exact production encoding map"
        )
        expect(
            QualityPreset.smaller.qualityLevel == .four
                && QualityPreset.balanced.qualityLevel == .six
                && QualityPreset.clearer.qualityLevel == .eight,
            "the three quick presets anchor levels four, six, and eight"
        )
        expect(
            CompressionQuality.default == .preset(.balanced)
                && CompressionQuality.default.level == .six,
            "initial compression defaults to balanced level six"
        )
        expect(
            CompressionQuality.advanced(.three).displayName == "高级 · 3/10",
            "a custom level keeps its advanced identity when the control collapses"
        )

        let candidateURL = URL(fileURLWithPath: "/tmp/quality-candidate.png")
        let belowReference = CompressionCandidate(
            format: .png,
            url: candidateURL,
            byteCount: 1,
            ssim: 0.979,
            quality: .advanced(.two)
        )
        let equalToReference = CompressionCandidate(
            format: .png,
            url: candidateURL,
            byteCount: 1,
            ssim: 0.98,
            quality: .advanced(.two)
        )
        let sameScoreLowerReference = CompressionCandidate(
            format: .jpeg,
            url: candidateURL,
            byteCount: 1,
            ssim: 0.79,
            quality: .advanced(.one)
        )
        expect(belowReference.isBelowReferenceQuality, "PNG quality below 0.98 is flagged")
        expect(!equalToReference.isBelowReferenceQuality, "PNG quality equal to 0.98 is accepted")
        expect(
            !sameScoreLowerReference.isBelowReferenceQuality,
            "each candidate uses the reference for its own quality level"
        )

        let item = SessionItem(
            requestID: UUID(),
            sourceURL: URL(fileURLWithPath: "/tmp/quality.png"),
            automaticTrashEnabled: false
        )
        let pngCandidate = CompressionCandidate(
            format: .png,
            url: URL(fileURLWithPath: "/tmp/quality-png.png"),
            byteCount: 80_000,
            ssim: 0.79,
            quality: .advanced(.two)
        )
        item.pngCandidates = [pngCandidate]
        item.selectedPNGCandidateID = pngCandidate.id
        item.jpegCandidate = CompressionCandidate(
            format: .jpeg,
            url: URL(fileURLWithPath: "/tmp/quality-jpeg.jpg"),
            byteCount: 60_000,
            ssim: 0.96,
            quality: .advanced(.nine)
        )
        item.selectedFormat = .png
        expect(item.selectedCandidate?.quality == .advanced(.two), "PNG retains its own custom level")
        item.selectedFormat = .jpeg
        expect(item.selectedCandidate?.quality == .advanced(.nine), "JPEG retains its own custom level")

        expect(
            !AdvancedQualityInteractionPolicy.shouldSubmit(
                level: .one,
                isEditing: true,
                currentQuality: .advanced(.ten)
            ),
            "moving the advanced slider does not submit while editing"
        )
        expect(
            AdvancedQualityInteractionPolicy.shouldSubmit(
                level: .one,
                isEditing: false,
                currentQuality: .advanced(.ten)
            ),
            "a settled discrete level submits once"
        )
        expect(
            !AdvancedQualityInteractionPolicy.shouldSubmit(
                level: .one,
                isEditing: false,
                currentQuality: .advanced(.one)
            ),
            "the current advanced level does not trigger duplicate recompression"
        )
        expect(
            !AdvancedQualityInteractionPolicy.shouldScheduleSettledChange(
                level: .four,
                isEditing: false,
                displayedQuality: .preset(.smaller)
            ),
            "programmatic synchronization to another candidate does not schedule recompression"
        )
        expect(
            AdvancedQualityInteractionPolicy.shouldScheduleSettledChange(
                level: .five,
                isEditing: false,
                displayedQuality: .preset(.smaller)
            ),
            "a settled keyboard or step change schedules the newly selected level"
        )

        expect(
            ExplicitRecompressionPolicy.accepts(originalBytes: 100_000, resultBytes: 99_999),
            "explicit Inspector recompression accepts any non-empty result smaller than the original"
        )
        expect(
            !CompressionPolicy.hasEffectiveSaving(originalBytes: 100_000, resultBytes: 99_999),
            "automatic compression keeps the original savings floor"
        )
        expect(
            CompressionPolicy.choose(
                inputFormat: .jpeg,
                hasTransparency: false,
                originalBytes: 100_000,
                preset: .balanced,
                png: nil,
                jpeg: CandidateFacts(format: .jpeg, byteCount: 99_999, ssim: 1)
            ) == .noBenefit,
            "automatic selection does not inherit the relaxed explicit-recompression rule"
        )
    }

    private static func pngPaletteCandidatePolicyKeepsOnlyEffectiveResults() {
        expect(
            PNGPaletteCandidatePolicy.maximumColors == [64, 128, 192, 256]
                && PNGPaletteCandidatePolicy.additionalPreparationOrder == [192, 128, 64]
                && PNGPaletteCandidatePolicy.initialMaximumColors == 256,
            "PNG palette budgets and preparation order stay fixed"
        )

        func candidate(
            maximumColors: Int?,
            bytes: Int64,
            id: UUID = UUID()
        ) -> CompressionCandidate {
            CompressionCandidate(
                id: id,
                format: .png,
                url: URL(fileURLWithPath: "/tmp/palette-\(maximumColors ?? 0)-\(id).png"),
                byteCount: bytes,
                ssim: maximumColors == nil ? 1 : 0.99,
                preset: .balanced,
                backend: maximumColors == nil ? .imageIO : .pngquant,
                pngPaletteMaximumColors: maximumColors
            )
        }

        let c64 = candidate(maximumColors: 64, bytes: 210_000)
        let c128 = candidate(maximumColors: 128, bytes: 280_000)
        let c192 = candidate(maximumColors: 192, bytes: 300_000)
        let c256 = candidate(maximumColors: 256, bytes: 310_000)
        let effective = PNGPaletteCandidatePolicy.effectiveCandidates(
            [c256, c64, c192, c128],
            originalByteCount: 1_000_000,
            preserving: c256.id
        )
        expect(
            effective.compactMap(\.pngPaletteMaximumColors) == [64, 128, 256],
            "only meaningfully smaller palette results remain in smaller-to-clearer order"
        )

        let equalCandidates = [64, 128, 192, 256].map {
            candidate(maximumColors: $0, bytes: 200_000)
        }
        let equalResult = PNGPaletteCandidatePolicy.effectiveCandidates(
            equalCandidates,
            originalByteCount: 1_000_000,
            preserving: equalCandidates.last?.id
        )
        expect(
            equalResult.map(\.pngPaletteMaximumColors) == [256],
            "equivalent palette results collapse to one visible position"
        )

        let nonDecreasing = [
            candidate(maximumColors: 64, bytes: 300_000),
            candidate(maximumColors: 128, bytes: 290_000),
            candidate(maximumColors: 192, bytes: 305_000),
            candidate(maximumColors: 256, bytes: 310_000),
        ]
        let monotonicResult = PNGPaletteCandidatePolicy.effectiveCandidates(
            nonDecreasing,
            originalByteCount: 1_000_000,
            preserving: nonDecreasing.last?.id
        )
        expect(
            monotonicResult.compactMap(\.pngPaletteMaximumColors) == [128, 256],
            "a smaller palette that does not make a smaller file is removed"
        )

        let preservedLossless = candidate(maximumColors: nil, bytes: 360_000)
        let unrelatedLossless = candidate(maximumColors: nil, bytes: 340_000)
        let withLossless = PNGPaletteCandidatePolicy.effectiveCandidates(
            [c64, c128, c192, c256, unrelatedLossless, preservedLossless],
            originalByteCount: 1_000_000,
            preserving: preservedLossless.id
        )
        expect(
            withLossless.last?.id == preservedLossless.id
                && !withLossless.contains(where: { $0.id == unrelatedLossless.id }),
            "only an already-selected lossless fallback is kept at the clear end"
        )
    }

    private static func outputNamingNeverOverwrites() {
        let source = URL(fileURLWithPath: "/tmp/photo.png")
        let directory = URL(fileURLWithPath: "/tmp")
        let first = OutputNaming.compressedURL(
            sourceURL: source,
            format: .jpeg,
            destinationDirectory: directory,
            fileExists: { _ in false }
        )
        expect(first.lastPathComponent == "photo-Lithed.jpg", "output uses the Lithed suffix")

        let existing: Set<String> = ["photo-Lithed.jpg", "photo-Lithed-2.jpg"]
        let result = OutputNaming.compressedURL(
            sourceURL: source,
            format: .jpeg,
            destinationDirectory: directory,
            fileExists: { existing.contains($0.lastPathComponent) }
        )
        expect(result.lastPathComponent == "photo-Lithed-3.jpg", "output suffix increments safely")

        var used = Set(["same.png"])
        expect(
            OutputNaming.uniqueName("same.png", usedNames: &used) == "same-2.png",
            "ZIP duplicate names retain the extension"
        )
    }

    @MainActor
    private static func selectionAndGenerationAreDeterministic() {
        let ids = [UUID(), UUID(), UUID()]
        let first = SelectionPolicy.updatedSelection(
            current: [],
            clickedID: ids[0],
            orderedIDs: ids,
            anchorID: nil,
            command: false,
            shift: false
        )
        let third = SelectionPolicy.updatedSelection(
            current: first.selection,
            clickedID: ids[2],
            orderedIDs: ids,
            anchorID: first.anchor,
            command: false,
            shift: true
        )
        expect(third.selection == Set(ids), "shift selection fills the ordered range")

        let item = SessionItem(
            requestID: UUID(),
            sourceURL: URL(fileURLWithPath: "/tmp/a.png"),
            automaticTrashEnabled: false
        )
        let old = item.beginGeneration()
        _ = item.beginGeneration()
        var applied = false
        expect(!item.applyIfCurrent(generation: old) { applied = true }, "stale generations are rejected")
        expect(!applied, "stale updates cannot mutate session state")
    }

    @MainActor
    private static func resultDragPlanAndMarqueeSelectionAreDeterministic() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheResultDrag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let firstSource = base.appendingPathComponent("First.png")
        let secondSource = base.appendingPathComponent("Second.png")
        let thirdSource = base.appendingPathComponent("Third.png")
        let firstFallback = base.appendingPathComponent("candidate-1-lossy.jpg")
        let secondFallback = base.appendingPathComponent("candidate-2-lossy.jpg")
        let thirdSnapshot = base.appendingPathComponent("source.png")
        let firstPublished = base.appendingPathComponent("First-Lithed.jpg")
        let missingPublished = base.appendingPathComponent("Second-Lithed.jpg")
        for url in [
            firstSource, secondSource, thirdSource, firstFallback, secondFallback,
            thirdSnapshot, firstPublished,
        ] {
            try Data(url.lastPathComponent.utf8).write(to: url)
        }

        func readyItem(source: URL, fallback: URL, published: URL) -> SessionItem {
            let item = SessionItem(
                requestID: UUID(),
                sourceURL: source,
                automaticTrashEnabled: false
            )
            item.jpegCandidate = CompressionCandidate(
                format: .jpeg,
                url: fallback,
                byteCount: 10,
                ssim: 1,
                preset: .balanced
            )
            item.selectedFormat = .jpeg
            item.publishedURL = published
            item.status = .ready
            return item
        }

        let first = readyItem(
            source: firstSource,
            fallback: firstFallback,
            published: firstPublished
        )
        let second = readyItem(
            source: secondSource,
            fallback: secondFallback,
            published: missingPublished
        )
        let third = SessionItem(
            requestID: UUID(),
            sourceURL: thirdSource,
            automaticTrashEnabled: false
        )
        third.snapshotURL = thirdSnapshot
        third.status = .noBenefit

        let model = SessionModel()
        model.append([first, second, third])
        model.selectedItemIDs = [first.id, second.id]
        let selectedDrag = model.prepareImageDrag(id: first.id, modifiers: [])
        expect(
            selectedDrag.map(\.itemID) == [first.id, second.id],
            "dragging a selected card emits every valid selected image in model order"
        )
        expect(
            selectedDrag[0].persistentURL == firstPublished,
            "an existing published result is dragged as its real file URL"
        )
        expect(
            selectedDrag[1].persistentURL == nil
                && selectedDrag[1].fallbackURL == secondFallback
                && selectedDrag[1].displayName == "Second-Lithed.jpg",
            "a removed published result promises the session file under its published name"
        )
        expect(
            selectedDrag[1].displayName != secondFallback.lastPathComponent,
            "a file promise never exposes an internal candidate name"
        )
        expect(
            selectedDrag[1].displayName == missingPublished.lastPathComponent,
            "a file promise preserves the exact published display name for Finder conflict handling"
        )

        let singleDrag = model.prepareImageDrag(id: third.id, modifiers: [])
        expect(
            model.selectedItemIDs == [third.id] && singleDrag.map(\.itemID) == [third.id],
            "dragging an unselected card without modifiers selects and drags only that card"
        )
        expect(
            singleDrag[0].persistentURL == thirdSource
                && singleDrag[0].displayName == "Third.png",
            "a no-benefit item uses the existing original URL and filename"
        )

        model.selectedItemIDs = [first.id]
        let commandDrag = model.prepareImageDrag(id: second.id, modifiers: [.command])
        expect(
            commandDrag.map(\.itemID) == [first.id, second.id],
            "command-dragging an unselected card merges it before creating the drag plan"
        )

        let frames = [
            first.id: CGRect(x: 0, y: 0, width: 96, height: 112),
            second.id: CGRect(x: 104, y: 0, width: 96, height: 112),
            third.id: CGRect(x: 0, y: 122, width: 96, height: 112),
        ]
        let rectangle = CGRect(x: 90, y: 10, width: 40, height: 160)
        let replacement = MarqueeSelectionPolicy.selection(
            cardFrames: frames,
            selectionRect: rectangle,
            baseSelection: [third.id],
            command: false
        )
        expect(
            replacement == [first.id, second.id, third.id],
            "marquee selection includes every intersecting image card"
        )
        let additive = MarqueeSelectionPolicy.selection(
            cardFrames: frames,
            selectionRect: CGRect(x: 110, y: 10, width: 20, height: 20),
            baseSelection: [third.id],
            command: true
        )
        expect(
            additive == [second.id, third.id],
            "command-marquee preserves the selection captured at drag start"
        )

        let dropDirectory = base.appendingPathComponent("FinderDrop", isDirectory: true)
        try FileManager.default.createDirectory(at: dropDirectory, withIntermediateDirectories: false)
        let coordinatedFinalURL = dropDirectory.appendingPathComponent("Second-Lithed copy.jpg")
        var promiseError: Error?
        var completedPromiseID: UUID?
        let delegate = ImageFilePromiseDelegate(
            sourceURL: secondFallback,
            displayName: "Second-Lithed.jpg",
            onCompletion: { completedPromiseID = $0 }
        )
        let provider = NSFilePromiseProvider(fileType: UTType.jpeg.identifier, delegate: delegate)
        expect(
            delegate.filePromiseProvider(provider, fileNameForType: UTType.jpeg.identifier)
                == "Second-Lithed.jpg",
            "the promise advertises its exact display name without pre-uniquing it"
        )
        delegate.filePromiseProvider(
            provider,
            writePromiseTo: coordinatedFinalURL,
            completionHandler: { promiseError = $0 }
        )
        expect(promiseError == nil, "the promise writes successfully to Finder's supplied URL")
        let promisedData = try Data(contentsOf: coordinatedFinalURL)
        expect(
            promisedData == Data(secondFallback.lastPathComponent.utf8),
            "the promise writes only to the receiver-coordinated final URL"
        )
        expect(
            !FileManager.default.fileExists(
                atPath: coordinatedFinalURL.appendingPathComponent("Second-Lithed.jpg").path
            ),
            "the promise does not append its display name to the supplied final URL"
        )
        expect(completedPromiseID == delegate.id, "the promise reports materialization completion")
    }

    @MainActor
    private static func resultPercentageUsesSelectedCandidateBytes() {
        let item = SessionItem(
            requestID: UUID(),
            sourceURL: URL(fileURLWithPath: "/tmp/PixPin.png"),
            automaticTrashEnabled: false
        )
        item.originalByteCount = 69_748
        let pngCandidate = CompressionCandidate(
            format: .png,
            url: URL(fileURLWithPath: "/tmp/PixPin-Lithed.png"),
            byteCount: 16_388,
            ssim: 0.995,
            preset: .balanced,
            backend: .pngquant
        )
        item.pngCandidates = [pngCandidate]
        item.selectedPNGCandidateID = pngCandidate.id
        item.selectedFormat = .png
        item.status = .ready
        expect(item.resultByteCount == 16_388, "ready item exposes selected candidate bytes")
        expect(item.reductionPercent == 77, "small PNG reduction rounds to the card percentage")

        item.selectedFormat = nil
        item.status = .noBenefit
        expect(item.resultByteCount == item.originalByteCount, "no-benefit item uses original bytes")
        expect(item.reductionPercent == 0, "no-benefit card exposes a zero-percent result")

        let model = SessionModel()
        expect(model.allowsResultPanelPresentation, "result panel is initially allowed")
        model.activities.insert(.inspector)
        expect(
            !model.allowsResultPanelPresentation,
            "result panel stays hidden while the inspector is open"
        )
        model.activities.remove(.inspector)
        model.isClosing = true
        expect(!model.allowsResultPanelPresentation, "closing suppresses result panel presentation")
    }

    private static func inspectorViewportClampsOverscroll() {
        let clipView = InspectorCenteringClipView()
        clipView.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 1_000, height: 800))

        let beforeStart = clipView.constrainBoundsRect(
            NSRect(x: -80, y: -60, width: 400, height: 300)
        )
        expect(beforeStart.origin == .zero, "zoomed image cannot expose blank space before its edges")

        let afterEnd = clipView.constrainBoundsRect(
            NSRect(x: 900, y: 700, width: 400, height: 300)
        )
        expect(
            afterEnd.origin == NSPoint(x: 600, y: 500),
            "zoomed image cannot expose blank space after its edges"
        )

        clipView.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 80))
        let fullyVisible = clipView.constrainBoundsRect(
            NSRect(x: 0, y: 0, width: 400, height: 300)
        )
        expect(
            fullyVisible.origin == NSPoint(x: -150, y: -110),
            "a fully visible small image is centered and may have surrounding space"
        )
    }

    private static func inspectorBackgroundChoicesAreUnified() {
        expect(
            InspectorBackground.allCases == [.transparent, .black, .white],
            "inspector exposes only transparent, black, and white canvas backgrounds"
        )
    }

    @MainActor
    private static func inspectorViewportUsesOneCanonicalCenter() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheInspectorViewport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let imageURL = base.appendingPathComponent("viewport.png")
        try makeTestPNG(at: imageURL, transparent: false, frameCount: 1)

        let group = SynchronizedViewportGroup()
        let first = InspectorCanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        let second = InspectorCanvasView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
        for canvas in [first, second] {
            canvas.viewportGroup = group
            canvas.update(
                url: imageURL,
                displaySize: nil,
                background: .transparent,
                isSelected: false,
                onSelect: { }
            )
            canvas.layoutSubtreeIfNeeded()
            group.register(canvas)
        }

        group.resetToActualSize()
        group.setViewport(
            ViewportState(magnification: 1, centerX: 0.75, centerY: 0.7),
            from: first
        )
        let firstState = first.viewportState
        let secondState = second.viewportState
        expect(abs(firstState.centerX - 0.75) < 0.001, "same-scale updates still move the viewport center")
        expect(abs(firstState.centerY - 0.7) < 0.001, "same-scale updates still move the vertical center")
        expect(
            abs(firstState.centerX - secondState.centerX) < 0.001
                && abs(firstState.centerY - secondState.centerY) < 0.001,
            "all inspector columns share one normalized image-space center"
        )
    }

    @MainActor
    private static func inspectorJPEGKeepsTwoCanvasColumnsAfterNavigation() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheInspectorJPEG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let jpegSource = base.appendingPathComponent("source.jpg")
        let jpegCandidateURL = base.appendingPathComponent("candidate.jpg")
        let pngSource = base.appendingPathComponent("source.png")
        let pngCandidateURL = base.appendingPathComponent("candidate.png")
        try makeTestJPEG(at: jpegSource, dpi: 144)
        try makeTestJPEG(at: jpegCandidateURL, dpi: 144, quality: 0.8)
        try makeTestPNG(at: pngSource, transparent: true, frameCount: 1)
        try makeTestPNG(at: pngCandidateURL, transparent: true, frameCount: 1)

        let jpegItem = SessionItem(
            requestID: UUID(),
            sourceURL: jpegSource,
            automaticTrashEnabled: false
        )
        jpegItem.snapshotURL = jpegSource
        jpegItem.originalByteCount = 100_000
        jpegItem.jpegCandidate = CompressionCandidate(
            format: .jpeg,
            url: jpegCandidateURL,
            byteCount: 70_000,
            ssim: 0.98,
            preset: .balanced,
            backend: .cjpegli
        )
        jpegItem.selectedFormat = .jpeg
        jpegItem.status = .ready

        let pngItem = SessionItem(
            requestID: UUID(),
            sourceURL: pngSource,
            automaticTrashEnabled: false
        )
        pngItem.snapshotURL = pngSource
        pngItem.originalByteCount = 100_000
        let pngCandidate = CompressionCandidate(
            format: .png,
            url: pngCandidateURL,
            byteCount: 70_000,
            ssim: 0.98,
            preset: .balanced,
            backend: .pngquant
        )
        pngItem.pngCandidates = [pngCandidate]
        pngItem.selectedPNGCandidateID = pngCandidate.id
        pngItem.jpegCandidate = CompressionCandidate(
            format: .jpeg,
            url: jpegCandidateURL,
            byteCount: 60_000,
            ssim: 0.96,
            preset: .balanced,
            backend: .cjpegli
        )
        pngItem.selectedFormat = .png
        pngItem.hasTransparency = true
        pngItem.status = .ready

        let model = SessionModel()
        model.append([jpegItem, pngItem])
        model.inspectorItemID = pngItem.id
        let actions = InspectorActions(
            close: { },
            previous: { },
            next: { },
            selectItem: { model.inspectorItemID = $0 },
            selectCandidate: { _ in },
            recompress: { _ in },
            resize: { _ in },
            preparePNGPaletteCandidates: { },
            selectPNGCandidate: { _ in }
        )
        let hostingView = NSHostingView(rootView: InspectorView(model: model, actions: actions))
        hostingView.frame = NSRect(x: 0, y: 0, width: 1_200, height: 690)
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(
            model.visitedInspectorItemIDs.contains(pngItem.id)
                && !model.visitedInspectorItemIDs.contains(jpegItem.id),
            "opening inspector marks only the viewed item as visited"
        )

        model.inspectorItemID = jpegItem.id
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()
        expect(
            model.visitedInspectorItemIDs.contains(pngItem.id)
                && model.visitedInspectorItemIDs.contains(jpegItem.id),
            "switching inspector items records visited state for previously viewed filenames"
        )

        func canvases(in view: NSView) -> [InspectorCanvasView] {
            let current = (view as? InspectorCanvasView).map { [$0] } ?? []
            return current + view.subviews.flatMap(canvases)
        }
        let jpegCanvases = canvases(in: hostingView)
        expect(jpegCanvases.count == 2, "JPEG inspector keeps original and candidate canvases")
        expect(
            jpegCanvases.allSatisfy { $0.frame.width > 420 && $0.frame.height > 500 },
            "JPEG inspector keeps both canvas columns visibly laid out"
        )
        expect(
            jpegCanvases.allSatisfy { canvas in
                canvas.clipsToBounds
                    && canvas.subviews.first?.frame.size == canvas.bounds.size
            },
            "native inspector scroll views stay clipped and constrained to their columns"
        )
    }

    @MainActor
    private static func sessionModelRecordRemovalPreservesFiles() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheRecordRemoval-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let source = base.appendingPathComponent("source.png")
        let snapshot = base.appendingPathComponent("snapshot.png")
        let candidateURL = base.appendingPathComponent("candidate.png")
        let published = base.appendingPathComponent("published.png")
        let zipSession = base.appendingPathComponent("session.zip")
        let zipPublished = base.appendingPathComponent("published.zip")
        for url in [source, snapshot, candidateURL, published, zipSession, zipPublished] {
            try Data("preserve \(url.lastPathComponent)".utf8).write(to: url)
        }

        let item = SessionItem(
            requestID: UUID(),
            sourceURL: source,
            automaticTrashEnabled: false
        )
        item.status = .ready
        item.snapshotURL = snapshot
        let pngCandidate = CompressionCandidate(
            format: .png,
            url: candidateURL,
            byteCount: 1,
            ssim: 1,
            preset: .balanced
        )
        item.pngCandidates = [pngCandidate]
        item.selectedPNGCandidateID = pngCandidate.id
        item.selectedFormat = .png
        item.publishedURL = published

        let model = SessionModel()
        model.append([item])
        model.selectedItemIDs = [item.id]
        model.selectionAnchorID = item.id
        model.inspectorItemID = item.id

        let zipItem = SessionZipItem(artifact: ZipArtifact(
            sessionURL: zipSession,
            publishedURL: zipPublished,
            includedItemIDs: [item.id]
        ))
        model.zipItems.append(zipItem)

        model.removeImageRecord(id: item.id)
        expect(model.items.isEmpty, "removing an image record removes only its model entry")
        expect(!model.selectedItemIDs.contains(item.id), "image record removal clears selection")
        expect(model.selectionAnchorID == nil, "image record removal clears the selection anchor")
        expect(model.inspectorItemID == nil, "image record removal clears the inspector reference")

        model.removeZipRecord(id: zipItem.id)
        expect(model.zipItems.isEmpty, "removing a ZIP record removes only its model entry")
        for url in [source, snapshot, candidateURL, published, zipSession, zipPublished] {
            expect(
                FileManager.default.fileExists(atPath: url.path),
                "record removal preserves \(url.lastPathComponent) on disk"
            )
        }
    }

    private static func batchClipboardAndCommitGateAreSafe() {
        let original = URL(fileURLWithPath: "/tmp/original.png")
        let compressed = URL(fileURLWithPath: "/tmp/compressed.jpg")
        expect(
            ClipboardBatchPolicy.URLs(for: [.noBenefit(original)]).isEmpty,
            "single no-benefit result leaves the clipboard untouched"
        )
        expect(
            ClipboardBatchPolicy.URLs(for: [.ready(compressed), .noBenefit(original), .failed])
                == [compressed, original],
            "batch clipboard preserves ready and no-benefit positions"
        )

        let gate = GenerationCommitGate()
        let itemID = UUID()
        let stale = gate.begin(itemID: itemID)
        let current = gate.begin(itemID: itemID)
        var staleCommitted = false
        let staleResult: Int? = gate.commitIfCurrent(itemID: itemID, generation: stale) {
            staleCommitted = true
            return 1
        }
        expect(staleResult == nil && !staleCommitted, "stale generation cannot enter the commit body")
        let currentResult = gate.commitIfCurrent(itemID: itemID, generation: current) { 2 }
        expect(currentResult == 2, "current generation commits exactly once")
        gate.cancelAll()
        let afterCancel = gate.begin(itemID: itemID)
        let cancelledResult: Int? = gate.commitIfCurrent(itemID: itemID, generation: afterCancel) { 3 }
        expect(cancelledResult == nil, "session cancellation closes the publication gate")

        let cancellation = SessionCancellationState()
        expect(!cancellation.isCancelled, "session begins active")
        cancellation.cancel()
        expect(cancellation.isCancelled, "session cancellation is visible to queued work")

        let duplicate = URL(fileURLWithPath: "/tmp/../tmp/original.png")
        expect(
            TrashDeduplication.uniqueStandardizedURLs([original, duplicate]) == [original],
            "Trash source URLs are standardized and deduplicated"
        )
    }

    private static func fileLifecyclePreservesChangedOutputs() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let source = base.appendingPathComponent("source.png")
        try Data(repeating: 7, count: 64_000).write(to: source)
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let snapshotData = try Data(contentsOf: snapshot)
        let sourceData = try Data(contentsOf: source)
        expect(snapshotData == sourceData, "snapshot preserves source bytes")
        expect(store.contentsMatch(source, snapshot), "unchanged original still matches its snapshot")
        try Data(repeating: 8, count: 64_000).write(to: source)
        expect(!store.contentsMatch(source, snapshot), "a replaced original is ineligible for trash")
        try sourceData.write(to: source)

        let candidate = base.appendingPathComponent("candidate.jpg")
        try Data(repeating: 3, count: 32_000).write(to: candidate)
        let publication = try store.publishInitial(
            candidateURL: candidate,
            sourceURL: source,
            format: .jpeg,
            fixedDestinationDirectory: base
        )
        try Data("user edit".utf8).write(to: publication.0)
        let replacement = base.appendingPathComponent("replacement.jpg")
        try Data(repeating: 4, count: 24_000).write(to: replacement)
        let republished = try store.republish(
            candidateURL: replacement,
            sourceURL: source,
            format: .jpeg,
            currentPublishedURL: publication.0,
            currentFingerprint: publication.1,
            fixedDestinationDirectory: base
        )
        expect(republished.preservedOldOutput, "externally changed output is preserved")
        expect(FileManager.default.fileExists(atPath: publication.0.path), "changed output remains on disk")
        expect(republished.0 != publication.0, "replacement receives a new safe URL")

        let stableReplacement = base.appendingPathComponent("stable-replacement.jpg")
        try Data(repeating: 5, count: 20_000).write(to: stableReplacement)
        let stable = try store.republish(
            candidateURL: stableReplacement,
            sourceURL: source,
            format: .jpeg,
            currentPublishedURL: republished.0,
            currentFingerprint: republished.1,
            fixedDestinationDirectory: base
        )
        expect(stable.0 == republished.0, "an untouched same-format output updates at the same URL")
        expect(!stable.preservedOldOutput, "untouched output does not create a visible preserved copy")
        let stableData = try Data(contentsOf: stable.0)
        expect(stableData == Data(repeating: 5, count: 20_000), "same-URL update publishes new bytes")
        let leftoverBackups = try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasPrefix(".lithe-backup-") }
        expect(leftoverBackups.isEmpty, "same-URL update removes its verified backup")
    }

    private static func abandonedSessionCleanupRequiresLitheManifest() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheCleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let store = try SessionFileStore(baseDirectory: base)
        let ownedSession = store.rootURL
        let decoy = base.appendingPathComponent("session-decoy", isDirectory: true)
        try FileManager.default.createDirectory(at: decoy, withIntermediateDirectories: false)
        try Data("not a Lithe manifest".utf8).write(
            to: decoy.appendingPathComponent(".lithe-session")
        )

        SessionFileStore.cleanAbandonedSessions(baseDirectory: base)
        expect(
            !FileManager.default.fileExists(atPath: ownedSession.path),
            "startup removes an abandoned directory with Lithe's exact manifest"
        )
        expect(
            FileManager.default.fileExists(atPath: decoy.path),
            "startup preserves lookalike directories without Lithe's exact manifest"
        )
    }

    private static func pasteboardContractUsesSharedTypes() throws {
        expect(LithePasteboard.generatedFilesType.rawValue == "com.lithe.generated-files", "marker contract")
        expect(LithePasteboard.requestIDType.rawValue == "com.lithe.request-id", "request ID contract")
        let board = NSPasteboard(name: NSPasteboard.Name("LitheTests-\(UUID().uuidString)"))
        let file = URL(fileURLWithPath: "/tmp/result.png")
        let requestID = UUID()
        LithePasteboard.write(fileURLs: [file], requestID: requestID, to: board)
        expect(board.types?.contains(LithePasteboard.generatedFilesType) == true, "marker is present")
        expect(board.string(forType: LithePasteboard.requestIDType) == requestID.uuidString, "request UUID is UTF-8 text")
        let urls = board.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        expect(urls == [file], "file URLs share the same pasteboard content")
    }

    private static func imagePipelineProducesValidatedCandidates() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheImages-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let source = base.appendingPathComponent("opaque.png")
        try makeTestPNG(at: source, transparent: false, frameCount: 1)
        let decoded = try ImageDecoder.decode(source)
        expect(decoded.format == .png && !decoded.hasTransparency, "opaque PNG analysis")
        expect(!decoded.hasEmbeddedICCProfile, "ordinary sRGB PNG has no embedded ICC profile")
        expect(StructuralSimilarity.score(reference: decoded.image, candidate: decoded.image) > 0.9999, "identical SSIM")

        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let pngquantArguments = base.appendingPathComponent("pngquant-arguments")
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\n' BEGIN "$@" >> '\(pngquantArguments.path)'
            exec '\(vendoredTools.appendingPathComponent("pngquant").path)' "$@"
            """,
            to: tools.appendingPathComponent("pngquant")
        )
        try writeExecutableScript(
            """
            #!/bin/sh
            exec '\(vendoredTools.appendingPathComponent("oxipng").path)' "$@"
            """,
            to: tools.appendingPathComponent("oxipng")
        )
        for name in ["cjpegli", "jpegtran"] {
            try FileManager.default.createSymbolicLink(
                at: tools.appendingPathComponent(name),
                withDestinationURL: vendoredTools.appendingPathComponent(name)
            )
        }
        let vendoredRunner = ToolRunner(toolsDirectory: tools)
        let engine = CompressionEngine(toolRunner: vendoredRunner)
        let result = try engine.compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(result.pngCandidate != nil, "PNG candidate exists")
        expect(result.jpegCandidate != nil, "opaque PNG receives JPEG candidate")
        expect(
            result.pngCandidate?.quality == .preset(.balanced)
                && result.jpegCandidate?.quality == .preset(.balanced)
                && result.pngCandidate?.quality.level == .six,
            "automatic initial candidates are encoded at balanced level six"
        )
        expect(result.jpegCandidate?.backend == .cjpegli, "opaque PNG uses bundled Jpegli")
        expect(result.pngCandidate?.ssim ?? 0 > 0.99, "lossless fallback remains faithful")
        let initialPaletteCandidate = result.pngCandidates.first {
            $0.pngPaletteMaximumColors == PNGPaletteCandidatePolicy.initialMaximumColors
        }
        expect(
            initialPaletteCandidate?.backend == .pngquant,
            "initial PNG compression records its real 256-color palette ceiling"
        )
        let initialArguments = try String(contentsOf: pngquantArguments, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        expect(
            initialArguments.contains("0-100")
                && initialArguments.contains("256")
                && initialArguments.filter({ $0 == "BEGIN" }).count == 1,
            "initial PNG compression invokes pngquant once with quality 0-100 and a 256-color ceiling"
        )
        let bestEffortPNG = try engine.recompress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 2,
            format: .png,
            quality: .preset(.balanced),
            fileStore: store
        )
        expect(
            bestEffortPNG.backend == .pngquant,
            "high-color PNG uses best-effort pngquant instead of falling back "
                + "(backend=\(bestEffortPNG.backend), ssim=\(bestEffortPNG.ssim))"
        )

        let paletteURL = base.appendingPathComponent("palette-friendly.png")
        try makeTestPNG(
            at: paletteURL,
            transparent: false,
            frameCount: 1,
            image: makePaletteFriendlyImage()
        )
        let paletteID = UUID()
        let paletteSnapshot = try store.createSnapshot(sourceURL: paletteURL, itemID: paletteID)
        let paletteResult = try CompressionEngine(toolRunner: vendoredRunner).compress(
            snapshotURL: paletteSnapshot,
            itemID: paletteID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(
            paletteResult.pngCandidate?.backend == .pngquant,
            "palette-friendly PNG is actually encoded by bundled pngquant "
                + "(backend=\(String(describing: paletteResult.pngCandidate?.backend)), "
                + "failures=\(paletteResult.candidateFailureMessage ?? "none"))"
        )

        let solidURL = base.appendingPathComponent("solid.png")
        try makeTestPNG(
            at: solidURL,
            transparent: false,
            frameCount: 1,
            image: makeSolidImage(red: 220, green: 30, blue: 40, alpha: 255)
        )
        let solidID = UUID()
        let solidSnapshot = try store.createSnapshot(sourceURL: solidURL, itemID: solidID)
        let solidInitial = try engine.compress(
            snapshotURL: solidSnapshot,
            itemID: solidID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        let solidGenerated = try engine.preparePNGPaletteCandidates(
            snapshotURL: solidSnapshot,
            itemID: solidID,
            generation: 2,
            existingCandidates: solidInitial.pngCandidates,
            fileStore: store
        )
        let solidVisible = PNGPaletteCandidatePolicy.effectiveCandidates(
            solidInitial.pngCandidates + solidGenerated,
            originalByteCount: solidInitial.originalByteCount,
            preserving: solidInitial.selectedFormat == .png ? solidInitial.selectedPNGCandidateID : nil
        )
        expect(solidVisible.count == 1, "a solid-color PNG exposes only one effective result")

        let displayP3URL = base.appendingPathComponent("display-p3.png")
        guard let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            expect(false, "Display P3 color space is available")
            return
        }
        try makeTestPNG(
            at: displayP3URL,
            transparent: false,
            frameCount: 1,
            colorSpace: displayP3,
            dpi: 144
        )
        let decodedDisplayP3 = try ImageDecoder.decode(displayP3URL)
        expect(decodedDisplayP3.hasEmbeddedICCProfile, "Display P3 PNG retains its embedded iCCP profile")
        let displayP3ID = UUID()
        let displayP3Snapshot = try store.createSnapshot(
            sourceURL: displayP3URL,
            itemID: displayP3ID
        )
        let displayP3Result = try CompressionEngine(toolRunner: vendoredRunner).compress(
            snapshotURL: displayP3Snapshot,
            itemID: displayP3ID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(
            displayP3Result.jpegCandidate?.backend == .cjpegli,
            "Display P3 is encoded by Jpegli instead of silently falling back"
        )
        expect(
            displayP3Result.jpegCandidate?.ssim ?? 0 >= QualityPreset.balanced.minimumSSIM,
            "Display P3 Jpegli output passes color-managed quality validation"
        )
        if let jpegURL = displayP3Result.jpegCandidate?.url {
            let displayP3JPEG = try ImageDecoder.decode(jpegURL)
            expect(
                displayP3JPEG.iccProfile != nil,
                "Display P3 Jpegli output retains an embedded color profile"
            )
        }

        let transparentURL = base.appendingPathComponent("transparent.png")
        try makeTestPNG(
            at: transparentURL,
            transparent: true,
            frameCount: 1,
            colorSpace: displayP3,
            dpi: 144
        )
        let transparentID = UUID()
        let transparentSnapshot = try store.createSnapshot(sourceURL: transparentURL, itemID: transparentID)
        let transparentResult = try CompressionEngine(toolRunner: vendoredRunner).compress(
            snapshotURL: transparentSnapshot,
            itemID: transparentID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(transparentResult.hasTransparency, "transparent pixels are detected")
        expect(transparentResult.jpegCandidate == nil, "transparent PNG never generates JPEG")
        let prepared = try engine.preparePNGPaletteCandidates(
            snapshotURL: transparentSnapshot,
            itemID: transparentID,
            generation: 2,
            existingCandidates: transparentResult.pngCandidates,
            fileStore: store
        )
        expect(
            Set(prepared.compactMap(\.pngPaletteMaximumColors)) == Set([64, 128, 192]),
            "dynamic PNG preparation reuses 256 and generates the three missing budgets"
        )
        for candidate in prepared {
            let preparedImage = try ImageDecoder.decode(candidate.url)
            expect(candidate.backend == .pngquant, "dynamic PNG candidates never use ImageIO fallback")
            expect(preparedImage.format == .png, "dynamic candidate remains PNG")
            expect(
                preparedImage.image.width == 512 && preparedImage.image.height == 384,
                "dynamic candidate preserves pixel dimensions"
            )
            expect(preparedImage.hasTransparency, "dynamic candidate preserves transparent pixels")
            expect(preparedImage.iccProfile != nil, "dynamic candidate preserves its ICC profile")
            expect(
                abs((preparedImage.dpiWidth ?? 0) - 144) < 0.5
                    && abs((preparedImage.dpiHeight ?? 0) - 144) < 0.5,
                "dynamic candidate preserves DPI"
            )
        }

        let animated = base.appendingPathComponent("animated.png")
        try makeTestPNG(at: animated, transparent: false, frameCount: 2)
        expectThrows("animated PNG is rejected") { _ = try ImageDecoder.decode(animated) }

        let singleFrameAPNG = base.appendingPathComponent("single-frame-apng.png")
        var synthetic = Data([137, 80, 78, 71, 13, 10, 26, 10])
        synthetic.append(contentsOf: [0, 0, 0, 8, 97, 99, 84, 76])
        synthetic.append(Data(repeating: 0, count: 12))
        try synthetic.write(to: singleFrameAPNG)
        expect(PNGAnimationDetector.containsAnimationControl(at: singleFrameAPNG), "single-frame acTL is detected")
        expectThrows("single-frame APNG is rejected before decode") {
            _ = try ImageDecoder.decode(singleFrameAPNG)
        }
    }

    private static func imageDecoderDistinguishesAlphaChannelFromTransparency() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheAlphaPixels-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let opaqueImage = makeTinyRGBAImage(hasTransparentPixel: false)
        let transparentImage = makeTinyRGBAImage(hasTransparentPixel: true)
        expect(imageDeclaresAlphaChannel(opaqueImage), "opaque RGBA fixture declares an alpha channel")
        expect(imageDeclaresAlphaChannel(transparentImage), "transparent fixture declares an alpha channel")

        let opaqueURL = base.appendingPathComponent("small-opaque-rgba.png")
        let transparentURL = base.appendingPathComponent("small-transparent-rgba.png")
        try makeTestPNG(
            at: opaqueURL,
            transparent: false,
            frameCount: 1,
            image: opaqueImage
        )
        try makeTestPNG(
            at: transparentURL,
            transparent: true,
            frameCount: 1,
            image: transparentImage
        )

        guard let opaqueSource = CGImageSourceCreateWithURL(opaqueURL as CFURL, nil),
              let rawOpaque = CGImageSourceCreateImageAtIndex(opaqueSource, 0, nil),
              let transparentSource = CGImageSourceCreateWithURL(transparentURL as CFURL, nil),
              let rawTransparent = CGImageSourceCreateImageAtIndex(transparentSource, 0, nil) else {
            expect(false, "RGBA PNG fixtures remain decodable through ImageIO")
            return
        }
        expect(imageDeclaresAlphaChannel(rawOpaque), "encoded opaque PNG keeps its alpha channel")
        expect(imageDeclaresAlphaChannel(rawTransparent), "encoded transparent PNG keeps its alpha channel")

        let opaqueDecoded = try ImageDecoder.decode(opaqueURL)
        let transparentDecoded = try ImageDecoder.decode(transparentURL)
        expect(!opaqueDecoded.hasTransparency, "alpha=255 pixels are treated as fully opaque")
        expect(transparentDecoded.hasTransparency, "an alpha<255 pixel is treated as transparent")

        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let runner = ToolRunner(toolsDirectory: base.appendingPathComponent("NoTools"))
        let engine = CompressionEngine(toolRunner: runner)

        let opaqueID = UUID()
        let opaqueSnapshot = try store.createSnapshot(sourceURL: opaqueURL, itemID: opaqueID)
        let opaqueResult = try engine.compress(
            snapshotURL: opaqueSnapshot,
            itemID: opaqueID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(opaqueResult.originalByteCount < CompressionPolicy.minimumAbsoluteSaving, "fixture is a small PNG")
        expect(opaqueResult.pngCandidate != nil, "small opaque RGBA generates a PNG candidate")
        expect(opaqueResult.jpegCandidate != nil, "small opaque RGBA generates a JPEG candidate")
        expect(opaqueResult.selectedFormat == nil, "small candidates below the savings floor are not published")

        let transparentID = UUID()
        let transparentSnapshot = try store.createSnapshot(
            sourceURL: transparentURL,
            itemID: transparentID
        )
        let transparentResult = try engine.compress(
            snapshotURL: transparentSnapshot,
            itemID: transparentID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(transparentResult.pngCandidate != nil, "small transparent PNG generates a PNG candidate")
        expect(transparentResult.jpegCandidate == nil, "actual transparency blocks JPEG generation")
    }

    private static func qualityMetricDetectsColorAndAlphaChanges() {
        let red = makeSolidImage(red: 255, green: 0, blue: 0, alpha: 255)
        let equalLumaGreen = makeSolidImage(red: 0, green: 130, blue: 0, alpha: 255)
        expect(
            StructuralSimilarity.score(reference: red, candidate: equalLumaGreen) < 0.5,
            "quality metric rejects a strong color shift even when luma is nearly unchanged"
        )
        let translucentRed = makeSolidImage(red: 128, green: 0, blue: 0, alpha: 128)
        expect(
            StructuralSimilarity.score(reference: red, candidate: translucentRed) < 0.95,
            "quality metric detects changed transparency"
        )
    }

    private static func imageDecoderNormalizesEXIFOrientation() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheOrientation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let source = base.appendingPathComponent("orientation-6.jpg")
        try makeTestJPEG(at: source, dpi: 72, orientation: 6, quality: 0.9)
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            expect(false, "oriented JPEG remains decodable before normalization")
            return
        }
        let decoded = try ImageDecoder.decode(source)
        expect(decoded.sourceOrientation == 6, "EXIF orientation is read from JPEG metadata")
        expect(raw.width == 512 && raw.height == 384, "fixture stores non-square raw JPEG pixels")
        expect(
            decoded.image.width == raw.height && decoded.image.height == raw.width,
            "orientation 6 swaps dimensions while normalizing JPEG pixels"
        )
    }

    private static func imagePipelineRejectsCorruptionAndPreservesJPEGRenderingMetadata() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheJPEG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let corrupt = base.appendingPathComponent("broken.jpg")
        try Data("not an image".utf8).write(to: corrupt)
        expectThrows("corrupt JPEG is rejected") { _ = try ImageDecoder.decode(corrupt) }

        let source = base.appendingPathComponent("相片 ' sample.jpg")
        try makeTestJPEG(at: source, dpi: 144)
        let decoded = try ImageDecoder.decode(source)
        expect(decoded.format == .jpeg, "JPEG input is detected")
        expect(abs((decoded.dpiWidth ?? 0) - 144) < 0.5, "JPEG input DPI is detected")

        let sanitized = base.appendingPathComponent("sanitized.jpg")
        try FileManager.default.copyItem(at: source, to: sanitized)
        try JPEGMetadataSanitizer.sanitize(sanitized, dpiWidth: 144, dpiHeight: 144)
        let sanitizedDecoded = try ImageDecoder.decode(sanitized)
        expect(abs((sanitizedDecoded.dpiWidth ?? 0) - 144) < 0.5, "sanitizer preserves JFIF density")
        guard let sanitizedRef = CGImageSourceCreateWithURL(sanitized as CFURL, nil),
              let sanitizedProperties = CGImageSourceCopyPropertiesAtIndex(
                sanitizedRef,
                0,
                nil
              ) as? [CFString: Any] else {
            expect(false, "sanitized JPEG properties are readable")
            return
        }
        expect(sanitizedProperties[kCGImagePropertyGPSDictionary] == nil, "sanitizer removes GPS markers")

        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let runner = ToolRunner(toolsDirectory: base.appendingPathComponent("NoTools", isDirectory: true))
        let result = try CompressionEngine(toolRunner: runner).compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        guard let candidate = result.jpegCandidate else {
            expect(false, "JPEG candidate exists")
            return
        }
        let candidateDecoded = try ImageDecoder.decode(candidate.url)
        expect(abs((candidateDecoded.dpiWidth ?? 0) - 144) < 0.5, "JPEG output preserves DPI")
        guard let sourceRef = CGImageSourceCreateWithURL(candidate.url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(sourceRef, 0, nil) as? [CFString: Any] else {
            expect(false, "JPEG output properties are readable")
            return
        }
        expect(properties[kCGImagePropertyGPSDictionary] == nil, "JPEG output strips GPS metadata")
        expect((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1 == 1, "orientation is normalized")
    }

    private static func jpegInputUsesLosslessJPEGTranBackend() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheJPEGTran-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }

        let vendoredJPEGTran = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin/jpegtran")
        expect(
            FileManager.default.isExecutableFile(atPath: vendoredJPEGTran.path),
            "vendored jpegtran is executable for the lossless-backend regression"
        )
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(
            at: tools.appendingPathComponent("jpegtran"),
            withDestinationURL: vendoredJPEGTran
        )

        let source = base.appendingPathComponent("already-lossy.jpg")
        try makeTestJPEG(at: source, dpi: 144, quality: 0.2)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let result = try CompressionEngine(
            toolRunner: ToolRunner(toolsDirectory: tools)
        ).compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .clearer,
            fileStore: store
        )
        expect(
            result.jpegCandidate?.backend == .jpegtran,
            "an already-lossy JPEG selects the real lossless jpegtran candidate "
                + "(backend=\(String(describing: result.jpegCandidate?.backend)), "
                + "failures=\(result.candidateFailureMessage ?? "none"))"
        )
    }

    private static func failingOptionalPNGToolFallsBack() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheFallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let failingPNGQuant = tools.appendingPathComponent("pngquant")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: failingPNGQuant)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: failingPNGQuant.path)

        let source = base.appendingPathComponent("图 片 ' \" $.png")
        try makeTestPNG(at: source, transparent: false, frameCount: 1)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let result = try CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools)).compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(
            result.pngCandidate?.backend == .imageIO,
            "a failing optional pngquant falls back to ImageIO"
        )
    }

    private static func opaquePNGCandidateBranchesRunConcurrentlyAndReuseSnapshot() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheParallelCandidates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)

        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let vendoredPNGQuant = vendoredTools.appendingPathComponent("pngquant")
        let vendoredCJPEGli = vendoredTools.appendingPathComponent("cjpegli")
        let pngStarted = base.appendingPathComponent("png-started")
        let jpegStarted = base.appendingPathComponent("jpeg-started")
        let pngSawPeer = base.appendingPathComponent("png-saw-peer")
        let jpegSawPeer = base.appendingPathComponent("jpeg-saw-peer")
        let pngInput = base.appendingPathComponent("png-input")
        let jpegInput = base.appendingPathComponent("jpeg-input")

        try writeExecutableScript(
            """
            #!/bin/sh
            echo started > '\(pngStarted.path)'
            last_argument=
            for argument in "$@"; do last_argument="$argument"; done
            printf '%s\\n' "$last_argument" > '\(pngInput.path)'
            attempt=0
            while [ ! -f '\(jpegStarted.path)' ] && [ "$attempt" -lt 200 ]; do
                /bin/sleep 0.01
                attempt=$((attempt + 1))
            done
            if [ -f '\(jpegStarted.path)' ]; then echo yes > '\(pngSawPeer.path)'; fi
            exec '\(vendoredPNGQuant.path)' "$@"
            """,
            to: tools.appendingPathComponent("pngquant")
        )
        try writeExecutableScript(
            """
            #!/bin/sh
            echo started > '\(jpegStarted.path)'
            printf '%s\\n' "$1" > '\(jpegInput.path)'
            attempt=0
            while [ ! -f '\(pngStarted.path)' ] && [ "$attempt" -lt 200 ]; do
                /bin/sleep 0.01
                attempt=$((attempt + 1))
            done
            if [ -f '\(pngStarted.path)' ]; then echo yes > '\(jpegSawPeer.path)'; fi
            exec '\(vendoredCJPEGli.path)' "$@"
            """,
            to: tools.appendingPathComponent("cjpegli")
        )

        let source = base.appendingPathComponent("opaque.png")
        try makeTestPNG(
            at: source,
            transparent: false,
            frameCount: 1,
            image: makePaletteFriendlyImage()
        )
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = source
        let result = try CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools)).compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )

        expect(result.pngCandidate != nil && result.jpegCandidate != nil, "both opaque PNG candidates exist")
        expect(
            FileManager.default.fileExists(atPath: pngSawPeer.path)
                && FileManager.default.fileExists(atPath: jpegSawPeer.path),
            "independent PNG and JPEG candidate tools observe each other's handshake"
        )
        let recordedPNGInput = try String(contentsOf: pngInput, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let recordedJPEGInput = try String(contentsOf: jpegInput, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        expect(
            recordedPNGInput == snapshot.path && recordedJPEGInput == snapshot.path,
            "static orientation-one PNG snapshots are passed directly to both bundled tools"
        )
    }

    private static func normalizedToolInputIsStableAcrossRecompression() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheNormalizedInput-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)

        let vendoredCJPEGli = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin/cjpegli")
        let inputLog = base.appendingPathComponent("inputs")
        let block = base.appendingPathComponent("block")
        let blockedPID = base.appendingPathComponent("blocked-pid")
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\\n' "$1" >> '\(inputLog.path)'
            if [ -f '\(block.path)' ]; then
                echo "$$" > '\(blockedPID.path)'
                exec /bin/sleep 10
            fi
            exec '\(vendoredCJPEGli.path)' "$@"
            """,
            to: tools.appendingPathComponent("cjpegli")
        )

        let source = base.appendingPathComponent("oriented.jpg")
        try makeTestJPEG(at: source, dpi: 144, orientation: 6, quality: 0.9)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))

        _ = try engine.compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        _ = try engine.recompress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 2,
            format: .jpeg,
            quality: .advanced(.six),
            fileStore: store
        )

        var inputs = try String(contentsOf: inputLog, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        expect(inputs.count == 2 && inputs[0] == inputs[1], "normalized input path is stable across generations")
        let normalizedInput = URL(fileURLWithPath: inputs[0])
        let normalizedBytes = try Data(contentsOf: normalizedInput)
        let sourceDecoded = try ImageDecoder.decode(source)
        let expectedHeader = Data(
            "P6\n\(sourceDecoded.image.width) \(sourceDecoded.image.height)\n255\n".utf8
        )
        expect(
            normalizedInput.pathExtension.lowercased() == "ppm"
                && normalizedBytes.starts(with: expectedHeader)
                && normalizedBytes.count
                    == expectedHeader.count + sourceDecoded.image.width * sourceDecoded.image.height * 3,
            "stable sRGB JPEG normalized input is a complete orientation-normalized binary PPM"
        )

        try Data("block".utf8).write(to: block)
        let completion = DispatchSemaphore(value: 0)
        let capturedError = CapturedError()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { completion.signal() }
            do {
                _ = try engine.recompress(
                    snapshotURL: snapshot,
                    itemID: itemID,
                    generation: 3,
                    format: .jpeg,
                    quality: .advanced(.six),
                    fileStore: store
                )
            } catch {
                capturedError.store(error)
            }
        }
        let blocked = waitForFile(at: blockedPID, timeout: 2)
        engine.cancel(itemID: itemID)
        let completed = completion.wait(timeout: .now() + 3) == .success
        expect(blocked && completed, "cancelled recompression reaches and stops its bundled tool")
        expect(isCancellation(capturedError.load()), "cancelled recompression reports cancellation")
        expect(
            (try? Data(contentsOf: normalizedInput)) == normalizedBytes,
            "cancellation cannot replace the reusable normalized input with partial data"
        )

        try FileManager.default.removeItem(at: block)
        _ = try engine.recompress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 4,
            format: .jpeg,
            quality: .advanced(.six),
            fileStore: store
        )
        inputs = try String(contentsOf: inputLog, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        expect(inputs.count == 4 && inputs.allSatisfy { $0 == inputs[0] }, "Inspector recompression reuses one normalized input")

        let itemDirectory = try store.itemDirectory(for: itemID)
        let leftovers = try FileManager.default.contentsOfDirectory(
            at: itemDirectory,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasPrefix(".normalized-input-") }
        expect(leftovers.isEmpty, "cancelled normalization leaves no reusable partial file")
    }

    private static func dynamicPNGPalettePreparationHandlesFailuresAndCancellation() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheDynamicPNG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let pngquantURL = tools.appendingPathComponent("pngquant")
        let oxipngURL = tools.appendingPathComponent("oxipng")
        try writeExecutableScript(
            "#!/bin/sh\nexec '\(vendoredTools.appendingPathComponent("pngquant").path)' \"$@\"\n",
            to: pngquantURL
        )
        try writeExecutableScript(
            "#!/bin/sh\nexec '\(vendoredTools.appendingPathComponent("oxipng").path)' \"$@\"\n",
            to: oxipngURL
        )

        let source = base.appendingPathComponent("source.png")
        try makeTestPNG(at: source, transparent: true, frameCount: 1)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))
        let initial = try engine.compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(
            initial.pngCandidates.contains { $0.pngPaletteMaximumColors == 256 },
            "dynamic failure fixture starts with a reusable 256-color candidate"
        )

        let budgetLog = base.appendingPathComponent("budgets")
        try writeExecutableScript(
            """
            #!/bin/sh
            for arg in "$@"; do
                case "$arg" in
                    64|128|192|256) printf '%s\n' "$arg" >> '\(budgetLog.path)' ;;
                esac
                if [ "$arg" = "64" ]; then exit 1; fi
            done
            exec '\(vendoredTools.appendingPathComponent("pngquant").path)' "$@"
            """,
            to: pngquantURL
        )
        let partial = try engine.preparePNGPaletteCandidates(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 2,
            existingCandidates: initial.pngCandidates,
            fileStore: store
        )
        expect(
            Set(partial.compactMap(\.pngPaletteMaximumColors)) == Set([128, 192]),
            "one failed palette probe is skipped while successful probes remain available"
        )
        let budgets = try String(contentsOf: budgetLog, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        expect(
            budgets.count == 3 && Set(budgets) == Set(["192", "128", "64"]),
            "dynamic probes execute every missing color budget"
        )
        expect(
            partial.compactMap(\.pngPaletteMaximumColors) == [192, 128],
            "concurrent dynamic probes preserve deterministic candidate ordering"
        )

        try writeExecutableScript("#!/bin/sh\nexit 1\n", to: pngquantURL)
        expectThrows("all failed palette probes report preparation failure") {
            _ = try engine.preparePNGPaletteCandidates(
                snapshotURL: snapshot,
                itemID: itemID,
                generation: 3,
                existingCandidates: initial.pngCandidates,
                fileStore: store
            )
        }
        expect(
            FileManager.default.fileExists(atPath: initial.pngCandidate?.url.path ?? ""),
            "all failed probes leave the current PNG result untouched"
        )

        try writeExecutableScript(
            "#!/bin/sh\nexec '\(vendoredTools.appendingPathComponent("pngquant").path)' \"$@\"\n",
            to: pngquantURL
        )
        try writeExecutableScript("#!/bin/sh\nexit 1\n", to: oxipngURL)
        expectThrows("OxiPNG failure does not create an ImageIO dynamic replacement") {
            _ = try engine.preparePNGPaletteCandidates(
                snapshotURL: snapshot,
                itemID: itemID,
                generation: 4,
                existingCandidates: initial.pngCandidates,
                fileStore: store
            )
        }

        let started = base.appendingPathComponent("dynamic-started")
        try writeExecutableScript(
            """
            #!/bin/sh
            for arg in "$@"; do
                if [ "$arg" = "192" ]; then
                    printf started > '\(started.path)'
                    exec /bin/sleep 10
                fi
            done
            exec '\(vendoredTools.appendingPathComponent("pngquant").path)' "$@"
            """,
            to: pngquantURL
        )
        try writeExecutableScript(
            "#!/bin/sh\nexec '\(vendoredTools.appendingPathComponent("oxipng").path)' \"$@\"\n",
            to: oxipngURL
        )
        let completion = DispatchSemaphore(value: 0)
        let capturedError = CapturedError()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { completion.signal() }
            do {
                _ = try engine.preparePNGPaletteCandidates(
                    snapshotURL: snapshot,
                    itemID: itemID,
                    generation: 5,
                    existingCandidates: initial.pngCandidates,
                    fileStore: store
                )
            } catch {
                capturedError.store(error)
            }
        }
        expect(waitForFile(at: started, timeout: 2), "dynamic cancellation reaches the active probe")
        engine.cancel(itemID: itemID, generation: 5)
        expect(
            completion.wait(timeout: .now() + 3) == .success,
            "dynamic cancellation stops the active probe promptly"
        )
        expect(isCancellation(capturedError.load()), "dynamic preparation propagates cancellation")
        for maximumColors in [128, 64] {
            let output = try store.candidateURL(
                itemID: itemID,
                format: .png,
                generation: 5,
                variant: "palette-\(maximumColors)"
            )
            expect(
                !FileManager.default.fileExists(atPath: output.path),
                "cancellation does not start the remaining \(maximumColors)-color probe"
            )
        }
    }

    private static func compressionCancellationStopsFallbackPipeline() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheCompressionCancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let pngquantStarted = base.appendingPathComponent("pngquant-started")
        let oxipngStarted = base.appendingPathComponent("oxipng-started")
        let cjpegliStarted = base.appendingPathComponent("cjpegli-started")
        try writeExecutableScript(
            """
            #!/bin/sh
            echo "$$" > '\(pngquantStarted.path)'
            exec /bin/sleep 10
            """,
            to: tools.appendingPathComponent("pngquant")
        )
        try writeExecutableScript(
            "#!/bin/sh\necho invoked > '\(oxipngStarted.path)'\nexit 1\n",
            to: tools.appendingPathComponent("oxipng")
        )
        try writeExecutableScript(
            "#!/bin/sh\necho \"$$\" > '\(cjpegliStarted.path)'\nexec /bin/sleep 10\n",
            to: tools.appendingPathComponent("cjpegli")
        )

        let source = base.appendingPathComponent("opaque.png")
        try makeTestPNG(at: source, transparent: false, frameCount: 1)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let lossyOutput = try store.candidateURL(
            itemID: itemID,
            format: .png,
            generation: 1,
            variant: "lossy"
        )
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))
        let completion = DispatchSemaphore(value: 0)
        let capturedError = CapturedError()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { completion.signal() }
            do {
                _ = try engine.compress(
                    snapshotURL: snapshot,
                    itemID: itemID,
                    generation: 1,
                    preset: .balanced,
                    fileStore: store
                )
            } catch {
                capturedError.store(error)
            }
        }

        let pngStarted = waitForFile(at: pngquantStarted, timeout: 5)
        let jpegStarted = waitForFile(at: cjpegliStarted, timeout: 5)
        engine.cancel()
        let completed = completion.wait(timeout: .now() + 3) == .success
        expect(pngStarted && jpegStarted, "compression cancellation fixture reaches both parallel tools")
        expect(completed, "compression cancellation returns promptly")
        expect(isCancellation(capturedError.load()), "compression reports cancellation")
        expect(
            !FileManager.default.fileExists(atPath: lossyOutput.path),
            "cancelled bundled encoding does not fall back to ImageIO"
        )
        expect(
            !FileManager.default.fileExists(atPath: oxipngStarted.path),
            "cancelled pngquant does not start oxipng"
        )
        expect(
            FileManager.default.fileExists(atPath: cjpegliStarted.path),
            "opaque PNG starts the independent JPEG candidate before cancellation"
        )
    }

    private static func toolRunnerDrainsLargeOutput() throws {
        let result = try ToolRunner().run(
            executableURL: URL(fileURLWithPath: "/usr/bin/jot"),
            arguments: ["50000", "1", "50000"]
        )
        expect(result.standardOutput.count > 100_000, "large stdout is drained without a pipe deadlock")
    }

    private static func toolRunnerPreflightCancellationDoesNotLaunch() throws {
        let marker = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheToolPreflight-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        do {
            _ = try ToolRunner().run(
                executableURL: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "echo started > \"$1\"", "lithe-preflight", marker.path],
                cancellationCheck: { true }
            )
            expect(false, "preflight-cancelled ToolRunner call throws")
        } catch {
            expect(isCancellation(error), "preflight cancellation reports cancellation")
        }
        expect(
            !FileManager.default.fileExists(atPath: marker.path),
            "preflight cancellation prevents the child from launching"
        )
    }

    private static func toolRunnerCancellationReapsChild() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheToolCancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let pidURL = base.appendingPathComponent("pid")
        let runner = ToolRunner(toolsDirectory: vendoredToolsURL())
        let completion = DispatchSemaphore(value: 0)
        let capturedError = CapturedError()
        let startedAt = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { completion.signal() }
            do {
                _ = try runner.run(
                    executableURL: URL(fileURLWithPath: "/bin/sh"),
                    arguments: [
                        "-c",
                        "echo \"$$\" > \"$1\"; exec /bin/sleep 10",
                        "lithe-cancel-test",
                        pidURL.path,
                    ]
                )
            } catch {
                capturedError.store(error)
            }
        }

        let started = waitForFile(at: pidURL, timeout: 2)
        runner.cancel()
        let completed = completion.wait(timeout: .now() + 3) == .success
        expect(started, "explicit-cancellation child process starts")
        expect(completed, "explicit ToolRunner cancellation returns promptly")
        expect(Date().timeIntervalSince(startedAt) < 4, "cancellation does not wait for child sleep")
        expect(isCancellation(capturedError.load()), "ToolRunner reports an explicit cancellation")

        guard let pidText = try? String(contentsOf: pidURL, encoding: .utf8),
              let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            expect(false, "cancellation fixture records its child PID")
            return
        }
        errno = 0
        let probe = Darwin.kill(pid, 0)
        expect(probe == -1 && errno == ESRCH, "cancelled child is reaped instead of orphaned")
    }

    private static func toolRunnerCancellationReapsConcurrentChildren() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheToolConcurrentCancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let pidURLs = [base.appendingPathComponent("pid-1"), base.appendingPathComponent("pid-2")]
        let errors = [CapturedError(), CapturedError()]
        let runner = ToolRunner(toolsDirectory: vendoredToolsURL())
        let group = DispatchGroup()

        for index in pidURLs.indices {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { group.leave() }
                do {
                    _ = try runner.run(
                        executableURL: URL(fileURLWithPath: "/bin/sh"),
                        arguments: [
                            "-c",
                            "echo \"$$\" > \"$1\"; exec /bin/sleep 10",
                            "lithe-concurrent-cancel-test",
                            pidURLs[index].path,
                        ]
                    )
                } catch {
                    errors[index].store(error)
                }
            }
        }

        let bothStarted = pidURLs.allSatisfy { waitForFile(at: $0, timeout: 2) }
        runner.cancel()
        let completed = group.wait(timeout: .now() + 3) == .success
        expect(bothStarted, "both concurrent ToolRunner children start")
        expect(completed, "one cancellation wakes and reaps every concurrent ToolRunner child")
        expect(errors.allSatisfy { isCancellation($0.load()) }, "all concurrent runs report cancellation")

        for pidURL in pidURLs {
            guard let pidText = try? String(contentsOf: pidURL, encoding: .utf8),
                  let pid = Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                expect(false, "concurrent cancellation fixture records every PID")
                return
            }
            errno = 0
            let probe = Darwin.kill(pid, 0)
            expect(probe == -1 && errno == ESRCH, "every concurrently cancelled child is reaped")
        }
    }

    private static func toolRunnerTimesOutAndReaps() {
        expectThrows("timed-out helper is stopped and reaped") {
            _ = try ToolRunner().run(
                executableURL: URL(fileURLWithPath: "/bin/sleep"),
                arguments: ["5"],
                timeout: 0.02
            )
        }
    }

    private static func zipServiceCreatesArchive() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheZip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let source = base.appendingPathComponent("one.txt")
        try Data("one".utf8).write(to: source)
        let unicodeSource = base.appendingPathComponent("设置截图 文字.txt")
        try Data("unicode".utf8).write(to: unicodeSource)
        let archive = store.rootURL.appendingPathComponent("test.zip")
        try ZipService.createZip(
            entries: [
                (source, "one.txt"),
                (source, "one.txt"),
                (unicodeSource, unicodeSource.lastPathComponent)
            ],
            sessionURL: archive,
            fileStore: store,
            toolRunner: ToolRunner()
        )
        expect(FileManager.default.fileExists(atPath: archive.path), "ZIP is produced")
        let archiveSize = try archive.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        expect(archiveSize > 0, "ZIP is nonempty")
        let listing = try ToolRunner().run(
            executableURL: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-Z1", archive.path]
        )
        let names = String(decoding: listing.standardOutput, as: UTF8.self)
            .split(separator: "\n")
            .map(String.init)
        expect(names.contains("one.txt"), "ZIP keeps the first file at archive root")
        expect(names.contains("one-2.txt"), "ZIP safely renames duplicate files at archive root")

        let extracted = base.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: false)
        _ = try ToolRunner().run(
            executableURL: URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-x", "-k", archive.path, extracted.path]
        )
        expect(
            FileManager.default.fileExists(
                atPath: extracted.appendingPathComponent(unicodeSource.lastPathComponent).path
            ),
            "ZIP round-trips Unicode names with the system archive tool"
        )
        expect(
            !FileManager.default.fileExists(atPath: extracted.appendingPathComponent("__MACOSX").path),
            "ZIP omits resource-fork metadata directories"
        )
    }

    private static func jpegSubsamplingPolicyAndDetectorFollowPhaseOneStrategy() throws {
        expect(
            JPEGSubsamplingPolicy.resolved(
                inputFormat: .jpeg,
                sourceSubsampling: .subsample420,
                level: .ten
            ) == .subsample420,
            "4:2:0 JPEG sources keep 4:2:0 even at maximum quality to avoid chroma bloat"
        )
        expect(
            JPEGSubsamplingPolicy.resolved(
                inputFormat: .jpeg,
                sourceSubsampling: .subsample444,
                level: .six
            ) == .subsample420,
            "4:4:4 JPEG sources use 4:2:0 at balanced quality"
        )
        expect(
            JPEGSubsamplingPolicy.resolved(
                inputFormat: .jpeg,
                sourceSubsampling: .subsample444,
                level: .eight
            ) == .subsample444,
            "4:4:4 JPEG sources preserve 4:4:4 at clearer quality"
        )
        expect(
            JPEGSubsamplingPolicy.resolved(
                inputFormat: .png,
                sourceSubsampling: nil,
                level: .four
            ) == .subsample420,
            "opaque PNG to JPEG uses 4:2:0 at smaller preset"
        )
        expect(
            JPEGSubsamplingPolicy.resolved(
                inputFormat: .png,
                sourceSubsampling: nil,
                level: .six
            ) == .subsample444,
            "opaque PNG to JPEG preserves 4:4:4 at balanced preset to protect colored text"
        )

        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheSubsampling-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)

        let cjpegliArgsLog = base.appendingPathComponent("cjpegli-args")
        let pngquantArgsLog = base.appendingPathComponent("pngquant-args")
        let oxipngArgsLog = base.appendingPathComponent("oxipng-args")
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\\n' "$@" >> '\(cjpegliArgsLog.path)'
            printf -- '---\\n' >> '\(cjpegliArgsLog.path)'
            exec '\(vendoredTools.appendingPathComponent("cjpegli").path)' "$@"
            """,
            to: tools.appendingPathComponent("cjpegli")
        )
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\\n' "$@" >> '\(pngquantArgsLog.path)'
            exec '\(vendoredTools.appendingPathComponent("pngquant").path)' "$@"
            """,
            to: tools.appendingPathComponent("pngquant")
        )
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\\n' "$@" >> '\(oxipngArgsLog.path)'
            exec '\(vendoredTools.appendingPathComponent("oxipng").path)' "$@"
            """,
            to: tools.appendingPathComponent("oxipng")
        )
        try FileManager.default.createSymbolicLink(
            at: tools.appendingPathComponent("jpegtran"),
            withDestinationURL: vendoredTools.appendingPathComponent("jpegtran")
        )

        let pngSource = base.appendingPathComponent("opaque.png")
        try makeTestPNG(at: pngSource, transparent: false, frameCount: 1)
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))

        let pngID = UUID()
        let pngSnapshot = try store.createSnapshot(sourceURL: pngSource, itemID: pngID)
        let pngResult = try engine.compress(
            snapshotURL: pngSnapshot,
            itemID: pngID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        guard let pngDerivedJPEG = pngResult.jpegCandidate?.url else {
            expect(false, "opaque PNG produces a Jpegli candidate")
            return
        }
        expect(
            JPEGChromaSubsamplingDetector.detect(at: pngDerivedJPEG) == .subsample444,
            "balanced opaque PNG to JPEG emits real 4:4:4 output"
        )
        let pngquantArgs = try String(contentsOf: pngquantArgsLog, encoding: .utf8)
        expect(pngquantArgs.contains("--speed\n3\n"), "pngquant runs with speed 3")
        let oxipngArgs = try String(contentsOf: oxipngArgsLog, encoding: .utf8)
        expect(oxipngArgs.contains("-a\n"), "oxipng runs with alpha optimization")

        let jpeg420URL = base.appendingPathComponent("input-420.jpg")
        _ = try ToolRunner().run(
            executableURL: vendoredTools.appendingPathComponent("cjpegli"),
            arguments: [pngSource.path, jpeg420URL.path, "--quality=96", "--chroma_subsampling=420"]
        )
        expect(
            JPEGChromaSubsamplingDetector.detect(at: jpeg420URL) == .subsample420,
            "SOF detector identifies 4:2:0 JPEG files"
        )
        let jpegID = UUID()
        let jpegSnapshot = try store.createSnapshot(sourceURL: jpeg420URL, itemID: jpegID)
        let jpegResult = try engine.compress(
            snapshotURL: jpegSnapshot,
            itemID: jpegID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        guard let outputJPEG = jpegResult.jpegCandidate?.url else {
            expect(false, "4:2:0 JPEG produces a compressed candidate")
            return
        }
        expect(
            JPEGChromaSubsamplingDetector.detect(at: outputJPEG) == .subsample420,
            "4:2:0 JPEG remains 4:2:0 after balanced compression"
        )
        let cjpegliArgs = try String(contentsOf: cjpegliArgsLog, encoding: .utf8)
        expect(
            cjpegliArgs.contains("--quality=86") && cjpegliArgs.contains("--chroma_subsampling=420"),
            "balanced JPEG runs Jpegli at quality 86 with 4:2:0 subsampling"
        )
    }

    @MainActor
    private static func resizeReminderThreeTriggerMatrixAndPresetPersistenceWork() {
        let landscape = ImagePixelSize(width: 4_000, height: 2_000)
        expect(
            ResizeOption.percentage(50).targetSize(for: landscape)
                == ImagePixelSize(width: 2_000, height: 1_000)
                && ResizeOption.percentage(50).shortTitle == "50%",
            "percentage scales proportionally and formats as N%"
        )
        expect(
            ResizeOption.maxWidth(1_920).targetSize(for: landscape)
                == ImagePixelSize(width: 1_920, height: 960)
                && ResizeOption.maxWidth(1_920).shortTitle == "1920w",
            "maxWidth preserves aspect ratio and formats as Nw"
        )
        expect(
            ResizeOption.maxHeight(1_080).targetSize(for: landscape)
                == ImagePixelSize(width: 2_160, height: 1_080)
                && ResizeOption.maxHeight(1_080).shortTitle == "1080h",
            "maxHeight preserves aspect ratio and formats as Nh"
        )
        expect(
            ResizeOption.maxWidth(4_000).targetSize(for: landscape) == nil
                && ResizeOption.maxHeight(2_500).targetSize(for: landscape) == nil,
            "resize options never upscale images"
        )

        let wideOnly = ResizeReminderPreferences(
            widthEnabled: true,
            widthThresholdPixels: 3_000,
            heightEnabled: false,
            heightThresholdPixels: 3_000,
            fileSizeEnabled: false,
            fileSizeThresholdMB: 2.0
        )
        expect(
            ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 3_200, height: 1_200),
                resultBytes: 400_000,
                isResized: false,
                preferences: wideOnly
            ),
            "width-only trigger flags wide images"
        )
        expect(
            !ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 1_200, height: 3_800),
                resultBytes: 5_000_000,
                isResized: false,
                preferences: wideOnly
            ),
            "width-only trigger ignores tall or large-file images below width threshold"
        )

        let tallOnly = ResizeReminderPreferences(
            widthEnabled: false,
            widthThresholdPixels: 3_000,
            heightEnabled: true,
            heightThresholdPixels: 2_500,
            fileSizeEnabled: false,
            fileSizeThresholdMB: 2.0
        )
        expect(
            ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 1_200, height: 2_600),
                resultBytes: 300_000,
                isResized: false,
                preferences: tallOnly
            ),
            "height-only trigger flags tall images independently of width"
        )

        let sizeOnly = ResizeReminderPreferences(
            widthEnabled: false,
            widthThresholdPixels: 3_000,
            heightEnabled: false,
            heightThresholdPixels: 3_000,
            fileSizeEnabled: true,
            fileSizeThresholdMB: 1.5
        )
        expect(
            ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 1_600, height: 1_200),
                resultBytes: 1_600_000,
                isResized: false,
                preferences: sizeOnly
            ),
            "file-size-only trigger flags heavy outputs regardless of pixel dimensions"
        )
        expect(
            !ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 1_600, height: 1_200),
                resultBytes: 1_600_000,
                isResized: true,
                preferences: sizeOnly
            ),
            "already-resized images suppress the subtle warning badge in favor of the resized badge"
        )

        let noneEnabled = ResizeReminderPreferences(
            widthEnabled: false,
            widthThresholdPixels: 3_000,
            heightEnabled: false,
            heightThresholdPixels: 3_000,
            fileSizeEnabled: false,
            fileSizeThresholdMB: 2.0
        )
        expect(
            !ResizeReminderPolicy.shouldShowDimensionReminder(
                pixelSize: ImagePixelSize(width: 8_000, height: 8_000),
                resultBytes: 20_000_000,
                isResized: false,
                preferences: noneEnabled
            ),
            "disabling all three triggers suppresses all subtle dimension badges"
        )

        let suiteName = "LitheResizeV2-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        expect(
            LitheDefaults.loadResizePresets(from: defaults).map(\.label) == ["75%", "50%", "1920w", "1080h"],
            "default quick resize presets match 75%, 50%, 1920w, 1080h"
        )
        let customOne = [ResizePresetItem(kind: .maxWidth, value: 1_280)]
        LitheDefaults.saveResizePresets(customOne, to: defaults)
        expect(
            LitheDefaults.loadResizePresets(from: defaults).map(\.label) == ["1280w"],
            "a single configured preset persists cleanly (minimum 1 preset excluding custom)"
        )
        let reordered = [
            ResizePresetItem(kind: .maxHeight, value: 1_080),
            ResizePresetItem(kind: .percentage, value: 50),
            ResizePresetItem(kind: .maxWidth, value: 1_920),
        ]
        LitheDefaults.saveResizePresets(reordered, to: defaults)
        expect(
            LitheDefaults.loadResizePresets(from: defaults).map(\.label) == ["1080h", "50%", "1920w"],
            "custom ordering of quick resize presets is preserved"
        )
        LitheDefaults.saveResizePresets([], to: defaults)
        expect(
            LitheDefaults.loadResizePresets(from: defaults).count == ResizePresetItem.defaults.count,
            "empty preset list falls back safely to defaults"
        )
        let tooMany = (1...10).map { ResizePresetItem(kind: .percentage, value: $0 * 10) }
        LitheDefaults.saveResizePresets(tooMany, to: defaults)
        expect(
            LitheDefaults.loadResizePresets(from: defaults).count == ResizePresetItem.maximumCount,
            "preset list caps at maximum count of 6"
        )
        expect(
            ExplicitRecompressionPolicy.accepts(originalBytes: 100, resultBytes: 120, isResized: true)
                && !ExplicitRecompressionPolicy.accepts(originalBytes: 100, resultBytes: 120, isResized: false),
            "explicit recompression accepts valid resized outputs while staying conservative for unresized outputs"
        )

        let model = SessionModel()
        model.activities.insert(.resizePopover)
        expect(
            model.shouldPauseAutoClose && !model.isBusy,
            "open custom resize popover pauses auto-close without blocking session actions"
        )
    }

    private static func imageResizeCompressionPreservesMetadataAndSnapshot() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheResizeEngine-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredTools))

        guard let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            expect(false, "Display P3 color space is available")
            return
        }
        let pngURL = base.appendingPathComponent("p3-transparent.png")
        try makeTestPNG(
            at: pngURL,
            transparent: true,
            frameCount: 1,
            colorSpace: displayP3,
            dpi: 144
        )
        let pngHeader = ImageHeaderInspector.inspect(pngURL)
        expect(
            pngHeader?.pixelSize == ImagePixelSize(width: 512, height: 384),
            "header inspector reads PNG dimensions without decoding"
        )
        let pngID = UUID()
        let pngSnapshot = try store.createSnapshot(sourceURL: pngURL, itemID: pngID)
        let snapshotBytesBefore = try Data(contentsOf: pngSnapshot)
        let pngResult = try engine.compress(
            snapshotURL: pngSnapshot,
            itemID: pngID,
            generation: 1,
            preset: .balanced,
            resize: .percentage(50),
            fileStore: store
        )
        expect(
            pngResult.originalPixelSize == ImagePixelSize(width: 512, height: 384)
                && pngResult.appliedResize == .percentage(50)
                && pngResult.selectedFormat == .png,
            "resized transparent PNG records original size, applied resize, and selects PNG"
        )
        guard let resizedPNGURL = pngResult.selectedCandidate?.url else {
            expect(false, "resized transparent PNG produces output")
            return
        }
        let decodedResizedPNG = try ImageDecoder.decode(resizedPNGURL)
        expect(
            decodedResizedPNG.pixelSize == ImagePixelSize(width: 256, height: 192)
                && decodedResizedPNG.hasTransparency
                && decodedResizedPNG.hasEmbeddedICCProfile
                && abs((decodedResizedPNG.dpiWidth ?? 0) - 144) < 0.5,
            "resized transparent PNG preserves dimensions, transparency, Display P3 ICC, and DPI"
        )
        let snapshotBytesAfter = try Data(contentsOf: pngSnapshot)
        expect(
            snapshotBytesAfter == snapshotBytesBefore,
            "resizing never mutates the immutable source snapshot"
        )

        let preparedPalettes = try engine.preparePNGPaletteCandidates(
            snapshotURL: pngSnapshot,
            itemID: pngID,
            generation: 2,
            existingCandidates: pngResult.pngCandidates,
            resize: .percentage(50),
            fileStore: store
        )
        expect(
            preparedPalettes.allSatisfy { $0.pixelSize == ImagePixelSize(width: 256, height: 192) },
            "dynamic PNG palette probes keep the active resized dimensions"
        )

        let orientedJPEG = base.appendingPathComponent("oriented.jpg")
        try makeTestJPEG(at: orientedJPEG, dpi: 144, orientation: 6, quality: 0.95)
        let jpegHeader = ImageHeaderInspector.inspect(orientedJPEG)
        expect(
            jpegHeader?.pixelSize == ImagePixelSize(width: 384, height: 512),
            "header inspector accounts for EXIF orientation when reading dimensions"
        )
        let jpegID = UUID()
        let jpegSnapshot = try store.createSnapshot(sourceURL: orientedJPEG, itemID: jpegID)
        let jpegResult = try engine.compress(
            snapshotURL: jpegSnapshot,
            itemID: jpegID,
            generation: 1,
            preset: .balanced,
            resize: .maxWidth(192),
            fileStore: store
        )
        guard let resizedJPEGURL = jpegResult.selectedCandidate?.url else {
            expect(false, "resized EXIF-oriented JPEG produces output")
            return
        }
        let decodedResizedJPEG = try ImageDecoder.decode(resizedJPEGURL)
        expect(
            decodedResizedJPEG.pixelSize == ImagePixelSize(width: 192, height: 256)
                && decodedResizedJPEG.sourceOrientation == 1
                && abs((decodedResizedJPEG.dpiWidth ?? 0) - 144) < 0.5,
            "resized EXIF-oriented JPEG normalizes orientation and outputs exact target dimensions"
        )

        let recompressedJPEG = try engine.recompress(
            snapshotURL: jpegSnapshot,
            itemID: jpegID,
            generation: 2,
            format: .jpeg,
            quality: .preset(.smaller),
            resize: .maxWidth(192),
            fileStore: store
        )
        expect(
            recompressedJPEG.pixelSize == ImagePixelSize(width: 192, height: 256),
            "recompressing a resized JPEG preserves its resized dimensions"
        )
    }

    private static func makeTestPNG(
        at url: URL,
        transparent: Bool,
        frameCount: Int,
        colorSpace: CGColorSpace? = nil,
        dpi: Double? = nil,
        image suppliedImage: CGImage? = nil
    ) throws {
        let image = suppliedImage
            ?? makePatternImage(transparent: transparent, colorSpace: colorSpace)
        guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.png.identifier as CFString,
                frameCount,
                nil
              ) else {
            throw CompressionEngineError.encodeFailed(.png)
        }
        var properties: [CFString: Any] = [:]
        if let dpi {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        for _ in 0..<frameCount {
            CGImageDestinationAddImage(
                destination,
                image,
                properties.isEmpty ? nil : properties as CFDictionary
            )
        }
        guard CGImageDestinationFinalize(destination) else {
            throw CompressionEngineError.encodeFailed(.png)
        }
    }

    private static func makeTestJPEG(
        at url: URL,
        dpi: Double,
        orientation: Int = 1,
        quality: Double = 1
    ) throws {
        let image = makePatternImage(transparent: false)
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 31.2,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 121.5,
                kCGImagePropertyGPSLongitudeRef: "E",
            ] as CFDictionary,
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }
    }

    private static func writeExecutableScript(_ contents: String, to url: URL) throws {
        try Data(contents.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private static func waitForFile(at url: URL, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private static func isCancellation(_ error: Error?) -> Bool {
        if let engineError = error as? CompressionEngineError,
           case .cancelled = engineError {
            return true
        }
        if let toolError = error as? ToolRunnerError,
           case .cancelled = toolError {
            return true
        }
        return false
    }

    private static func makePatternImage(
        transparent: Bool,
        colorSpace: CGColorSpace? = nil
    ) -> CGImage {
        let width = 512
        let height = 384
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let alpha = transparent && x < width / 4 ? UInt8((x * 255) / (width / 4)) : 255
                pixels[index] = UInt8((x * Int(alpha)) / width)
                pixels[index + 1] = UInt8((y * Int(alpha)) / height)
                pixels[index + 2] = UInt8(((x ^ y) & 0xff) * Int(alpha) / 255)
                pixels[index + 3] = alpha
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct deterministic test image")
        }
        return image
    }

    private static func makeSolidImage(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) -> CGImage {
        let width = 64
        let height = 64
        var pixels = [UInt8]()
        pixels.reserveCapacity(width * height * 4)
        for _ in 0..<(width * height) {
            pixels.append(contentsOf: [red, green, blue, alpha])
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct solid test image")
        }
        return image
    }

    private static func makeTinyRGBAImage(hasTransparentPixel: Bool) -> CGImage {
        let width = 4
        let height = 4
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = 24
            pixels[index + 1] = 80
            pixels[index + 2] = 160
            pixels[index + 3] = 255
        }
        if hasTransparentPixel {
            pixels[0] = 0
            pixels[1] = 0
            pixels[2] = 0
            pixels[3] = 0
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct tiny RGBA test image")
        }
        return image
    }

    private static func imageDeclaresAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    private static func resultPanelHeightExpandsOnlyWhenScrollingUpToThreeAndHalfRows() {
        let compact = ResultPanelHeightPolicy.compactHeight
        expect(!ResultPanelHeightPolicy.canExpand(cardCount: 1), "1 card stays single-row")
        expect(!ResultPanelHeightPolicy.canExpand(cardCount: 3), "3 cards fit in one row")
        expect(ResultPanelHeightPolicy.canExpand(cardCount: 4), "4 cards overflow into row 2")

        // Before scrolling, multi-row panels remain compact.
        expect(
            ResultPanelHeightPolicy.targetHeight(cardCount: 12, hasBanner: false, isScrollExpanded: false) == compact,
            "unscrolled 12-card panel stays compact"
        )
        // Single-row panel never grows even if scroll expansion is requested.
        expect(
            ResultPanelHeightPolicy.targetHeight(cardCount: 3, hasBanner: false, isScrollExpanded: true) == compact,
            "3-card panel never expands"
        )

        let twoRows = ResultPanelHeightPolicy.targetHeight(cardCount: 4, hasBanner: false, isScrollExpanded: true)
        let threeRows = ResultPanelHeightPolicy.targetHeight(cardCount: 9, hasBanner: false, isScrollExpanded: true)
        let fourRows = ResultPanelHeightPolicy.targetHeight(cardCount: 12, hasBanner: false, isScrollExpanded: true)
        let twentyRows = ResultPanelHeightPolicy.targetHeight(cardCount: 20, hasBanner: false, isScrollExpanded: true)
        let fourRowsWithBanner = ResultPanelHeightPolicy.targetHeight(cardCount: 12, hasBanner: true, isScrollExpanded: true)
        expect(twoRows > compact && twoRows < threeRows, "2-row expansion adapts cleanly between compact and 3 rows")
        expect(threeRows < fourRows, "4+ rows expand further to show 3.5 rows")
        expect(fourRows == twentyRows, "4+ rows cap consistently at 3.5 visible rows")
        expect(fourRowsWithBanner == fourRows + ResultPanelHeightPolicy.bannerExtraHeight, "banner reserves its own vertical space")

        // Downward resize anchors top edge and clamps inside visible screen height.
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let topAnchored = ResultPanelHeightPolicy.resizedFrame(
            currentFrame: NSRect(x: 800, y: 608, width: 360, height: compact),
            targetHeight: fourRows,
            visibleFrame: visible
        )
        expect(abs(topAnchored.maxY - (608 + compact)) < 0.5, "expanding downward keeps top edge fixed")
        expect(abs(topAnchored.height - fourRows) < 0.5, "expanded frame adopts target height")

        let clampedNearBottom = ResultPanelHeightPolicy.resizedFrame(
            currentFrame: NSRect(x: 800, y: 20, width: 360, height: compact),
            targetHeight: fourRows,
            visibleFrame: visible
        )
        expect(clampedNearBottom.minY >= visible.minY + ResultPanelHeightPolicy.screenEdgeMargin, "near-bottom expansion stays on screen")
        expect(clampedNearBottom.maxY <= visible.maxY - ResultPanelHeightPolicy.screenEdgeMargin, "clamped panel stays below top margin")
    }

    private static func inspectorSidebarWidthPersistsAndClampsSafely() {
        let suiteName = "com.lithe.tests.sidebar-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            expect(false, "failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        expect(
            InspectorSidebarWidthPolicy.load(from: defaults) == InspectorSidebarWidthPolicy.defaultWidth,
            "sidebar width defaults to wider defaultWidth when unset"
        )
        InspectorSidebarWidthPolicy.save(295, to: defaults)
        expect(
            InspectorSidebarWidthPolicy.load(from: defaults) == 295,
            "dragged sidebar width persists across inspector reopenings"
        )
        InspectorSidebarWidthPolicy.save(0, to: defaults)
        expect(
            InspectorSidebarWidthPolicy.load(from: defaults) == 295,
            "collapsing sidebar to zero width never overwrites saved width"
        )
        InspectorSidebarWidthPolicy.save(600, to: defaults)
        expect(
            InspectorSidebarWidthPolicy.load(from: defaults) == InspectorSidebarWidthPolicy.maxWidth,
            "oversized sidebar width clamps to maximum"
        )
    }

    private static func makePaletteFriendlyImage() -> CGImage {
        let width = 512
        let height = 384
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var generator: UInt32 = 0xC0FFEE
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                generator = generator &* 1_664_525 &+ 1_013_904_223
                let paletteIndex = UInt8(truncatingIfNeeded: generator >> 24)
                pixels[index] = paletteIndex
                pixels[index + 1] = paletteIndex &* 73
                pixels[index + 2] = paletteIndex &* 151
                pixels[index + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct palette-friendly test image")
        }
        return image
    }

    private static func makePhotoLikeOpaqueImage(colorSpace: CGColorSpace? = nil) -> CGImage {
        let width = 512
        let height = 384
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let fy = Double(y) / Double(height)
            for x in 0..<width {
                let fx = Double(x) / Double(width)
                let r = 128.0 + 80.0 * sin(fx * 6.0) * cos(fy * 4.0) + 40.0 * fx
                let g = 120.0 + 75.0 * cos(fx * 5.0 + fy * 3.0) + 35.0 * fy
                let b = 132.0 + 70.0 * sin((fx + fy) * 5.0) - 30.0 * fx
                let index = (y * width + x) * 4
                pixels[index] = UInt8(max(0, min(255, Int(r))))
                pixels[index + 1] = UInt8(max(0, min(255, Int(g))))
                pixels[index + 2] = UInt8(max(0, min(255, Int(b))))
                pixels[index + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct photo-like opaque test image")
        }
        return image
    }

    private static func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Lithe-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func vendoredToolsURL() -> URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
    }

    private static func headlessToolDirectoryResolvesHelperBundleRelativeToSymlink() throws {
        let base = try makeTempDir("HeadlessToolDir")
        defer { try? FileManager.default.removeItem(at: base) }

        let contents = base.appendingPathComponent("Fake.app/Contents", isDirectory: true)
        let helpers = contents.appendingPathComponent("Helpers", isDirectory: true)
        let tools = contents.appendingPathComponent("Resources/Tools", isDirectory: true)
        let aiDir = contents.appendingPathComponent("Resources/AI", isDirectory: true)
        let overrideTools = base.appendingPathComponent("override-tools", isDirectory: true)
        let binDir = base.appendingPathComponent("bin", isDirectory: true)
        for dir in [helpers, tools, aiDir, overrideTools, binDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let helperURL = helpers.appendingPathComponent("lithe")
        try writeExecutableScript("#!/bin/sh\nexit 0\n", to: helperURL)
        for tool in HeadlessCompression.requiredToolNames {
            try writeExecutableScript("#!/bin/sh\nexit 0\n", to: tools.appendingPathComponent(tool))
        }
        try Data("# setup\n".utf8).write(to: aiDir.appendingPathComponent("ai-setup.md"))
        try Data("# skill\n".utf8).write(to: aiDir.appendingPathComponent("SKILL.md"))
        let plist: [String: Any] = ["CFBundleShortVersionString": "9.8.7"]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))

        let symlinkURL = binDir.appendingPathComponent("lithe")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: helperURL)

        let resolvedTools = ToolRunner.defaultCLIToolsDirectory(
            executablePath: symlinkURL.path,
            environment: [:]
        )
        expect(
            resolvedTools?.resolvingSymlinksInPath().path == tools.resolvingSymlinksInPath().path,
            "symlinked helper resolves to bundle Resources/Tools"
        )

        let overridden = ToolRunner.defaultCLIToolsDirectory(
            executablePath: symlinkURL.path,
            environment: ["LITHE_TOOLS_DIR": overrideTools.path]
        )
        expect(
            overridden?.resolvingSymlinksInPath().path == overrideTools.resolvingSymlinksInPath().path,
            "LITHE_TOOLS_DIR takes precedence when pointing to a valid directory"
        )

        let invalidOverrideFallback = ToolRunner.defaultCLIToolsDirectory(
            executablePath: symlinkURL.path,
            environment: ["LITHE_TOOLS_DIR": base.appendingPathComponent("missing").path]
        )
        expect(
            invalidOverrideFallback?.resolvingSymlinksInPath().path == tools.resolvingSymlinksInPath().path,
            "non-existent LITHE_TOOLS_DIR falls back to bundle Resources/Tools"
        )

        let standaloneBinary = binDir.appendingPathComponent("standalone-lithe")
        try writeExecutableScript("#!/bin/sh\nexit 0\n", to: standaloneBinary)
        expect(
            ToolRunner.defaultCLIToolsDirectory(executablePath: standaloneBinary.path, environment: [:]) == nil,
            "non-bundle executable without LITHE_TOOLS_DIR returns nil"
        )

        let versionReport = HeadlessCompression.versionReport(
            executablePath: symlinkURL.path,
            environment: [:]
        )
        expect(
            versionReport.schemaVersion == 1
                && versionReport.version == "9.8.7"
                && versionReport.allToolsAvailable
                && versionReport.aiSetupPath?.hasSuffix("/Contents/Resources/AI/ai-setup.md") == true
                && versionReport.skillPath?.hasSuffix("/Contents/Resources/AI/SKILL.md") == true,
            "versionReport reads Info.plist version, all bundled tools, and AI docs via symlink"
        )
    }

    private static func headlessToolDirectoryResolvesBareCommandViaPATH() throws {
        let base = try makeTempDir("HeadlessPATH")
        defer { try? FileManager.default.removeItem(at: base) }

        let contents = base.appendingPathComponent("Fake.app/Contents", isDirectory: true)
        let helpers = contents.appendingPathComponent("Helpers", isDirectory: true)
        let tools = contents.appendingPathComponent("Resources/Tools", isDirectory: true)
        let aiDir = contents.appendingPathComponent("Resources/AI", isDirectory: true)
        let binDir = base.appendingPathComponent("bin", isDirectory: true)
        let dirWithFolderNamedLithe = base.appendingPathComponent("shadow-dir", isDirectory: true)
        let folderNamedLithe = dirWithFolderNamedLithe.appendingPathComponent("lithe", isDirectory: true)
        let otherCWD = base.appendingPathComponent("other-cwd", isDirectory: true)
        for dir in [helpers, tools, aiDir, binDir, folderNamedLithe, otherCWD] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let helperURL = helpers.appendingPathComponent("lithe")
        try writeExecutableScript("#!/bin/sh\nexit 0\n", to: helperURL)
        for tool in HeadlessCompression.requiredToolNames {
            try writeExecutableScript("#!/bin/sh\nexit 0\n", to: tools.appendingPathComponent(tool))
        }
        let expectedAISetup = aiDir.appendingPathComponent("ai-setup.md")
        let expectedSkill = aiDir.appendingPathComponent("SKILL.md")
        try Data("# setup\n".utf8).write(to: expectedAISetup)
        try Data("# skill\n".utf8).write(to: expectedSkill)
        let plist: [String: Any] = ["CFBundleShortVersionString": "9.8.7"]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))

        let symlinkURL = binDir.appendingPathComponent("lithe")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: helperURL)

        let originalCWD = FileManager.default.currentDirectoryPath
        expect(FileManager.default.changeCurrentDirectoryPath(otherCWD.path), "switched cwd to other-cwd")
        defer { _ = FileManager.default.changeCurrentDirectoryPath(originalCWD) }

        let env = ["PATH": "\(dirWithFolderNamedLithe.path):\(binDir.path)"]
        let resolvedExec = ToolRunner.resolveCLIExecutableURL(executablePath: "lithe", environment: env)
        expect(
            resolvedExec?.path == helperURL.resolvingSymlinksInPath().standardizedFileURL.path,
            "bare command name resolves via PATH symlink and skips directory named lithe"
        )
        let resolvedTools = ToolRunner.defaultCLIToolsDirectory(executablePath: "lithe", environment: env)
        expect(
            resolvedTools?.path == tools.resolvingSymlinksInPath().standardizedFileURL.path,
            "bare command name resolves bundle Resources/Tools from another cwd"
        )
        expect(
            ToolRunner.resolveCLIExecutableURL(executablePath: "", environment: env) == nil,
            "empty explicit executablePath returns nil"
        )

        let report = HeadlessCompression.versionReport(executablePath: "lithe", environment: env)
        expect(
            report.version == "9.8.7"
                && report.allToolsAvailable
                && report.executablePath == helperURL.resolvingSymlinksInPath().standardizedFileURL.path
                && report.toolsDirectory == tools.resolvingSymlinksInPath().standardizedFileURL.path
                && report.aiSetupPath == expectedAISetup.resolvingSymlinksInPath().standardizedFileURL.path
                && report.skillPath == expectedSkill.resolvingSymlinksInPath().standardizedFileURL.path,
            "versionReport resolves bare PATH invocation to simulated .app bundle"
        )

        // Empty PATH entry resolves to "." (otherCWD).
        let cwdExecutable = otherCWD.appendingPathComponent("lithe")
        try writeExecutableScript("#!/bin/sh\nexit 0\n", to: cwdExecutable)
        let emptyEntryResolved = ToolRunner.resolveCLIExecutableURL(
            executablePath: "lithe",
            environment: ["PATH": ":\(binDir.path)"]
        )
        expect(
            emptyEntryResolved?.path == cwdExecutable.resolvingSymlinksInPath().standardizedFileURL.path,
            "empty PATH entry resolves bare command against current working directory"
        )
    }

    private static func embeddedStandardSRGBICCPPNGCompressesAndResizesAcrossOpaqueAndTransparent() throws {
        let base = try makeTempDir("StandardSRGBICCP")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let tools = vendoredToolsURL()
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))

        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let sRGBICC = sRGB.copyICCData() as Data?,
              let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            expect(false, "sRGB and Display P3 color spaces are available")
            return
        }

        let opaqueURL = base.appendingPathComponent("opaque-srgb-iccp.png")
        let transparentURL = base.appendingPathComponent("transparent-srgb-iccp.png")
        let displayP3URL = base.appendingPathComponent("display-p3-opaque.png")
        let displayP3AlphaURL = base.appendingPathComponent("display-p3-alpha.png")
        try makeTestPNGWithEmbeddedICCP(
            at: opaqueURL,
            image: makePhotoLikeOpaqueImage(),
            iccData: sRGBICC,
            dpi: 144
        )
        try makeTestPNGWithEmbeddedICCP(
            at: transparentURL,
            image: makePatternImage(transparent: true, colorSpace: sRGB),
            iccData: sRGBICC,
            dpi: 144
        )
        try makeTestPNG(
            at: displayP3URL,
            transparent: false,
            frameCount: 1,
            colorSpace: displayP3,
            dpi: 144,
            image: makePhotoLikeOpaqueImage(colorSpace: displayP3)
        )
        try makeTestPNG(
            at: displayP3AlphaURL,
            transparent: true,
            frameCount: 1,
            colorSpace: displayP3,
            dpi: 144
        )

        let opaqueChunks = try pngChunkTypes(at: opaqueURL)
        let transparentChunks = try pngChunkTypes(at: transparentURL)
        expect(
            opaqueChunks.contains("iCCP") && !opaqueChunks.contains("sRGB"),
            "opaque fixture has embedded sRGB iCCP and no sRGB chunk"
        )
        expect(
            transparentChunks.contains("iCCP") && !transparentChunks.contains("sRGB"),
            "transparent fixture has embedded sRGB iCCP and no sRGB chunk"
        )
        let decodedOpaque = try ImageDecoder.decode(opaqueURL)
        let decodedTransparent = try ImageDecoder.decode(transparentURL)
        expect(
            decodedOpaque.hasEmbeddedICCProfile && decodedOpaque.isStandardSRGB,
            "opaque sRGB-iCCP PNG is recognized as standard sRGB with embedded ICC"
        )
        expect(
            decodedTransparent.hasEmbeddedICCProfile && decodedTransparent.isStandardSRGB,
            "transparent sRGB-iCCP PNG is recognized as standard sRGB with embedded ICC"
        )

        // Opaque: normal compression and 50% resize both auto-convert to JPEG cleanly.
        for (label, resize) in [("normal", Optional<ResizeOption>.none), ("resize50", .percentage(50))] {
            let itemID = UUID()
            let snapshot = try store.createSnapshot(sourceURL: opaqueURL, itemID: itemID)
            let result = try engine.compress(
                snapshotURL: snapshot,
                itemID: itemID,
                generation: 1,
                preset: .balanced,
                resize: resize,
                fileStore: store
            )
            expect(
                result.selectedFormat == .jpeg && result.selectedCandidate != nil,
                "opaque sRGB-iCCP PNG (\(label)) auto-converts to JPEG without ICC failure "
                    + "(failures=\(result.candidateFailureMessage ?? "none"))"
            )
            if let pngOut = result.pngCandidate?.url {
                let chunks = try pngChunkTypes(at: pngOut)
                expect(
                    !(chunks.contains("iCCP") && chunks.contains("sRGB")),
                    "opaque PNG candidate (\(label)) never has both iCCP and sRGB chunks"
                )
                _ = try ImageDecoder.decode(pngOut)
            }
            if let jpegOut = result.jpegCandidate?.url {
                let decodedJPEG = try ImageDecoder.decode(jpegOut)
                let expectedSize = resize == nil
                    ? ImagePixelSize(width: 512, height: 384)
                    : ImagePixelSize(width: 256, height: 192)
                expect(
                    decodedJPEG.format == .jpeg && decodedJPEG.pixelSize == expectedSize,
                    "opaque sRGB-iCCP JPEG output (\(label)) decodes at expected size"
                )
            }
        }

        // Transparent: normal compression and 50% resize keep PNG + transparency + valid chunks.
        for (label, resize) in [("normal", Optional<ResizeOption>.none), ("resize50", .percentage(50))] {
            let itemID = UUID()
            let snapshot = try store.createSnapshot(sourceURL: transparentURL, itemID: itemID)
            let result = try engine.compress(
                snapshotURL: snapshot,
                itemID: itemID,
                generation: 1,
                preset: .balanced,
                resize: resize,
                fileStore: store
            )
            guard let selected = result.selectedCandidate, result.selectedFormat == .png else {
                expect(
                    false,
                    "transparent sRGB-iCCP PNG (\(label)) succeeds as PNG "
                        + "(failures=\(result.candidateFailureMessage ?? "none"))"
                )
                return
            }
            let chunks = try pngChunkTypes(at: selected.url)
            expect(
                !(chunks.contains("iCCP") && chunks.contains("sRGB")),
                "transparent PNG output (\(label)) never has both iCCP and sRGB chunks"
            )
            let decodedOut = try ImageDecoder.decode(selected.url)
            let expectedSize = resize == nil
                ? ImagePixelSize(width: 512, height: 384)
                : ImagePixelSize(width: 256, height: 192)
            expect(
                decodedOut.format == .png
                    && decodedOut.pixelSize == expectedSize
                    && decodedOut.hasTransparency
                    && abs((decodedOut.dpiWidth ?? 0) - 144) < 0.5,
                "transparent sRGB-iCCP PNG output (\(label)) preserves size, alpha, and DPI"
            )
        }

        // Restorer strips existing sRGB chunk when restoring iCCP (never both).
        let sRGBChunkedTarget = base.appendingPathComponent("with-srgb-chunk.png")
        try makeTestPNG(at: sRGBChunkedTarget, transparent: false, frameCount: 1, colorSpace: sRGB)
        try ensureSRGBChunk(at: sRGBChunkedTarget)
        let targetChunksBefore = try pngChunkTypes(at: sRGBChunkedTarget)
        expect(targetChunksBefore.contains("sRGB"), "restorer test target contains sRGB chunk")
        try PNGRenderingMetadataRestorer.restore(from: opaqueURL, to: sRGBChunkedTarget, preserveICCP: true)
        let restoredChunks = try pngChunkTypes(at: sRGBChunkedTarget)
        expect(
            restoredChunks.contains("iCCP") && !restoredChunks.contains("sRGB"),
            "PNGRenderingMetadataRestorer strips sRGB chunk when restoring iCCP"
        )

        // Wide-gamut Display P3 still strictly retains embedded iCCP / APP2 ICC_PROFILE.
        let p3ID = UUID()
        let p3Snapshot = try store.createSnapshot(sourceURL: displayP3URL, itemID: p3ID)
        let p3Result = try engine.compress(
            snapshotURL: p3Snapshot,
            itemID: p3ID,
            generation: 1,
            preset: .balanced,
            resize: .percentage(50),
            fileStore: store
        )
        if let p3JPEG = p3Result.jpegCandidate?.url {
            expect(
                EmbeddedICCProfileDetector.containsProfile(at: p3JPEG, format: .jpeg),
                "resized Display P3 JPEG strictly retains embedded APP2 ICC_PROFILE"
            )
        } else {
            expect(false, "resized Display P3 produces JPEG candidate")
        }
        if let p3PNG = p3Result.pngCandidate?.url {
            let chunks = try pngChunkTypes(at: p3PNG)
            expect(
                chunks.contains("iCCP") && !chunks.contains("sRGB"),
                "resized Display P3 PNG strictly retains iCCP without sRGB"
            )
        }

        // ImageIO-only fallback path (no pngquant/oxipng) also preserves Display P3 iCCP.
        let emptyTools = base.appendingPathComponent("empty-tools", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyTools, withIntermediateDirectories: true)
        let fallbackEngine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: emptyTools))
        let p3AlphaID = UUID()
        let p3AlphaSnapshot = try store.createSnapshot(sourceURL: displayP3AlphaURL, itemID: p3AlphaID)
        let p3AlphaFallback = try fallbackEngine.compress(
            snapshotURL: p3AlphaSnapshot,
            itemID: p3AlphaID,
            generation: 1,
            preset: .balanced,
            resize: .percentage(50),
            fileStore: store
        )
        guard let fallbackPNG = p3AlphaFallback.selectedCandidate?.url else {
            expect(false, "Display P3 ImageIO fallback produces PNG output")
            return
        }
        let fallbackChunks = try pngChunkTypes(at: fallbackPNG)
        expect(
            fallbackChunks.contains("iCCP") && !fallbackChunks.contains("sRGB"),
            "Display P3 ImageIO fallback retains iCCP without sRGB"
        )
    }

    private static func makeTestPNGWithEmbeddedICCP(
        at url: URL,
        image: CGImage,
        iccData: Data,
        dpi: Double? = nil
    ) throws {
        try makeTestPNG(at: url, transparent: false, frameCount: 1, dpi: dpi, image: image)
        var iccpPayload = Data("ICC Profile\0".utf8)
        iccpPayload.append(0) // zlib deflate method
        iccpPayload.append(try zlibWrapDeflate(iccData))
        let raw = try Data(contentsOf: url)
        let sig = Data([137, 80, 78, 71, 13, 10, 26, 10])
        var rebuilt = sig
        var offset = sig.count
        while offset + 12 <= raw.count {
            let length = raw[offset ..< offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let end = offset + 12 + length
            let type = String(data: raw[(offset + 4) ..< (offset + 8)], encoding: .ascii) ?? ""
            if type != "iCCP" && type != "sRGB" && type != "gAMA" && type != "cHRM" {
                rebuilt.append(raw[offset ..< end])
                if type == "IHDR" {
                    rebuilt.append(makePNGChunk(type: "iCCP", payload: iccpPayload))
                }
            }
            offset = end
            if type == "IEND" { break }
        }
        try rebuilt.write(to: url, options: .atomic)
    }

    private static func ensureSRGBChunk(at url: URL) throws {
        let raw = try Data(contentsOf: url)
        if try pngChunkTypes(at: url).contains("sRGB") { return }
        let sig = Data([137, 80, 78, 71, 13, 10, 26, 10])
        var rebuilt = sig
        var offset = sig.count
        while offset + 12 <= raw.count {
            let length = raw[offset ..< offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let end = offset + 12 + length
            let type = String(data: raw[(offset + 4) ..< (offset + 8)], encoding: .ascii) ?? ""
            if type != "iCCP" {
                rebuilt.append(raw[offset ..< end])
                if type == "IHDR" {
                    rebuilt.append(makePNGChunk(type: "sRGB", payload: Data([0])))
                }
            }
            offset = end
            if type == "IEND" { break }
        }
        try rebuilt.write(to: url, options: .atomic)
    }

    private static func zlibWrapDeflate(_ input: Data) throws -> Data {
        let rawDeflate = try (input as NSData).compressed(using: .zlib) as Data
        var wrapped = Data([0x78, 0x9C])
        wrapped.append(rawDeflate)
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        for byte in input {
            s1 = (s1 + UInt32(byte)) % 65_521
            s2 = (s2 + s1) % 65_521
        }
        let adler = (s2 << 16) | s1
        var adlerBE = adler.bigEndian
        withUnsafeBytes(of: &adlerBE) { wrapped.append(contentsOf: $0) }
        return wrapped
    }

    private static func makePNGChunk(type: String, payload: Data) -> Data {
        let typeData = Data(type.utf8)
        var lengthBE = UInt32(payload.count).bigEndian
        var chunk = Data()
        withUnsafeBytes(of: &lengthBE) { chunk.append(contentsOf: $0) }
        chunk.append(typeData)
        chunk.append(payload)
        var crcData = Data()
        crcData.append(typeData)
        crcData.append(payload)
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in crcData {
            crc ^= UInt32(byte)
            for _ in 0 ..< 8 {
                crc = (crc & 1) != 0 ? (0xEDB8_8320 ^ (crc >> 1)) : (crc >> 1)
            }
        }
        var crcBE = (crc ^ 0xFFFF_FFFF).bigEndian
        withUnsafeBytes(of: &crcBE) { chunk.append(contentsOf: $0) }
        return chunk
    }

    private static func pngChunkTypes(at url: URL) throws -> [String] {
        let data = try Data(contentsOf: url)
        let sig = Data([137, 80, 78, 71, 13, 10, 26, 10])
        guard data.prefix(sig.count) == sig else {
            throw CompressionEngineError.validationFailed("PNG 签名无效")
        }
        var types: [String] = []
        var offset = sig.count
        while offset + 12 <= data.count {
            let length = data[offset ..< offset + 4].reduce(0) { ($0 << 8) | Int($1) }
            let end = offset + 12 + length
            guard end <= data.count,
                  let type = String(data: data[(offset + 4) ..< (offset + 8)], encoding: .ascii) else {
                break
            }
            types.append(type)
            offset = end
            if type == "IEND" { break }
        }
        return types
    }

    private static func headlessInspectReportsMetadataAndTransparency() throws {
        let base = try makeTempDir("HeadlessInspect")
        defer { try? FileManager.default.removeItem(at: base) }

        guard let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            expect(false, "Display P3 color space is available")
            return
        }
        let opaqueURL = base.appendingPathComponent("opaque.png")
        let transparentURL = base.appendingPathComponent("transparent.png")
        let jpegURL = base.appendingPathComponent("oriented.jpg")
        let apngURL = base.appendingPathComponent("animated.png")
        let missingURL = base.appendingPathComponent("missing.png")

        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1, colorSpace: displayP3, dpi: 144)
        try makeTestPNG(at: transparentURL, transparent: true, frameCount: 1)
        try makeTestJPEG(at: jpegURL, dpi: 120, orientation: 6, quality: 0.92)
        try makeTestPNG(at: apngURL, transparent: false, frameCount: 2)

        let report = try HeadlessCompression.inspect(paths: [
            opaqueURL.path,
            transparentURL.path,
            jpegURL.path,
            apngURL.path,
            missingURL.path,
        ])
        expect(report.schemaVersion == 1 && report.items.count == 5, "inspect returns schemaVersion 1 and all items")

        let opaque = report.items[0]
        expect(
            opaque.format == "png"
                && opaque.pixelSize == HeadlessPixelSize(width: 512, height: 384)
                && opaque.hasTransparency == false
                && opaque.isAnimatedPNG == false
                && opaque.hasEmbeddedICCProfile == true
                && abs((opaque.dpiWidth ?? 0) - 144) < 0.5
                && opaque.error == nil,
            "inspect reports opaque PNG dimensions, transparency, ICC, and DPI"
        )

        let transparent = report.items[1]
        expect(
            transparent.format == "png"
                && transparent.hasTransparency == true
                && transparent.isAnimatedPNG == false
                && transparent.error == nil,
            "inspect reports transparent PNG transparency accurately"
        )

        let jpeg = report.items[2]
        expect(
            jpeg.format == "jpeg"
                && jpeg.pixelSize == HeadlessPixelSize(width: 384, height: 512)
                && jpeg.hasTransparency == false
                && jpeg.orientation == 6
                && abs((jpeg.dpiWidth ?? 0) - 120) < 0.5
                && jpeg.error == nil,
            "inspect reports JPEG orientation-adjusted size, orientation, and DPI"
        )

        let apng = report.items[3]
        expect(
            apng.format == "png" && apng.isAnimatedPNG && apng.error != nil,
            "inspect detects animated PNG and reports error"
        )

        let missing = report.items[4]
        expect(missing.byteCount == 0 && missing.error != nil, "inspect reports missing file cleanly")
    }

    private static func headlessCompressMatchesGUIPolicyDecisionForSameParameters() throws {
        let base = try makeTempDir("HeadlessParity")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)
        let guiStore = try SessionFileStore(baseDirectory: sessions)
        defer { guiStore.cleanup() }

        let opaqueURL = base.appendingPathComponent("opaque.png")
        let photoURL = base.appendingPathComponent("photo-opaque.png")
        let alphaURL = base.appendingPathComponent("alpha.png")
        let jpegURL = base.appendingPathComponent("photo.jpg")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1)
        try makeTestPNG(at: photoURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        try makeTestPNG(at: alphaURL, transparent: true, frameCount: 1)
        try makeTestJPEG(at: jpegURL, dpi: 72, quality: 0.98)

        for sourceURL in [opaqueURL, photoURL, alphaURL, jpegURL] {
            let itemID = UUID()
            let snapshot = try guiStore.createSnapshot(sourceURL: sourceURL, itemID: itemID)
            let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))
            let guiResult = try engine.compress(
                snapshotURL: snapshot,
                itemID: itemID,
                generation: 1,
                preset: .balanced,
                resize: nil,
                fileStore: guiStore
            )
            let cliReport = try HeadlessCompression.compress(
                options: HeadlessCompressOptions(
                    paths: [sourceURL.path],
                    quality: .preset(.balanced),
                    format: .auto,
                    dryRun: true
                ),
                toolsDirectory: tools,
                sessionBaseDirectory: sessions
            )
            expect(cliReport.results.count == 1, "single input yields single result")
            let cliResult = cliReport.results[0]
            expect(cliResult.inputFormat == guiResult.inputFormat.rawValue, "inputFormat matches GUI")
            expect(cliResult.hasTransparency == guiResult.hasTransparency, "hasTransparency matches GUI")
            if let guiCandidate = guiResult.selectedCandidate {
                let roundedSSIM = (guiCandidate.ssim * 10_000).rounded() / 10_000
                expect(
                    cliResult.status == "compressed"
                        && cliResult.outputFormat == guiCandidate.format.rawValue
                        && cliResult.outputBytes == guiCandidate.byteCount
                        && cliResult.backend == guiCandidate.backend.rawValue
                        && cliResult.ssim == roundedSSIM
                        && cliResult.reviewRecommended == guiResult.reviewRecommended,
                    "headless decision matches GUI for \(sourceURL.lastPathComponent)"
                )
            } else {
                expect(
                    cliResult.status == "no_benefit" && cliResult.outputPath == nil,
                    "no-benefit decision matches GUI for \(sourceURL.lastPathComponent)"
                )
            }
        }
    }

    private static func headlessCompressDefaultsToNonDestructiveOutput() throws {
        let base = try makeTempDir("HeadlessNonDestructive")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let opaqueURL = base.appendingPathComponent("hero.png")
        let alphaURL = base.appendingPathComponent("icon.png")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1)
        try makeTestPNG(at: alphaURL, transparent: true, frameCount: 1)
        let opaqueBefore = try Data(contentsOf: opaqueURL)
        let alphaBefore = try Data(contentsOf: alphaURL)

        let first = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [opaqueURL.path, alphaURL.path]),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(first.summary.failed == 0 && first.summary.compressed == 2, "first default batch compresses both images")
        let firstHeroOut = first.results[0].outputPath.map(URL.init(fileURLWithPath:))
        let firstIconOut = first.results[1].outputPath.map(URL.init(fileURLWithPath:))
        expect(firstHeroOut?.lastPathComponent.hasPrefix("hero-Lithed.") == true, "first output uses -Lithed suffix")
        expect(firstIconOut?.lastPathComponent == "icon-Lithed.png", "transparent PNG output keeps .png")
        let opaqueAfterFirst = try Data(contentsOf: opaqueURL)
        let alphaAfterFirst = try Data(contentsOf: alphaURL)
        expect(opaqueAfterFirst == opaqueBefore, "opaque original preserved")
        expect(alphaAfterFirst == alphaBefore, "transparent original preserved")
        let firstHeroData = try Data(contentsOf: firstHeroOut!)

        let second = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [opaqueURL.path]),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        let secondHeroOut = second.results[0].outputPath.map(URL.init(fileURLWithPath:))
        expect(secondHeroOut?.lastPathComponent.hasPrefix("hero-Lithed-2.") == true, "second run increments suffix to -Lithed-2")
        let firstHeroDataAfter = try Data(contentsOf: firstHeroOut!)
        let opaqueAfterSecond = try Data(contentsOf: opaqueURL)
        expect(firstHeroDataAfter == firstHeroData, "first published output is never overwritten")
        expect(opaqueAfterSecond == opaqueBefore, "original remains intact after second run")
    }

    private static func headlessCompressRejectsImplicitInPlaceViaOutputPath() throws {
        let base = try makeTempDir("HeadlessRejectImplicitInPlace")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let sourceURL = base.appendingPathComponent("hero.png")
        try makeTestPNG(at: sourceURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        let originalData = try Data(contentsOf: sourceURL)

        let symlinkURL = base.appendingPathComponent("hero-link.png")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: sourceURL)

        expectThrows("-o pointing directly to source path is rejected") {
            _ = try HeadlessCompression.compress(
                options: HeadlessCompressOptions(paths: [sourceURL.path], outputPath: sourceURL.path),
                toolsDirectory: tools,
                sessionBaseDirectory: sessions
            )
        }
        expectThrows("-o pointing via symlink to source path is rejected") {
            _ = try HeadlessCompression.compress(
                options: HeadlessCompressOptions(paths: [sourceURL.path], outputPath: symlinkURL.path),
                toolsDirectory: tools,
                sessionBaseDirectory: sessions
            )
        }
        let sourceAfterReject = try Data(contentsOf: sourceURL)
        expect(sourceAfterReject == originalData, "source file untouched after rejected -o")

        let mismatchedOut = base.appendingPathComponent("still-png.png")
        let mismatchReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [sourceURL.path],
                format: .auto,
                outputPath: mismatchedOut.path
            ),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        if mismatchReport.results[0].inputFormat == "png",
           mismatchReport.results[0].status == "failed" {
            expect(
                !FileManager.default.fileExists(atPath: mismatchedOut.path),
                "mismatched output extension refuses to write JPEG bytes into .png"
            )
        } else {
            expect(false, "expected opaque PNG auto-converted to JPEG to reject .png explicit output path")
        }
    }

    private static func headlessCompressInPlaceConvertsOpaquePNGToJPEGWithNotice() throws {
        let base = try makeTempDir("HeadlessInPlaceConvert")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let pngURL = base.appendingPathComponent("hero.png")
        let jpgURL = base.appendingPathComponent("hero.jpg")
        try makeTestPNG(at: pngURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())

        let report = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [pngURL.path], format: .auto, inPlace: true),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(report.summary.failed == 0 && report.summary.formatChangedCount == 1, "in-place opaque PNG converts once")
        let item = report.results[0]
        expect(
            item.status == "compressed"
                && item.formatChanged
                && item.inputFormat == "png"
                && item.outputFormat == "jpeg"
                && item.replacedOriginal
                && item.outputPath == jpgURL.path,
            "in-place conversion reports format change and new .jpg path"
        )
        expect(!FileManager.default.fileExists(atPath: pngURL.path), "original hero.png removed after verified conversion")
        expect(FileManager.default.fileExists(atPath: jpgURL.path), "hero.jpg created")
        let decoded = try ImageDecoder.decode(jpgURL)
        expect(decoded.format == .jpeg && decoded.pixelSize == ImagePixelSize(width: 512, height: 384), "converted hero.jpg decodes as valid JPEG")
        let notice = item.notice ?? ""
        expect(
            notice.contains("不透明 PNG 已自动转为 JPEG")
                && notice.contains("hero.png")
                && notice.contains("hero.jpg")
                && notice.contains("--format png")
                && !notice.contains("open -a Lithe"),
            "in-place conversion emits clear format-change notice without open -a Lithe"
        )
    }

    private static func headlessCompressInPlaceProtectsExistingSameStemJPEGConflict() throws {
        let base = try makeTempDir("HeadlessSameStemConflict")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let pngURL = base.appendingPathComponent("photo.png")
        let jpgURL = base.appendingPathComponent("photo.jpg")
        try makeTestPNG(at: pngURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        try makeTestJPEG(at: jpgURL, dpi: 72, quality: 0.9)
        let pngBefore = try Data(contentsOf: pngURL)
        let jpgBefore = try Data(contentsOf: jpgURL)

        let report = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [pngURL.path], format: .auto, inPlace: true, overwrite: false),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(report.summary.failed == 1, "existing same-stem .jpg triggers conflict failure")
        expect(report.results[0].status == "failed" && !report.results[0].replacedOriginal, "conflict never marks original replaced")
        let pngAfterConflict = try Data(contentsOf: pngURL)
        let jpgAfterConflict = try Data(contentsOf: jpgURL)
        expect(pngAfterConflict == pngBefore, "conflict preserves original photo.png")
        expect(jpgAfterConflict == jpgBefore, "conflict preserves existing photo.jpg")
    }

    private static func makeMutatingToolsDirectory(
        in base: URL,
        targetFile: URL,
        replacementBytes: Data
    ) throws -> URL {
        let realTools = vendoredToolsURL()
        let fakeTools = base.appendingPathComponent("tools-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeTools, withIntermediateDirectories: true)
        for name in HeadlessCompression.requiredToolNames where name != "cjpegli" {
            try FileManager.default.createSymbolicLink(
                at: fakeTools.appendingPathComponent(name),
                withDestinationURL: realTools.appendingPathComponent(name)
            )
        }
        let payloadURL = base.appendingPathComponent("payload-\(UUID().uuidString).bin")
        let markerURL = base.appendingPathComponent("mutated-\(UUID().uuidString).flag")
        try replacementBytes.write(to: payloadURL)
        let wrapper = """
        #!/bin/sh
        if [ ! -f "\(markerURL.path)" ]; then
            cp "\(payloadURL.path)" "\(targetFile.path)"
            : > "\(markerURL.path)"
        fi
        exec "\(realTools.appendingPathComponent("cjpegli").path)" "$@"
        """
        try writeExecutableScript(wrapper, to: fakeTools.appendingPathComponent("cjpegli"))
        return fakeTools
    }

    private static func headlessCompressInPlaceAbortsWhenOriginalChangesDuringCompression() throws {
        let base = try makeTempDir("HeadlessInPlaceRace")
        defer { try? FileManager.default.removeItem(at: base) }
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        // Same-format path (JPEG -> JPEG)
        let jpegURL = base.appendingPathComponent("race-same.jpg")
        try makeTestJPEG(at: jpegURL, dpi: 72, quality: 0.99)
        let modifiedJPEG = Data("USER_MODIFIED_JPEG_VERSION".utf8)
        let jpegTools = try makeMutatingToolsDirectory(
            in: base,
            targetFile: jpegURL,
            replacementBytes: modifiedJPEG
        )
        let jpegReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [jpegURL.path], format: .jpeg, inPlace: true),
            toolsDirectory: jpegTools,
            sessionBaseDirectory: sessions
        )
        expect(
            jpegReport.results[0].status == "failed" && !jpegReport.results[0].replacedOriginal,
            "same-format in-place aborts when original changes during compression"
        )
        let jpegAfterRace = try Data(contentsOf: jpegURL)
        expect(
            jpegAfterRace == modifiedJPEG,
            "same-format race preserves user's modified JPEG"
        )

        // Format-changed path (opaque PNG -> JPEG)
        let pngURL = base.appendingPathComponent("race-convert.png")
        let convertedURL = base.appendingPathComponent("race-convert.jpg")
        try makeTestPNG(at: pngURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        let modifiedPNG = Data("USER_MODIFIED_PNG_VERSION".utf8)
        let pngTools = try makeMutatingToolsDirectory(
            in: base,
            targetFile: pngURL,
            replacementBytes: modifiedPNG
        )
        let pngReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [pngURL.path], format: .auto, inPlace: true),
            toolsDirectory: pngTools,
            sessionBaseDirectory: sessions
        )
        expect(
            pngReport.results[0].status == "failed" && !pngReport.results[0].replacedOriginal,
            "format-changed in-place aborts when original changes during compression"
        )
        let pngAfterRace = try Data(contentsOf: pngURL)
        expect(
            pngAfterRace == modifiedPNG,
            "format-changed race never deletes user's modified PNG"
        )
        expect(
            !FileManager.default.fileExists(atPath: convertedURL.path),
            "format-changed race stops before writing conflicting JPEG when pre-commit check detects change"
        )
    }

    private static func headlessBatchDetectsCrossFileOutputCollisions() throws {
        let base = try makeTempDir("HeadlessBatchCollisions")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        // Case A: in-place batch where a.png wants to convert to a.jpg while a.jpg is also in the batch.
        let inPlaceDir = base.appendingPathComponent("inplace", isDirectory: true)
        try FileManager.default.createDirectory(at: inPlaceDir, withIntermediateDirectories: true)
        let pngURL = inPlaceDir.appendingPathComponent("a.png")
        let jpgURL = inPlaceDir.appendingPathComponent("a.jpg")
        try makeTestPNG(at: pngURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        try makeTestJPEG(at: jpgURL, dpi: 72, quality: 0.95)
        let pngBefore = try Data(contentsOf: pngURL)
        let jpgBefore = try Data(contentsOf: jpgURL)

        let inPlaceReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [pngURL.path, jpgURL.path], format: .auto, inPlace: true),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        let pngRes = inPlaceReport.results.first { $0.inputPath == pngURL.path }!
        expect(
            pngRes.status == "failed" && !pngRes.replacedOriginal,
            "in-place batch rejects a.png -> a.jpg when a.jpg is in the same batch"
        )
        let pngAfterCollision = try Data(contentsOf: pngURL)
        expect(pngAfterCollision == pngBefore, "a.png remains intact on cross-file in-place collision")
        let jpgDecoded = try ImageDecoder.decode(jpgURL)
        expect(jpgDecoded.format == .jpeg && jpgBefore.count > 0, "a.jpg remains a valid JPEG")

        // Case B: two subdirectories both writing icon.png to the same --out-dir.
        let sub1 = base.appendingPathComponent("sub1", isDirectory: true)
        let sub2 = base.appendingPathComponent("sub2", isDirectory: true)
        let outDir = base.appendingPathComponent("out", isDirectory: true)
        for dir in [sub1, sub2, outDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let icon1 = sub1.appendingPathComponent("icon.png")
        let icon2 = sub2.appendingPathComponent("icon.png")
        try makeTestPNG(at: icon1, transparent: true, frameCount: 1)
        try makeTestPNG(at: icon2, transparent: true, frameCount: 1)

        let outDirReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [icon1.path, icon2.path],
                outputDir: outDir.path,
                overwrite: true
            ),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(
            outDirReport.summary.failed == 2
                && !FileManager.default.fileExists(atPath: outDir.appendingPathComponent("icon.png").path),
            "out-dir batch detects duplicate target names across subdirectories and writes neither"
        )

        // Case C: --out-dir equal to source directory conflicts with batch input.
        let selfOutReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [icon1.path],
                outputDir: sub1.path,
                overwrite: true
            ),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(
            selfOutReport.summary.failed == 1,
            "out-dir colliding with batch input path refuses implicit overwrite"
        )
    }

    private static func headlessCompressLockedFormatAndTransparentPNGGuard() throws {
        let base = try makeTempDir("HeadlessFormatGuards")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let opaqueURL = base.appendingPathComponent("opaque.png")
        let alphaURL = base.appendingPathComponent("alpha.png")
        let jpegURL = base.appendingPathComponent("photo.jpg")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())
        try makeTestPNG(at: alphaURL, transparent: true, frameCount: 1)
        try makeTestJPEG(at: jpegURL, dpi: 72, quality: 0.98)

        let lockedPNG = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [opaqueURL.path], format: .png, dryRun: true),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(
            lockedPNG.results[0].status != "failed"
                && lockedPNG.results[0].outputFormat == "png"
                && !lockedPNG.results[0].formatChanged,
            "locked --format png prevents opaque PNG from converting to JPEG"
        )

        let alphaToJPEG = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [alphaURL.path], format: .jpeg),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(
            alphaToJPEG.results[0].status == "failed"
                && (alphaToJPEG.results[0].error ?? "").contains("透明"),
            "transparent PNG refuses explicit --format jpeg"
        )

        let explicitPNGToJPEG = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(paths: [opaqueURL.path], format: .jpeg, dryRun: true),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        let explicitJPEGNotice = explicitPNGToJPEG.results[0].notice ?? ""
        expect(
            explicitPNGToJPEG.results[0].status == "compressed"
                && explicitPNGToJPEG.results[0].formatChanged
                && explicitJPEGNotice.contains("已按要求将 PNG 转为 JPEG"),
            "explicit --format jpeg reports explicit-conversion notice"
        )

        let explicitJPEGToPNG = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [jpegURL.path],
                format: .png,
                resize: .percentage(10),
                dryRun: true
            ),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        let explicitPNGNotice = explicitJPEGToPNG.results[0].notice ?? ""
        expect(
            explicitJPEGToPNG.results[0].status == "compressed"
                && explicitJPEGToPNG.results[0].formatChanged
                && explicitPNGNotice.contains("已按要求将 JPEG 转为 PNG"),
            "explicit --format png on JPEG reports explicit JPEG->PNG conversion notice"
        )

        for format in [HeadlessFormatOption.auto, .png] {
            let pngColorsOnJPEG = try HeadlessCompression.compress(
                options: HeadlessCompressOptions(paths: [jpegURL.path], format: format, pngColors: 128),
                toolsDirectory: tools,
                sessionBaseDirectory: sessions
            )
            expect(
                pngColorsOnJPEG.results[0].status == "failed"
                    && (pngColorsOnJPEG.results[0].error ?? "").contains("--png-colors"),
                "--png-colors on JPEG fails explicitly under format \(format.rawValue)"
            )
        }

        expectThrows("--png-colors combined with --format jpeg is rejected upfront") {
            _ = try HeadlessCompression.compress(
                options: HeadlessCompressOptions(paths: [opaqueURL.path], format: .jpeg, pngColors: 128),
                toolsDirectory: tools,
                sessionBaseDirectory: sessions
            )
        }
    }

    private static func headlessCompressDryRunDoesNotWriteFiles() throws {
        let base = try makeTempDir("HeadlessDryRun")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)
        let sourceDir = base.appendingPathComponent("src", isDirectory: true)
        let outDir = base.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let opaqueURL = sourceDir.appendingPathComponent("opaque.png")
        let alphaURL = sourceDir.appendingPathComponent("alpha.png")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1)
        try makeTestPNG(at: alphaURL, transparent: true, frameCount: 1)
        let opaqueBefore = try Data(contentsOf: opaqueURL)
        let alphaBefore = try Data(contentsOf: alphaURL)

        let report = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [opaqueURL.path, alphaURL.path],
                outputDir: outDir.path,
                dryRun: true
            ),
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )
        expect(report.dryRun && report.summary.failed == 0, "dry-run succeeds")
        expect(
            report.results.allSatisfy { $0.outputPath == nil && !$0.replacedOriginal },
            "dry-run leaves outputPath null and replacedOriginal false"
        )
        expect(
            report.results.allSatisfy { ($0.notice ?? "").contains("--dry-run") },
            "dry-run includes reminder in notice"
        )
        let srcEntries = try FileManager.default.contentsOfDirectory(atPath: sourceDir.path).sorted()
        let outEntries = try FileManager.default.contentsOfDirectory(atPath: outDir.path)
        expect(srcEntries == ["alpha.png", "opaque.png"], "dry-run creates no files in source dir")
        expect(outEntries.isEmpty, "dry-run creates no files in outputDir")
        let opaqueAfterDryRun = try Data(contentsOf: opaqueURL)
        let alphaAfterDryRun = try Data(contentsOf: alphaURL)
        expect(opaqueAfterDryRun == opaqueBefore && alphaAfterDryRun == alphaBefore, "dry-run leaves originals untouched")
    }

    private static func headlessConcurrentTasksUseIsolatedEnginesAndCancelSafely() throws {
        let base = try makeTempDir("HeadlessConcurrency")
        defer { try? FileManager.default.removeItem(at: base) }
        let realTools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)

        let slowTools = base.appendingPathComponent("slow-tools", isDirectory: true)
        try FileManager.default.createDirectory(at: slowTools, withIntermediateDirectories: true)
        let startedMarker = base.appendingPathComponent("slow.started")
        for name in HeadlessCompression.requiredToolNames {
            if name == "cjpegli" {
                let script = """
                #!/bin/sh
                : > "\(startedMarker.path)"
                exec /bin/sleep 10
                """
                try writeExecutableScript(script, to: slowTools.appendingPathComponent(name))
            } else {
                try FileManager.default.createSymbolicLink(
                    at: slowTools.appendingPathComponent(name),
                    withDestinationURL: realTools.appendingPathComponent(name)
                )
            }
        }

        let slowJPEG = base.appendingPathComponent("slow.jpg")
        let fastPNG1 = base.appendingPathComponent("fast1.png")
        let fastPNG2 = base.appendingPathComponent("fast2.png")
        try makeTestJPEG(at: slowJPEG, dpi: 72, quality: 0.95)
        try makeTestPNG(at: fastPNG1, transparent: false, frameCount: 1)
        try makeTestPNG(at: fastPNG2, transparent: true, frameCount: 1)

        let cancelToken = HeadlessCancellationToken()
        let healthyToken = HeadlessCancellationToken()
        let group = DispatchGroup()
        var slowReport: HeadlessBatchReport?
        var fastReport: HeadlessBatchReport?
        let captured = CapturedError()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            do {
                slowReport = try HeadlessCompression.compress(
                    options: HeadlessCompressOptions(paths: [slowJPEG.path], format: .jpeg),
                    toolsDirectory: slowTools,
                    sessionBaseDirectory: sessions,
                    cancellationToken: cancelToken
                )
            } catch {
                captured.store(error)
            }
        }

        expect(waitForFile(at: startedMarker, timeout: 5.0), "slow task launched fake cjpegli")

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            do {
                fastReport = try HeadlessCompression.compress(
                    options: HeadlessCompressOptions(
                        paths: [fastPNG1.path, fastPNG2.path],
                        jobs: 2
                    ),
                    toolsDirectory: realTools,
                    sessionBaseDirectory: sessions,
                    cancellationToken: healthyToken
                )
            } catch {
                captured.store(error)
            }
        }

        let cancelStart = Date()
        cancelToken.cancel()
        let waitResult = group.wait(timeout: .now() + 15.0)
        expect(waitResult == .success, "cancelled and concurrent healthy tasks both complete promptly")
        expect(Date().timeIntervalSince(cancelStart) < 10.0, "cancellation terminates slow tool before sleep finishes")
        expect(captured.load() == nil, "concurrent runs do not throw unexpected errors")
        expect(slowReport?.summary.failed == 1, "cancelled task reports failure")
        expect(
            fastReport?.summary.compressed == 2 && fastReport?.summary.failed == 0,
            "cancelling one task never affects concurrent healthy tasks using isolated engines"
        )
    }

    private static func headlessSessionCleanupRespectsActiveFlockAndManifest() throws {
        let base = try makeTempDir("HeadlessCleanup")
        defer { try? FileManager.default.removeItem(at: base) }
        let oldDate = Date().addingTimeInterval(-7_200)

        let activeStore = try SessionFileStore(baseDirectory: base, useSessionLock: true)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: activeStore.rootURL.path)

        let abandoned = base.appendingPathComponent("session-abandoned", isDirectory: true)
        try FileManager.default.createDirectory(at: abandoned, withIntermediateDirectories: true)
        try Data("Lithe session v1".utf8).write(to: abandoned.appendingPathComponent(".lithe-session"))
        try Data().write(to: abandoned.appendingPathComponent(".lithe-lock"))
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: abandoned.path)

        let recent = base.appendingPathComponent("session-recent", isDirectory: true)
        try FileManager.default.createDirectory(at: recent, withIntermediateDirectories: true)
        try Data("Lithe session v1".utf8).write(to: recent.appendingPathComponent(".lithe-session"))
        try Data().write(to: recent.appendingPathComponent(".lithe-lock"))

        let foreign = base.appendingPathComponent("session-foreign", isDirectory: true)
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        try Data().write(to: foreign.appendingPathComponent(".lithe-lock"))
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: foreign.path)

        let wrongManifest = base.appendingPathComponent("session-wrong-manifest", isDirectory: true)
        try FileManager.default.createDirectory(at: wrongManifest, withIntermediateDirectories: true)
        try Data("Not Lithe".utf8).write(to: wrongManifest.appendingPathComponent(".lithe-session"))
        try Data().write(to: wrongManifest.appendingPathComponent(".lithe-lock"))
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: wrongManifest.path)

        let symlinkTarget = base.appendingPathComponent("external-target", isDirectory: true)
        try FileManager.default.createDirectory(at: symlinkTarget, withIntermediateDirectories: true)
        try Data("Lithe session v1".utf8).write(to: symlinkTarget.appendingPathComponent(".lithe-session"))
        try Data().write(to: symlinkTarget.appendingPathComponent(".lithe-lock"))
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: symlinkTarget.path)
        let symlink = base.appendingPathComponent("session-symlink")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: symlinkTarget)

        SessionFileStore.cleanAbandonedSessions(
            baseDirectory: base,
            requireSessionLock: true,
            minimumAge: 600
        )

        expect(FileManager.default.fileExists(atPath: activeStore.rootURL.path), "active flock-held session is preserved")
        expect(!FileManager.default.fileExists(atPath: abandoned.path), "old unlocked valid session is removed")
        expect(FileManager.default.fileExists(atPath: recent.path), "recent session inside grace period is preserved")
        expect(FileManager.default.fileExists(atPath: foreign.path), "session without manifest is preserved")
        expect(FileManager.default.fileExists(atPath: wrongManifest.path), "session with mismatched manifest is preserved")
        expect(FileManager.default.fileExists(atPath: symlink.path) && FileManager.default.fileExists(atPath: symlinkTarget.path), "symlink session and target are preserved")

        let activePath = activeStore.rootURL.path
        activeStore.cleanup()
        expect(!FileManager.default.fileExists(atPath: activePath), "cleanup deletes active session directory")
    }

    private static func mcpServerHandlesInitializeToolsListAndToolCallsCleanly() throws {
        let base = try makeTempDir("HeadlessMCP")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = vendoredToolsURL()
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)
        let opaqueURL = base.appendingPathComponent("opaque.png")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1, image: makePhotoLikeOpaqueImage())

        let server = LitheMCPServer(
            executablePath: "/Applications/Lithe.app/Contents/Helpers/lithe",
            toolsDirectory: tools,
            sessionBaseDirectory: sessions
        )

        final class FrameCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var storage: [Data] = []
            func append(_ data: Data) {
                lock.lock()
                storage.append(data)
                lock.unlock()
            }
            func all() -> [Data] {
                lock.lock()
                defer { lock.unlock() }
                return storage
            }
        }

        func send(_ object: [String: Any]) throws -> [[String: Any]] {
            let line = try JSONSerialization.data(withJSONObject: object, options: [])
            let collector = FrameCollector()
            server.handleMessageSync(line) { data in
                collector.append(data)
            }
            return try collector.all().map { frame in
                expect(frame.last == 0x0A, "MCP frame ends with newline")
                let body = frame.dropLast()
                expect(!body.contains(0x0A), "MCP frame is strictly single-line JSON")
                return try JSONSerialization.jsonObject(with: body) as! [String: Any]
            }
        }

        let init2024 = try send([
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["protocolVersion": "2024-11-05", "capabilities": [:]],
        ])
        let init2024Result = init2024[0]["result"] as! [String: Any]
        expect(init2024Result["protocolVersion"] as? String == "2024-11-05", "negotiates 2024-11-05")
        expect((init2024Result["serverInfo"] as? [String: Any])?["name"] as? String == "lithe", "reports serverInfo.name")

        let initFallback = try send([
            "jsonrpc": "2.0",
            "id": 2,
            "method": "initialize",
            "params": ["protocolVersion": "2099-01-01", "capabilities": [:]],
        ])
        expect(
            (initFallback[0]["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-11-25",
            "falls back to latest supported protocolVersion"
        )

        let initialized = try send(["jsonrpc": "2.0", "method": "notifications/initialized"])
        expect(initialized.isEmpty, "notification emits no response")

        let listed = try send(["jsonrpc": "2.0", "id": 3, "method": "tools/list"])
        let toolList = (listed[0]["result"] as! [String: Any])["tools"] as! [[String: Any]]
        expect(
            toolList.compactMap { $0["name"] as? String } == ["compress_images", "inspect_images"],
            "tools/list exposes compress_images and inspect_images"
        )

        let inspected = try send([
            "jsonrpc": "2.0",
            "id": 4,
            "method": "tools/call",
            "params": ["name": "inspect_images", "arguments": ["paths": [opaqueURL.path]]],
        ])
        let inspectResult = inspected[0]["result"] as! [String: Any]
        expect(inspectResult["isError"] as? Bool == false, "inspect_images succeeds")
        let inspectedItems = (inspectResult["structuredContent"] as! [String: Any])["items"] as! [[String: Any]]
        expect(inspectedItems[0]["hasTransparency"] as? Bool == false, "inspect_images reports transparency")

        let compressed = try send([
            "jsonrpc": "2.0",
            "id": 5,
            "method": "tools/call",
            "params": ["name": "compress_images", "arguments": ["paths": [opaqueURL.path]]],
        ])
        let compressResult = compressed[0]["result"] as! [String: Any]
        expect(compressResult["isError"] as? Bool == false, "compress_images succeeds")
        let structured = compressResult["structuredContent"] as! [String: Any]
        expect(structured["schemaVersion"] as? Int == 1, "compress_images returns schemaVersion 1")
        let summary = structured["summary"] as! [String: Any]
        expect(summary["compressed"] as? Int == 1 && summary["failed"] as? Int == 0, "compress_images compresses opaque PNG")

        let conflict = try send([
            "jsonrpc": "2.0",
            "id": 6,
            "method": "tools/call",
            "params": [
                "name": "compress_images",
                "arguments": ["paths": [opaqueURL.path], "preset": "balanced", "quality": 6],
            ],
        ])
        let conflictResult = conflict[0]["result"] as! [String: Any]
        expect(conflictResult["isError"] as? Bool == true, "conflicting MCP arguments return isError: true")

        let badInPlace = try send([
            "jsonrpc": "2.0",
            "id": 7,
            "method": "tools/call",
            "params": [
                "name": "compress_images",
                "arguments": ["paths": [opaqueURL.path], "outputPath": opaqueURL.path],
            ],
        ])
        let badInPlaceResult = badInPlace[0]["result"] as! [String: Any]
        expect(badInPlaceResult["isError"] as? Bool == true, "implicit in-place via outputPath returns isError: true")

        let parseCollector = FrameCollector()
        server.handleMessageSync(Data("{not-json".utf8)) { parseCollector.append($0) }
        let parseFrames = parseCollector.all()
        let parseObj = try JSONSerialization.jsonObject(with: parseFrames[0].dropLast()) as! [String: Any]
        expect((parseObj["error"] as? [String: Any])?["code"] as? Int == -32700, "malformed JSON returns -32700")
    }

    private static func settingsAIOnboardingPromptEmbedsBundlePaths() {
        let prompt = LitheAIOnboardingPrompt.prompt(appBundlePath: "/Applications/Lithe.app/")
        expect(
            prompt.contains("/Applications/Lithe.app/Contents/Resources/AI/ai-setup.md")
                && prompt.contains("/Applications/Lithe.app/Contents/Helpers/lithe")
                && prompt.contains("/Applications/Lithe.app/Contents/Resources/AI/SKILL.md")
                && prompt.contains(LitheAIOnboardingPrompt.onlineSetupGuideURL)
                && !prompt.contains("Lithe.app//Contents")
                && !prompt.contains("open -a Lithe"),
            "AI onboarding prompt embeds normalized bundle paths and online guide URL"
        )
    }

    private static func finderExtensionStatusParserHandlesStatesAndDuplicates() {
        let bundleID = FinderExtensionManager.bundleIdentifier
        let expectedPath = "/Applications/Lithe.app/Contents/PlugIns/LitheFinderSync.appex"
        let duplicateOutput = """
        +    \(bundleID)(1.2.0)\tAAA-111\t2026-12-24 06:00:00 +0000\t/Users/dev/Lithe/.build/Lithe.app/Contents/PlugIns/LitheFinderSync.appex
        -    \(bundleID)(1.2.0)\tBBB-222\t2026-12-24 06:01:00 +0000\t\(expectedPath)
         (2 plug-ins)
        """
        expect(
            FinderExtensionStatusParser.parse(
                output: duplicateOutput,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == .disabled,
            "parser prefers exact expected bundle path when duplicates exist"
        )

        let enabledOutput = """
        +    \(bundleID)(1.2.0)\tBBB-222\t2026-12-24 06:01:00 +0000\t\(expectedPath)
         (1 plug-in)
        """
        expect(
            FinderExtensionStatusParser.parse(
                output: enabledOutput,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == .enabled,
            "parser maps + flag to enabled"
        )

        let debuggerAndSuperseded = """
        =    \(bundleID)(1.1.0)\tCCC-333\t2026-12-20 00:00:00 +0000\t/Old/Lithe.app/Contents/PlugIns/LitheFinderSync.appex
        !    \(bundleID)(1.2.0)\tDDD-444\t2026-12-24 06:02:00 +0000\t/Other/Lithe.app/Contents/PlugIns/LitheFinderSync.appex
        """
        expect(
            FinderExtensionStatusParser.parse(
                output: debuggerAndSuperseded,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == .disabled,
            "parser does not treat superseded or debugger-only entries as enabled"
        )

        let unrelatedOutput = """
        +    com.aone.keka.KekaFinderIntegration(1.6.8)\tEEE-555\t2026-12-16 13:46:04 +0000\t/Applications/Keka.app/Contents/PlugIns/KekaFinderIntegration.appex
         (1 plug-in)
        """
        expect(
            FinderExtensionStatusParser.parse(
                output: unrelatedOutput,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == .notRegistered,
            "parser ignores unrelated FinderSync extensions"
        )

        let noFlagOutput = """
             \(bundleID)(1.2.0)\tFFF-666\t2026-12-24 06:50:45 +0000\t\(expectedPath)
         (1 plug-in)
        """
        expect(
            FinderExtensionStatusParser.parse(
                output: noFlagOutput,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == .disabled,
            "parser maps pluginkit no-flag entry to disabled"
        )

        let validPayload = FinderExtensionHandoffPayload.decode(
            from: #"{"id":"req-1","paths":["/tmp/a.png","relative.png","/tmp/b.jpg"]}"#
        )
        expect(
            validPayload == FinderExtensionHandoffPayload(
                id: "req-1",
                paths: ["/tmp/a.png", "/tmp/b.jpg"]
            ),
            "handoff payload decoder keeps only absolute paths"
        )
        expect(
            FinderExtensionHandoffPayload.decode(from: #"{"id":"","paths":["/tmp/a.png"]}"#) == nil
                && FinderExtensionHandoffPayload.decode(from: #"{"id":"req-2","paths":["rel.png"]}"#) == nil
                && FinderExtensionHandoffPayload.decode(from: "not-json") == nil,
            "handoff payload decoder rejects malformed or empty payloads"
        )
    }

    private static func appUpdateModelsParseReleasesScheduleAndNotes() {
        expect(SemanticVersion(tag: "v1.10.0")! > SemanticVersion(tag: "1.9.9")!, "numeric minor comparison")
        expect(SemanticVersion(tag: "1.3.1")?.description == "1.3.1", "plain semantic version")
        expect(SemanticVersion(tag: "v1.3") == nil, "reject incomplete version")
        expect(SemanticVersion(tag: "v1.3.1-beta") == nil, "reject prerelease tag")

        let releaseJSON = Data(
            #"{"tag_name":"v1.4.0","html_url":"https://github.com/OM-KEN/Lithe/releases/tag/v1.4.0"}"#.utf8
        )
        if case let .release(release) = LatestReleaseParser.parse(statusCode: 200, data: releaseJSON) {
            expect(release.version == SemanticVersion(tag: "1.4.0"), "release version parsed")
            expect(!release.isImportantUpdate, "missing body is an ordinary update")
            expect(release.releaseNotes.isEmpty, "missing body has no release notes")
        } else {
            expect(false, "valid latest release response")
        }
        expect(LatestReleaseParser.parse(statusCode: 404, data: Data()) == .noStableRelease, "404 means no stable release")
        expect(LatestReleaseParser.parse(statusCode: 500, data: Data()) == .failure, "server error fails")
        expect(LatestReleaseParser.parse(statusCode: 200, data: Data("{}".utf8)) == .failure, "malformed response fails")
        let untrustedHost = Data(
            #"{"tag_name":"v1.4.0","html_url":"https://example.com/releases/v1.4.0"}"#.utf8
        )
        expect(LatestReleaseParser.parse(statusCode: 200, data: untrustedHost) == .failure, "untrusted host fails")

        let marker = AppRelease.importantUpdateMarker
        let bodies: [(Any, Bool)] = [
            (NSNull(), false),
            ("", false),
            ("Ordinary release notes", false),
            (marker, true),
            ("## 修复\n\(marker)\n- 重要修复", true),
            ("## Fixes\r\n\(marker)\r\n- Important fix", true),
            ("Inline \(marker)", false),
            ("\(marker) extra", false),
            ("<!-- copied:important-update -->", false),
        ]
        for (body, isImportant) in bodies {
            let data = try! JSONSerialization.data(withJSONObject: [
                "tag_name": "v1.4.0",
                "html_url": "https://github.com/OM-KEN/Lithe/releases/tag/v1.4.0",
                "body": body,
            ])
            guard case let .release(release) = LatestReleaseParser.parse(statusCode: 200, data: data) else {
                expect(false, "optional release body must parse")
                continue
            }
            expect(
                release.isImportantUpdate == isImportant,
                "only standalone Lithe marker marks an important update"
            )
            expect(release.releaseNotes == (body as? String ?? ""), "parser preserves body text")
        }

        let english = "## What's New\n- English feature.\n\n## Fixes\n- English fix."
        let chinese = "## 新功能\n- 中文功能。\n\n## 修复\n- 中文修复。"
        let bilingual = AppRelease(
            version: SemanticVersion(tag: "1.4.0")!,
            pageURL: URL(string: "https://github.com/OM-KEN/Lithe/releases/tag/v1.4.0")!,
            isImportantUpdate: true,
            releaseNotes: "\(marker)\n\n\(english)\n\n\(chinese)"
        )
        expect(bilingual.displayNotes(localization: "zh-Hans") == chinese, "Chinese interface selects Chinese notes")
        expect(bilingual.displayNotes(localization: "en") == english, "English interface selects English notes")
        expect(!bilingual.displayNotes(localization: nil).contains(marker), "hidden marker is stripped")

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let day1Morning = utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 0))!
        let day1Night = utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 59, second: 59))!
        let day2Midnight = utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 0, minute: 0, second: 1))!
        let day2Morning = utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 10, minute: 0))!

        var schedule = AppUpdateSchedule(lastSuccessfulCheck: nil, lastFailedCheck: nil)
        expect(
            schedule.shouldRunAutomaticCheck(at: day1Morning, enabled: true, calendar: utcCalendar),
            "initial automatic check allowed"
        )
        schedule.record(.failure, at: day1Morning)
        expect(
            !schedule.shouldRunAutomaticCheck(at: day1Morning.addingTimeInterval(3599), enabled: true, calendar: utcCalendar),
            "failure retry floor throttles within 1 hour"
        )
        expect(
            schedule.shouldRunAutomaticCheck(at: day1Morning.addingTimeInterval(3600), enabled: true, calendar: utcCalendar),
            "failure does not consume the calendar day quota and retries after 1 hour"
        )
        schedule.record(.success, at: day1Morning)
        expect(
            !schedule.shouldRunAutomaticCheck(at: day1Night, enabled: true, calendar: utcCalendar),
            "same calendar day skips subsequent automatic checks"
        )
        expect(
            schedule.shouldRunAutomaticCheck(at: day2Midnight, enabled: true, calendar: utcCalendar),
            "crossing into the next calendar day allows a fresh automatic check"
        )
        expect(
            !schedule.shouldRunAutomaticCheck(at: day2Morning, enabled: false, calendar: utcCalendar),
            "disabled toggle stops schedule even on a new day"
        )
    }

    @MainActor
    private static func appUpdateServiceManualAutomaticCacheAndImportantPromptWork() {
        var suites: [String] = []
        defer {
            for suite in suites {
                UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            }
        }

        func makeDefaults() -> UserDefaults {
            let suite = "com.lithe.update-tests.\(UUID().uuidString)"
            suites.append(suite)
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            return defaults
        }

        func makeSession() -> URLSession {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [MockUpdateURLProtocol.self]
            configuration.urlCache = nil
            return URLSession(configuration: configuration)
        }

        let currentVersion = SemanticVersion(tag: "1.3.1")!
        func makeService(
            defaults: UserDefaults,
            calendar: Calendar = .current,
            nowProvider: @escaping () -> Date = Date.init
        ) -> AppUpdateService {
            AppUpdateService(
                defaults: defaults,
                session: makeSession(),
                calendar: calendar,
                nowProvider: nowProvider,
                currentVersionProvider: { currentVersion }
            )
        }

        func waitUntil(timeout: TimeInterval = 2, _ condition: @escaping () -> Bool) {
            let deadline = Date().addingTimeInterval(timeout)
            while !condition(), Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
        }

        func releaseJSON(version: String = "1.4.0", body: String? = nil) -> Data {
            var response: [String: Any] = [
                "tag_name": "v\(version)",
                "html_url": "https://github.com/OM-KEN/Lithe/releases/tag/v\(version)",
            ]
            if let body { response["body"] = body }
            return try! JSONSerialization.data(withJSONObject: response)
        }

        // 1. Automatic disabled skips background check, preserves manual check
        let disabledDefaults = makeDefaults()
        disabledDefaults.set(false, forKey: AppUpdateService.automaticRemindersKey)
        MockUpdateURLProtocol.reset(response: .http(404))
        let disabledService = makeService(defaults: disabledDefaults)
        disabledService.startAutomaticChecks()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        expect(MockUpdateURLProtocol.requestCount == 0, "automatic off must not send background request")
        disabledService.checkManually()
        waitUntil { disabledService.status == .noStableRelease }
        expect(MockUpdateURLProtocol.requestCount == 1, "manual check still works when automatic reminders are off")
        disabledService.stopForTesting()

        // 2. Background error stays silent; manual error is visible
        MockUpdateURLProtocol.reset(response: .failure(URLError(.notConnectedToInternet)))
        let silentService = makeService(defaults: makeDefaults())
        silentService.startAutomaticChecks()
        waitUntil { MockUpdateURLProtocol.requestCount == 1 }
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        if case .manualFailure = silentService.status {
            expect(false, "background error must not expose manualFailure")
        }
        MockUpdateURLProtocol.reset(response: .failure(URLError(.timedOut)))
        silentService.checkManually()
        waitUntil {
            if case .manualFailure = silentService.status { return true }
            return false
        }
        if case .manualFailure = silentService.status {} else {
            expect(false, "manual error must be surfaced to the user")
        }
        silentService.stopForTesting()

        // 3. Cache restores across instances and clears on up-to-date or 404
        let cacheDefaults = makeDefaults()
        MockUpdateURLProtocol.reset(response: .http(200, releaseJSON(version: "1.4.0")))
        let firstService = makeService(defaults: cacheDefaults)
        firstService.checkManually()
        waitUntil { firstService.availableRelease?.version == SemanticVersion(tag: "1.4.0") }
        firstService.stopForTesting()

        MockUpdateURLProtocol.reset(response: .http(500))
        let restored = makeService(defaults: cacheDefaults)
        expect(restored.availableRelease?.version == SemanticVersion(tag: "1.4.0"), "cached release restores across instances")
        expect(restored.status == .updateAvailable(SemanticVersion(tag: "1.4.0")!), "cached status restores")
        expect(restored.showsUpdateIndicator, "indicator reflects cached update while enabled")
        var emissionCount = 0
        let cancellable = restored.objectWillChange.sink { emissionCount += 1 }
        restored.setAutomaticRemindersEnabled(false)
        expect(emissionCount > 0 && !restored.showsUpdateIndicator, "toggling reminders off updates indicator and publishes change")
        withExtendedLifetime(cancellable) {}

        MockUpdateURLProtocol.reset(response: .http(200, releaseJSON(version: "1.3.1")))
        restored.checkManually()
        waitUntil { restored.status == .upToDate }
        expect(restored.availableRelease == nil, "up-to-date clears available release")
        restored.stopForTesting()

        let afterUpToDate = makeService(defaults: cacheDefaults)
        expect(afterUpToDate.availableRelease == nil, "up-to-date clears persisted release cache")
        afterUpToDate.stopForTesting()

        // 4. Important update prompts once per version automatically, never on manual check
        let importantDefaults = makeDefaults()
        let importantBody = "\(AppRelease.importantUpdateMarker)\n## 修复\n- 关键修复。"
        MockUpdateURLProtocol.reset(response: .http(200, releaseJSON(version: "1.5.0", body: importantBody)))
        let manualImportantService = makeService(defaults: importantDefaults)
        var shownVersions: [SemanticVersion] = []
        manualImportantService.installImportantUpdatePresenter { shownVersions.append($0.version); return true }
        manualImportantService.checkManually()
        waitUntil { manualImportantService.availableRelease?.version == SemanticVersion(tag: "1.5.0") }
        expect(shownVersions.isEmpty, "manual check does not open the automatic important update window")
        manualImportantService.startAutomaticChecks()
        expect(shownVersions == [SemanticVersion(tag: "1.5.0")!], "cached important release opens once when automatic checks start")
        manualImportantService.startAutomaticChecks()
        expect(shownVersions.count == 1, "same important release does not prompt twice")
        manualImportantService.stopForTesting()

        // 5. Automatic checks run at most once per calendar day across launches
        var testCalendar = Calendar(identifier: .gregorian)
        testCalendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let day1Launch1 = testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 21, minute: 0))!
        let day1Launch2 = testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 22, minute: 30))!
        let day2Launch = testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9, minute: 30))!

        let dailyDefaults = makeDefaults()
        MockUpdateURLProtocol.reset(response: .http(200, releaseJSON(version: "1.3.1")))
        let firstLaunch = makeService(
            defaults: dailyDefaults,
            calendar: testCalendar,
            nowProvider: { day1Launch1 }
        )
        firstLaunch.startAutomaticChecks()
        waitUntil { MockUpdateURLProtocol.requestCount == 1 }
        waitUntil { firstLaunch.status == .upToDate }
        firstLaunch.stopForTesting()

        let sameDayLaunch = makeService(
            defaults: dailyDefaults,
            calendar: testCalendar,
            nowProvider: { day1Launch2 }
        )
        sameDayLaunch.startAutomaticChecks()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        expect(MockUpdateURLProtocol.requestCount == 1, "second launch on the same calendar day skips automatic check")
        sameDayLaunch.stopForTesting()

        MockUpdateURLProtocol.reset(response: .http(200, releaseJSON(version: "1.4.0")))
        let nextDayLaunch = makeService(
            defaults: dailyDefaults,
            calendar: testCalendar,
            nowProvider: { day2Launch }
        )
        nextDayLaunch.startAutomaticChecks()
        waitUntil { nextDayLaunch.availableRelease?.version == SemanticVersion(tag: "1.4.0") }
        expect(MockUpdateURLProtocol.requestCount == 1, "first launch on the next calendar day checks again")
        nextDayLaunch.stopForTesting()
    }

    private static func feedbackSupportGeneratesLitheEmailAndGitHubURLs() {
        let environment = FeedbackEnvironment(
            appVersion: "1.3.1",
            macOSVersion: "26.6.0",
            architecture: "Apple Silicon"
        )
        let url = FeedbackSupport.emailURL(for: environment)
        let components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let query = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map {
            ($0.name, $0.value ?? "")
        })

        expect(components?.scheme == "mailto", "feedback email uses mailto scheme")
        expect(components?.path == FeedbackSupport.recipient, "feedback email targets support inbox")
        expect(
            query["subject"] == "[Lithe][问题反馈] v1.3.1",
            "feedback subject identifies Lithe and its version"
        )
        expect(query["body"]?.contains("Lithe 版本：1.3.1") == true, "feedback body includes Lithe version")
        expect(query["body"]?.contains("macOS 版本：26.6.0") == true, "feedback body includes macOS version")
        expect(query["body"]?.contains("芯片架构：Apple Silicon") == true, "feedback body includes architecture")
        expect(
            query["body"]?.contains("不包含图片内容、文件路径、设置或日志。") == true,
            "feedback body clarifies privacy boundaries"
        )
        expect(
            FeedbackSupport.githubIssueChooserURL.absoluteString
                == "https://github.com/OM-KEN/Lithe/issues/new/choose",
            "GitHub feedback targets Lithe issue chooser"
        )
    }

    @MainActor
    private static func settingsWindowControllerRespectsInitialTabSelection() {
        let controller = LitheSettingsWindowController(initialTab: .about) {}
        expect(
            controller.window?.title == LitheSettingsTab.about.title
                && controller.window?.toolbar?.selectedItemIdentifier
                    == LitheSettingsTab.about.toolbarItemIdentifier,
            "settings window can open directly on the About tab"
        )
        controller.selectTab(.resize, animated: false)
        expect(
            controller.window?.title == LitheSettingsTab.resize.title
                && controller.window?.toolbar?.selectedItemIdentifier
                    == LitheSettingsTab.resize.toolbarItemIdentifier,
            "settings window switches tabs and toolbar selection cleanly"
        )
        controller.close()
    }

    @MainActor
    private static func inspectorCanvasUsesLayerBackedCGImageAndSkipsZeroViewportScroll() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheInspectorLayer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let imageURL = base.appendingPathComponent("sample.png")
        try makeTestPNG(at: imageURL, transparent: true, frameCount: 1)

        let group = SynchronizedViewportGroup()
        let canvas = InspectorCanvasView(frame: .zero)
        canvas.viewportGroup = group
        canvas.update(
            url: imageURL,
            displaySize: NSSize(width: 1024, height: 1024),
            background: .transparent,
            isSelected: true,
            onSelect: {}
        )
        group.register(canvas)

        guard let scrollView = canvas.subviews.first as? InspectorZoomScrollView,
              let clipView = scrollView.contentView as? InspectorCenteringClipView,
              let docView = scrollView.documentView as? InspectorImageDocumentView else {
            expect(false, "inspector canvas exposes scroll, clip, and document views")
            return
        }
        expect(
            clipView.bounds.origin == .zero,
            "zero-sized canvas must not pre-scroll to document midpoint before layout"
        )
        let deadline = Date().addingTimeInterval(2.0)
        while docView.cgImage == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        expect(
            docView.wantsLayer && docView.wantsUpdateLayer && docView.cgImage != nil,
            "inspector document view renders CGImage directly via CALayer without CPU draw tiling"
        )

        // Switching another canvas to the same URL hits the memory cache synchronously.
        let cachedCanvas = InspectorCanvasView(frame: NSRect(x: 0, y: 0, width: 587, height: 618))
        cachedCanvas.update(
            url: imageURL,
            displaySize: NSSize(width: 1024, height: 1024),
            background: .transparent,
            isSelected: false,
            onSelect: {}
        )
        let cachedDocView = (cachedCanvas.subviews.first as? InspectorZoomScrollView)?.documentView as? InspectorImageDocumentView
        expect(
            cachedDocView?.cgImage != nil,
            "cached inspector image renders synchronously on repeat view"
        )

        canvas.frame = NSRect(x: 0, y: 0, width: 587, height: 618)
        canvas.layoutSubtreeIfNeeded()
        expect(
            abs(canvas.viewportState.centerX - 0.5) < 0.01
                && abs(canvas.viewportState.centerY - 0.5) < 0.01,
            "first non-zero layout immediately centers the image"
        )
    }

    private static func displayP3JPEGPreservesICCThroughPNGNormalizedInput() throws {
        let base = try makeTempDir("DisplayP3JPEG")
        defer { try? FileManager.default.removeItem(at: base) }
        let tools = base.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let vendoredCJPEGli = vendoredToolsURL().appendingPathComponent("cjpegli")
        let inputLog = base.appendingPathComponent("p3-inputs")
        try writeExecutableScript(
            """
            #!/bin/sh
            printf '%s\\n' "$1" >> '\(inputLog.path)'
            exec '\(vendoredCJPEGli.path)' "$@"
            """,
            to: tools.appendingPathComponent("cjpegli")
        )

        guard let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            expect(false, "Display P3 color space is available")
            return
        }
        let image = makePhotoLikeOpaqueImage(colorSpace: displayP3)
        let source = base.appendingPathComponent("wide-gamut.jpg")
        guard let dest = CGImageDestinationCreateWithURL(
            source as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }
        CGImageDestinationAddImage(
            dest,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary
        )
        guard CGImageDestinationFinalize(dest) else {
            throw CompressionEngineError.encodeFailed(.jpeg)
        }

        let store = try SessionFileStore(baseDirectory: base)
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: source, itemID: itemID)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: tools))
        let result = try engine.compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )

        let inputs = try String(contentsOf: inputLog, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        expect(
            inputs.first.map { URL(fileURLWithPath: $0).pathExtension.lowercased() == "png" } == true,
            "Display P3 JPEG routes through PNG normalized input rather than PPM to preserve ICC"
        )
        guard let candidate = result.jpegCandidate else {
            expect(false, "Display P3 JPEG produces a JPEG candidate")
            return
        }
        let candidateDecoded = try ImageDecoder.decode(candidate.url)
        expect(
            candidate.backend == .cjpegli
                && candidateDecoded.hasEmbeddedICCProfile
                && !candidateDecoded.isStandardSRGB,
            "Display P3 JPEG compressed with cjpegli retains its non-sRGB ICC profile"
        )
    }

    private static func vectorizedSSIMMatchesReferenceScalarFormula() {
        func referenceScalarSSIM(_ left: CGImage, _ right: CGImage) -> Double {
            let w = left.width, h = left.height
            func extract(_ img: CGImage) -> [UInt8] {
                var bytes = [UInt8](repeating: 0, count: w * h * 4)
                let alpha = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                let ctx = CGContext(
                    data: &bytes,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.union(alpha).rawValue
                )!
                ctx.interpolationQuality = .high
                ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
                return bytes
            }
            let lb = extract(left), rb = extract(right)
            var hasAlpha = false
            for idx in stride(from: 3, to: lb.count, by: 4) {
                if lb[idx] < 255 || rb[idx] < 255 { hasAlpha = true; break }
            }
            let channels = hasAlpha ? [0, 1, 2, 3] : [0, 1, 2]
            let c1 = pow(0.01 * 255.0, 2.0), c2 = pow(0.03 * 255.0, 2.0)
            let scores = channels.map { ch -> Double in
                var total = 0.0, blocks = 0
                for y in stride(from: 0, to: h, by: 8) {
                    for x in stride(from: 0, to: w, by: 8) {
                        let maxX = min(x + 8, w), maxY = min(y + 8, h)
                        let n = Double((maxX - x) * (maxY - y))
                        guard n > 1 else { continue }
                        var ml = 0.0, mr = 0.0
                        for row in y ..< maxY {
                            for col in x ..< maxX {
                                let i = (row * w + col) * 4 + ch
                                ml += Double(lb[i]); mr += Double(rb[i])
                            }
                        }
                        ml /= n; mr /= n
                        var vl = 0.0, vr = 0.0, cov = 0.0
                        for row in y ..< maxY {
                            for col in x ..< maxX {
                                let i = (row * w + col) * 4 + ch
                                let dl = Double(lb[i]) - ml, dr = Double(rb[i]) - mr
                                vl += dl * dl; vr += dr * dr; cov += dl * dr
                            }
                        }
                        vl /= n - 1; vr /= n - 1; cov /= n - 1
                        let num = (2 * ml * mr + c1) * (2 * cov + c2)
                        let den = (ml * ml + mr * mr + c1) * (vl + vr + c2)
                        total += den == 0 ? 1 : num / den
                        blocks += 1
                    }
                }
                return max(0, min(1, total / Double(blocks)))
            }
            return scores.reduce(0, +) / Double(scores.count)
        }

        func makePerturbedPattern(transparent: Bool) -> CGImage {
            let width = 512
            let height = 384
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0 ..< height {
                for x in 0 ..< width {
                    let index = (y * width + x) * 4
                    let alpha = transparent && x < width / 4
                        ? UInt8(min(255, (x * 255) / (width / 4) + 12))
                        : 255
                    let r = min(255, ((x * Int(alpha)) / width) + ((x + y) % 17))
                    let g = max(0, ((y * Int(alpha)) / height) - ((x * 3 + y) % 13))
                    let b = min(255, (((x ^ y) & 0xff) * Int(alpha) / 255) + (y % 9))
                    pixels[index] = UInt8(r)
                    pixels[index + 1] = UInt8(g)
                    pixels[index + 2] = UInt8(b)
                    pixels[index + 3] = alpha
                }
            }
            let provider = CGDataProvider(data: Data(pixels) as CFData)!
            return CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )!
        }

        let opaqueA = makePatternImage(transparent: false)
        let opaqueB = makePerturbedPattern(transparent: false)
        let transA = makePatternImage(transparent: true)
        let transB = makePerturbedPattern(transparent: true)

        let opaqueActual = StructuralSimilarity.score(reference: opaqueA, candidate: opaqueB)
        let opaqueRef = referenceScalarSSIM(opaqueA, opaqueB)
        let transActual = StructuralSimilarity.score(reference: transA, candidate: transB)
        let transRef = referenceScalarSSIM(transA, transB)
        expect(
            opaqueActual > 0.5 && opaqueActual < 1.0 && abs(opaqueActual - opaqueRef) < 1e-6,
            "vectorized SSIM matches scalar reference on opaque images"
        )
        expect(
            transActual > 0.5 && transActual < 1.0 && abs(transActual - transRef) < 1e-6,
            "vectorized SSIM matches scalar reference on transparent images"
        )
    }

    @MainActor
    private static func sessionItemFilePresenceCacheTracksDiskMutationsOnRefresh() throws {
        let base = try makeTempDir("FilePresenceCache")
        defer { try? FileManager.default.removeItem(at: base) }
        let source = base.appendingPathComponent("src.png")
        let published = base.appendingPathComponent("src-Lithed.png")
        try Data("src".utf8).write(to: source)
        try Data("out".utf8).write(to: published)

        let item = SessionItem(requestID: UUID(), sourceURL: source, automaticTrashEnabled: false)
        item.publishedURL = published
        item.status = .ready
        let model = SessionModel()
        model.append([item])

        expect(item.publishedOutputExists && item.sourceFileExists, "cached presence starts true when files exist")
        try FileManager.default.removeItem(at: published)
        expect(item.publishedOutputExists, "presence cache avoids per-read disk stat before explicit refresh")
        model.refreshOutputPresence()
        expect(!item.publishedOutputExists && item.sourceFileExists, "explicit refresh detects external output removal")
    }

    @MainActor
    private static func finderExtensionStateRetainsStatusAcrossGeneralTabSwitches() {
        let state = FinderExtensionState(manager: FinderExtensionManager(appBundleURL: URL(fileURLWithPath: "/nonexistent.app")))
        expect(!state.hasLoadedInitialStatus && state.status == .notRegistered, "fresh state starts unloaded")
        state.applyRefreshedStatus(.enabled)
        expect(state.hasLoadedInitialStatus && state.status == .enabled, "refreshed status is retained")

        // Mounting general tab views across tab switches reuses the persisted state directly.
        let firstMount = LitheGeneralSettingsTab(finderExtensionState: state)
        let secondMount = LitheGeneralSettingsTab(finderExtensionState: state)
        expect(
            firstMount.finderExtensionState.status == .enabled
                && secondMount.finderExtensionState.status == .enabled
                && secondMount.finderExtensionState.hasLoadedInitialStatus,
            "switching away and back to General tab preserves enabled status without resetting to off"
        )
    }

    @MainActor
    private static func selectionScopedActionsAndBatchResizePolicyWorkAsExpected() {
        let model = SessionModel()
        let snapshot = URL(fileURLWithPath: "/tmp/snapshot.png")
        let candidate = CompressionCandidate(
            format: .jpeg,
            url: URL(fileURLWithPath: "/tmp/candidate.jpg"),
            byteCount: 18_000,
            ssim: 0.96,
            preset: .balanced,
            backend: .cjpegli
        )

        let large = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/large.png"), automaticTrashEnabled: false)
        large.snapshotURL = snapshot
        large.originalPixelSize = ImagePixelSize(width: 4_000, height: 3_000)
        large.outputPixelSize = large.originalPixelSize
        large.jpegCandidate = candidate
        large.selectedFormat = .jpeg
        large.status = .ready

        let medium = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/medium.png"), automaticTrashEnabled: false)
        medium.snapshotURL = snapshot
        medium.originalPixelSize = ImagePixelSize(width: 2_400, height: 1_600)
        medium.outputPixelSize = ImagePixelSize(width: 1_200, height: 800)
        medium.appliedResize = .percentage(50)
        medium.jpegCandidate = candidate
        medium.selectedFormat = .jpeg
        medium.status = .ready
        medium.trashedURL = URL(fileURLWithPath: "/tmp/.Trash/medium.png")

        let smallNoBenefit = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/small.png"), automaticTrashEnabled: false)
        smallNoBenefit.snapshotURL = snapshot
        smallNoBenefit.originalPixelSize = ImagePixelSize(width: 1_200, height: 900)
        smallNoBenefit.outputPixelSize = smallNoBenefit.originalPixelSize
        smallNoBenefit.status = .noBenefit

        let processing = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/busy.png"), automaticTrashEnabled: false)
        processing.status = .processing

        model.append([large, medium, smallNoBenefit, processing])

        // Global trash targets only untrashed ready items.
        expect(
            model.selectedOrAllTrashableItems().map(\.id) == [large.id],
            "unselected trash targets all eligible untrashed ready items"
        )

        // Single selection scopes trashable/effective items strictly to the selected item.
        model.selectedItemIDs = [medium.id]
        expect(
            model.selectedOrAllTrashableItems().isEmpty,
            "selecting an already-trashed item disables trash instead of trashing other items"
        )
        model.selectedItemIDs = [large.id]
        expect(
            model.selectedOrAllTrashableItems().map(\.id) == [large.id]
                && model.selectedOrAllEffectiveItems().map(\.id) == [large.id],
            "single selection scopes zip and trash strictly to the selected item"
        )

        // Multi-selection scopes batch resize without upscaling smaller images.
        model.selectedItemIDs = [large.id, medium.id, smallNoBenefit.id]
        let resizable = model.selectedResizableItems()
        expect(resizable.count == 3, "ready and noBenefit items with snapshots are batch-resizable")
        let widthLimited = BatchResizePolicy.applicableItems(in: resizable, for: .maxWidth(1_920))
        expect(
            widthLimited.map(\.id) == [large.id, medium.id],
            "batch width resize skips smaller images instead of upscaling"
        )
        let restoreTargets = BatchResizePolicy.applicableItems(in: resizable, for: nil)
        expect(
            restoreTargets.map(\.id) == [medium.id],
            "batch restore original only targets already-resized items"
        )
        expect(
            BatchResizePolicy.uniformOriginalSize(in: resizable) == nil
                && BatchResizePolicy.uniformAppliedResize(in: resizable) == nil,
            "mixed original dimensions and resize options report non-uniform state"
        )

        // Uniform original size detection works when dimensions match.
        let sameA = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/a.png"), automaticTrashEnabled: false)
        sameA.snapshotURL = snapshot
        sameA.originalPixelSize = ImagePixelSize(width: 2_000, height: 1_000)
        sameA.outputPixelSize = ImagePixelSize(width: 1_000, height: 500)
        sameA.appliedResize = .percentage(50)
        sameA.status = .ready
        let sameB = SessionItem(requestID: UUID(), sourceURL: URL(fileURLWithPath: "/tmp/b.png"), automaticTrashEnabled: false)
        sameB.snapshotURL = snapshot
        sameB.originalPixelSize = ImagePixelSize(width: 2_000, height: 1_000)
        sameB.outputPixelSize = ImagePixelSize(width: 1_000, height: 500)
        sameB.appliedResize = .percentage(50)
        sameB.status = .ready
        expect(
            BatchResizePolicy.uniformOriginalSize(in: [sameA, sameB]) == ImagePixelSize(width: 2_000, height: 1_000)
                && BatchResizePolicy.uniformAppliedResize(in: [sameA, sameB]) == .percentage(50),
            "identical original dimensions and resize option report uniform state"
        )

        // Batch remove skips in-flight processing items and clears removed IDs from selection.
        model.selectedItemIDs = [large.id, smallNoBenefit.id, processing.id]
        model.removeImageRecords(ids: model.selectedItemIDs)
        expect(
            model.items.map(\.id) == [medium.id, processing.id]
                && model.selectedItemIDs == [processing.id],
            "batch remove removes only removable records and updates selection safely"
        )
    }

    private static func resultPanelExpansionStateExpandsOnHoverDuringAndAfterCompression() {
        var state = ResultPanelExpansionState()

        // 3 or fewer cards never expand on hover.
        state.setHovered(true, cardCount: 3)
        expect(!state.shouldUseExpandedHeight, "3 cards stay compact even when hovered")

        // Adding a 4th card (e.g. creating a ZIP) while hovered expands immediately.
        state.reconcile(cardCount: 4)
        expect(state.shouldUseExpandedHeight, "growing past 3 cards while hovered expands immediately")

        // Leaving hover keeps the expanded panel open so dragging out never collapses the grid.
        state.setHovered(false, cardCount: 4)
        expect(state.shouldUseExpandedHeight, "leaving hover preserves expanded height for 4+ cards")

        // Starting a new unhovered compression animation returns to compact until hovered.
        state.setAnimationCoveringContent(true, cardCount: 6)
        expect(!state.shouldUseExpandedHeight, "unhovered compression animation stays compact")

        // Hovering in during compression (which starts reveal -> covering becomes false) expands right away.
        state.setAnimationCoveringContent(false, cardCount: 6)
        state.setHovered(true, cardCount: 6)
        expect(state.shouldUseExpandedHeight, "hovering in during compression expands immediately")

        // Hovering in after compression (post-reveal, previously unhovered) also expands immediately.
        state.reset()
        state.setAnimationCoveringContent(true, cardCount: 6)
        state.setHovered(true, cardCount: 6)
        expect(!state.shouldUseExpandedHeight, "covered animation stays compact until reveal clears cover")
        state.setAnimationCoveringContent(false, cardCount: 6)
        expect(state.shouldUseExpandedHeight, "clearing cover while hovered expands immediately")

        // Shrinking back to 3 cards collapses to compact height.
        state.reconcile(cardCount: 3)
        expect(!state.shouldUseExpandedHeight, "removing cards down to 3 collapses back to compact")
    }

    @MainActor
    private static func inspectorReviewRecommendationClearsAfterInspectionAndSelectionDropsOnClear() {
        let requestID = UUID()
        let first = SessionItem(
            requestID: requestID,
            sourceURL: URL(fileURLWithPath: "/tmp/review-first.png"),
            automaticTrashEnabled: false
        )
        first.reviewRecommended = true
        let second = SessionItem(
            requestID: requestID,
            sourceURL: URL(fileURLWithPath: "/tmp/review-second.png"),
            automaticTrashEnabled: false
        )
        second.reviewRecommended = true

        let model = SessionModel()
        model.append([first, second])
        model.selectedItemIDs = [first.id, second.id]
        model.selectionAnchorID = second.id

        model.markInspectorItemReviewed(first.id)
        expect(!first.reviewRecommended, "markInspectorItemReviewed clears reviewRecommended on the inspected item")
        expect(second.reviewRecommended, "markInspectorItemReviewed leaves uninspected items untouched")

        model.clearSelection()
        expect(
            model.selectedItemIDs.isEmpty && model.selectionAnchorID == nil,
            "clearSelection drops all selected items and resets selection anchor"
        )
    }

    @MainActor
    private static func imageDragPreviewPreservesAspectRatioAndIncludesShadowPadding() {
        let wide = ImageDragPreview.fittedContentSize(for: NSSize(width: 1_983, height: 793))
        expect(
            wide == NSSize(width: 96, height: 38),
            "wide image drag preview preserves aspect ratio instead of stretching into a square"
        )

        let tall = ImageDragPreview.fittedContentSize(for: NSSize(width: 600, height: 1_200))
        expect(
            tall == NSSize(width: 48, height: 96),
            "portrait image drag preview preserves aspect ratio"
        )

        let square = ImageDragPreview.fittedContentSize(for: NSSize(width: 512, height: 512))
        expect(
            square == NSSize(width: 96, height: 96),
            "square image drag preview keeps 96x96 content size"
        )

        let wideImage = NSImage(size: NSSize(width: 256, height: 102), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let preview = ImageDragPreview.makePreview(for: wideImage)
        let expectedCanvas = NSSize(
            width: 96 + ImageDragPreview.shadowPadding * 2,
            height: 38 + ImageDragPreview.shadowPadding * 2
        )
        expect(
            preview.canvasSize == expectedCanvas && preview.image.size == expectedCanvas,
            "rendered drag preview includes shadow padding around aspect-fitted image"
        )

        let requestID = UUID()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lithe-drag-thumb-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("wide.png")
        try? Data("stub".utf8).write(to: fileURL)

        let item = SessionItem(requestID: requestID, sourceURL: fileURL, automaticTrashEnabled: false)
        item.snapshotURL = fileURL
        item.status = .noBenefit
        item.thumbnail = wideImage
        let model = SessionModel()
        model.append([item])
        let dragItems = model.prepareImageDrag(id: item.id, modifiers: [])
        expect(
            dragItems.count == 1 && dragItems[0].thumbnail === wideImage,
            "prepareImageDrag preserves each item's own thumbnail for multi-item previews"
        )
    }

    @MainActor
    private static func resultCardRemainingPercentAndSingleRowBannerHeightWork() {
        let item = SessionItem(
            requestID: UUID(),
            sourceURL: URL(fileURLWithPath: "/tmp/sample.png"),
            automaticTrashEnabled: false
        )
        item.originalByteCount = 100_000
        let candidate95 = CompressionCandidate(
            format: .jpeg,
            url: URL(fileURLWithPath: "/tmp/sample-Lithed.jpg"),
            byteCount: 5_000,
            ssim: 0.992,
            preset: .balanced,
            backend: .cjpegli
        )
        item.jpegCandidate = candidate95
        item.selectedFormat = .jpeg
        item.status = .ready
        expect(item.reductionPercent == 95, "95% reduction stays accurate")
        expect(item.remainingPercent == 5, "95% reduction displays as 5% remaining")

        let tinyCandidate = CompressionCandidate(
            format: .jpeg,
            url: URL(fileURLWithPath: "/tmp/tiny-Lithed.jpg"),
            byteCount: 200,
            ssim: 0.99,
            preset: .balanced,
            backend: .cjpegli
        )
        item.jpegCandidate = tinyCandidate
        expect(item.remainingPercent == 1, "non-empty compressed output clamps to at least 1% instead of 0%")

        item.selectedFormat = nil
        item.status = .noBenefit
        expect(item.remainingPercent == 100, "no-benefit item remains at 100%")

        let compact = ResultPanelHeightPolicy.compactHeight
        let bannerExtra = ResultPanelHeightPolicy.bannerExtraHeight
        expect(
            ResultPanelHeightPolicy.targetHeight(cardCount: 1, hasBanner: true, isScrollExpanded: false)
                == compact + bannerExtra,
            "single-row panel grows by bannerExtraHeight when banner is shown"
        )
        expect(
            ResultPanelHeightPolicy.targetHeight(cardCount: 3, hasBanner: true, isScrollExpanded: true)
                == compact + bannerExtra,
            "3-card single-row panel still reserves banner space"
        )
        expect(
            ResultPanelHeightPolicy.targetHeight(cardCount: 6, hasBanner: true, isScrollExpanded: false)
                == compact + bannerExtra,
            "unexpanded multi-row panel also reserves banner space"
        )
        expect(
            ResultPanelHeightPolicy.targetHeight(
                cardCount: 1,
                hasBanner: true,
                isScrollExpanded: false,
                availableHeight: compact + 20
            ) == compact,
            "single-row banner height still clamps to available screen height"
        )
    }

    @MainActor
    private static func panelDropIntakeClassifiesSupportedDuplicatesAndUnsupportedFiles() {
        expect(
            OutputNaming.isCompressedOutputName(URL(fileURLWithPath: "/tmp/photo-Lithed.jpg")),
            "detects standard -Lithed output name"
        )
        expect(
            OutputNaming.isCompressedOutputName(URL(fileURLWithPath: "/tmp/photo-Lithed-2.png")),
            "detects numbered -Lithed-2 output name"
        )
        expect(
            !OutputNaming.isCompressedOutputName(URL(fileURLWithPath: "/tmp/photo.jpg")),
            "plain image name is not treated as already compressed"
        )
        expect(
            !OutputNaming.isCompressedOutputName(URL(fileURLWithPath: "/tmp/photo-Lithed-edit.jpg")),
            "custom suffixed name is not falsely flagged"
        )

        let published = URL(fileURLWithPath: "/tmp/custom-output-name.jpg")
        let fresh = URL(fileURLWithPath: "/tmp/fresh.png")
        let lithed = URL(fileURLWithPath: "/tmp/card-Lithed.jpg")
        let pdf = URL(fileURLWithPath: "/tmp/doc.pdf")
        let isSupported: (URL) -> Bool = {
            ["jpg", "jpeg", "png"].contains($0.pathExtension.lowercased())
        }

        let singleDup = PanelDropIntakePolicy.classify(
            urls: [published],
            existingPublishedURLs: [published],
            isSupportedImage: isSupported
        )
        expect(
            singleDup.compressibleURLs.isEmpty
                && singleDup.alreadyCompressedURLs == [published]
                && singleDup.bannerMessage == "图片已压缩",
            "dropping current session output reports concise already-compressed notice"
        )

        let multiDup = PanelDropIntakePolicy.classify(
            urls: [published, lithed],
            existingPublishedURLs: [published],
            isSupportedImage: isSupported
        )
        expect(
            multiDup.compressibleURLs.isEmpty
                && multiDup.alreadyCompressedURLs.count == 2
                && multiDup.bannerMessage == "图片已压缩",
            "dropping multiple compressed results uses unified notice"
        )

        let unsupportedOnly = PanelDropIntakePolicy.classify(
            urls: [pdf],
            existingPublishedURLs: [],
            isSupportedImage: isSupported
        )
        expect(
            unsupportedOnly.compressibleURLs.isEmpty
                && unsupportedOnly.unsupportedURLs == [pdf]
                && unsupportedOnly.bannerMessage == "不支持此格式",
            "dropping unsupported file reports concise format notice"
        )

        let dupAndUnsupported = PanelDropIntakePolicy.classify(
            urls: [lithed, pdf],
            existingPublishedURLs: [],
            isSupportedImage: isSupported
        )
        expect(
            dupAndUnsupported.compressibleURLs.isEmpty
                && dupAndUnsupported.bannerMessage == "图片已压缩或格式不支持",
            "dropping mixed duplicate and unsupported files reports combined notice"
        )

        let mixed = PanelDropIntakePolicy.classify(
            urls: [fresh, fresh, lithed, pdf],
            existingPublishedURLs: [published],
            isSupportedImage: isSupported
        )
        expect(
            mixed.compressibleURLs == [fresh]
                && mixed.alreadyCompressedURLs == [lithed]
                && mixed.unsupportedURLs == [pdf]
                && mixed.bannerMessage == "已跳过 1 张已压缩图片、1 个不支持文件",
            "mixed drop keeps fresh image, deduplicates, and summarizes skipped files"
        )

        let viewportGroup = SynchronizedViewportGroup()
        expect(!viewportGroup.isPanning, "viewport group starts without active panning")
        viewportGroup.setPanning(true)
        expect(viewportGroup.isPanning, "viewport group tracks active canvas drag to hide floating pills")
        viewportGroup.setPanning(false)
        expect(!viewportGroup.isPanning, "viewport group clears panning on drag end")

        let model = SessionModel()
        let stubItem = SessionItem(
            requestID: UUID(),
            sourceURL: fresh,
            automaticTrashEnabled: false
        )
        model.beginCompressionPresentation(for: [stubItem])
        expect(model.compressionProgress.cycleID != nil, "normal intake starts animation cycle")
        model.suppressCompressionPresentation()
        expect(
            model.compressionProgress.cycleID == nil && model.compressionProgress.total == 0,
            "dropped intake suppresses full-panel animation cycle"
        )
        model.activities.insert(.dropTarget)
        expect(model.shouldPauseAutoClose && !model.isBusy, "drop target pauses auto-close without blocking")
    }

    private static func finderExtensionReconcileCleansDuplicatesAndReloadsSafely() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory
            .appendingPathComponent("lithe-ext-reconcile-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let appURL = tempRoot.appendingPathComponent("Lithe.app", isDirectory: true)
        let appexURL = appURL.appendingPathComponent("Contents/PlugIns/LitheFinderSync.appex", isDirectory: true)
        let macosURL = appexURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macosURL, withIntermediateDirectories: true)
        let execURL = macosURL.appendingPathComponent("LitheFinderSync")
        try Data("stub".utf8).write(to: execURL)
        let infoPlist: [String: Any] = [
            "CFBundleShortVersionString": "1.6.0",
            "CFBundleVersion": "1.6.0",
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: appexURL.appendingPathComponent("Contents/Info.plist"))

        let bundleID = FinderExtensionManager.bundleIdentifier
        let expectedPath = appexURL.standardizedFileURL.path
        let duplicatePath = "/Users/dev/Lithe/.build/Lithe.app/Contents/PlugIns/LitheFinderSync.appex"

        let duplicateListing = """
        +    \(bundleID)(1.5.0)\tAAA-111\t2026-12-26 00:00:00 +0000\t\(duplicatePath)
        +    \(bundleID)(1.6.0)\tBBB-222\t2026-12-27 00:00:00 +0000\t\(expectedPath)
         (2 plug-ins)
        """
        expect(
            FinderExtensionStatusParser.duplicateBundlePaths(
                in: duplicateListing,
                bundleIdentifier: bundleID,
                expectedBundlePath: expectedPath
            ) == [duplicatePath],
            "duplicateBundlePaths extracts only non-matching bundle paths"
        )

        let suite = "com.lithe.finder-ext-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        final class MockPluginkit: @unchecked Sendable {
            private let lock = NSLock()
            var calls: [[String]] = []
            var queryOutput: String
            var postAddOutput: String

            init(queryOutput: String, postAddOutput: String) {
                self.queryOutput = queryOutput
                self.postAddOutput = postAddOutput
            }

            func run(_ args: [String]) -> String {
                lock.lock()
                defer { lock.unlock() }
                calls.append(args)
                if args.first == "-a" {
                    queryOutput = postAddOutput
                }
                if args.first == "-m" {
                    return queryOutput
                }
                return ""
            }
        }

        let cleanEnabled = "+    \(bundleID)(1.6.0)\tBBB-222\t2026-12-27 00:00:00 +0000\t\(expectedPath)\n (1 plug-in)\n"
        let mock1 = MockPluginkit(queryOutput: duplicateListing, postAddOutput: cleanEnabled)
        let manager1 = FinderExtensionManager(
            appBundleURL: appURL,
            defaults: defaults,
            reloadDelay: 0,
            pluginkitRunner: { mock1.run($0) }
        )

        let reconciled = manager1.reconcileOnLaunch()
        expect(reconciled == .enabled, "reconcile reloads enabled extension when duplicates exist")
        expect(
            mock1.calls.contains(["-e", "ignore", "-i", bundleID])
                && mock1.calls.contains(["-r", duplicatePath])
                && mock1.calls.contains(["-a", expectedPath])
                && mock1.calls.contains(["-e", "use", "-i", bundleID]),
            "reconcile ignores, unregisters duplicate path, re-adds, and re-enables"
        )

        // Second launch with clean state and unchanged fingerprint should skip reload
        mock1.calls.removeAll()
        let secondPass = manager1.reconcileOnLaunch()
        expect(secondPass == .enabled && mock1.calls.count == 1, "unchanged clean extension skips redundant reload")

        // Explicit '-' disable must be respected and never re-enabled
        let explicitlyDisabled = "-    \(bundleID)(1.6.0)\tBBB-222\t2026-12-27 00:00:00 +0000\t\(expectedPath)\n (1 plug-in)\n"
        let mockDisabled = MockPluginkit(queryOutput: explicitlyDisabled, postAddOutput: cleanEnabled)
        let managerDisabled = FinderExtensionManager(
            appBundleURL: appURL,
            defaults: defaults,
            reloadDelay: 0,
            pluginkitRunner: { mockDisabled.run($0) }
        )
        let disabledResult = managerDisabled.reconcileOnLaunch(forceReload: true)
        expect(
            disabledResult == .disabled && mockDisabled.calls.count == 1 && !defaults.bool(forKey: FinderExtensionManager.desiredEnabledKey),
            "explicitly disabled extension is never re-enabled during reconcile"
        )

        // Lost registration after app replacement restores when user previously desired enabled
        defaults.set(true, forKey: FinderExtensionManager.desiredEnabledKey)
        let mockLost = MockPluginkit(queryOutput: " (0 plug-ins)\n", postAddOutput: cleanEnabled)
        let managerLost = FinderExtensionManager(
            appBundleURL: appURL,
            defaults: defaults,
            reloadDelay: 0,
            pluginkitRunner: { mockLost.run($0) }
        )
        let restoredResult = managerLost.reconcileOnLaunch()
        expect(
            restoredResult == .enabled && mockLost.calls.contains(["-a", expectedPath]),
            "missing registration restores automatically when desiredEnabled was true"
        )
    }

    @MainActor
    private static func sparkleConfigurationAndPostUpdateDetectionWork() throws {
        let infoURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Info.plist")
        let plistDict = NSDictionary(contentsOf: infoURL) as? [String: Any]
        let parsedConfig = SparkleConfiguration.from(infoDictionary: plistDict)
        expect(parsedConfig != nil, "Info.plist contains a valid Sparkle SUFeedURL and 32-byte EdDSA public key")
        expect(
            parsedConfig?.feedURL.absoluteString == SparkleConfiguration.defaultFeedURLString,
            "Info.plist SUFeedURL points to Lithe appcast.xml"
        )

        expect(
            SparkleConfiguration.from(infoDictionary: [
                "SUFeedURL": "http://raw.githubusercontent.com/OM-KEN/Lithe/main/appcast.xml",
                "SUPublicEDKey": parsedConfig!.publicEDKey,
            ]) == nil,
            "non-HTTPS Sparkle feed URL is rejected"
        )
        expect(
            SparkleConfiguration.from(infoDictionary: [
                "SUFeedURL": "https://evil.example.com/appcast.xml",
                "SUPublicEDKey": parsedConfig!.publicEDKey,
            ]) == nil,
            "untrusted Sparkle feed host is rejected"
        )
        expect(
            SparkleConfiguration.from(infoDictionary: [
                "SUFeedURL": SparkleConfiguration.defaultFeedURLString,
                "SUPublicEDKey": "not-a-valid-key",
            ]) == nil,
            "malformed EdDSA public key is rejected"
        )

        let suite = "com.lithe.sparkle-relaunch-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // Normal launch without marker does not route to About
        let normalLaunch = AppUpdateService(
            defaults: defaults,
            nowProvider: { t0 },
            currentVersionProvider: { SemanticVersion(tag: "1.5.1") }
        )
        expect(!normalLaunch.consumePendingSparkleRelaunch(), "normal launch returns false")

        // Valid relaunch within 60s on newer version returns true once and clears
        let oldApp = AppUpdateService(
            defaults: defaults,
            nowProvider: { t0 },
            currentVersionProvider: { SemanticVersion(tag: "1.5.0") }
        )
        oldApp.markPendingSparkleRelaunch()
        let relaunchedNewApp = AppUpdateService(
            defaults: defaults,
            nowProvider: { t0.addingTimeInterval(12) },
            currentVersionProvider: { SemanticVersion(tag: "1.5.1") }
        )
        expect(relaunchedNewApp.consumePendingSparkleRelaunch(), "fresh Sparkle relaunch on newer version opens About")
        expect(!relaunchedNewApp.consumePendingSparkleRelaunch(), "relaunch marker is consumed one-shot")

        // Expired marker (> 60s) returns false
        oldApp.markPendingSparkleRelaunch()
        let lateManualOpen = AppUpdateService(
            defaults: defaults,
            nowProvider: { t0.addingTimeInterval(AppUpdateService.sparkleRelaunchWindowSeconds + 5) },
            currentVersionProvider: { SemanticVersion(tag: "1.5.1") }
        )
        expect(!lateManualOpen.consumePendingSparkleRelaunch(), "expired marker does not hijack later manual open")

        // Same version returns false
        oldApp.markPendingSparkleRelaunch()
        let sameVersionOpen = AppUpdateService(
            defaults: defaults,
            nowProvider: { t0.addingTimeInterval(3) },
            currentVersionProvider: { SemanticVersion(tag: "1.5.0") }
        )
        expect(!sameVersionOpen.consumePendingSparkleRelaunch(), "same version does not trigger post-update About tab")

        // Last update check timestamp loads from Sparkle SULastCheckTime
        let checkTime = Date(timeIntervalSince1970: 1_800_001_234)
        defaults.set(checkTime, forKey: AppUpdateService.sparkleLastCheckTimeKey)
        let serviceWithLastCheck = AppUpdateService(
            defaults: defaults,
            currentVersionProvider: { SemanticVersion(tag: "1.5.2") }
        )
        expect(
            serviceWithLastCheck.lastUpdateCheckDate == checkTime,
            "lastUpdateCheckDate restores persisted Sparkle SULastCheckTime"
        )
        expect(
            !LitheAboutSettingsTab.formatLastCheckDate(checkTime).isEmpty,
            "last update check timestamp formats cleanly"
        )
        serviceWithLastCheck.stopForTesting()

        normalLaunch.stopForTesting()
        oldApp.stopForTesting()
        relaunchedNewApp.stopForTesting()
        lateManualOpen.stopForTesting()
        sameVersionOpen.stopForTesting()
    }

    private static func localizationBundlesHaveParityMatchingSpecifiersAndResolve() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let languages = ["zh-Hans", "zh-Hant", "en"]
        let specRegex = try NSRegularExpression(
            pattern: #"%(?:%|(?:\d+\$)?[-+# 0]*\d*(?:\.\d+)?(?:ll|l|h|hh|z|t|j)?[@dDuUxXoOfeEgGcCsSp])"#
        )

        func extractSpecifiers(from value: String) -> [String] {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            return specRegex.matches(in: value, range: range).compactMap { match in
                guard let swiftRange = Range(match.range, in: value) else { return nil }
                let token = String(value[swiftRange])
                return token == "%%" ? nil : token
            }
        }

        func verifyTables(baseDirectory: URL, label: String) {
            for tableName in ["Localizable.strings", "InfoPlist.strings"] {
                var dicts: [String: [String: String]] = [:]
                for lang in languages {
                    let fileURL = baseDirectory
                        .appendingPathComponent("\(lang).lproj", isDirectory: true)
                        .appendingPathComponent(tableName)
                    expect(
                        FileManager.default.fileExists(atPath: fileURL.path),
                        "\(label) \(lang).lproj/\(tableName) exists"
                    )
                    guard let raw = NSDictionary(contentsOf: fileURL) as? [String: String] else {
                        expect(false, "\(label) \(lang).lproj/\(tableName) parses as [String: String]")
                        return
                    }
                    expect(!raw.isEmpty, "\(label) \(lang).lproj/\(tableName) is non-empty")
                    for (key, value) in raw {
                        expect(!value.isEmpty, "\(label) \(lang).lproj/\(tableName) value for \(key) is non-empty")
                    }
                    dicts[lang] = raw
                }
                let baselineKeys = Set(dicts["zh-Hans"]!.keys)
                for lang in ["zh-Hant", "en"] {
                    let otherKeys = Set(dicts[lang]!.keys)
                    expect(
                        otherKeys == baselineKeys,
                        "\(label) \(tableName) has 100% key parity for \(lang)"
                    )
                }
                for key in baselineKeys.sorted() {
                    let baseSpecs = extractSpecifiers(from: dicts["zh-Hans"]![key]!)
                    for lang in ["zh-Hant", "en"] {
                        let otherSpecs = extractSpecifiers(from: dicts[lang]![key]!)
                        expect(
                            otherSpecs == baseSpecs,
                            "\(label) \(tableName) format specifiers match for \(key) in \(lang)"
                        )
                    }
                }
            }
        }

        let appL10nDir = root.appendingPathComponent("Resources", isDirectory: true)
        let extL10nDir = root.appendingPathComponent("FinderSyncExtension/Resources", isDirectory: true)
        verifyTables(baseDirectory: appL10nDir, label: "App")
        verifyTables(baseDirectory: extL10nDir, label: "FinderSyncExtension")

        // Verify Info.plist CFBundleLocalizations declarations
        for plistRel in ["Info.plist", "FinderSyncExtension/Info.plist"] {
            let plistURL = root.appendingPathComponent(plistRel)
            let plist = NSDictionary(contentsOf: plistURL) as? [String: Any]
            let declared = plist?["CFBundleLocalizations"] as? [String]
            expect(
                declared == languages,
                "\(plistRel) declares CFBundleLocalizations = \(languages)"
            )
        }

        // Verify L10n resolves strings from each .lproj bundle directly (including formatting)
        let zhHansBundle = Bundle(url: appL10nDir.appendingPathComponent("zh-Hans.lproj", isDirectory: true))!
        let zhHantBundle = Bundle(url: appL10nDir.appendingPathComponent("zh-Hant.lproj", isDirectory: true))!
        let enBundle = Bundle(url: appL10nDir.appendingPathComponent("en.lproj", isDirectory: true))!

        L10n.withBundle(zhHansBundle) {
            expect(L10n.tr("result.dock.inspect", fallback: "") == "对照检查", "zh-Hans dock inspect label")
            expect(L10n.tr("settings.tab.general", fallback: "") == "通用", "zh-Hans general tab")
            expect(L10n.fmt("session.summary", fallback: "", 3, 42) == "3 张图片 · 共减少 42%", "zh-Hans summary format")
        }
        L10n.withBundle(zhHantBundle) {
            expect(L10n.tr("result.dock.inspect", fallback: "") == "對照檢查", "zh-Hant dock inspect label")
            expect(L10n.tr("settings.tab.general", fallback: "") == "一般", "zh-Hant general tab")
            expect(L10n.tr("result.dock.trash", fallback: "") == "刪除原圖", "zh-Hant trash label")
            expect(L10n.tr("settings.general.autoCopy", fallback: "").contains("剪貼簿"), "zh-Hant uses 剪貼簿")
            expect(L10n.tr("settings.general.autoTrash", fallback: "").contains("垃圾桶"), "zh-Hant uses 垃圾桶")
            expect(L10n.fmt("session.summary", fallback: "", 3, 42) == "3 張圖片 · 共減少 42%", "zh-Hant summary format")
        }
        L10n.withBundle(enBundle) {
            expect(L10n.tr("result.dock.inspect", fallback: "") == "Inspect", "en dock inspect label")
            expect(L10n.tr("result.dock.reveal", fallback: "") == "Reveal", "en dock reveal label")
            expect(L10n.tr("result.dock.zipAll", fallback: "") == "Zip All", "en dock zip all label")
            expect(L10n.tr("result.dock.trash", fallback: "") == "Trash", "en dock trash label")
            expect(L10n.tr("settings.tab.general", fallback: "") == "General", "en general tab")
            expect(L10n.fmt("session.summary", fallback: "", 3, 42) == "3 image(s) · 42% smaller", "en summary format")
        }

        // Verify FinderSyncExtension menu title resolves cleanly per locale
        let expectedExtTitles: [String: String] = [
            "zh-Hans": "用 Lithe 压缩",
            "zh-Hant": "使用 Lithe 壓縮",
            "en": "Compress with Lithe",
        ]
        for (lang, expected) in expectedExtTitles {
            let bundle = Bundle(url: extL10nDir.appendingPathComponent("\(lang).lproj", isDirectory: true))!
            let title = bundle.localizedString(forKey: "finder.menu.compress", value: "", table: nil)
            expect(title == expected, "FinderSyncExtension \(lang) menu title matches \(expected)")
        }

        // Verify fallback still works cleanly when no Localizable.strings exists (e.g. CLI helper)
        expect(
            L10n.tr("result.dock.inspect", fallback: "对照检查") == "对照检查",
            "L10n returns fallback outside app bundle"
        )
    }

    private static func resultAnimationPointerFallbackPolicyRespectsVisibilityTopWindowAndCorners() {
        let frame = CGRect(x: 1000, y: 700, width: 368, height: 280)
        let cornerRadius: CGFloat = 32
        let panelWindow = 4201

        let centerHit = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1184, y: 840),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: true,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            centerHit == CGPoint(x: 184, y: 140),
            "center hit maps AppKit screen coordinates to SwiftUI top-left coordinates"
        )

        let upperLeftInsideArc = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1020, y: 960),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: true,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            upperLeftInsideArc == CGPoint(x: 20, y: 20),
            "point inside rounded corner arc resolves with top-left y flipped from maxY"
        )

        let outsideCornerClip = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1002, y: 978),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: true,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            outsideCornerClip == nil,
            "point in transparent exterior outside the 32pt corner radius is ignored"
        )

        let coveredByOtherWindow = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1184, y: 840),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: true,
            topWindowNumberAtPoint: 9999,
            panelWindowNumber: panelWindow
        )
        expect(
            coveredByOtherWindow == nil,
            "pointer over a window occluding the result panel never triggers reveal"
        )

        let animationNotCovering = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1184, y: 840),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: false,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            animationNotCovering == nil,
            "fallback stays inactive once the animation is already revealing or dismissed"
        )

        let hiddenPanel = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 1184, y: 840),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: false,
            isAnimationCovering: true,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            hiddenPanel == nil,
            "hidden panel never triggers reveal"
        )

        let outsideFrame = ResultAnimationPointerFallbackPolicy.localPointIfInsidePanel(
            screenPoint: CGPoint(x: 999, y: 840),
            panelFrame: frame,
            cornerRadius: cornerRadius,
            isPanelVisible: true,
            isAnimationCovering: true,
            topWindowNumberAtPoint: panelWindow,
            panelWindowNumber: panelWindow
        )
        expect(
            outsideFrame == nil,
            "pointer outside panel frame returns nil"
        )
    }

    private static func makeTransparentPhotoLikeImage(
        width: Int = 512,
        height: Int = 384,
        colorSpace: CGColorSpace? = nil
    ) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let fy = Double(y) / Double(height)
            for x in 0..<width {
                let fx = Double(x) / Double(width)
                let alpha: Double = x < width / 5 ? Double(x) / Double(max(1, width / 5)) : 1.0
                let r = (128.0 + 80.0 * sin(fx * 6.0) * cos(fy * 4.0) + 40.0 * fx) * alpha
                let g = (120.0 + 75.0 * cos(fx * 5.0 + fy * 3.0) + 35.0 * fy) * alpha
                let b = (132.0 + 70.0 * sin((fx + fy) * 5.0) - 30.0 * fx) * alpha
                let index = (y * width + x) * 4
                pixels[index] = UInt8(max(0, min(255, Int(r))))
                pixels[index + 1] = UInt8(max(0, min(255, Int(g))))
                pixels[index + 2] = UInt8(max(0, min(255, Int(b))))
                pixels[index + 3] = UInt8(max(0, min(255, Int(alpha * 255.0))))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct transparent photo-like test image")
        }
        return image
    }

    private static func writeCGImage(
        _ image: CGImage,
        typeIdentifier: String,
        to url: URL,
        properties: [CFString: Any] = [:]
    ) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            typeIdentifier as CFString,
            1,
            nil
        ) else {
            throw CompressionEngineError.encodeFailed(.png)
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CompressionEngineError.encodeFailed(.png)
        }
    }

    private static func writeSyntheticHDRImage(
        format: LitheImageFormat,
        to url: URL
    ) throws {
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let width = 1024
        let height = 768
        var sdrPixels = [UInt8](repeating: 0, count: width * height * 4)
        var floats = [Float](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let fy = Double(y) / Double(height)
            for x in 0..<width {
                let fx = Double(x) / Double(width)
                let wave1 = sin(fx * 24.0) * cos(fy * 18.0)
                let wave2 = cos(fx * 42.0 - fy * 31.0) * 0.45
                let wave3 = sin((fx + fy) * 55.0) * 0.25
                let sr = max(0.05, min(0.95, 0.50 + 0.24 * wave1 + 0.14 * wave2 + 0.08 * wave3))
                let sg = max(0.05, min(0.95, 0.48 + 0.22 * wave2 - 0.16 * wave1 + 0.09 * wave3))
                let sb = max(0.05, min(0.95, 0.52 + 0.20 * wave3 + 0.15 * wave1 - 0.10 * wave2))
                let idx = (y * width + x) * 4
                sdrPixels[idx] = UInt8(sr * 255.0)
                sdrPixels[idx + 1] = UInt8(sg * 255.0)
                sdrPixels[idx + 2] = UInt8(sb * 255.0)
                sdrPixels[idx + 3] = 255

                let cx = fx - 0.5
                let cy = fy - 0.5
                let dist = sqrt(cx * cx + cy * cy)
                let boost = dist < 0.30 ? (1.0 + (0.30 - dist) * 4.0) : 1.0
                // Approximate sRGB/P3 transfer to linear for consistent HDR headroom
                floats[idx] = Float(pow(sr, 2.2) * boost)
                floats[idx + 1] = Float(pow(sg, 2.2) * boost)
                floats[idx + 2] = Float(pow(sb, 2.2) * boost)
                floats[idx + 3] = 1.0
            }
        }
        guard let sdrProvider = CGDataProvider(data: Data(sdrPixels) as CFData),
              let baseCG = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: p3,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: sdrProvider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            fatalError("unable to construct textured HDR base image")
        }

        let context = CIContext()
        let baseCI = CIImage(cgImage: baseCG)
        let encodedData: Data?

        if #available(macOS 15, *) {
            let extP3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
            let floatData = floats.withUnsafeBufferPointer { Data(buffer: $0) }
            guard let provider = CGDataProvider(data: floatData as CFData),
                  let hdrCG = CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 32,
                    bitsPerPixel: 128,
                    bytesPerRow: width * 16,
                    space: extP3,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                  ) else {
                fatalError("unable to construct synthetic extended HDR CGImage")
            }
            let hdrCI = CIImage(cgImage: hdrCG)
            let options: [CIImageRepresentationOption: Any] = [
                .hdrImage: hdrCI,
                CIImageRepresentationOption(
                    rawValue: kCGImageDestinationLossyCompressionQuality as String
                ): 0.98,
            ]
            switch format {
            case .jpeg:
                encodedData = context.jpegRepresentation(of: baseCI, colorSpace: p3, options: options)
            case .heic:
                encodedData = context.heifRepresentation(of: baseCI, format: .RGBA8, colorSpace: p3, options: options)
            default:
                encodedData = nil
            }
        } else {
            let gainPixels = Data(repeating: 200, count: (width / 2) * (height / 2))
            let auxData: [CFString: Any] = [
                kCGImageAuxiliaryDataInfoData: gainPixels as CFData,
                kCGImageAuxiliaryDataInfoDataDescription: [
                    kCGImagePropertyWidth: width / 2,
                    kCGImagePropertyHeight: height / 2,
                    kCGImagePropertyBytesPerRow: width / 2,
                    kCGImagePropertyPixelFormat: kCVPixelFormatType_OneComponent8,
                ],
            ]
            let typeID = format == .jpeg ? UTType.jpeg.identifier : UTType.heic.identifier
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, typeID as CFString, 1, nil) else {
                throw CompressionEngineError.encodeFailed(format)
            }
            CGImageDestinationAddImage(dest, baseCG, [kCGImageDestinationLossyCompressionQuality: 0.98] as CFDictionary)
            CGImageDestinationAddAuxiliaryDataInfo(dest, kCGImageAuxiliaryDataTypeHDRGainMap, auxData as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw CompressionEngineError.encodeFailed(format)
            }
            return
        }

        guard let encodedData, !encodedData.isEmpty else {
            throw CompressionEngineError.encodeFailed(format)
        }
        try encodedData.write(to: url, options: .atomic)
    }

    private static func heicAndAvifStaticCompressionPreservesAlphaAndP3() throws {
        let tempDir = try makeTempDir("HEICAndAVIF")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let alphaP3 = makeTransparentPhotoLikeImage(colorSpace: p3)
        let autoWebPPrefs = CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: true,
            allowAutoConvertToWebP: true,
            preserveHDRGainMap: true
        )

        // HEIC
        let heicURL = tempDir.appendingPathComponent("alpha-p3.heic")
        try writeCGImage(
            alphaP3,
            typeIdentifier: UTType.heic.identifier,
            to: heicURL,
            properties: [kCGImageDestinationLossyCompressionQuality: 0.98]
        )
        let heicSnapshot = try store.createSnapshot(sourceURL: heicURL, itemID: UUID())
        let heicResult = try engine.compress(
            snapshotURL: heicSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: autoWebPPrefs,
            fileStore: store
        )
        expect(heicResult.inputFormat == .heic, "HEIC input format detected")
        expect(heicResult.selectedFormat == .heic, "HEIC must never auto-convert to WebP even when allowAutoConvertToWebP is true")
        expect(heicResult.candidatesByFormat[.webp] == nil, "HEIC must not pre-encode WebP candidate automatically")
        guard let heicCandidate = heicResult.selectedCandidate else {
            expect(false, "HEIC should produce a selected candidate")
            return
        }
        expect(heicCandidate.byteCount < heicResult.originalByteCount, "HEIC should shrink from high quality")
        let decodedHEIC = try ImageDecoder.decode(heicCandidate.url)
        expect(decodedHEIC.format == .heic, "HEIC output decodes as HEIC")
        expect(decodedHEIC.hasTransparency, "HEIC output preserves transparency")
        expect(decodedHEIC.iccProfile != nil && !decodedHEIC.isStandardSRGB, "HEIC output preserves Display P3 profile")

        // Manual WebP conversion from HEIC still works
        let manualWebP = try engine.recompress(
            snapshotURL: heicSnapshot,
            itemID: UUID(),
            generation: 2,
            format: .webp,
            quality: .default,
            fileStore: store
        )
        expect(manualWebP.format == .webp && manualWebP.byteCount > 0, "HEIC supports manual WebP conversion")

        // AVIF
        let avifURL = tempDir.appendingPathComponent("alpha-p3.avif")
        try writeCGImage(
            alphaP3,
            typeIdentifier: "public.avif",
            to: avifURL,
            properties: [kCGImageDestinationLossyCompressionQuality: 0.98]
        )
        let avifSnapshot = try store.createSnapshot(sourceURL: avifURL, itemID: UUID())
        let avifResult = try engine.compress(
            snapshotURL: avifSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: autoWebPPrefs,
            fileStore: store
        )
        expect(avifResult.inputFormat == .avif, "AVIF input format detected")
        expect(avifResult.selectedFormat == .avif, "AVIF must never auto-convert to WebP even when allowAutoConvertToWebP is true")
        expect(avifResult.candidatesByFormat[.webp] == nil, "AVIF must not pre-encode WebP candidate automatically")
        guard let avifCandidate = avifResult.selectedCandidate else {
            expect(false, "AVIF should produce a selected candidate")
            return
        }
        expect(avifCandidate.byteCount < avifResult.originalByteCount, "AVIF should shrink from high quality")
        let decodedAVIF = try ImageDecoder.decode(avifCandidate.url)
        expect(decodedAVIF.format == .avif, "AVIF output decodes as AVIF")
        expect(decodedAVIF.hasTransparency, "AVIF output preserves transparency")
        expect(decodedAVIF.iccProfile != nil && !decodedAVIF.isStandardSRGB, "AVIF output preserves Display P3 profile")
    }

    private static func webpCompressionViaCwebpPreservesAlphaAndP3AndSupportsManualConversion() throws {
        let tempDir = try makeTempDir("WebPCompress")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let alphaP3 = makeTransparentPhotoLikeImage(colorSpace: p3)

        let sourcePNG = tempDir.appendingPathComponent("alpha-p3.png")
        try writeCGImage(alphaP3, typeIdentifier: UTType.png.identifier, to: sourcePNG)
        let sourceWebP = tempDir.appendingPathComponent("alpha-p3.webp")
        let runner = ToolRunner(toolsDirectory: vendoredToolsURL())
        let cwebpURL = vendoredToolsURL().appendingPathComponent("cwebp")
        _ = try runner.run(
            executableURL: cwebpURL,
            arguments: ["-quiet", "-lossless", "-z", "1", "-metadata", "icc", sourcePNG.path, "-o", sourceWebP.path]
        )

        let snapshot = try store.createSnapshot(sourceURL: sourceWebP, itemID: UUID())
        let result = try engine.compress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(result.inputFormat == .webp, "WebP input format detected")
        expect(result.selectedFormat == .webp, "WebP stays WebP")
        guard let candidate = result.selectedCandidate else {
            expect(false, "lossless photo WebP should compress smaller")
            return
        }
        expect(candidate.byteCount < result.originalByteCount, "WebP candidate should be smaller than lossless source")
        let decoded = try ImageDecoder.decode(candidate.url)
        expect(decoded.format == .webp, "output decodes as WebP")
        expect(decoded.hasTransparency, "WebP output preserves transparency")
        expect(
            EmbeddedICCProfileDetector.containsProfile(at: candidate.url, format: .webp),
            "WebP output embeds Display P3 ICC profile"
        )

        // Manual conversion to PNG and HEIC
        let manualPNG = try engine.recompress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 2,
            format: .png,
            quality: .default,
            fileStore: store
        )
        expect(manualPNG.format == .png && manualPNG.byteCount > 0, "WebP supports manual conversion to PNG")
        let manualHEIC = try engine.recompress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 3,
            format: .heic,
            quality: .default,
            fileStore: store
        )
        expect(manualHEIC.format == .heic && manualHEIC.byteCount > 0, "WebP supports manual conversion to HEIC")
    }

    private static func autoFormatConversionPreferencesControlPNGToJPEGAndWebPScope() throws {
        let tempDir = try makeTempDir("AutoFormatPrefs")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))
        let photo = makePhotoLikeOpaqueImage()

        let pngURL = tempDir.appendingPathComponent("opaque-photo.png")
        try writeCGImage(photo, typeIdentifier: UTType.png.identifier, to: pngURL)
        let pngSnapshot = try store.createSnapshot(sourceURL: pngURL, itemID: UUID())

        // 1. Both disabled: stays PNG, no JPEG, no lazy WebP
        let keepPNGPrefs = CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: false,
            allowAutoConvertToWebP: false,
            preserveHDRGainMap: true
        )
        let keepPNGResult = try engine.compress(
            snapshotURL: pngSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: keepPNGPrefs,
            fileStore: store
        )
        expect(keepPNGResult.selectedFormat == .png, "opaque PNG stays PNG when allowAutoConvertOpaquePNGToJPEG is false")
        expect(keepPNGResult.candidatesByFormat[.jpeg] == nil, "no JPEG candidate when PNG->JPEG disabled")
        expect(keepPNGResult.candidatesByFormat[.webp] == nil, "no WebP candidate when allowAutoConvertToWebP is false (lazy WebP)")

        // 2. PNG->JPEG enabled, WebP disabled: selects JPEG, still no lazy WebP
        let defaultPrefs = CompressionPreferences.default
        let pngToJPEGResult = try engine.compress(
            snapshotURL: pngSnapshot,
            itemID: UUID(),
            generation: 2,
            preset: .balanced,
            preferences: defaultPrefs,
            fileStore: store
        )
        expect(pngToJPEGResult.selectedFormat == .jpeg, "opaque photo PNG converts to JPEG under default preferences")
        expect(pngToJPEGResult.candidatesByFormat[.webp] == nil, "default preferences do not pre-encode WebP")

        // 3. Auto-WebP enabled on PNG: evaluates WebP candidate
        let autoWebPPrefs = CompressionPreferences(
            allowAutoConvertOpaquePNGToJPEG: true,
            allowAutoConvertToWebP: true,
            preserveHDRGainMap: true
        )
        let pngAutoWebPResult = try engine.compress(
            snapshotURL: pngSnapshot,
            itemID: UUID(),
            generation: 3,
            preset: .balanced,
            preferences: autoWebPPrefs,
            fileStore: store
        )
        expect(pngAutoWebPResult.candidatesByFormat[.webp] != nil, "PNG evaluates WebP when allowAutoConvertToWebP is true")

        // 4. JPEG with WebP disabled vs enabled
        let jpgURL = tempDir.appendingPathComponent("photo.jpg")
        try writeCGImage(
            photo,
            typeIdentifier: UTType.jpeg.identifier,
            to: jpgURL,
            properties: [kCGImageDestinationLossyCompressionQuality: 0.98]
        )
        let jpgSnapshot = try store.createSnapshot(sourceURL: jpgURL, itemID: UUID())
        let jpgNoWebP = try engine.compress(
            snapshotURL: jpgSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: defaultPrefs,
            fileStore: store
        )
        expect(jpgNoWebP.candidatesByFormat[.webp] == nil, "JPEG does not pre-encode WebP when allowAutoConvertToWebP is false")

        let jpgWithWebP = try engine.compress(
            snapshotURL: jpgSnapshot,
            itemID: UUID(),
            generation: 2,
            preset: .balanced,
            preferences: autoWebPPrefs,
            fileStore: store
        )
        expect(jpgWithWebP.candidatesByFormat[.webp] != nil, "JPEG evaluates WebP when allowAutoConvertToWebP is true")
    }

    private static func hdrJPEGAndHEICPreserveAndStripGainMap() throws {
        let tempDir = try makeTempDir("HDRGainMap")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))

        let hdrJPEGURL = tempDir.appendingPathComponent("hdr.jpg")
        try writeSyntheticHDRImage(format: .jpeg, to: hdrJPEGURL)
        let decodedSrcJPEG = try ImageDecoder.decode(hdrJPEGURL)
        expect(decodedSrcJPEG.hasHDRGainMap, "synthetic HDR JPEG must have HDR gain map")
        let jpegSnapshot = try store.createSnapshot(sourceURL: hdrJPEGURL, itemID: UUID())

        // Preserve HDR JPEG
        let preserveJPEG = try engine.compress(
            snapshotURL: jpegSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: CompressionPreferences(
                allowAutoConvertOpaquePNGToJPEG: true,
                allowAutoConvertToWebP: false,
                preserveHDRGainMap: true
            ),
            fileStore: store
        )
        expect(preserveJPEG.hasHDRGainMap && preserveJPEG.preserveHDR, "HDR JPEG result records HDR state")
        guard let preservedJPEGCandidate = preserveJPEG.selectedCandidate else {
            expect(false, "HDR JPEG should produce a compressed candidate (orig=\(preserveJPEG.originalByteCount), err=\(preserveJPEG.candidateFailureMessage ?? "nil"))")
            return
        }
        expect(preservedJPEGCandidate.preservesHDRGainMap, "preserved HDR JPEG candidate marks preservesHDRGainMap")
        expect(ImageDecoder.hasHDRGainMap(at: preservedJPEGCandidate.url), "preserved HDR JPEG output retains gain map")

        // Resized HDR JPEG preserves Gain Map
        let resizedHDRJPEG = try engine.compress(
            snapshotURL: jpegSnapshot,
            itemID: UUID(),
            generation: 2,
            preset: .balanced,
            resize: .maxLongEdge(256),
            preferences: CompressionPreferences(
                allowAutoConvertOpaquePNGToJPEG: true,
                allowAutoConvertToWebP: false,
                preserveHDRGainMap: true
            ),
            fileStore: store
        )
        guard let resizedCandidate = resizedHDRJPEG.selectedCandidate else {
            expect(false, "resized HDR JPEG should produce a candidate")
            return
        }
        expect(resizedCandidate.pixelSize == ImagePixelSize(width: 256, height: 192), "resized HDR JPEG has expected pixel dimensions")
        expect(resizedCandidate.preservesHDRGainMap && ImageDecoder.hasHDRGainMap(at: resizedCandidate.url), "resized HDR JPEG preserves gain map")

        // Strip HDR JPEG -> routes through cjpegli and strips Gain Map
        let stripJPEG = try engine.compress(
            snapshotURL: jpegSnapshot,
            itemID: UUID(),
            generation: 3,
            preset: .balanced,
            preferences: CompressionPreferences(
                allowAutoConvertOpaquePNGToJPEG: true,
                allowAutoConvertToWebP: false,
                preserveHDRGainMap: false
            ),
            fileStore: store
        )
        guard let strippedJPEGCandidate = stripJPEG.selectedCandidate else {
            expect(false, "stripped HDR JPEG should produce a candidate")
            return
        }
        expect(!strippedJPEGCandidate.preservesHDRGainMap, "stripped HDR JPEG marks preservesHDRGainMap = false")
        expect(!ImageDecoder.hasHDRGainMap(at: strippedJPEGCandidate.url), "stripped HDR JPEG removes gain map")
        expect(strippedJPEGCandidate.backend == .cjpegli, "stripped HDR JPEG routes through cjpegli")

        // HDR HEIC preserve & strip & recompress toggle
        let hdrHEICURL = tempDir.appendingPathComponent("hdr.heic")
        try writeSyntheticHDRImage(format: .heic, to: hdrHEICURL)
        let decodedSrcHEIC = try ImageDecoder.decode(hdrHEICURL)
        expect(decodedSrcHEIC.hasHDRGainMap, "synthetic HDR HEIC must have HDR gain map")
        let heicSnapshot = try store.createSnapshot(sourceURL: hdrHEICURL, itemID: UUID())

        let preserveHEIC = try engine.compress(
            snapshotURL: heicSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: CompressionPreferences(
                allowAutoConvertOpaquePNGToJPEG: true,
                allowAutoConvertToWebP: false,
                preserveHDRGainMap: true
            ),
            fileStore: store
        )
        guard let preservedHEICCandidate = preserveHEIC.selectedCandidate else {
            expect(false, "HDR HEIC should produce a compressed candidate (orig=\(preserveHEIC.originalByteCount), err=\(preserveHEIC.candidateFailureMessage ?? "nil"))")
            return
        }
        expect(preservedHEICCandidate.preservesHDRGainMap && ImageDecoder.hasHDRGainMap(at: preservedHEICCandidate.url), "preserved HDR HEIC retains gain map")

        let strippedHEIC = try engine.recompress(
            snapshotURL: heicSnapshot,
            itemID: UUID(),
            generation: 2,
            format: .heic,
            quality: .default,
            preserveHDR: false,
            fileStore: store
        )
        expect(!strippedHEIC.preservesHDRGainMap && !ImageDecoder.hasHDRGainMap(at: strippedHEIC.url), "recompress with preserveHDR=false strips HEIC gain map")
    }

    private static func rotatedDisplayP3HDRHEICAndLowHeadroomGainMapCompressCleanly() throws {
        let tempDir = try makeTempDir("RotatedHDRHEIC")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))

        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        let ciCtx = CIContext(options: [.cacheIntermediates: false])
        let width = 800
        let height = 600
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var seed: UInt64 = 12345
        for y in 0..<height {
            let fy = Double(y) / Double(height)
            for x in 0..<width {
                let fx = Double(x) / Double(width)
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let grain = Double(Int((seed >> 40) & 0x1F) - 16)
                let wave = sin(fx * 24.0) * cos(fy * 18.0) * 32.0
                let detail = sin(fx * 110.0 + fy * 85.0) * 14.0
                let idx = (y * width + x) * 4
                pixels[idx] = UInt8(max(0, min(255, Int(115 + fx * 110 + wave + detail + grain))))
                pixels[idx + 1] = UInt8(max(0, min(255, Int(95 + fy * 115 - wave * 0.5 + detail + grain))))
                pixels[idx + 2] = UInt8(max(0, min(255, Int(135 + (fx - fy) * 65 + detail + grain))))
                pixels[idx + 3] = 255
            }
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let rawImg = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: p3,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!

        // 1. Portrait (EXIF orientation 6) Display P3 ISO HDR HEIC (simulates real iPhone portrait HDR photo)
        let isoHDRURL = tempDir.appendingPathComponent("iphone-portrait-iso-hdr.heic")
        if #available(macOS 15, *) {
            let hdrCI = CIImage(cgImage: rawImg).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 2.0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 2.0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 2.0, w: 0),
            ])
            let sdrCI = CIImage(cgImage: rawImg).settingProperties([
                kCGImagePropertyOrientation as String: 6,
                kCGImagePropertyDPIWidth as String: 72.0,
                kCGImagePropertyDPIHeight as String: 72.0,
            ])
            let data = ciCtx.heifRepresentation(
                of: sdrCI,
                format: .RGBA8,
                colorSpace: p3,
                options: [
                    .hdrImage: hdrCI,
                    CIImageRepresentationOption(
                        rawValue: kCGImageDestinationLossyCompressionQuality as String
                    ): 0.98,
                ]
            )
            expect(data != nil, "synthetic portrait ISO HDR HEIC should encode")
            try data!.write(to: isoHDRURL)

            let decodedISO = try ImageDecoder.decode(isoHDRURL)
            expect(decodedISO.pixelSize == ImagePixelSize(width: 600, height: 800), "orientation 6 swaps width/height")
            expect(decodedISO.image.colorSpace?.name == CGColorSpace.displayP3, "normalize preserves Display P3 instead of degrading to DeviceRGB")
            expect(decodedISO.hasHDRGainMap, "portrait ISO HDR HEIC has gain map")

            let snapshot = try store.createSnapshot(sourceURL: isoHDRURL, itemID: UUID())
            let result = try engine.compress(
                snapshotURL: snapshot,
                itemID: UUID(),
                generation: 1,
                preset: .balanced,
                preferences: .default,
                fileStore: store
            )
            expect(result.selectedCandidate != nil, "portrait ISO HDR HEIC compresses cleanly without failing")
            if let candidate = result.selectedCandidate {
                expect(candidate.pixelSize == ImagePixelSize(width: 600, height: 800), "compressed portrait HDR HEIC keeps oriented dimensions")
                expect(candidate.preservesHDRGainMap && ImageDecoder.hasHDRGainMap(at: candidate.url), "compressed portrait HDR HEIC preserves HDR gain map")
            }
        }

        // 2. Portrait (EXIF orientation 6) realistic iPhone Apple HDRGainMap HEIC with MakerApple headroom (33/48)
        let appleGMURL = tempDir.appendingPathComponent("iphone-portrait-apple-gm.heic")
        let dst = CGImageDestinationCreateWithURL(appleGMURL as CFURL, "public.heic" as CFString, 1, nil)!
        CGImageDestinationAddImage(dst, rawImg, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyDPIWidth: 72.0,
            kCGImagePropertyDPIHeight: 72.0,
            kCGImageDestinationLossyCompressionQuality: 0.85,
            kCGImagePropertyMakerAppleDictionary: [
                "33": 0.0,
                "48": 0.01,
            ],
        ] as CFDictionary)
        let gmMeta = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(
            gmMeta,
            "http://ns.apple.com/HDRGainMap/1.0/" as CFString,
            "HDRGainMap" as CFString,
            nil
        )
        CGImageMetadataSetValueWithPath(
            gmMeta,
            nil,
            "HDRGainMap:HDRGainMapVersion" as CFString,
            "131072" as CFString
        )
        let gmAux: [CFString: Any] = [
            kCGImageAuxiliaryDataInfoData: Data([UInt8](repeating: 50, count: 400 * 300)),
            kCGImageAuxiliaryDataInfoDataDescription: [
                kCGImagePropertyWidth: 400,
                kCGImagePropertyHeight: 300,
                kCGImagePropertyBytesPerRow: 400,
                kCGImagePropertyPixelFormat: kCVPixelFormatType_OneComponent8,
            ] as [CFString: Any],
            kCGImageAuxiliaryDataInfoMetadata: gmMeta,
        ]
        CGImageDestinationAddAuxiliaryDataInfo(dst, kCGImageAuxiliaryDataTypeHDRGainMap, gmAux as CFDictionary)
        expect(CGImageDestinationFinalize(dst), "synthetic Apple HDRGainMap HEIC finalizes")

        let decodedGM = try ImageDecoder.decode(appleGMURL)
        expect(decodedGM.hasHDRGainMap, "Apple HDRGainMap HEIC detected")
        let gmSnapshot = try store.createSnapshot(sourceURL: appleGMURL, itemID: UUID())
        let gmResult = try engine.compress(
            snapshotURL: gmSnapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: .default,
            fileStore: store
        )
        let gmDetails = "orig=\(gmResult.originalByteCount) cand=\(gmResult.heicCandidate?.byteCount ?? -1) ssim=\(gmResult.heicCandidate?.ssim ?? -1) err=\(gmResult.candidateFailureMessage ?? "nil")"
        expect(gmResult.selectedCandidate != nil, "portrait Apple HDRGainMap HEIC shrinks cleanly at balanced preset (\(gmDetails))")
        if let candidate = gmResult.selectedCandidate {
            expect(candidate.byteCount < gmResult.originalByteCount, "preserved Apple HDR HEIC is smaller than original iPhone HEIC")
            expect(candidate.preservesHDRGainMap && ImageDecoder.hasHDRGainMap(at: candidate.url), "Apple HDRGainMap HEIC retains gain map")
            if let outSrc = CGImageSourceCreateWithURL(candidate.url as CFURL, nil),
               let outAux = CGImageSourceCopyAuxiliaryDataInfoAtIndex(
                   outSrc,
                   0,
                   kCGImageAuxiliaryDataTypeHDRGainMap
               ) as? [CFString: Any],
               let outGMData = outAux[kCGImageAuxiliaryDataInfoData] as? Data,
               !outGMData.isEmpty {
                let sampleByte = Int(outGMData[outGMData.count / 2])
                expect(
                    abs(sampleByte - 50) <= 3,
                    "gain map raw byte must not suffer gamma shift/overexposure (expected ~50, got \(sampleByte))"
                )
            } else {
                expect(false, "could not read back preserved Apple HDRGainMap raw bytes")
            }
            if #available(macOS 15, *) {
                let outHDR = CIImage(contentsOf: candidate.url, options: [.expandToHDR: true, .applyOrientationProperty: true])
                expect((outHDR?.contentHeadroom ?? 1.0) > 2.0, "preserved Apple HDRGainMap HEIC keeps real HDR headroom > 2.0 (got \(outHDR?.contentHeadroom ?? 0))")
            }
        }
    }

    private static func tiffLosslessCompressionAndUnsafeFormatGuards() throws {
        let tempDir = try makeTempDir("TIFFGuards")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))
        let photo = makePhotoLikeOpaqueImage()

        // 1. 8-bit uncompressed TIFF compresses losslessly via ZIP/LZW
        let tiffURL = tempDir.appendingPathComponent("uncompressed.tiff")
        try writeCGImage(
            photo,
            typeIdentifier: UTType.tiff.identifier,
            to: tiffURL,
            properties: [
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFCompression: 1,
                ],
            ]
        )
        let snapshot = try store.createSnapshot(sourceURL: tiffURL, itemID: UUID())
        let result = try engine.compress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(result.inputFormat == .tiff && result.selectedFormat == .tiff, "8-bit TIFF stays TIFF by default")
        guard let candidate = result.selectedCandidate else {
            expect(false, "uncompressed 8-bit TIFF should compress losslessly")
            return
        }
        expect(candidate.byteCount < result.originalByteCount, "lossless TIFF output should shrink")

        // 2. Multi-page TIFF rejected safely
        let multiPageURL = tempDir.appendingPathComponent("multipage.tiff")
        guard let multiDest = CGImageDestinationCreateWithURL(
            multiPageURL as CFURL,
            UTType.tiff.identifier as CFString,
            2,
            nil
        ) else {
            expect(false, "failed to create multi-page TIFF destination")
            return
        }
        CGImageDestinationAddImage(multiDest, photo, nil)
        CGImageDestinationAddImage(multiDest, photo, nil)
        expect(CGImageDestinationFinalize(multiDest), "multi-page TIFF finalized")
        expectThrows("multi-page TIFF must be rejected safely") {
            _ = try ImageDecoder.decode(multiPageURL)
        }

        // 3. 16-bit TIFF rejected safely
        let width = 32
        let height = 32
        let data16 = Data(repeating: 0x7F, count: width * height * 4 * 2)
        guard let provider16 = CGDataProvider(data: data16 as CFData),
              let cg16 = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 16,
                bitsPerPixel: 64,
                bytesPerRow: width * 8,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                provider: provider16,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            expect(false, "failed to construct 16-bit CGImage")
            return
        }
        let tiff16URL = tempDir.appendingPathComponent("depth16.tiff")
        try writeCGImage(cg16, typeIdentifier: UTType.tiff.identifier, to: tiff16URL)
        expectThrows("16-bit TIFF must be rejected safely") {
            _ = try ImageDecoder.decode(tiff16URL)
        }

        // 4. CMYK TIFF rejected safely
        let dataCMYK = Data(repeating: 0x40, count: width * height * 4)
        guard let providerCMYK = CGDataProvider(data: dataCMYK as CFData),
              let cgCMYK = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceCMYK(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: providerCMYK,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            expect(false, "failed to construct CMYK CGImage")
            return
        }
        let tiffCMYKURL = tempDir.appendingPathComponent("cmyk.tiff")
        try writeCGImage(cgCMYK, typeIdentifier: UTType.tiff.identifier, to: tiffCMYKURL)
        expectThrows("CMYK TIFF must be rejected safely") {
            _ = try ImageDecoder.decode(tiffCMYKURL)
        }
    }

    @MainActor
    private static func bmpNeedsFormatConversionAndManualOrAutoConversion() throws {
        let tempDir = try makeTempDir("BMPConversion")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = try SessionFileStore(baseDirectory: tempDir.appendingPathComponent("session", isDirectory: true))
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredToolsURL()))
        let photo = makePhotoLikeOpaqueImage()

        let bmpURL = tempDir.appendingPathComponent("sample.bmp")
        try writeCGImage(photo, typeIdentifier: UTType.bmp.identifier, to: bmpURL)
        let snapshot = try store.createSnapshot(sourceURL: bmpURL, itemID: UUID())

        // 1. Default preferences -> .needsFormatConversion & canInspect == true
        let defaultResult = try engine.compress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 1,
            preset: .balanced,
            preferences: .default,
            fileStore: store
        )
        expect(defaultResult.selection == .needsFormatConversion, "BMP defaults to .needsFormatConversion")
        expect(defaultResult.needsFormatConversion, "BMP result.needsFormatConversion is true")
        expect(defaultResult.selectedCandidate == nil, "BMP default result produces no output candidate")
        expect(defaultResult.candidatesByFormat.isEmpty, "BMP default result skips pre-encoding")

        let item = SessionItem(requestID: UUID(), sourceURL: bmpURL, automaticTrashEnabled: false)
        item.snapshotURL = snapshot
        item.inputFormat = .bmp
        item.status = .needsFormatConversion
        expect(item.canInspect, "BMP .needsFormatConversion item must have canInspect == true")

        // 2. allowAutoConvertToWebP = true -> WebP compressed
        let autoWebPResult = try engine.compress(
            snapshotURL: snapshot,
            itemID: UUID(),
            generation: 2,
            preset: .balanced,
            preferences: CompressionPreferences(
                allowAutoConvertOpaquePNGToJPEG: true,
                allowAutoConvertToWebP: true,
                preserveHDRGainMap: true
            ),
            fileStore: store
        )
        expect(autoWebPResult.selectedFormat == .webp, "BMP with auto-WebP selects WebP")
        expect(autoWebPResult.selectedCandidate != nil, "BMP with auto-WebP compresses directly")
        expect((autoWebPResult.selectedCandidate?.byteCount ?? Int64.max) < autoWebPResult.originalByteCount, "BMP->WebP is smaller")

        // 3. Manual recompress to WebP / PNG / JPEG
        for (gen, target) in [(3, LitheImageFormat.webp), (4, LitheImageFormat.png), (5, LitheImageFormat.jpeg)] {
            let manual = try engine.recompress(
                snapshotURL: snapshot,
                itemID: UUID(),
                generation: gen,
                format: target,
                quality: .default,
                fileStore: store
            )
            expect(manual.format == target, "BMP manual conversion produces \(target.displayName)")
            expect(manual.byteCount < defaultResult.originalByteCount, "BMP manual \(target.displayName) shrinks vs BMP")
        }
    }

    private static func headlessMultiFormatAndHDRAndBMPStatus() throws {
        let tempDir = try makeTempDir("HeadlessMultiFormat")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let toolsDir = vendoredToolsURL()
        let sessions = tempDir.appendingPathComponent("sessions", isDirectory: true)
        let photo = makePhotoLikeOpaqueImage()

        let bmpURL = tempDir.appendingPathComponent("sample.bmp")
        try writeCGImage(photo, typeIdentifier: UTType.bmp.identifier, to: bmpURL)

        // BMP default -> needs_format_conversion
        let bmpDefaultReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [bmpURL.path],
                outputDir: tempDir.appendingPathComponent("out-bmp-default").path
            ),
            toolsDirectory: toolsDir,
            sessionBaseDirectory: sessions
        )
        expect(bmpDefaultReport.summary.needsFormatConversion == 1, "headless BMP default increments needsFormatConversion")
        expect(bmpDefaultReport.results.first?.status == "needs_format_conversion", "headless BMP default status is needs_format_conversion")
        expect(bmpDefaultReport.results.first?.outputPath == nil, "headless BMP default does not write output")

        // BMP with allowAutoConvertToWebP -> compressed to webp
        let bmpAutoWebPReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [bmpURL.path],
                outputDir: tempDir.appendingPathComponent("out-bmp-webp").path,
                allowAutoConvertToWebP: true
            ),
            toolsDirectory: toolsDir,
            sessionBaseDirectory: sessions
        )
        expect(bmpAutoWebPReport.summary.compressed == 1, "headless BMP with --auto-webp compresses")
        expect(bmpAutoWebPReport.results.first?.outputFormat == "webp", "headless BMP with --auto-webp outputs webp")

        // HDR JPEG preserve vs strip
        let hdrJPEGURL = tempDir.appendingPathComponent("hdr.jpg")
        try writeSyntheticHDRImage(format: .jpeg, to: hdrJPEGURL)
        let hdrInspect = try HeadlessCompression.inspect(paths: [hdrJPEGURL.path])
        expect(hdrInspect.items.first?.hasHDRGainMap == true, "headless inspect detects HDR gain map")

        let hdrKeepReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [hdrJPEGURL.path],
                outputDir: tempDir.appendingPathComponent("out-hdr-keep").path,
                preserveHDRGainMap: true
            ),
            toolsDirectory: toolsDir,
            sessionBaseDirectory: sessions
        )
        expect(hdrKeepReport.results.first?.status == "compressed", "headless HDR keep compresses")
        expect(hdrKeepReport.results.first?.preservesHDRGainMap == true, "headless HDR keep preserves gain map")
        if let keepPath = hdrKeepReport.results.first?.outputPath {
            expect(ImageDecoder.hasHDRGainMap(at: URL(fileURLWithPath: keepPath)), "headless HDR keep output file has gain map")
        }

        let hdrStripReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [hdrJPEGURL.path],
                outputDir: tempDir.appendingPathComponent("out-hdr-strip").path,
                preserveHDRGainMap: false
            ),
            toolsDirectory: toolsDir,
            sessionBaseDirectory: sessions
        )
        expect(hdrStripReport.results.first?.status == "compressed", "headless HDR strip compresses")
        expect(hdrStripReport.results.first?.preservesHDRGainMap == false, "headless HDR strip removes gain map")
        if let stripPath = hdrStripReport.results.first?.outputPath {
            expect(!ImageDecoder.hasHDRGainMap(at: URL(fileURLWithPath: stripPath)), "headless HDR strip output file has no gain map")
        }

        // TIFF lossless via headless
        let tiffURL = tempDir.appendingPathComponent("uncompressed.tiff")
        try writeCGImage(
            photo,
            typeIdentifier: UTType.tiff.identifier,
            to: tiffURL,
            properties: [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 1]]
        )
        let tiffReport = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [tiffURL.path],
                outputDir: tempDir.appendingPathComponent("out-tiff").path
            ),
            toolsDirectory: toolsDir,
            sessionBaseDirectory: sessions
        )
        expect(tiffReport.results.first?.status == "compressed", "headless TIFF compresses losslessly")
        expect(tiffReport.results.first?.outputFormat == "tiff", "headless TIFF stays TIFF")
    }

    private static func displayP3PNGQuantizationPreservesWideGamutWithoutShiftAndProtectsSnapshot() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheP3PNG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let p3Space = CGColorSpace(name: CGColorSpace.displayP3)!
        let width = 128
        let height = 128
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: p3Space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            expect(false, "failed to create Display P3 bitmap context")
            return
        }
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (220.0 / 255.0, 60.0 / 255.0, 40.0 / 255.0),
            (40.0 / 255.0, 210.0 / 255.0, 60.0 / 255.0),
            (40.0 / 255.0, 80.0 / 255.0, 220.0 / 255.0),
            (180.0 / 255.0, 120.0 / 255.0, 60.0 / 255.0),
        ]
        for qy in 0 ..< 2 {
            for qx in 0 ..< 2 {
                let c = palette[qy * 2 + qx]
                ctx.setFillColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
                ctx.fill(CGRect(x: qx * 64, y: qy * 64, width: 64, height: 64))
            }
        }
        let cgImage = ctx.makeImage()!
        let p3URL = base.appendingPathComponent("p3-blocks.png")
        try writeCGImage(
            cgImage,
            typeIdentifier: UTType.png.identifier,
            to: p3URL,
            properties: [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144]
        )
        let originalSnapshotData = try Data(contentsOf: p3URL)

        let store = try SessionFileStore(baseDirectory: base.appendingPathComponent("sessions", isDirectory: true))
        defer { store.cleanup() }
        let toolsDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: toolsDir))
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: p3URL, itemID: itemID)
        let candidate = try engine.recompress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            format: .png,
            quality: .preset(.balanced),
            fileStore: store
        )

        let snapshotDataAfter = try Data(contentsOf: snapshot)
        expect(
            snapshotDataAfter == originalSnapshotData,
            "Display P3 PNG quantization never mutates the immutable snapshot"
        )
        expect(
            candidate.ssim >= 0.999,
            "Display P3 PNG quantization avoids double-gamut color shift (ssim=\(candidate.ssim))"
        )
        let decodedCandidate = try ImageDecoder.decode(candidate.url)
        expect(
            !decodedCandidate.isStandardSRGB && decodedCandidate.hasEmbeddedICCProfile,
            "Display P3 indexed PNG keeps wide-gamut color space and effective baseColorSpace detection"
        )
        expect(
            EmbeddedICCProfileDetector.containsProfile(at: candidate.url, format: .png),
            "quantized Display P3 PNG preserves iCCP/cICP chunk"
        )
        expect(
            PNGRenderingMetadataRestorer.containsPhysicalDimensionsChunk(at: candidate.url),
            "quantized Display P3 PNG preserves pHYs chunk"
        )
    }

    private static func storeOnlyPNGEncoderPreservesPixelsAlphaICCAndDPI() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheStorePNG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let p3Space = CGColorSpace(name: CGColorSpace.displayP3)!
        // Odd width (131) exercises trailing pixel paths and multi-block IDAT streaming
        let width = 131
        let height = 197
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: p3Space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            expect(false, "failed to create Display P3 RGBA context")
            return
        }
        for y in 0 ..< height {
            let t = CGFloat(y) / CGFloat(height)
            ctx.setFillColor(red: 0.9 * t, green: 0.35 + 0.4 * (1 - t), blue: 0.8, alpha: y < 40 ? 0.5 : 1.0)
            ctx.fill(CGRect(x: 0, y: y, width: width, height: 1))
        }
        let alphaURL = base.appendingPathComponent("p3-alpha.png")
        try writeCGImage(
            ctx.makeImage()!,
            typeIdentifier: UTType.png.identifier,
            to: alphaURL,
            properties: [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144]
        )

        let decodedAlpha = try ImageDecoder.decode(alphaURL)
        let storeAlphaURL = base.appendingPathComponent("store-alpha.png")
        try ImageEncoder.encodeStoreOnlyPNG(decodedAlpha, to: storeAlphaURL)
        let roundTrippedAlpha = try ImageDecoder.decode(storeAlphaURL)
        expect(roundTrippedAlpha.format == .png, "store-only PNG decodes as PNG")
        expect(roundTrippedAlpha.image.width == width && roundTrippedAlpha.image.height == height, "store-only PNG preserves odd dimensions")
        expect(roundTrippedAlpha.hasTransparency, "store-only PNG preserves alpha transparency")
        expect(!roundTrippedAlpha.isStandardSRGB && roundTrippedAlpha.hasEmbeddedICCProfile, "store-only PNG preserves Display P3 ICC")
        expect(
            abs((roundTrippedAlpha.dpiWidth ?? 0) - 144) < 1.5 && abs((roundTrippedAlpha.dpiHeight ?? 0) - 144) < 1.5,
            "store-only PNG preserves pHYs DPI"
        )
        let alphaSSIM = StructuralSimilarity.score(reference: decodedAlpha.image, candidate: roundTrippedAlpha.image)
        expect(alphaSSIM >= 0.9999, "store-only transparent P3 PNG round-trip is visually exact (ssim=\(alphaSSIM))")

        // Opaque Display P3 variant (RGB 24-bit color type 2)
        guard let opaqueCtx = CGContext(
            data: nil,
            width: 149,
            height: 113,
            bitsPerComponent: 8,
            bytesPerRow: 149 * 4,
            space: p3Space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return }
        opaqueCtx.setFillColor(red: 0.95, green: 0.25, blue: 0.15, alpha: 1)
        opaqueCtx.fill(CGRect(x: 0, y: 0, width: 149, height: 113))
        let opaqueURL = base.appendingPathComponent("p3-opaque.jpg")
        try writeCGImage(opaqueCtx.makeImage()!, typeIdentifier: UTType.jpeg.identifier, to: opaqueURL)
        let decodedOpaque = try ImageDecoder.decode(opaqueURL)
        let storeOpaqueURL = base.appendingPathComponent("store-opaque.png")
        try ImageEncoder.encodeStoreOnlyPNG(decodedOpaque, to: storeOpaqueURL)
        let roundTrippedOpaque = try ImageDecoder.decode(storeOpaqueURL)
        expect(!roundTrippedOpaque.hasTransparency, "opaque store-only PNG stays opaque")
        expect(!roundTrippedOpaque.isStandardSRGB, "opaque store-only PNG keeps Display P3 ICC")
        let opaqueSSIM = StructuralSimilarity.score(reference: decodedOpaque.image, candidate: roundTrippedOpaque.image)
        expect(opaqueSSIM >= 0.9999, "store-only opaque P3 PNG round-trip is exact")
    }

    private static func oxiPNGAndConcurrencyPoliciesMatchSpecification() {
        expect(OxiPNGPolicy.postQuantizationLevel() == 2, "post-pngquant oxipng uses -o 2")
        expect(
            OxiPNGPolicy.losslessFallbackLevel(pixelCount: 16_000_000) == 3,
            "lossless fallback <= 16MP uses -o 3"
        )
        expect(
            OxiPNGPolicy.losslessFallbackLevel(pixelCount: 16_000_001) == 2,
            "lossless fallback > 16MP adapts down to -o 2"
        )
        expect(
            OxiPNGPolicy.threadCount(cpuCount: 10, outerConcurrency: 1, innerParallelism: 1) == nil,
            "single uncontended oxipng keeps default full-machine threading"
        )
        expect(
            OxiPNGPolicy.threadCount(cpuCount: 10, outerConcurrency: 4, innerParallelism: 1) == 2,
            "4-way batch on 10-core machine bounds oxipng to 2 threads"
        )
        expect(
            OxiPNGPolicy.threadCount(cpuCount: 4, outerConcurrency: 4, innerParallelism: 2) == 1,
            "oversubscribed batch clamps oxipng to 1 thread"
        )
        expect(CompressionConcurrencyPolicy.defaultLimit(activeProcessorCount: 2) == 2, "default concurrency floor is 2")
        expect(CompressionConcurrencyPolicy.defaultLimit(activeProcessorCount: 6) == 3, "6-core machine defaults to 3")
        expect(CompressionConcurrencyPolicy.defaultLimit(activeProcessorCount: 10) == 4, "10-core machine defaults to 4")
        expect(CompressionConcurrencyPolicy.defaultLimit(activeProcessorCount: 24) == 4, "default concurrency caps at 4")
        expect(
            HeadlessCompression.defaultJobCount(activeProcessorCount: 10) == 4,
            "headless CLI/MCP default jobs aligns with shared concurrency policy"
        )
    }

    private static func zipServiceStoresCompressedImagesAndDeflatesUncompressedBMP() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheZipStore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let store = try SessionFileStore(baseDirectory: base.appendingPathComponent("sessions", isDirectory: true))
        defer { store.cleanup() }
        let jpgURL = base.appendingPathComponent("photo.jpg")
        try makeTestJPEG(at: jpgURL, dpi: 72)
        let bmpURL = base.appendingPathComponent("flat.bmp")
        try writeCGImage(
            try ImageDecoder.decode(jpgURL).image,
            typeIdentifier: UTType.bmp.identifier,
            to: bmpURL
        )

        let archiveURL = base.appendingPathComponent("bundle.zip")
        try ZipService.createZip(
            entries: [
                (sourceURL: jpgURL, archiveName: "photo.jpg"),
                (sourceURL: bmpURL, archiveName: "flat.bmp"),
            ],
            sessionURL: archiveURL,
            fileStore: store,
            toolRunner: ToolRunner()
        )
        let info = try ToolRunner().run(
            executableURL: URL(fileURLWithPath: "/usr/bin/zipinfo"),
            arguments: ["-v", archiveURL.path]
        )
        let text = String(data: info.standardOutput, encoding: .utf8) ?? ""
        expect(text.contains("compression method:") && text.contains("none (stored)"), "compressed JPEG is stored without redundant DEFLATE")
        expect(text.contains("deflated"), "uncompressed BMP is still deflated in ZIP")
    }

    private static func sessionCleanupExcludesActiveLockedSessionAndEvictsNormalizedInputBudget() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheSessionSafety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let activeStore = try SessionFileStore(
            baseDirectory: base,
            useSessionLock: true,
            normalizedInputBudgetBytes: 100_000
        )
        defer { activeStore.cleanup() }

        // Simulate a brand-new legacy lockless directory (must NOT be deleted before grace age)
        let recentLegacy = base.appendingPathComponent("session-recent-legacy", isDirectory: true)
        try FileManager.default.createDirectory(at: recentLegacy, withIntermediateDirectories: true)
        try Data("Lithe session v1".utf8).write(to: recentLegacy.appendingPathComponent(".lithe-session"))

        // Simulate an old legacy lockless directory (past 600s grace age, MUST be cleaned)
        let staleLegacy = base.appendingPathComponent("session-stale-legacy", isDirectory: true)
        try FileManager.default.createDirectory(at: staleLegacy, withIntermediateDirectories: true)
        try Data("Lithe session v1".utf8).write(to: staleLegacy.appendingPathComponent(".lithe-session"))
        let pastDate = Date().addingTimeInterval(-1200)
        try FileManager.default.setAttributes([.modificationDate: pastDate], ofItemAtPath: staleLegacy.path)

        SessionFileStore.cleanAbandonedSessions(
            baseDirectory: base,
            excludingSessionURL: activeStore.rootURL,
            requireSessionLock: true,
            minimumAge: 0,
            legacyLocklessMinimumAge: 600
        )

        expect(FileManager.default.fileExists(atPath: activeStore.rootURL.path), "cleanup preserves active locked session")
        expect(FileManager.default.fileExists(atPath: recentLegacy.path), "cleanup respects legacy grace age")
        expect(!FileManager.default.fileExists(atPath: staleLegacy.path), "cleanup removes stale legacy lockless sessions")

        // Verify normalized input LRU budget eviction respects pinned items
        let firstID = UUID()
        let secondID = UUID()
        let firstNorm = try activeStore.normalizedInputURL(itemID: firstID)
        let secondNorm = try activeStore.normalizedInputURL(itemID: secondID)
        activeStore.pinNormalizedInput(itemID: firstID)
        try Data(repeating: 0xAA, count: 70_000).write(to: firstNorm)
        activeStore.recordNormalizedInput(at: firstNorm, itemID: firstID)
        activeStore.pinNormalizedInput(itemID: secondID)
        try Data(repeating: 0xBB, count: 70_000).write(to: secondNorm)
        activeStore.recordNormalizedInput(at: secondNorm, itemID: secondID)
        expect(
            FileManager.default.fileExists(atPath: firstNorm.path)
                && FileManager.default.fileExists(atPath: secondNorm.path),
            "pinned normalized inputs are protected from budget eviction while active"
        )
        activeStore.unpinNormalizedInput(itemID: firstID)
        expect(
            !FileManager.default.fileExists(atPath: firstNorm.path)
                && FileManager.default.fileExists(atPath: secondNorm.path),
            "unpinning evicts oldest normalized input once total exceeds budget"
        )
        activeStore.unpinNormalizedInput(itemID: secondID)
        activeStore.removeItemDirectory(for: secondID)
        expect(!FileManager.default.fileExists(atPath: secondNorm.deletingLastPathComponent().path), "removeItemDirectory cleans per-item temp directory")
    }

    @MainActor
    private static func finderExtensionStateSerializesLaunchReconcileWithAwaitStatus() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheFinderRace-\(UUID().uuidString)", isDirectory: true)
        let appBundle = base.appendingPathComponent("Lithe.app", isDirectory: true)
        let appex = appBundle.appendingPathComponent(FinderExtensionManager.relativeBundlePath, isDirectory: true)
        let macOSDir = appex.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try Data("bin".utf8).write(to: macOSDir.appendingPathComponent("LitheFinderSync"))
        try Data("plist".utf8).write(to: appex.appendingPathComponent("Contents/Info.plist"))

        let suiteName = "com.lithe.tests.finderRace.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        final class PluginkitMockState: @unchecked Sendable {
            private let lock = NSLock()
            var isTemporarilyIgnored = false
            var concurrentCalls = 0
            var maxConcurrentCalls = 0

            func enter() {
                lock.lock()
                concurrentCalls += 1
                maxConcurrentCalls = max(maxConcurrentCalls, concurrentCalls)
                lock.unlock()
            }

            func leave() {
                lock.lock()
                concurrentCalls -= 1
                lock.unlock()
            }

            func setIgnored(_ value: Bool) {
                lock.lock()
                isTemporarilyIgnored = value
                lock.unlock()
            }

            func currentIgnored() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return isTemporarilyIgnored
            }

            func peakConcurrency() -> Int {
                lock.lock()
                defer { lock.unlock() }
                return maxConcurrentCalls
            }
        }

        let mockState = PluginkitMockState()
        let expectedPath = appex.standardizedFileURL.path

        let manager = FinderExtensionManager(
            appBundleURL: appBundle,
            defaults: defaults,
            reloadDelay: 0.08,
            pluginkitRunner: { args in
                mockState.enter()
                defer { mockState.leave() }
                if args.contains("-e") && args.contains("ignore") {
                    mockState.setIgnored(true)
                    return ""
                }
                if args.contains("-e") && args.contains("use") {
                    mockState.setIgnored(false)
                    return ""
                }
                if args.contains("-m") {
                    let prefix = mockState.currentIgnored() ? "-" : "+"
                    return "\(prefix)    com.lithe.app.FinderSync(1.6.0)\t11111111-1111-1111-1111-111111111111\t2026-12-28\t\(expectedPath)\n"
                }
                return ""
            }
        )

        let state = FinderExtensionState(manager: manager)
        var awaitedStatus: FinderExtensionStatus?
        let done = DispatchSemaphore(value: 0)
        state.reconcileOnLaunch(forceReload: true) {
            done.signal()
        }
        // Immediately trigger concurrent settings appear + prompt check during reload window
        state.refreshIfNeeded()
        state.awaitStatus { status in
            awaitedStatus = status
        }

        let deadline = Date().addingTimeInterval(3.0)
        while awaitedStatus == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        _ = done.wait(timeout: .now() + 3.0)

        let maxConcurrentCalls = mockState.peakConcurrency()
        expect(maxConcurrentCalls == 1, "pluginkit calls are strictly serialized (maxConcurrent=\(maxConcurrentCalls))")
        expect(awaitedStatus == .enabled && state.status == .enabled, "awaitStatus receives settled .enabled instead of transient .disabled during reload")
    }

    @MainActor
    private static func inspectorParameterSummaryCacheLimitAndItemSwitchBehavior() throws {
        for level in QualityLevel.allCases {
            let webpSummary = InspectorParameterSummary.text(level: level, format: .webp)
            let heicSummary = InspectorParameterSummary.text(level: level, format: .heic)
            let avifSummary = InspectorParameterSummary.text(level: level, format: .avif)
            expect(webpSummary.contains("Q\(level.webpQualityPercent)"), "inspector WebP summary uses webpQualityPercent (\(webpSummary))")
            expect(heicSummary.contains("Q\(level.heicQualityPercent)"), "inspector HEIC summary uses heicQualityPercent (\(heicSummary))")
            expect(avifSummary.contains("Q\(level.avifQualityPercent)"), "inspector AVIF summary uses avifQualityPercent (\(avifSummary))")
        }

        expect(
            InspectorImageCache.recommendedCacheCostLimit(physicalMemory: 8 * 1_073_741_824) == 512 * 1_024 * 1_024,
            "8GB Mac scales inspector cache limit to 512MB"
        )
        expect(
            InspectorImageCache.recommendedCacheCostLimit(physicalMemory: 32 * 1_073_741_824) == 1_024 * 1_024 * 1_024,
            "32GB Mac caps inspector cache limit at 1GB"
        )
        expect(
            InspectorImageCache.recommendedCacheCostLimit(physicalMemory: 2 * 1_073_741_824) == 256 * 1_024 * 1_024,
            "low-RAM Mac keeps 256MB floor"
        )
        expect(
            InspectorImageCache.isImmutableSessionURL(URL(fileURLWithPath: "/tmp/com.lithe.app/session-123/item/candidate-1-lossy.jpg")),
            "session candidate URL is recognized as immutable cache key"
        )
        expect(
            !InspectorImageCache.isImmutableSessionURL(URL(fileURLWithPath: "/Users/om/Downloads/photo.jpg")),
            "external user URL still validates file metadata for cache key"
        )

        // Switching to a different item clears stale image while recompressing same item keeps previous bitmap
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheInspectorSwitch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let firstURL = base.appendingPathComponent("first.png")
        let secondURL = base.appendingPathComponent("second.png")
        try makeTestPNG(at: firstURL, transparent: false, frameCount: 1)
        try makeTestPNG(at: secondURL, transparent: true, frameCount: 1)

        InspectorImageCache.shared.removeAll()
        let canvas = InspectorCanvasView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        let itemA = UUID()
        let itemB = UUID()
        canvas.update(itemID: itemA, url: firstURL, displaySize: NSSize(width: 64, height: 64), background: .transparent, isSelected: false, onSelect: {})
        let docView = (canvas.subviews.first as? InspectorZoomScrollView)?.documentView as? InspectorImageDocumentView
        let deadline = Date().addingTimeInterval(2.0)
        while docView?.cgImage == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        expect(docView?.cgImage != nil, "first item decodes into inspector document view")

        // Same item switching to uncached URL retains previous cgImage until decode finishes
        let firstRecompressedURL = base.appendingPathComponent("first-recompressed.png")
        try FileManager.default.copyItem(at: secondURL, to: firstRecompressedURL)
        canvas.update(itemID: itemA, url: firstRecompressedURL, displaySize: NSSize(width: 64, height: 64), background: .transparent, isSelected: false, onSelect: {})
        expect(docView?.cgImage != nil, "same-item recompression retains prior cgImage to avoid blank flash")

        // Different item switching to uncached URL clears stale cgImage immediately
        let thirdURL = base.appendingPathComponent("third.png")
        try FileManager.default.copyItem(at: secondURL, to: thirdURL)
        canvas.update(itemID: itemB, url: thirdURL, displaySize: NSSize(width: 64, height: 64), background: .transparent, isSelected: false, onSelect: {})
        expect(docView?.cgImage == nil, "switching to a different uncached item clears previous item's image")
    }

    private static func headlessPNGColorsSingleBudgetAndPerItemCleanupAndBatchInspect() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheHeadlessPerf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let toolsDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let fakeTools = base.appendingPathComponent("tools", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeTools, withIntermediateDirectories: true)
        let budgetLog = base.appendingPathComponent("pngquant-budgets.log")
        let pngquantWrapper = fakeTools.appendingPathComponent("pngquant")
        try writeExecutableScript(
            """
            #!/bin/sh
            for arg in "$@"; do
                case "$arg" in
                    64|128|192|256) printf '%s\\n' "$arg" >> '\(budgetLog.path)' ;;
                esac
            done
            exec '\(toolsDir.appendingPathComponent("pngquant").path)' "$@"
            """,
            to: pngquantWrapper
        )
        for tool in ["oxipng", "cjpegli", "jpegtran", "cwebp"] {
            try FileManager.default.createSymbolicLink(
                at: fakeTools.appendingPathComponent(tool),
                withDestinationURL: toolsDir.appendingPathComponent(tool)
            )
        }

        let pngURL = base.appendingPathComponent("palette.png")
        try makeTestPNG(at: pngURL, transparent: true, frameCount: 1)
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)
        let report = try HeadlessCompression.compress(
            options: HeadlessCompressOptions(
                paths: [pngURL.path],
                format: .png,
                pngColors: 64,
                outputDir: base.appendingPathComponent("out", isDirectory: true).path
            ),
            toolsDirectory: fakeTools,
            sessionBaseDirectory: sessions
        )
        expect(report.results.first?.status == "compressed", "headless --png-colors 64 succeeds")
        let invokedBudgets = try String(contentsOf: budgetLog, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        expect(invokedBudgets == ["64"], "headless --png-colors 64 encodes only the requested color budget (got \(invokedBudgets))")

        // Verify batch inspect handles multiple formats concurrently including BMP fast path
        let jpgURL = base.appendingPathComponent("sample.jpg")
        try makeTestJPEG(at: jpgURL, dpi: 72)
        let bmpURL = base.appendingPathComponent("sample.bmp")
        try writeCGImage(
            try ImageDecoder.decode(jpgURL).image,
            typeIdentifier: UTType.bmp.identifier,
            to: bmpURL
        )
        let inspectReport = try HeadlessCompression.inspect(paths: [pngURL.path, jpgURL.path, bmpURL.path])
        expect(inspectReport.items.count == 3, "batch inspect returns all 3 items in input order")
        expect(inspectReport.items[0].format == "png" && inspectReport.items[0].hasTransparency == true, "batch inspect PNG item matches")
        expect(inspectReport.items[1].format == "jpeg" && inspectReport.items[1].hasTransparency == false, "batch inspect JPEG item matches")
        expect(inspectReport.items[2].format == "bmp" && inspectReport.items[2].hasTransparency == false && inspectReport.items[2].error == nil, "batch inspect BMP fast path succeeds")
    }

    private static func structuralSimilarityReferenceReuseAndFastTransparencyScanMatchScalar() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheSSIMFastAlpha-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let opaqueURL = base.appendingPathComponent("opaque.png")
        let transparentURL = base.appendingPathComponent("transparent.png")
        try makeTestPNG(at: opaqueURL, transparent: false, frameCount: 1)
        try makeTestPNG(at: transparentURL, transparent: true, frameCount: 1)
        let opaque = try ImageDecoder.decode(opaqueURL)
        let transparent = try ImageDecoder.decode(transparentURL)

        expect(!opaque.hasTransparency, "fast 32bpp scan reports opaque PNG as non-transparent")
        expect(transparent.hasTransparency, "fast 32bpp scan detects transparent pixels")

        // Odd-width single trailing transparent pixel test
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let oddCtx = CGContext(
            data: nil,
            width: 33,
            height: 17,
            bitsPerComponent: 8,
            bytesPerRow: 33 * 4,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        oddCtx.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        oddCtx.fill(CGRect(x: 0, y: 0, width: 33, height: 17))
        let oddOpaqueURL = base.appendingPathComponent("odd-opaque.png")
        try writeCGImage(oddCtx.makeImage()!, typeIdentifier: UTType.png.identifier, to: oddOpaqueURL)
        let oddOpaqueDecoded = try ImageDecoder.decode(oddOpaqueURL)
        expect(!oddOpaqueDecoded.hasTransparency, "odd-width opaque image passes trailing pixel scan")

        oddCtx.clear(CGRect(x: 32, y: 16, width: 1, height: 1))
        let oddTrailingAlphaURL = base.appendingPathComponent("odd-trailing-alpha.png")
        try writeCGImage(oddCtx.makeImage()!, typeIdentifier: UTType.png.identifier, to: oddTrailingAlphaURL)
        let oddTrailingDecoded = try ImageDecoder.decode(oddTrailingAlphaURL)
        expect(oddTrailingDecoded.hasTransparency, "odd-width trailing pixel transparency is detected")

        let ref = StructuralSimilarity.makeReference(for: opaque.image)
        expect(ref != nil, "StructuralSimilarity.makeReference builds reusable reference")
        let directScore = StructuralSimilarity.score(reference: opaque.image, candidate: transparent.image)
        let reusedScore = StructuralSimilarity.score(reference: ref!, candidate: transparent.image)
        expect(abs(directScore - reusedScore) < 1e-12, "precomputed SSIM reference matches direct score identically")
    }

    private static func largeBaselineJPEGSSIMMatchesProgressiveAndCompressesWithCjpegli() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitheLargeBaselineJPEG-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        // Width > 2048px triggers macOS ImageIO's >2x JPEG DCT subsampled decode shortcut
        // when CGContext.draw downscales raw ImageIO-backed JPEGs to 1024px.
        let width = 2_600
        let height = 1_462
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: srgb,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.union(
                CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
            ).rawValue
        ) else {
            expect(false, "allocate large test canvas")
            return
        }
        ctx.setFillColor(red: 0.14, green: 0.05, blue: 0.18, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for i in stride(from: 0, to: width, by: 24) {
            let phase = Double((i * 37) % 255) / 255.0
            ctx.setFillColor(red: 0.85, green: 0.15 + 0.7 * phase, blue: 0.12, alpha: 1)
            ctx.fill(CGRect(x: i, y: (i * 19) % (height - 120), width: 11, height: 120))
        }
        for y in stride(from: 0, to: height, by: 18) {
            ctx.setFillColor(red: 0.98, green: 0.84, blue: 0.25, alpha: 1)
            ctx.fill(CGRect(x: (y * 13) % (width - 220), y: y, width: 220, height: 5))
        }
        guard let canvasImage = ctx.makeImage() else {
            expect(false, "render large test image")
            return
        }

        func writeJPEG(progressive: Bool, to url: URL) throws {
            guard let dest = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) else {
                expect(false, "create JPEG destination")
                return
            }
            let props: [CFString: Any] = [
                kCGImagePropertyOrientation: 1,
                kCGImageDestinationLossyCompressionQuality: 0.98,
                kCGImagePropertyJFIFDictionary: [
                    kCGImagePropertyJFIFIsProgressive: progressive,
                ] as CFDictionary,
            ]
            CGImageDestinationAddImage(dest, canvasImage, props as CFDictionary)
            expect(CGImageDestinationFinalize(dest), "finalize \(progressive ? "progressive" : "baseline") JPEG")
        }

        let baselineURL = base.appendingPathComponent("large-baseline.jpg")
        let progressiveURL = base.appendingPathComponent("large-progressive.jpg")
        try writeJPEG(progressive: false, to: baselineURL)
        try writeJPEG(progressive: true, to: progressiveURL)

        let baselineDecoded = try ImageDecoder.decode(baselineURL)
        let progressiveDecoded = try ImageDecoder.decode(progressiveURL)
        let pairSSIM = StructuralSimilarity.score(
            reference: baselineDecoded.image,
            candidate: progressiveDecoded.image
        )
        expect(
            pairSSIM >= 0.98,
            "large (>2048px) baseline vs progressive JPEG SSIM stays accurate without ImageIO subsampling skew (got \(pairSSIM))"
        )

        let store = try SessionFileStore(baseDirectory: base.appendingPathComponent("session", isDirectory: true))
        defer { store.cleanup() }
        let itemID = UUID()
        let snapshot = try store.createSnapshot(sourceURL: baselineURL, itemID: itemID)
        let vendoredTools = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Vendor/bin", isDirectory: true)
        let engine = CompressionEngine(toolRunner: ToolRunner(toolsDirectory: vendoredTools))
        let result = try engine.compress(
            snapshotURL: snapshot,
            itemID: itemID,
            generation: 1,
            preset: .balanced,
            fileStore: store
        )
        expect(result.selectedFormat == .jpeg, "large baseline JPEG compresses cleanly instead of noBenefit")
        expect(result.selectedCandidate?.backend == .cjpegli, "large baseline JPEG selects cjpegli rather than falling back to jpegtran")
        expect((result.selectedCandidate?.ssim ?? 0) >= 0.95, "large baseline JPEG balanced SSIM stays high (got \(result.selectedCandidate?.ssim ?? -1))")
        expect(!result.reviewRecommended, "large baseline JPEG balanced result does not falsely trigger reviewRecommended")
    }
}

private final class MockUpdateURLProtocol: URLProtocol {
    struct Response {
        let statusCode: Int?
        let data: Data
        let error: Error?

        static func http(_ statusCode: Int, _ data: Data = Data()) -> Response {
            Response(statusCode: statusCode, data: data, error: nil)
        }

        static func failure(_ error: Error) -> Response {
            Response(statusCode: nil, data: Data(), error: error)
        }
    }

    private static let lock = NSLock()
    private static var response = Response.http(404)
    private static var count = 0

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    static func reset(response: Response) {
        lock.lock()
        self.response = response
        count = 0
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.count += 1
        let response = Self.response
        Self.lock.unlock()

        if let error = response.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let httpResponse = HTTPURLResponse(
            url: request.url!,
            statusCode: response.statusCode!,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

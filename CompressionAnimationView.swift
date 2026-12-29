import AppKit
import MetalKit
import Observation
import SwiftUI

private struct FiberFrameData {
    var geom = SIMD4<Float>(repeating: 0)  // lineFront, born, headY, radiusScale
    var phase = SIMD4<Float>(repeating: 0) // laneScale, waveSpeed1, waveSpeed2, headMerge
}

private struct StarRayData {
    var dirLen = SIMD4<Float>(repeating: 0) // cos(a), sin(a), length, gain
}

private struct CompressionAnimationUniforms {
    var viewport = SIMD4<Float>(repeating: 0)
    var phase = SIMD4<Float>(repeating: 0)
    var reveal = SIMD4<Float>(0.5, 0.5, 0, -1)
    var cursor = SIMD4<Float>(0.5, 0.5, 0.5, 0.5)
    var options = SIMD4<Float>(0, 1, 0, 0.5)
    var fogParams = SIMD4<Float>(repeating: 0)
    var starParams = SIMD4<Float>(repeating: 0)
    var headGeom = SIMD4<Float>(repeating: 0)
    var fibers: (
        FiberFrameData, FiberFrameData, FiberFrameData,
        FiberFrameData, FiberFrameData, FiberFrameData
    ) = (
        FiberFrameData(), FiberFrameData(), FiberFrameData(),
        FiberFrameData(), FiberFrameData(), FiberFrameData()
    )
    var rays: (
        StarRayData, StarRayData, StarRayData, StarRayData,
        StarRayData, StarRayData, StarRayData
    ) = (
        StarRayData(), StarRayData(), StarRayData(), StarRayData(),
        StarRayData(), StarRayData(), StarRayData()
    )
}

// Mirror of CompressionAnimation.metal fiber and starburst tables.
private enum AnimationConstants {
    static let origins: [Double]     = [-104, 78, -55, 108, -24, 2]
    static let delays: [Double]      = [0, 0.08, 0.17, 0.28, 0.87, 1.05]
    static let wavelengths: [Double] = [49, 67, 43, 76, 54, 71]
    static let invWaves2: [Double]   = [1/97, 1/104, 1/111, 1/118, 1/146, 1/153]
    static let phases: [Double]      = [0.3, 2.2, 4.4, 1.3, 4.9, 0.9]
    static let amplitudes: [Double]  = [14, 22, 17, 25, 23, 18]
    static let waveRates: [Double]   = [2.7, 2.87, 3.04, 3.21, 3.89, 4.06]
    static let rayAngles: [Double]   = [0.29, 1.02, 1.77, 2.42, 3.36, 4.25, 5.48]
    static let rayLengths: [Double]  = [54, 34, 65, 43, 74, 45, 59]

    static func ease(_ x: Double) -> Double {
        let clamped = min(1, max(0, x))
        return clamped * clamped * (3 - 2 * clamped)
    }

    static func hash21(_ x: Double, _ y: Double) -> Double {
        let dot = x * 127.1 + y * 311.7
        let value = sin(dot) * 43758.5453
        return value - floor(value)
    }

    static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = floor(x), iy = floor(y)
        let fx = x - ix, fy = y - iy
        let ux = fx * fx * (3 - 2 * fx)
        let uy = fy * fy * (3 - 2 * fy)
        let a = hash21(ix, iy)
        let b = hash21(ix + 1, iy)
        let c = hash21(ix, iy + 1)
        let d = hash21(ix + 1, iy + 1)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    }

    static func seed(from cycleID: UUID) -> Double {
        let b = cycleID.uuid
        let mixed = UInt32(b.0) ^ (UInt32(b.4) << 8) ^ (UInt32(b.9) << 16) ^ (UInt32(b.15) << 24)
        return Double(mixed % 10_000) / 10_000.0
    }
}

@Observable
@MainActor
final class CompressionAnimationPresentation {
    private(set) var isVisible = false
    private(set) var blocksContent = false
    private(set) var percent = 0
    private(set) var detail = ""
    private(set) var hint = ""
    private(set) var isComplete = false
    private(set) var isRevealing = false
    private(set) var brightBackground = false
    private(set) var revealAnchorHeight: CGFloat?
    @ObservationIgnored private var snapshot = CompressionProgress()
    @ObservationIgnored private var timeline: CompressionAnimationTimeline?
    @ObservationIgnored private var cycleSeed = 0.0
    @ObservationIgnored private var lastFrame = 0.0
    @ObservationIgnored private var lastLabel = -1.0
    @ObservationIgnored private var displayedFraction = 0.0
    @ObservationIgnored private var revealStart: TimeInterval?
    @ObservationIgnored private var lastKnownSize = CGSize(
        width: ResultPanelHeightPolicy.panelWidth,
        height: ResultPanelHeightPolicy.compactHeight
    )
    @ObservationIgnored private var originPoint = CGPoint(
        x: ResultPanelHeightPolicy.panelWidth * 0.5,
        y: ResultPanelHeightPolicy.compactHeight * 0.5
    )
    @ObservationIgnored private var pointerPoint = CGPoint(
        x: ResultPanelHeightPolicy.panelWidth * 0.5,
        y: ResultPanelHeightPolicy.compactHeight * 0.5
    )
    @ObservationIgnored private var lastObservedPointerPoint: CGPoint?
    @ObservationIgnored private var laggedPointerPoint = CGPoint(
        x: ResultPanelHeightPolicy.panelWidth * 0.5,
        y: ResultPanelHeightPolicy.compactHeight * 0.5
    )
    @ObservationIgnored private var previousPointerPoint = CGPoint(
        x: ResultPanelHeightPolicy.panelWidth * 0.5,
        y: ResultPanelHeightPolicy.compactHeight * 0.5
    )
    @ObservationIgnored private var holdingAutoClose = false
    @ObservationIgnored private var onActivity: ((Bool) -> Void)?

    func update(_ progress: CompressionProgress, onActivity: @escaping (Bool) -> Void) {
        self.onActivity = onActivity
        guard let cycleID = progress.cycleID, progress.total > 0 else { return }
        CompressionMetalResources.warmUpInBackground()
        let now = CACurrentMediaTime()
        if cycleID != snapshot.cycleID {
            timeline = CompressionAnimationTimeline(startTime: now)
            cycleSeed = AnimationConstants.seed(from: cycleID)
            lastFrame = now
            lastLabel = -1
            displayedFraction = 0
            revealStart = nil
            revealAnchorHeight = nil
            isVisible = true
            blocksContent = true
            isComplete = false
            isRevealing = false
            brightBackground = false
            percent = 0
            hint = ""
            setHoldingAutoClose(true)
        }
        snapshot = progress
        timeline?.update(progress, at: now)
        updateLabels(at: now, force: true)
    }

    func pointerMoved(to point: CGPoint, in size: CGSize) {
        let clampedSize = CGSize(width: max(1, size.width), height: max(1, size.height))
        lastKnownSize = clampedSize
        let clampedPoint = CGPoint(
            x: min(clampedSize.width, max(0, point.x)),
            y: min(clampedSize.height, max(0, point.y))
        )
        pointerPoint = clampedPoint
        lastObservedPointerPoint = clampedPoint
        guard isVisible else { return }
        reveal()
    }

    func pointerExited() {
        lastObservedPointerPoint = nil
    }

    func reveal() {
        guard isVisible, revealStart == nil else { return }
        revealAnchorHeight = max(1, lastKnownSize.height)
        originPoint = lastObservedPointerPoint ?? CGPoint(
            x: lastKnownSize.width * 0.5,
            y: lastKnownSize.height * 0.5
        )
        laggedPointerPoint = originPoint
        previousPointerPoint = originPoint
        revealStart = CACurrentMediaTime()
        isRevealing = true
    }

    func stop() {
        if isVisible { isVisible = false }
        if blocksContent { blocksContent = false }
        if isRevealing { isRevealing = false }
        if revealAnchorHeight != nil { revealAnchorHeight = nil }
        setHoldingAutoClose(false)
    }

    fileprivate var isBreathingOnly: Bool {
        revealStart == nil && timeline?.endingIsComplete(at: CACurrentMediaTime()) == true
    }

    fileprivate var isSettledStatic: Bool {
        isBreathingOnly
    }

    fileprivate func frame(
        size: CGSize,
        drawableSize: CGSize,
        dark: Bool,
        reducedMotion: Bool
    ) -> CompressionAnimationUniforms {
        let now = CACurrentMediaTime()
        let dt = min(0.1, max(0, now - lastFrame))
        lastFrame = now
        if size.width > 1, size.height > 1 {
            lastKnownSize = size
        }
        timeline?.advance(to: now)
        guard let timeline else { return CompressionAnimationUniforms() }
        displayedFraction += (snapshot.fraction - displayedFraction) * (1 - exp(-dt / 0.22))
        updateLabels(at: now, force: false, dark: dark)
        if timeline.endingIsComplete(at: now) {
            setHoldingAutoClose(false)
            if snapshot.failed > 0 { reveal() }
        }

        let elapsed = now - timeline.startTime
        let motion = reducedMotion ? 0.0 : elapsed
        let opening = min(1, elapsed / CompressionAnimationTimeline.openingDuration)
        let easedOpening = AnimationConstants.ease(opening)
        let finish = timeline.finishFraction(at: now)
        let fogTime = timeline.diffusionTime(at: now) * 0.8
        let expansion = min(1, max(0, fogTime / 0.62))
        let front = timeline.head * Double(size.width)
        let height = Double(size.height)
        let centerY = height * 0.5 - 12.0
        let merge = 0.35 * easedOpening + 0.65 * AnimationConstants.ease((finish - 0.64) / 0.32)
        let thinning = 1.0 - AnimationConstants.ease((max(0, finish - 0.96) * 0.5 + fogTime) / 0.29)
        let joined = AnimationConstants.ease((elapsed * 3.4166667 - 0.25) / 1.8)
        let spread = 0.25 * expansion + 0.75 * expansion * expansion
        let headFade = 1.0 - AnimationConstants.ease((fogTime - 0.14) / 0.56)
        let pixelScale = Float(Double(max(1, size.height)) / Double(max(1, drawableSize.height)))

        var frame = CompressionAnimationUniforms()
        frame.viewport = SIMD4(Float(size.width), Float(size.height), Float(elapsed), Float(front))
        frame.phase = SIMD4(Float(opening), Float(finish), Float(fogTime), dark ? 1 : 0)
        frame.options = SIMD4(reducedMotion ? 1 : 0, 1.0, Float(cycleSeed), pixelScale)

        // Precompute fog uniforms once per frame.
        let ft = reducedMotion ? 0.0 : fogTime
        let advance = 1.65 * (0.4 * expansion + 0.6 * expansion * expansion)
        let edgeStrength = 1.4 * AnimationConstants.ease(expansion / 0.10) * (1.0 - AnimationConstants.ease((expansion - 0.65) / 0.35))
        let settled = max(0.0, ft - 0.62)
        let breathAmount = reducedMotion ? 0.0 : AnimationConstants.ease(settled / 0.7)
        let breathPhase = settled * .pi * 2.0 / 3.8
        frame.fogParams = SIMD4(Float(advance), Float(edgeStrength), Float(breathAmount), Float(breathPhase))

        // Precompute starburst ray directions/lengths/gains once per frame.
        let pulse = 0.82 + 0.18 * AnimationConstants.noise(motion * 0.8, 7.13 + cycleSeed * 11.0)
        let mergedSize = 1.68 * (0.55 + 0.45 * joined) * (1.0 + 3.2 * spread)
        let mergedScale = 2.2 * (1.0 + 0.65 * pulse)
        frame.starParams = SIMD4(Float(pulse), Float(mergedScale), Float(headFade), Float(joined))
        frame.headGeom = SIMD4(Float(front), Float(centerY), Float(mergedSize), Float(expansion))

        let spreadAmp = (0.035 + 0.52 * AnimationConstants.ease((elapsed * 1.2 - 1.5) / 3.5)) * (1.0 - 0.965 * merge)
        let seedPhase = cycleSeed * .pi * 2.0
        var fiberList = [FiberFrameData](repeating: FiberFrameData(), count: 6)
        for slot in 0..<6 {
            let delay = AnimationConstants.delays[slot]
            let born = AnimationConstants.ease((elapsed * 3.4166667 - delay) / 0.18)
            let lineFront = front - delay * 52.0 * (1.0 - easedOpening)
            let age = max(0.0, elapsed * 3.4166667 - delay)
            let headMerge = 0.55 + 0.45 * AnimationConstants.ease(age / (2.05 - delay))
            let laneScale = AnimationConstants.origins[slot] * (height / 280.0) * (1.0 - 0.32 * (1.0 - exp(-age / 1.7))) * (1.0 - merge)
            let waveSpeed1 = motion * AnimationConstants.waveRates[slot]
            let waveSpeed2 = motion * 1.18
            let qHead = 1.0 // at x = lineFront
            let waveHead = sin(lineFront / AnimationConstants.wavelengths[slot] - waveSpeed1 + AnimationConstants.phases[slot] + seedPhase * 0.35) * (AnimationConstants.amplitudes[slot] * 1.61)
                + sin(lineFront * AnimationConstants.invWaves2[slot] - waveSpeed2 + AnimationConstants.phases[slot] * 1.7 + seedPhase * 0.25) * (7.0 * 1.61)
            let headY = centerY + (laneScale + waveHead * spreadAmp) * (1.0 - AnimationConstants.ease(qHead) * headMerge)
            fiberList[slot] = FiberFrameData(
                geom: SIMD4(Float(lineFront), Float(born), Float(headY), Float(thinning * 1.45)),
                phase: SIMD4(Float(laneScale), Float(waveSpeed1), Float(waveSpeed2), Float(headMerge))
            )
        }
        frame.fibers = (fiberList[0], fiberList[1], fiberList[2], fiberList[3], fiberList[4], fiberList[5])

        var rayList = [StarRayData](repeating: StarRayData(), count: 7)
        for i in 0..<7 {
            let n = AnimationConstants.noise(motion * (0.6 + Double(i) * 0.037), Double(i) * 5.13 + cycleSeed * 5.0)
            let a = AnimationConstants.rayAngles[i]
                + (AnimationConstants.noise(motion * 0.47, Double(i) * 3.7 + 12.0 + cycleSeed * 7.0) - 0.5) * 0.32
                + (cycleSeed - 0.5) * 0.14
            let length = AnimationConstants.rayLengths[i] * (0.65 + 0.8 * n)
            let gain = 0.55 + 0.45 * n
            rayList[i] = StarRayData(dirLen: SIMD4(Float(cos(a)), Float(sin(a)), Float(length), Float(gain)))
        }
        frame.rays = (rayList[0], rayList[1], rayList[2], rayList[3], rayList[4], rayList[5], rayList[6])

        if let revealStart {
            let age = now - revealStart
            let duration = reducedMotion ? 0.2 : 1.35
            let progress = min(1, age / duration)
            let amount = 1 - pow(1 - progress, 3)
            previousPointerPoint = laggedPointerPoint
            let follow = 1 - exp(-dt / 0.085)
            laggedPointerPoint.x += (pointerPoint.x - laggedPointerPoint.x) * follow
            laggedPointerPoint.y += (pointerPoint.y - laggedPointerPoint.y) * follow
            let safeW = max(1.0, Double(size.width))
            let safeH = max(1.0, Double(size.height))
            frame.reveal = SIMD4(
                Float(Double(originPoint.x) / safeW),
                Float(Double(originPoint.y) / safeH),
                Float(amount),
                Float(age)
            )
            frame.cursor = SIMD4(
                Float(Double(laggedPointerPoint.x) / safeW),
                Float(Double(laggedPointerPoint.y) / safeH),
                Float(Double(previousPointerPoint.x) / safeW),
                Float(Double(previousPointerPoint.y) / safeH)
            )
            if age >= 0.18, blocksContent { blocksContent = false }
            if progress >= 1 { stop() }
        }
        return frame
    }

    private func updateLabels(at now: TimeInterval, force: Bool, dark: Bool = true) {
        guard let timeline else { return }
        let arrived = timeline.hasArrived(at: now)
        if isComplete != arrived { isComplete = arrived }
        // In light mode the paper surface is always bright; in dark mode wait until the
        // fog wave nears the panel center before switching text to dark ink.
        let bright = !dark || timeline.diffusionTime(at: now) >= 0.34
        if brightBackground != bright { brightBackground = bright }
        let nextCandidate = arrived ? 100 : min(99, Int(displayedFraction * 100))
        let elapsedSinceLabel = now - lastLabel
        let refreshNumber = lastLabel < 0
            || elapsedSinceLabel >= 0.14
            || (arrived && percent != 100)
            || (nextCandidate != percent && elapsedSinceLabel >= 0.09)
        if refreshNumber {
            lastLabel = now
            if percent != nextCandidate { percent = nextCandidate }
        }
        if force || refreshNumber {
            let nextDetail: String
            if arrived {
                nextDetail = snapshot.failed > 0
                    ? L10n.fmt("animation.status.finishedWithFailures", fallback: "处理结束 · 已处理 %lld 张 · %lld 个失败", snapshot.completed, snapshot.failed)
                    : L10n.fmt("animation.status.completed", fallback: "压缩完成 · 已处理 %lld 张", snapshot.completed)
            } else {
                nextDetail = L10n.fmt("animation.status.progress", fallback: "正在压缩 · 已处理 %lld / %lld 张", snapshot.completed, snapshot.total)
            }
            if detail != nextDetail { detail = nextDetail }
            let elapsed = now - timeline.startTime
            let messages = [
                L10n.tr("animation.hint.1", fallback: "正在移动像素"),
                L10n.tr("animation.hint.2", fallback: "给画面减点负担"),
                L10n.tr("animation.hint.3", fallback: "正在检查像素"),
                L10n.tr("animation.hint.4", fallback: "正在对比画面"),
            ]
            let nextHint = elapsed >= 3 && !arrived ? messages[Int((elapsed - 3) / 3) % messages.count] : ""
            if hint != nextHint { hint = nextHint }
        }
    }

    private func setHoldingAutoClose(_ active: Bool) {
        guard active != holdingAutoClose else { return }
        holdingAutoClose = active
        onActivity?(active)
    }
}

struct CompressionAnimationOverlay: View {
    let presentation: CompressionAnimationPresentation
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private let metalReadiness = CompressionMetalReadiness.shared

    private var inkColor: Color {
        presentation.brightBackground || colorScheme == .light
            ? Color(red: 0.071, green: 0.125, blue: 0.212) // #122036 deep ocean navy
            : Color.primary
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if !presentation.isRevealing {
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [
                                Color(red: 20.0 / 255.0, green: 27.0 / 255.0, blue: 42.0 / 255.0),
                                Color(red: 14.0 / 255.0, green: 18.0 / 255.0, blue: 29.0 / 255.0),
                            ]
                            : [
                                Color(red: 249.0 / 255.0, green: 251.0 / 255.0, blue: 255.0 / 255.0),
                                Color(red: 227.0 / 255.0, green: 236.0 / 255.0, blue: 246.0 / 255.0),
                            ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                if let resources = metalReadiness.resources {
                    CompressionMetalSurface(
                        presentation: presentation,
                        resources: resources,
                        dark: colorScheme == .dark,
                        reducedMotion: reducedMotion,
                        isRevealing: presentation.isRevealing
                    )
                } else if !metalReadiness.isSettled {
                    // Metal shader pipeline is compiling asynchronously; keep the matching
                    // gradient backdrop visible and advance progress/reveal smoothly.
                    Color.clear
                        .task {
                            CompressionMetalResources.warmUpInBackground()
                            while !Task.isCancelled && presentation.isVisible && !metalReadiness.isSettled {
                                _ = presentation.frame(
                                    size: geometry.size,
                                    drawableSize: geometry.size,
                                    dark: colorScheme == .dark,
                                    reducedMotion: reducedMotion
                                )
                                try? await Task.sleep(for: .milliseconds(16))
                            }
                        }
                } else {
                    // Metal can be unavailable in remote sessions. Progress and access remain usable.
                    (presentation.brightBackground || colorScheme == .light
                        ? Color(red: 0.88, green: 0.92, blue: 0.96)
                        : Color(nsColor: .windowBackgroundColor))
                        .opacity(presentation.isRevealing ? 0 : 1)
                        .animation(reducedMotion ? nil : .linear(duration: 0.24), value: presentation.isRevealing)
                        .task {
                            while !Task.isCancelled && presentation.isVisible {
                                _ = presentation.frame(
                                    size: geometry.size,
                                    drawableSize: geometry.size,
                                    dark: colorScheme == .dark,
                                    reducedMotion: true
                                )
                                try? await Task.sleep(for: .milliseconds(33))
                            }
                        }
                }
                let layoutHeight = presentation.revealAnchorHeight ?? geometry.size.height
                let overlayTextOpacity = presentation.isRevealing ? 0.0 : 1.0
                Text(presentation.hint)
                    .font(.system(size: 11))
                    .foregroundStyle(inkColor.opacity(0.62))
                    .position(x: geometry.size.width / 2, y: layoutHeight * 0.20)
                    .opacity(overlayTextOpacity)
                    .animation(reducedMotion ? nil : .linear(duration: 0.24), value: presentation.isRevealing)
                VStack(spacing: 7) {
                    CompressionProgressNumber(value: presentation.percent, size: presentation.isComplete ? 42 : 25)
                    Text(presentation.detail)
                        .font(.system(size: 11))
                }
                .foregroundStyle(inkColor)
                .position(x: geometry.size.width / 2, y: layoutHeight * (presentation.isComplete ? 0.5 : 0.77))
                .opacity(overlayTextOpacity)
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.55), value: presentation.isComplete)
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.22), value: presentation.brightBackground)
                .animation(reducedMotion ? nil : .linear(duration: 0.24), value: presentation.isRevealing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.fmt("animation.accessibility.label", fallback: "%lld%%，%@", presentation.percent, presentation.detail))
        .accessibilityAction(named: Text(L10n.tr("animation.accessibility.showResults", fallback: "显示结果"))) { presentation.reveal() }
    }
}

private struct CompressionProgressNumber: View {
    let value: Int
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach([100, 10, 1], id: \.self) { divisor in
                if value >= divisor || divisor == 1 {
                    Text("\(value / divisor % 10)")
                        .id(value / divisor % 10)
                        .transition(.asymmetric(
                            insertion: .modifier(active: DigitMotion(offset: 10, blur: 3, opacity: 0), identity: DigitMotion(offset: 0, blur: 0, opacity: 1)),
                            removal: .modifier(active: DigitMotion(offset: -10, blur: 3, opacity: 0), identity: DigitMotion(offset: 0, blur: 0, opacity: 1))
                        ))
                        .frame(width: size * 0.62)
                }
            }
            Text("%")
                .font(.system(size: size * 0.54, weight: .semibold, design: .rounded))
                .padding(.leading, 1)
        }
        .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
        .animation(reducedMotion ? nil : .easeOut(duration: 0.28), value: value)
    }

    private struct DigitMotion: ViewModifier {
        let offset: CGFloat
        let blur: CGFloat
        let opacity: Double
        func body(content: Content) -> some View {
            content.offset(y: offset).blur(radius: blur).opacity(opacity)
        }
    }
}

@Observable
@MainActor
final class CompressionMetalReadiness {
    static let shared = CompressionMetalReadiness()

    private(set) var resources: CompressionMetalResources?
    private(set) var isSettled = false

    func apply(_ resolved: CompressionMetalResources?) {
        resources = resolved
        isSettled = true
    }
}

final class CompressionMetalResources: @unchecked Sendable {
    private enum LoadState {
        case idle
        case loading
        case ready(CompressionMetalResources)
        case failed
    }

    private static let lock = NSLock()
    private static var state: LoadState = .idle
    private static var waiters: [@MainActor (CompressionMetalResources?) -> Void] = []

    static var readyInstance: CompressionMetalResources? {
        lock.lock()
        defer { lock.unlock() }
        if case let .ready(resources) = state {
            return resources
        }
        return nil
    }

    static func warmUpInBackground() {
        loadAsync(completion: nil)
    }

    static func loadAsync(completion: (@MainActor (CompressionMetalResources?) -> Void)? = nil) {
        lock.lock()
        switch state {
        case let .ready(resources):
            lock.unlock()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if !CompressionMetalReadiness.shared.isSettled {
                        CompressionMetalReadiness.shared.apply(resources)
                    }
                    completion?(resources)
                }
            }
            return
        case .failed:
            lock.unlock()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if !CompressionMetalReadiness.shared.isSettled {
                        CompressionMetalReadiness.shared.apply(nil)
                    }
                    completion?(nil)
                }
            }
            return
        case .loading:
            if let completion {
                waiters.append(completion)
            }
            lock.unlock()
            return
        case .idle:
            state = .loading
            if let completion {
                waiters.append(completion)
            }
            lock.unlock()
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let built = try? CompressionMetalResources()
            lock.lock()
            state = built.map { .ready($0) } ?? .failed
            let pending = waiters
            waiters.removeAll()
            lock.unlock()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    CompressionMetalReadiness.shared.apply(built)
                    for callback in pending {
                        callback(built)
                    }
                }
            }
        }
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let url = Bundle.main.url(forResource: "CompressionAnimation", withExtension: "metal") else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "compressionVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "compressionFragment")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }
}

private struct CompressionMetalSurface: NSViewRepresentable {
    let presentation: CompressionAnimationPresentation
    let resources: CompressionMetalResources
    let dark: Bool
    let reducedMotion: Bool
    let isRevealing: Bool

    func makeNSView(context: Context) -> CompressionMetalView {
        CompressionMetalView(presentation: presentation, resources: resources)
    }

    func updateNSView(_ view: CompressionMetalView, context: Context) {
        let appearanceChanged = view.dark != dark || view.reducedMotion != reducedMotion || view.isRevealing != isRevealing
        view.dark = dark
        view.reducedMotion = reducedMotion
        view.isRevealing = isRevealing
        view.refreshPlayback(forceRedraw: appearanceChanged)
    }

    static func dismantleNSView(_ view: CompressionMetalView, coordinator: ()) {
        view.isPaused = true
        view.delegate = nil
        view.releaseDrawables()
    }
}

@MainActor
private final class CompressionMetalView: MTKView, MTKViewDelegate {
    let presentation: CompressionAnimationPresentation
    var dark = true
    var reducedMotion = false
    var isRevealing = false
    private let resources: CompressionMetalResources
    private let inFlight = DispatchSemaphore(value: 2)
    private var occlusionObserver: NSObjectProtocol?
    private weak var observedWindow: NSWindow?

    init(presentation: CompressionAnimationPresentation, resources: CompressionMetalResources) {
        self.presentation = presentation
        self.resources = resources
        super.init(frame: .zero, device: resources.device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        framebufferOnly = true
        depthStencilPixelFormat = .invalid
        layer?.isOpaque = false
        delegate = self
        isPaused = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Use init(presentation:)") }

    deinit {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if observedWindow !== window {
            if let occlusionObserver {
                NotificationCenter.default.removeObserver(occlusionObserver)
                self.occlusionObserver = nil
            }
            observedWindow = window
            if let window {
                occlusionObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.refreshPlayback()
                    }
                }
            }
        }
        refreshPlayback(forceRedraw: true)
    }

    func refreshPlayback(forceRedraw: Bool = false) {
        let isVisibleWindow = window?.occlusionState.contains(.visible) == true
        let isStaticSettled = reducedMotion && presentation.isSettledStatic && !isRevealing
        let frameRate = reducedMotion ? 15 : presentation.isBreathingOnly ? 20 : 60
        if preferredFramesPerSecond != frameRate { preferredFramesPerSecond = frameRate }
        let paused = window == nil || !isVisibleWindow || !presentation.isVisible || isStaticSettled
        if isPaused != paused { isPaused = paused }
        if forceRedraw, isVisibleWindow, presentation.isVisible, bounds.width > 0, bounds.height > 0 {
            draw()
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if reducedMotion && presentation.isSettledStatic {
            refreshPlayback(forceRedraw: true)
        }
    }

    func draw(in view: MTKView) {
        guard inFlight.wait(timeout: .now()) == .success else { return }
        var uniforms = presentation.frame(
            size: bounds.size,
            drawableSize: drawableSize,
            dark: dark,
            reducedMotion: reducedMotion
        )
        guard let descriptor = currentRenderPassDescriptor, let drawable = currentDrawable,
              let command = resources.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else {
            inFlight.signal()
            return
        }
        encoder.setRenderPipelineState(resources.pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CompressionAnimationUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.commit()
        refreshPlayback()
    }
}

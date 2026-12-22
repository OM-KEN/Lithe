import AppKit
import MetalKit
import Observation
import SwiftUI

private struct CompressionAnimationUniforms {
    var viewport = SIMD4<Float>(repeating: 0)
    var phase = SIMD4<Float>(repeating: 0)
    var reveal = SIMD4<Float>(0.5, 0.5, 0, -1)
    var cursor = SIMD4<Float>(0.5, 0.5, 0.5, 0.5)
    var options = SIMD4<Float>(0, 1, 0, 0)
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
    private(set) var brightBackground = false
    private(set) var textOpacity = 1.0
    @ObservationIgnored private var snapshot = CompressionProgress()
    @ObservationIgnored private var timeline: CompressionAnimationTimeline?
    @ObservationIgnored private var lastFrame = 0.0
    @ObservationIgnored private var lastLabel = -1.0
    @ObservationIgnored private var displayedFraction = 0.0
    @ObservationIgnored private var revealStart: TimeInterval?
    @ObservationIgnored private var origin = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private var pointer = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private var laggedPointer = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private var previousPointer = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private var holdingAutoClose = false
    @ObservationIgnored private var onActivity: ((Bool) -> Void)?

    func update(_ progress: CompressionProgress, onActivity: @escaping (Bool) -> Void) {
        self.onActivity = onActivity
        guard let cycleID = progress.cycleID, progress.total > 0 else { return }
        // Finish the one-time shader setup before starting the visible opening clock.
        _ = CompressionMetalResources.shared
        let now = CACurrentMediaTime()
        if cycleID != snapshot.cycleID {
            timeline = CompressionAnimationTimeline(startTime: now)
            lastFrame = now
            lastLabel = -1
            displayedFraction = 0
            revealStart = nil
            isVisible = true
            blocksContent = true
            isComplete = false
            brightBackground = false
            textOpacity = 1
            percent = 0
            hint = ""
            setHoldingAutoClose(true)
        }
        snapshot = progress
        timeline?.update(progress, at: now)
        updateLabels(at: now, force: true)
    }

    func pointerMoved(to point: CGPoint, in size: CGSize) {
        pointer = CGPoint(
            x: min(1, max(0, point.x / max(1, size.width))),
            y: min(1, max(0, point.y / max(1, size.height)))
        )
        reveal()
    }

    func reveal() {
        guard isVisible, revealStart == nil else { return }
        origin = pointer
        laggedPointer = pointer
        previousPointer = pointer
        revealStart = CACurrentMediaTime()
    }

    func stop() {
        isVisible = false
        blocksContent = false
        setHoldingAutoClose(false)
    }

    fileprivate var isBreathingOnly: Bool {
        revealStart == nil && timeline?.endingIsComplete(at: CACurrentMediaTime()) == true
    }

    fileprivate func frame(size: CGSize, dark: Bool, reducedMotion: Bool) -> CompressionAnimationUniforms {
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - lastFrame))
        lastFrame = now
        timeline?.advance(to: now)
        guard let timeline else { return CompressionAnimationUniforms() }
        displayedFraction += (snapshot.fraction - displayedFraction) * (1 - exp(-dt / 0.22))
        updateLabels(at: now, force: false)
        if timeline.endingIsComplete(at: now) {
            setHoldingAutoClose(false)
            if snapshot.failed > 0 { reveal() }
        }
        let elapsed = now - timeline.startTime
        var frame = CompressionAnimationUniforms()
        frame.viewport = SIMD4(Float(size.width), Float(size.height), Float(elapsed), Float(timeline.head))
        frame.phase = SIMD4(
            Float(min(1, elapsed / CompressionAnimationTimeline.openingDuration)),
            Float(timeline.finishFraction(at: now)),
            Float(timeline.diffusionTime(at: now) * 0.8), dark ? 1 : 0
        )
        frame.options = SIMD4(reducedMotion ? 1 : 0, Float(min(1, elapsed / 0.15)), 0, 0)
        if let revealStart {
            let age = now - revealStart, duration = reducedMotion ? 0.2 : 1.35
            let progress = min(1, age / duration), amount = 1 - pow(1 - progress, 3)
            previousPointer = laggedPointer
            let follow = 1 - exp(-dt / 0.085)
            laggedPointer.x += (pointer.x - laggedPointer.x) * follow
            laggedPointer.y += (pointer.y - laggedPointer.y) * follow
            frame.reveal = SIMD4(Float(origin.x), Float(origin.y), Float(amount), Float(age))
            frame.cursor = SIMD4(Float(laggedPointer.x), Float(laggedPointer.y), Float(previousPointer.x), Float(previousPointer.y))
            textOpacity = max(0, 1 - age / 0.24)
            if age >= 0.18 { blocksContent = false }
            if progress >= 1 { stop() }
        }
        return frame
    }

    private func updateLabels(at now: TimeInterval, force: Bool) {
        guard let timeline else { return }
        let arrived = timeline.hasArrived(at: now)
        if isComplete != arrived { isComplete = arrived }
        let bright = timeline.diffusionTime(at: now) >= 0.23
        if brightBackground != bright { brightBackground = bright }
        let refreshNumber = lastLabel < 0 || now - lastLabel >= 0.5 || (arrived && percent != 100)
        if refreshNumber {
            lastLabel = now
            percent = arrived ? 100 : min(99, Int(displayedFraction * 100))
        }
        if force || refreshNumber {
            if arrived {
                detail = snapshot.failed > 0
                    ? "处理结束 · 已处理 \(snapshot.completed) 张 · \(snapshot.failed) 个失败"
                    : "压缩完成 · 已处理 \(snapshot.completed) 张"
            } else {
                detail = "正在压缩 · 已处理 \(snapshot.completed) / \(snapshot.total) 张"
            }
            let elapsed = now - timeline.startTime
            let messages = ["正在移动像素", "给画面减点负担", "正在检查像素", "正在对比画面"]
            hint = elapsed >= 3 && !arrived ? messages[Int((elapsed - 3) / 3) % messages.count] : ""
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

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if CompressionMetalResources.shared != nil {
                    CompressionMetalSurface(presentation: presentation, dark: colorScheme == .dark, reducedMotion: reducedMotion)
                } else {
                    // Metal can be unavailable in remote sessions. Progress and access remain usable.
                    (presentation.brightBackground
                        ? Color(red: 0.80, green: 0.85, blue: 0.90)
                        : Color(nsColor: .windowBackgroundColor))
                        .opacity(presentation.textOpacity)
                        .task {
                            while !Task.isCancelled && presentation.isVisible {
                                _ = presentation.frame(size: geometry.size, dark: colorScheme == .dark, reducedMotion: true)
                                try? await Task.sleep(for: .milliseconds(33))
                            }
                        }
                }
                Text(presentation.hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .position(x: geometry.size.width / 2, y: geometry.size.height * 0.20)
                    .opacity(presentation.textOpacity)
                VStack(spacing: 7) {
                    CompressionProgressNumber(value: presentation.percent, size: presentation.isComplete ? 42 : 25)
                    Text(presentation.detail)
                        .font(.system(size: 11))
                }
                .foregroundStyle(presentation.brightBackground ? Color(red: 0.078, green: 0.133, blue: 0.22) : Color.primary)
                .position(x: geometry.size.width / 2, y: geometry.size.height * (presentation.isComplete ? 0.5 : 0.77))
                .opacity(presentation.textOpacity)
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.55), value: presentation.isComplete)
                .animation(reducedMotion ? nil : .easeInOut(duration: 0.2), value: presentation.brightBackground)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(presentation.percent)%，\(presentation.detail)")
        .accessibilityAction(named: Text("显示结果")) { presentation.reveal() }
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

final class CompressionMetalResources: @unchecked Sendable {
    private static let lock = NSLock()
    private static var initialized = false
    private static var cached: CompressionMetalResources?

    static var shared: CompressionMetalResources? {
        lock.lock()
        defer { lock.unlock() }
        if !initialized {
            cached = try? CompressionMetalResources()
            initialized = true
        }
        return cached
    }

    static func warmUpInBackground() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.shared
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
    let dark: Bool
    let reducedMotion: Bool

    func makeNSView(context: Context) -> CompressionMetalView {
        CompressionMetalView(presentation: presentation)
    }

    func updateNSView(_ view: CompressionMetalView, context: Context) {
        view.dark = dark
        view.reducedMotion = reducedMotion
        view.refreshPlayback()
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
    private let resources: CompressionMetalResources
    private let inFlight = DispatchSemaphore(value: 2)

    init(presentation: CompressionAnimationPresentation) {
        self.presentation = presentation
        resources = CompressionMetalResources.shared!
        super.init(frame: .zero, device: resources.device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        framebufferOnly = true
        depthStencilPixelFormat = .invalid
        layer?.isOpaque = false
        delegate = self
        isPaused = true
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Use init(presentation:)") }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshPlayback()
    }

    @objc private func visibilityChanged() { refreshPlayback() }

    func refreshPlayback() {
        let frameRate = reducedMotion ? 15 : presentation.isBreathingOnly ? 30 : 60
        if preferredFramesPerSecond != frameRate { preferredFramesPerSecond = frameRate }
        let paused = window == nil || window?.occlusionState.contains(.visible) != true || !presentation.isVisible
        if isPaused != paused { isPaused = paused }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        guard inFlight.wait(timeout: .now()) == .success else { return }
        var uniforms = presentation.frame(size: bounds.size, dark: dark, reducedMotion: reducedMotion)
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

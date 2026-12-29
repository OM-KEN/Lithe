import AppKit
import Observation
import SwiftUI

enum SwissOptics {
    // MARK: - Adaptive Neutral Chassis Tint & Surfaces
    static let chassisGlaze = adaptive(
        light: NSColor(srgbRed: 0.925, green: 0.937, blue: 0.953, alpha: 0.42),
        dark: NSColor(srgbRed: 0.075, green: 0.086, blue: 0.110, alpha: 0.56)
    )
    static let chassisRaised = adaptive(
        light: NSColor(srgbRed: 0.965, green: 0.969, blue: 0.976, alpha: 1.0),
        dark: NSColor(srgbRed: 0.102, green: 0.118, blue: 0.149, alpha: 1.0)
    )
    static let recess = adaptive(
        light: NSColor(srgbRed: 0.886, green: 0.902, blue: 0.925, alpha: 1.0),
        dark: NSColor(srgbRed: 0.047, green: 0.059, blue: 0.078, alpha: 1.0)
    )
    static let statusVeil = adaptive(
        light: NSColor(srgbRed: 0.886, green: 0.902, blue: 0.925, alpha: 0.80),
        dark: NSColor(srgbRed: 0.047, green: 0.059, blue: 0.078, alpha: 0.78)
    )
    static let lightHairline = Color(
        nsColor: NSColor(srgbRed: 0.067, green: 0.082, blue: 0.114, alpha: 0.12)
    )
    static let darkHairline = Color(
        nsColor: NSColor(white: 1.0, alpha: 0.11)
    )
    static let hairline = adaptive(
        light: NSColor(srgbRed: 0.067, green: 0.082, blue: 0.114, alpha: 0.12),
        dark: NSColor(white: 1.0, alpha: 0.11)
    )

    // MARK: - Ink Hierarchy
    static let ink = adaptive(
        light: NSColor(srgbRed: 0.067, green: 0.082, blue: 0.114, alpha: 1.0),
        dark: NSColor(srgbRed: 0.933, green: 0.949, blue: 0.965, alpha: 1.0)
    )
    static let inkSecondary = adaptive(
        light: NSColor(srgbRed: 0.067, green: 0.082, blue: 0.114, alpha: 0.72),
        dark: NSColor(srgbRed: 0.933, green: 0.949, blue: 0.965, alpha: 0.70)
    )
    static let inkTertiary = adaptive(
        light: NSColor(srgbRed: 0.067, green: 0.082, blue: 0.114, alpha: 0.56),
        dark: NSColor(srgbRed: 0.933, green: 0.949, blue: 0.965, alpha: 0.56)
    )

    // MARK: - Restrained Signal Palette
    static let accent = adaptive(
        light: NSColor(srgbRed: 0.000, green: 0.525, blue: 0.839, alpha: 1.0),
        dark: NSColor(srgbRed: 0.110, green: 0.690, blue: 0.965, alpha: 1.0)
    )
    static let accentHoverInk = adaptive(
        light: NSColor(srgbRed: 0.000, green: 0.357, blue: 0.588, alpha: 1.0),
        dark: NSColor(srgbRed: 0.918, green: 0.973, blue: 1.000, alpha: 1.0)
    )
    static let accentSoft = adaptive(
        light: NSColor(srgbRed: 0.000, green: 0.525, blue: 0.839, alpha: 0.10),
        dark: NSColor(srgbRed: 0.110, green: 0.690, blue: 0.965, alpha: 0.14)
    )
    static let accentSoftHover = adaptive(
        light: NSColor(srgbRed: 0.000, green: 0.525, blue: 0.839, alpha: 0.16),
        dark: NSColor(srgbRed: 0.110, green: 0.690, blue: 0.965, alpha: 0.22)
    )
    static let accentBorder = adaptive(
        light: NSColor(srgbRed: 0.000, green: 0.525, blue: 0.839, alpha: 0.38),
        dark: NSColor(srgbRed: 0.110, green: 0.690, blue: 0.965, alpha: 0.44)
    )

    static let amber = adaptive(
        light: NSColor(srgbRed: 0.831, green: 0.384, blue: 0.000, alpha: 1.0),
        dark: NSColor(srgbRed: 1.000, green: 0.580, blue: 0.212, alpha: 1.0)
    )
    static let amberSoft = adaptive(
        light: NSColor(srgbRed: 0.831, green: 0.384, blue: 0.000, alpha: 0.10),
        dark: NSColor(srgbRed: 1.000, green: 0.580, blue: 0.212, alpha: 0.14)
    )
    static let amberActive = adaptive(
        light: NSColor(srgbRed: 0.831, green: 0.384, blue: 0.000, alpha: 0.18),
        dark: NSColor(srgbRed: 1.000, green: 0.580, blue: 0.212, alpha: 0.24)
    )
    static let amberBorder = adaptive(
        light: NSColor(srgbRed: 0.831, green: 0.384, blue: 0.000, alpha: 0.34),
        dark: NSColor(srgbRed: 1.000, green: 0.580, blue: 0.212, alpha: 0.40)
    )

    static let green = adaptive(
        light: NSColor(srgbRed: 0.039, green: 0.553, blue: 0.357, alpha: 1.0),
        dark: NSColor(srgbRed: 0.176, green: 0.831, blue: 0.627, alpha: 1.0)
    )

    // MARK: - Helpers
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }

    static func monoFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Matches the rounded numeric typeface used by `CompressionProgressNumber` in the animation overlay.
    static func animationNumberFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static func remainingRatio(originalBytes: Int64, resultBytes: Int64?) -> Double {
        guard originalBytes > 0, let resultBytes, resultBytes > 0 else { return 1.0 }
        return min(1.0, max(0.03, Double(resultBytes) / Double(originalBytes)))
    }
}

// MARK: - System Glass Press-Drag Specular Highlight (borderless, neutral pearlescent light)

@Observable
@MainActor
final class SwissPointerTracker {
    var location: CGPoint?
}

struct SwissCursorGlint: View {
    let pointerTracker: SwissPointerTracker
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastLocation: CGPoint?

    /// Smooth C2-continuous bell curve stops (zero slope at both center and outer edge)
    /// so the radial falloff stays wide, soft, and free of visible rings or banding.
    static func smoothStops(peakOpacity: Double, decay: Double) -> [Gradient.Stop] {
        let locations: [Double] = [
            0.00, 0.08, 0.16, 0.24, 0.32, 0.42, 0.52, 0.62, 0.72, 0.82, 0.90, 0.96, 1.00,
        ]
        return locations.map { t in
            let oneMinusT2 = max(0.0, 1.0 - t * t)
            let weight = oneMinusT2 * oneMinusT2 * exp(-decay * t * t)
            return Gradient.Stop(
                color: Color.white.opacity(peakOpacity * weight),
                location: t
            )
        }
    }

    static let darkGlintStops = smoothStops(peakOpacity: 0.142, decay: 2.2)
    static let lightGlintStops = smoothStops(peakOpacity: 1.0, decay: 2.35)
    static let darkSelectionStops = smoothStops(peakOpacity: 0.15, decay: 2.35)
    static let lightSelectionStops = smoothStops(peakOpacity: 0.78, decay: 2.35)

    var body: some View {
        let pointerLocation = pointerTracker.location
        GeometryReader { geometry in
            let isActive = !reduceMotion && pointerLocation != nil
            let anchor = pointerLocation ?? lastLocation ?? CGPoint(
                x: geometry.size.width * 0.5,
                y: geometry.size.height * 0.5
            )
            if !reduceMotion, geometry.size.width > 0, geometry.size.height > 0 {
                let unit = UnitPoint(x: anchor.x / geometry.size.width, y: anchor.y / geometry.size.height)
                let radius = max(218, max(geometry.size.width, geometry.size.height) * 0.66)
                RadialGradient(
                    stops: colorScheme == .dark ? Self.darkGlintStops : Self.lightGlintStops,
                    center: unit,
                    startRadius: 0,
                    endRadius: radius
                )
                .opacity(isActive ? 1.0 : 0.0)
                .animation(.easeOut(duration: isActive ? 0.14 : 0.28), value: isActive)
                .onChange(of: pointerLocation) { _, newValue in
                    if let newValue { lastLocation = newValue }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Soft Wide Tilted Highlight Sweep Directly Over Original Thumbnail

struct SwissHorizontalScanSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travel: CGFloat = -1.80

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            if reduceMotion {
                LinearGradient(
                    stops: [
                        .init(color: SwissOptics.accent.opacity(0.44), location: 0.0),
                        .init(color: .clear, location: 0.65),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                ZStack {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.00),
                            .init(color: SwissOptics.accent.opacity(0.06), location: 0.08),
                            .init(color: SwissOptics.accent.opacity(0.14), location: 0.14),
                            .init(color: Color.white.opacity(0.24), location: 0.23),
                            .init(color: Color.white.opacity(0.48), location: 0.34),
                            .init(color: Color.white.opacity(0.68), location: 0.43),
                            .init(color: Color.white.opacity(0.76), location: 0.50),
                            .init(color: Color.white.opacity(0.68), location: 0.57),
                            .init(color: Color.white.opacity(0.48), location: 0.66),
                            .init(color: Color.white.opacity(0.24), location: 0.77),
                            .init(color: SwissOptics.accent.opacity(0.14), location: 0.86),
                            .init(color: SwissOptics.accent.opacity(0.06), location: 0.92),
                            .init(color: .clear, location: 1.00),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w * 2.35, height: h * 2.2)
                    .rotationEffect(.degrees(18))
                    .offset(x: travel * w, y: 0)
                }
                .frame(width: w, height: h)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.95).repeatForever(autoreverses: false)) {
                        travel = 1.80
                    }
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Finder-Style Solid Selection Tile with Clipped Cursor Light Boost

struct SwissSelectionTile: View {
    var cornerRadius: CGFloat = 15
    let pointerTracker: SwissPointerTracker
    let coordinateSpaceName: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastLocalLocation: CGPoint?

    var body: some View {
        let pointerLocation = pointerTracker.location
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { geometry in
            let tileFrame = geometry.frame(in: .named(coordinateSpaceName))
            let localPointer = pointerLocation.map {
                CGPoint(x: $0.x - tileFrame.minX, y: $0.y - tileFrame.minY)
            }
            let isActive = !reduceMotion && localPointer != nil
            let anchor = localPointer ?? lastLocalLocation ?? CGPoint(
                x: geometry.size.width * 0.5,
                y: geometry.size.height * 0.5
            )

            ZStack {
                // Clean solid Finder-style selection plate
                shape.fill(
                    colorScheme == .dark
                        ? Color(nsColor: NSColor(srgbRed: 0.60, green: 0.75, blue: 0.92, alpha: 0.16))
                        : Color(nsColor: NSColor(srgbRed: 0.08, green: 0.26, blue: 0.46, alpha: 0.23))
                )

                // Extra cursor glint stacked inside the selected block (strictly clipped to block)
                if !reduceMotion, geometry.size.width > 0, geometry.size.height > 0 {
                    let unit = UnitPoint(
                        x: anchor.x / geometry.size.width,
                        y: anchor.y / geometry.size.height
                    )
                    RadialGradient(
                        stops: colorScheme == .dark
                            ? SwissCursorGlint.darkSelectionStops
                            : SwissCursorGlint.lightSelectionStops,
                        center: unit,
                        startRadius: 0,
                        endRadius: 165
                    )
                    .opacity(isActive ? 1.0 : 0.0)
                    .animation(.easeOut(duration: isActive ? 0.14 : 0.28), value: isActive)
                    .onChange(of: localPointer) { _, newValue in
                        if let newValue { lastLocalLocation = newValue }
                    }
                }
            }
            .clipShape(shape)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Optical Tick Rule (paired with native Slider)

struct SwissDialTicks: View {
    let tickCount: Int

    var body: some View {
        Canvas { context, size in
            guard tickCount > 1, size.width > 1 else { return }
            let step = (size.width - 1) / CGFloat(tickCount - 1)
            let tickColor = SwissOptics.inkTertiary
            for index in 0..<tickCount {
                let x = CGFloat(index) * step
                let isEnd = index == 0 || index == tickCount - 1
                let rect = CGRect(x: x, y: isEnd ? 0 : 1, width: 1, height: isEnd ? 5 : 4)
                context.fill(Path(rect), with: .color(tickColor.opacity(isEnd ? 0.85 : 0.58)))
            }
        }
        .frame(height: 5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Reusable Native-Backed Bottom Dock Action ButtonStyle

enum SwissDockVariant {
    case primary
    case neutral
    case danger
}

struct SwissDockActionButtonStyle: ButtonStyle {
    let variant: SwissDockVariant
    var isActive: Bool = false
    var badgeCount: Int? = nil

    func makeBody(configuration: Configuration) -> some View {
        SwissDockActionBody(
            configuration: configuration,
            variant: variant,
            isActive: isActive,
            badgeCount: badgeCount
        )
    }
}

private struct SwissDockActionBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: SwissDockVariant
    let isActive: Bool
    let badgeCount: Int?

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var activeHover: Bool { isEnabled && isHovered }
    private var activePress: Bool { isEnabled && configuration.isPressed }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(backgroundColor)

            if activePress {
                LinearGradient(
                    colors: [
                        Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12),
                        .clear,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            // Top indicator line is reserved strictly for genuinely active/selected states (not emphasized actions).
            if isActive {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(SwissOptics.accent)
                        .frame(height: 1.5)
                    Spacer(minLength: 0)
                }
            }

            configuration.label
                .foregroundStyle(foregroundColor)
                .scaleEffect(activePress ? 0.96 : 1.0)
                .animation(.easeOut(duration: 0.10), value: activePress)
        }
        .overlay(alignment: .topTrailing) {
            if let badgeCount, badgeCount > 0, isEnabled {
                Text("\(badgeCount)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 17)
                    .swissNativeGlassCapsule()
                    .padding(.top, 5)
                    .padding(.trailing, 6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1.0 : 0.38)
        .animation(.easeOut(duration: 0.14), value: activeHover)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return activePress ? .white : (activeHover ? SwissOptics.accentHoverInk : SwissOptics.accent)
        }
        switch variant {
        case .primary:
            return activePress ? .white : (activeHover ? SwissOptics.accentHoverInk : SwissOptics.accent)
        case .neutral:
            return activeHover || activePress ? SwissOptics.ink : SwissOptics.inkSecondary
        case .danger:
            return SwissOptics.amber
        }
    }

    private var backgroundColor: Color {
        if isActive {
            if activePress { return SwissOptics.accent }
            if activeHover { return SwissOptics.accentSoftHover }
            return SwissOptics.accentSoft
        }
        switch variant {
        case .primary:
            if activePress { return SwissOptics.accent }
            if activeHover { return SwissOptics.accentSoft }
            return .clear
        case .neutral:
            if activePress {
                return colorScheme == .dark
                    ? Color.white.opacity(0.115)
                    : Color(red: 0.067, green: 0.082, blue: 0.114).opacity(0.10)
            }
            if activeHover {
                return colorScheme == .dark
                    ? Color.white.opacity(0.065)
                    : Color(red: 0.067, green: 0.082, blue: 0.114).opacity(0.055)
            }
            return .clear
        case .danger:
            if activePress { return SwissOptics.amberActive }
            if activeHover { return SwissOptics.amberSoft }
            return .clear
        }
    }
}

extension View {
    @ViewBuilder
    func swissNativeGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self.background(.regularMaterial, in: Capsule())
        }
        #else
        self.background(.regularMaterial, in: Capsule())
        #endif
    }
}

struct LitheMenuIconView: View {
    var pointSize: CGFloat = 34

    var body: some View {
        if let image = LitheMenuIconLoader.templateImage {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: pointSize, height: pointSize)
        } else {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: pointSize * 0.82, weight: .light))
        }
    }
}

private enum LitheMenuIconLoader {
    static let templateImage: NSImage? = loadTemplateImage()

    private static func loadTemplateImage() -> NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "LitheMenuIcon", withExtension: "pdf"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("FinderSyncExtension/LitheMenuIcon.pdf"),
        ]
        for case let url? in candidates {
            guard FileManager.default.fileExists(atPath: url.path),
                  let image = NSImage(contentsOf: url) else {
                continue
            }
            image.isTemplate = true
            return image
        }
        return nil
    }
}

struct LitheLogoMarkView: View {
    var pointSize: CGFloat = 32
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let image = LitheLogoMarkLoader.markImage(maxExtent: pointSize) {
            Image(nsImage: image)
                .interpolation(.high)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.30 : 0.16),
                    radius: 2,
                    y: 1
                )
        } else {
            LitheAppIconView()
                .scaledToFit()
        }
    }
}

enum LitheLogoMarkLoader {
    private static let lock = NSLock()
    private static var cachedMarks: [Int: NSImage] = [:]
    private static let sourceCGImage: CGImage? = loadTrimmedCGImage()

    static func warmUpInBackground(pointSizes: [CGFloat] = [32]) {
        DispatchQueue.global(qos: .utility).async {
            for size in pointSizes {
                _ = markImage(maxExtent: size)
            }
        }
    }

    static func markImage(maxExtent: CGFloat) -> NSImage? {
        let key = max(1, Int(maxExtent.rounded()))
        lock.lock()
        if let cached = cachedMarks[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let source = sourceCGImage,
              let rendered = makeMultiScaleImage(from: source, maxExtent: CGFloat(key)) else {
            return nil
        }

        lock.lock()
        cachedMarks[key] = rendered
        lock.unlock()
        return rendered
    }

    private static func makeMultiScaleImage(from source: CGImage, maxExtent: CGFloat) -> NSImage? {
        let srcW = CGFloat(source.width)
        let srcH = CGFloat(source.height)
        guard srcW > 0, srcH > 0, maxExtent > 0 else { return nil }

        let scale = maxExtent / max(srcW, srcH)
        let contentWidth = max(1, (srcW * scale).rounded())
        let contentHeight = max(1, (srcH * scale).rounded())
        // Add 1pt transparent margin around the target bitmap so outer anti-aliasing
        // stays intact without shrinking the visible motif below `maxExtent`.
        let edgePadding: CGFloat = 1
        let logicalSize = NSSize(
            width: contentWidth + edgePadding * 2,
            height: contentHeight + edgePadding * 2
        )

        let image = NSImage(size: logicalSize)
        var addedRep = false
        for backingScale in [1, 2, 3] {
            let pixelWidth = Int(logicalSize.width) * backingScale
            let pixelHeight = Int(logicalSize.height) * backingScale
            let drawRect = CGRect(
                x: edgePadding * CGFloat(backingScale),
                y: edgePadding * CGFloat(backingScale),
                width: contentWidth * CGFloat(backingScale),
                height: contentHeight * CGFloat(backingScale)
            )
            guard let rep = resampleRepresentation(
                from: source,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                drawRect: drawRect,
                logicalSize: logicalSize
            ) else { continue }
            image.addRepresentation(rep)
            addedRep = true
        }
        return addedRep ? image : nil
    }

    private static func resampleRepresentation(
        from source: CGImage,
        pixelWidth: Int,
        pixelHeight: Int,
        drawRect: CGRect,
        logicalSize: NSSize
    ) -> NSBitmapImageRep? {
        guard pixelWidth > 0, pixelHeight > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: pixelWidth,
                  pixelsHigh: pixelHeight,
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bitmapFormat: [],
                  bytesPerRow: pixelWidth * 4,
                  bitsPerPixel: 32
              ),
              let context = CGContext(
                  data: rep.bitmapData,
                  width: pixelWidth,
                  height: pixelHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: rep.bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.interpolationQuality = .high
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.draw(source, in: drawRect)
        rep.size = logicalSize
        return rep
    }

    private static func loadTrimmedCGImage() -> CGImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "LitheLogoMark", withExtension: "png"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("AppIcon.icon/Assets/motif.png"),
        ]
        for case let url? in candidates {
            guard FileManager.default.fileExists(atPath: url.path),
                  let image = NSImage(contentsOf: url),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }
            return trimTransparentPadding(from: cgImage) ?? cgImage
        }
        return nil
    }

    private static func trimTransparentPadding(from image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for y in 0 ..< height {
                let rowStart = y * bytesPerRow
                var rowLeft = 0
                while rowLeft < width, base[rowStart + rowLeft * 4 + 3] <= 8 {
                    rowLeft += 1
                }
                guard rowLeft < width else { continue }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
                if rowLeft < minX { minX = rowLeft }
                var rowRight = width - 1
                while rowRight > rowLeft, base[rowStart + rowRight * 4 + 3] <= 8 {
                    rowRight -= 1
                }
                if rowRight > maxX { maxX = rowRight }
            }
        }
        guard minX <= maxX, minY <= maxY else { return nil }
        let rect = CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
        return image.cropping(to: rect)
    }
}

struct LitheAppIconView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let cgImage = resolvedAppIconCGImage {
            Image(decorative: cgImage, scale: 2)
                .resizable()
                .interpolation(.high)
        } else {
            Image(nsImage: resolvedAppIconNSImage)
                .resizable()
                .interpolation(.high)
        }
    }

    private var resolvedAppIconNSImage: NSImage {
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app" {
            return NSImage(named: NSImage.applicationIconName)
                ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        }
        return NSApp?.applicationIconImage
            ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    private var resolvedAppIconCGImage: CGImage? {
        let icon = resolvedAppIconNSImage
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        var result: CGImage?
        let resolve = {
            var rect = NSRect(x: 0, y: 0, width: 256, height: 256)
            result = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(resolve)
        } else {
            resolve()
        }
        return result
    }
}

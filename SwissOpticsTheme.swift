import AppKit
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

struct SwissCursorGlint: View {
    let pointerLocation: CGPoint?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastLocation: CGPoint?

    var body: some View {
        GeometryReader { geometry in
            let isActive = !reduceMotion && pointerLocation != nil
            let anchor = pointerLocation ?? lastLocation ?? CGPoint(
                x: geometry.size.width * 0.5,
                y: geometry.size.height * 0.5
            )
            if !reduceMotion, geometry.size.width > 0, geometry.size.height > 0 {
                let unit = UnitPoint(x: anchor.x / geometry.size.width, y: anchor.y / geometry.size.height)
                ZStack {
                    // Broad gentle glass ambient bounce
                    RadialGradient(
                        stops: [
                            .init(
                                color: Color.white.opacity(colorScheme == .dark ? 0.055 : 0.30),
                                location: 0.0
                            ),
                            .init(
                                color: Color.white.opacity(colorScheme == .dark ? 0.018 : 0.10),
                                location: 0.52
                            ),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: unit,
                        startRadius: 0,
                        endRadius: 190
                    )
                    // Tight crisp specular core reminiscent of macOS 26 glass drag illumination
                    RadialGradient(
                        stops: [
                            .init(
                                color: Color.white.opacity(colorScheme == .dark ? 0.14 : 0.62),
                                location: 0.0
                            ),
                            .init(
                                color: Color.white.opacity(colorScheme == .dark ? 0.05 : 0.22),
                                location: 0.42
                            ),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: unit,
                        startRadius: 0,
                        endRadius: 96
                    )
                }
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
    @State private var travel: CGFloat = -1.35

    var body: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            if reduceMotion {
                LinearGradient(
                    stops: [
                        .init(color: SwissOptics.accent.opacity(0.22), location: 0.0),
                        .init(color: .clear, location: 0.55),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                ZStack {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: SwissOptics.accent.opacity(0.08), location: 0.20),
                            .init(color: Color.white.opacity(0.22), location: 0.40),
                            .init(color: Color.white.opacity(0.36), location: 0.50),
                            .init(color: Color.white.opacity(0.20), location: 0.62),
                            .init(color: SwissOptics.accent.opacity(0.07), location: 0.80),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: w * 1.45, height: h * 1.9)
                    .blur(radius: 10)
                    .rotationEffect(.degrees(18))
                    .offset(x: travel * w, y: 0)
                }
                .frame(width: w, height: h)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.75).repeatForever(autoreverses: false)) {
                        travel = 1.35
                    }
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Rich Ethereal Selection Aura (no hard thick stroke)

struct SwissSelectionAura: View {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            // Deep wide atmospheric bloom
            shape
                .stroke(
                    SwissOptics.accent.opacity(colorScheme == .dark ? 0.56 : 0.44),
                    lineWidth: 7
                )
                .blur(radius: 11)
            // Rich mid luminous halo
            shape
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.72 : 0.60),
                            SwissOptics.accent.opacity(colorScheme == .dark ? 0.92 : 0.78),
                            Color(red: 0.48, green: 0.90, blue: 1.0).opacity(colorScheme == .dark ? 0.78 : 0.62),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 3.4
                )
                .blur(radius: 4)
            // Delicate glass catchlight rim
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.78 : 0.85),
                            SwissOptics.accent.opacity(colorScheme == .dark ? 0.68 : 0.54),
                            SwissOptics.accent.opacity(colorScheme == .dark ? 0.30 : 0.24),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        }
        .shadow(
            color: SwissOptics.accent.opacity(colorScheme == .dark ? 0.42 : 0.30),
            radius: 12,
            y: 0
        )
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

    func makeBody(configuration: Configuration) -> some View {
        SwissDockActionBody(configuration: configuration, variant: variant, isActive: isActive)
    }
}

private struct SwissDockActionBody: View {
    let configuration: ButtonStyle.Configuration
    let variant: SwissDockVariant
    let isActive: Bool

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

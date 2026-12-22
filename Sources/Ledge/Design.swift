import SwiftUI

/// The island is always pure black so it disappears into the hardware notch; everything on it is
/// white at a few fixed strengths, plus one accent sampled from the album art. Text strengths keep at
/// least 4.5:1 contrast on black, as Apple's guidelines ask, so even the quietest line stays readable.
enum Palette {
    static let paper = Color.white
    static let graphite = Color.white.opacity(0.64)
    static let ash = Color.white.opacity(0.46)
    /// Fills for controls and selections.
    static let rail = Color.white.opacity(0.14)
    /// The faintest fill: a row under the pointer, and the tiles in Stats.
    static let well = Color.white.opacity(0.08)
    static let warning = Color(nsColor: .systemOrange) // a usage limit is nearly spent
    static let live = Color(nsColor: .systemGreen) // something running right now
    // Notification accents are quiet on black; the bright badge anchors the capsule at a glance.
    static let notificationBadge = Color(red: 0.96, green: 0.96, blue: 0.97)
    static let notificationIris = Color(red: 0.72, green: 0.65, blue: 1)
    static let notificationMint = Color(red: 0.66, green: 0.86, blue: 0.78)
    static let notificationAmber = Color(red: 0.94, green: 0.80, blue: 0.53)
}

/// Corner radii nest: the island's corner is 34pt, a tile sits 10pt inside it, and what a tile holds
/// sits 10pt inside that, so every curve runs parallel to the one around it.
enum Radius {
    static let island: CGFloat = 34
    static let tile: CGFloat = 24
    static let inner: CGFloat = 14
    static let control: CGFloat = 10
}

enum Motion {
    /// Opening: Apple-style spring with a little bounce, so the island feels alive.
    static let open = Animation.spring(duration: 0.5, bounce: 0.2)
    /// Closing is quicker and doesn't bounce: the user is already done with it.
    static let close = Animation.spring(duration: 0.3, bounce: 0)
    /// Selection moving between tabs or days: critically damped, so it settles without overshoot.
    static let snappy = Animation.spring(duration: 0.35, bounce: 0)
    /// Lyrics stepping up a line is on-screen movement, so ease-in-out.
    static let lyric = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.3)
    /// A soft arrival, then a brisk return along the same path. Content fades independently.
    static let notificationEnter = open
    static let notificationExit = easeOut(0.22)
    static let notificationFade = easeOut(0.15)

    static func move(_ duration: Double) -> Animation { .timingCurve(0.77, 0, 0.175, 1, duration: duration) }
    static func easeOut(_ duration: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: duration) }
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.25, 0.1, 0.25, 1, duration: duration) }
}

extension View {
    /// The box behind each reading in Stats. Everywhere else content sits straight on the black.
    func tile(radius: CGFloat = Radius.tile) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Palette.well))
    }

    /// The cover's own colour, glowing softly around it. It fades out before the hardware notch, whose
    /// black would otherwise show as a cut-out.
    func artGlow(_ accent: Color?) -> some View {
        background {
            RadialGradient(colors: [(accent ?? .clear).opacity(0.42), .clear], center: .center, startRadius: 20, endRadius: 125)
                .frame(width: 250, height: 250)
                .animation(Motion.easeOut(0.25), value: accent)
                .allowsHitTesting(false)
        }
    }
}

/// Digits roll to their new value as a countdown ticks; under Reduce Motion they just fade.
struct RollingDigits<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
            .animation(Motion.easeOut(0.25), value: value)
    }
}

extension View {
    func rollingDigits<Value: Equatable>(_ value: Value) -> some View { modifier(RollingDigits(value: value)) }
}

/// The hardware notch's silhouette: straight sides, rounded bottom corners, and concave top corners
/// that flare out into the screen edge. Both radii animate, so the island morphs instead of resizing.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var bend: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(topRadius, bottomRadius), bend) }
        set { (topRadius, bottomRadius, bend) = (newValue.first.first, newValue.first.second, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let t = topRadius, b = bottomRadius
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t), control: CGPoint(x: rect.minX + t, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        let c = b * 0.4 // near-circular handles, so the corner runs parallel to the tiles inside it
        path.addCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                      control1: CGPoint(x: rect.minX + t, y: rect.maxY - c), control2: CGPoint(x: rect.minX + t + c, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY),
                      control1: CGPoint(x: rect.midX - b, y: rect.maxY + bend),
                      control2: CGPoint(x: rect.midX + b, y: rect.maxY + bend))
        path.addCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                      control1: CGPoint(x: rect.maxX - t - c, y: rect.maxY), control2: CGPoint(x: rect.maxX - t, y: rect.maxY - c))
        path.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - t, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

extension AnyTransition {
    /// Content settling in as the island opens: up from a slight blur and scale, anchored at the notch.
    static var reveal: AnyTransition {
        .modifier(active: Reveal(progress: 0), identity: Reveal(progress: 1))
    }
}

private struct Reveal: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
            .scaleEffect(0.96 + 0.04 * progress, anchor: .top)
    }
}

/// A Solar icon (480 Design, CC BY 4.0, via Iconify) from the app's Icons folder, tinted like text.
struct Icon: View {
    let name: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image = Self.image(name) {
                Image(nsImage: image).renderingMode(Self.fullColor.contains(name) ? .original : .template).resizable().interpolation(.high)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Brand marks keep their own colours instead of being tinted like text.
    static let fullColor: Set<String> = ["claude-logo"]

    @MainActor private static var cache: [String: NSImage] = [:]

    /// SVGs load as vectors, so one file stays sharp at every size; a PNG is the fallback for artwork
    /// that only exists as an image (the Codex mark).
    @MainActor static func image(_ name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Icons")
                ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Icons"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = !fullColor.contains(name)
        image.size = NSSize(width: 18, height: 18) // the SVGs say "1em"; give places that use the natural size (the menu bar) a real one
        cache[name] = image
        return image
    }
}

/// The type scale. Weight carries the hierarchy, so the line that matters reads first even at small
/// sizes: semibold for what something is and the values you scan, medium for supporting text.
enum Typeface {
    static let display = Font.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit()
    static let heading = Font.system(size: 16, weight: .bold, design: .rounded)
    static let lyric = Font.system(size: 17, weight: .semibold, design: .rounded)
    static let title = Font.system(size: 14, weight: .semibold, design: .rounded)
    static let headline = Font.system(size: 12, weight: .semibold, design: .rounded)
    static let row = Font.system(size: 12, weight: .medium, design: .rounded)
    static let body = Font.system(size: 11, weight: .medium, design: .rounded)
    static let caption = Font.system(size: 10.5, weight: .medium, design: .rounded)
    static let label = Font.system(size: 11, weight: .semibold, design: .rounded)
    static let value = Font.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit()
    static let micro = Font.system(size: 9, weight: .semibold, design: .rounded)
    static let wing = Font.system(size: 12, weight: .bold, design: .rounded).monospacedDigit()
}

/// The one main action on a page: a white capsule.
struct PrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typeface.label)
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(Capsule().fill(Palette.paper))
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.easeOut(0.16), value: configuration.isPressed)
            .animation(Motion.ease(0.15), value: isEnabled)
    }
}

/// A quieter companion to `PrimaryStyle`, for Back and Skip: plain text that brightens under the pointer.
struct SecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration)
    }

    private struct HoverLabel: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Typeface.label)
                .foregroundStyle(hovering ? Palette.paper : Palette.graphite)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { hovering = $0 }
                .animation(Motion.ease(0.15), value: hovering)
        }
    }
}

/// For actions that sit in a list beside others, like Allow on each permission: filled, but grey, so
/// the page keeps a single white button for the step forward.
struct TintedStyle: ButtonStyle {
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        HoverLabel(configuration: configuration, height: height)
    }

    private struct HoverLabel: View {
        let configuration: ButtonStyleConfiguration
        let height: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Typeface.label)
                .foregroundStyle(Palette.paper)
                .padding(.horizontal, 12)
                .frame(height: height)
                .background(Capsule().fill(Palette.rail).opacity(hovering ? 1.6 : 1))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .onHover { hovering = $0 }
                .animation(Motion.ease(0.15), value: hovering)
                .animation(Motion.easeOut(0.16), value: configuration.isPressed)
        }
    }
}

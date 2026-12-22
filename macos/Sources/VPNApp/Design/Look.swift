import NovrinUI
import SwiftUI
import VPNCore

extension VPNModel.Page {
    var title: String { switch self { case .home: "Home"; case .profiles: "Profiles"; case .settings: "Settings" } }
    var emblem: Emblem { switch self { case .home: .world; case .profiles: .key; case .settings: .settings } }
}

extension Palette {
    init(_ style: VPNCore.Settings.Style) {
        self = switch style { case .novrin: .indigo; case .violet: .violet; case .emerald: .green; case .ember: .orange }
    }
}
extension VPNCore.Settings.Style {
    var name: String { rawValue.capitalized }
}

extension Emblem {
    static let world = Emblem(light: 0xA5E4FF, middle: 0x3554D1, dark: 0x101A5C, body: circle, marks: [
        Mark("M120 66a50 50 0 1 0 .1 0Z", stroke: 9), Mark("M120 66c-28 24-28 76 0 100M120 66c28 24 28 76 0 100M71 116h98", stroke: 8),
    ])
    static let key = Emblem(light: 0x9FDCFF, middle: 0x2A7FDC, dark: 0x0A3D6B, body: square, marks: [
        Mark("M92 124a22 22 0 1 0 .1 0Z", stroke: 12), Mark("M108 132l58-58M146 94l16 16M128 112l12 12", stroke: 12),
    ])
    static let shield = Emblem(light: 0xC9B6FF, middle: 0x6A3FE6, dark: 0x271D6E, body: "M120 18c28 17 56 24 84 24v70c0 58-34 88-84 110-50-22-84-52-84-110V42c28 0 56-7 84-24Z", marks: [
        Mark("M102 108V92a18 18 0 0 1 36 0v16", stroke: 11), Mark("M96 106h48a9 9 0 0 1 9 9v32a9 9 0 0 1-9 9H96a9 9 0 0 1-9-9v-32a9 9 0 0 1 9-9Z"),
    ])
    static let again = Emblem(light: 0x9FFFF0, middle: 0x14A89A, dark: 0x0B4F57, body: circle, marks: [
        Mark("M156 106a38 38 0 1 0-8 36", stroke: 13), Mark("M136 80l36 10-26 26Z"),
    ])
    static let place = Emblem(light: 0xA5BDFF, middle: 0x3554D1, dark: 0x16206B, body: drop, marks: [
        Mark("M120 178c-24-20-38-38-38-58a38 38 0 0 1 76 0c0 20-14 38-38 58ZM120 106a14 14 0 1 0 .1 0Z"),
    ])
}

/// The motion of Novrin VPN on every system: the same durations and curves as the Linux app's kit.
enum Motion {
    /// Qt's OutBack; 1.7 is its usual overshoot.
    struct OutBack: CustomAnimation {
        let seconds: Double, overshoot: Double
        func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
            guard time < seconds else { return nil }
            return value.scaled(by: Self.at(time / seconds, overshoot))
        }
        static func at(_ t: Double, _ s: Double) -> Double { let u = t - 1; return u * u * ((s + 1) * u + s) + 1 }
    }
    static let press = Animation(OutBack(seconds: 0.25, overshoot: 1.70158))
    static let layout = Animation(OutBack(seconds: 0.75, overshoot: 1.2))
    static let label = Animation(OutBack(seconds: 0.45, overshoot: 1.2))
    static let ring = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.45)
    static let face = Animation.linear(duration: 0.5), hero = Animation.linear(duration: 0.9), hover = Animation.linear(duration: 0.2)

    /// Back and forth between 0 and 1, resting at both ends
    static func swing(_ time: Double, seconds: Double) -> Double { 0.5 - 0.5 * cos(time * 2 * .pi / seconds) }
    /// A ripple: 2.1 s growing and fading, then a pause; three of them 0.7 s apart. Nil while it waits.
    static func ripple(_ time: Double, _ n: Int) -> (scale: Double, opacity: Double)? {
        let t = (time - Double(n) * 0.7).truncatingRemainder(dividingBy: 3.5) / 2.1
        guard t >= 0, t < 1 else { return nil }
        let u = t - 1
        return (0.95 + 0.95 * (u * u * u + 1), 0.9 * (1 - t))
    }
    /// The globe's six meridians, a sixth of a half-turn apart: half-width as a share of the radius (left is negative) and strength.
    static func meridians(_ phase: Double) -> [(width: Double, strength: Double)] {
        (0..<6).map { i in
            var a = (phase + Double(i) * .pi / 6).truncatingRemainder(dividingBy: .pi)
            if a < 0 { a += .pi }
            return (sin(a - .pi / 2), 0.35 + 0.65 * cos(a - .pi / 2))
        }
    }
}

private struct SeenKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// False while nobody can see the window; everything that moves by itself then stops.
    var isSeen: Bool { get { self[SeenKey.self] } set { self[SeenKey.self] = newValue } }
}

extension Color {
    static let ok = Color(hex: 0x2DD4BF), onTheWay = Color(hex: 0x7DD3FC)
}

/// A small light: steady, or blinking while something is on its way.
struct DotView: View {
    let dot: Words.Dot
    var size = 8.0
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.isSeen) private var isSeen
    private var color: Color { switch dot { case .off: Color(hex: 0x94A3B8); case .ok: .ok; case .attention: Tone.warning; case .connecting: .onTheWay } }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: dot != .connecting || calm || !isSeen)) { frame in
            Circle().fill(color).shadow(color: color.opacity(dot == .off ? 0 : 0.8), radius: 4)
                .opacity(dot == .connecting && !calm ? 1 - 0.65 * Motion.swing(frame.date.timeIntervalSinceReferenceDate, seconds: 1) : 1)
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct Press: ButtonStyle {
    var scale = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed ? scale : 1).animation(Motion.press, value: configuration.isPressed)
    }
}

struct Pill: ButtonStyle {
    var isMain = false, isLarge = false
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @State private var isOver = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: isLarge ? 15 : 13, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
            .padding(.horizontal, isLarge ? 22 : 15).frame(minHeight: isLarge ? 40 : 30)
            .background { if isMain { Capsule().fill(LinearGradient(colors: [palette.main, palette.main.opacity(0.7)], startPoint: .top, endPoint: .bottom)) } else { Capsule().fill(.white.opacity(isOver && isEnabled ? 0.26 : 0.15)) } }
            .overlay(Capsule().strokeBorder(isMain ? palette.bright.opacity(0.6) : .white.opacity(0.16)))
            .brightness(isMain && isOver && isEnabled ? 0.08 : 0).opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.95 : 1).animation(Motion.press, value: configuration.isPressed).animation(Motion.hover, value: isOver)
            .contentShape(Capsule()).onHover { isOver = $0 }
    }
}

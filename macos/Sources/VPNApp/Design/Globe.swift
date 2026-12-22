import NovrinUI
import SwiftUI
import VPNCore

/// The globe with its orbits and server light, after the emblem of Novrin VPN. Grey while off, blue and turning while
/// connecting with ripples running out from it, green and slowly turning while connected.
struct GlobeView: View {
    let mode: Words.Mode
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.isSeen) private var isSeen
    /// How far the globe has turned when the speed last changed, so it never jumps.
    @State private var turned = (at: Date(), phase: 0.0)

    private var speed: Double { switch mode { case .off: 2 * .pi / 40; case .connecting: 2 * .pi / 5; case .connected: 2 * .pi / 16 } }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm || !isSeen)) { frame in
            let t = frame.date.timeIntervalSinceReferenceDate, isMoving = !calm
            let phase = turned.phase + (isMoving ? frame.date.timeIntervalSince(turned.at) * speed : 0)
            ZStack {
                glow(isMoving && mode == .connecting ? Motion.swing(t, seconds: 3.6) : 0)
                if isMoving, mode == .connecting {
                    Canvas { context, size in
                        for n in 0..<3 {
                            guard let r = Motion.ripple(t, n) else { continue }
                            let side = size.width * 0.4 * r.scale
                            context.stroke(Path(ellipseIn: CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)), with: .color(.white.opacity(0.5 * r.opacity)), lineWidth: 1.5)
                        }
                    }
                }
                ZStack {
                    Sphere(colors: .off, phase: phase).opacity(mode == .off ? 0.9 : 0)
                    Sphere(colors: .connecting, phase: phase).opacity(mode == .connecting ? 1 : 0)
                    Sphere(colors: .connected, phase: phase).opacity(mode == .connected ? 1 : 0)
                }
                .animation(calm ? nil : Motion.hero, value: mode)
                .padding(22)
                .offset(y: isMoving ? -4 + 8 * Motion.swing(t, seconds: 6) : 0)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: mode) { old, _ in
            let now = Date(), before: Double = switch old { case .off: 2 * .pi / 40; case .connecting: 2 * .pi / 5; case .connected: 2 * .pi / 16 }
            turned = (now, turned.phase + now.timeIntervalSince(turned.at) * before)
        }
        .accessibilityHidden(true)
    }

    private func glow(_ breath: Double) -> some View {
        let color: Color = switch mode { case .off: Color(hex: 0x3554D1); case .connecting: .onTheWay; case .connected: .ok }
        return Circle().fill(EllipticalGradient(colors: [color.opacity(mode == .off ? 0.3 : 0.5), color.opacity(0)]))
            .scaleEffect(1 + 0.06 * breath).opacity(0.85 + 0.15 * breath).animation(calm ? nil : Motion.hero, value: mode)
    }
}

private struct Sphere: View {
    struct Colors {
        let light, bright, middle, dark: Color
        static let off = Colors(light: Color(hex: 0xEEF3FF), bright: Color(hex: 0x9FB0D8), middle: Color(hex: 0x5D6CA3), dark: Color(hex: 0x232C5C))
        static let connecting = Colors(light: Color(hex: 0xC4ECFF), bright: Color(hex: 0x5B8CFF), middle: Color(hex: 0x3554D1), dark: Color(hex: 0x101A5C))
        static let connected = Colors(light: Color(hex: 0xC8FFF4), bright: Color(hex: 0x2DD4BF), middle: Color(hex: 0x0F9488), dark: Color(hex: 0x083D4A))
    }
    let colors: Colors, phase: Double

    var body: some View {
        // Drawn in the emblem's own 200 × 200 box
        Canvas { context, size in
            context.scaleBy(x: size.width / 200, y: size.height / 200)
            let center = CGPoint(x: 100, y: 100), ball = Path(ellipseIn: CGRect(x: 38, y: 38, width: 124, height: 124))
            func gradient(_ stops: [Gradient.Stop], _ from: CGPoint, _ to: CGPoint) -> GraphicsContext.Shading { .linearGradient(Gradient(stops: stops), startPoint: from, endPoint: to) }
            let orbitInk = gradient([.init(color: Color(hex: 0xA5E4FF, opacity: 0.25), location: 0), .init(color: .white.opacity(0.9), location: 0.55), .init(color: Color(hex: 0x5EEAD4, opacity: 0.35), location: 1)], CGPoint(x: 6, y: 100), CGPoint(x: 194, y: 100))
            /// Half an orbit: the far half behind the globe, the near one in front
            func orbit(_ rx: Double, _ ry: Double, tilt: Double, near: Bool, width: Double, opacity: Double) {
                var c = context
                c.translateBy(x: 100, y: 100); c.rotate(by: .degrees(tilt)); c.translateBy(x: -100, y: -100)
                c.opacity = opacity
                let half = Path { p in
                    for i in 0...40 {
                        let a = Double.pi * Double(i) / 40, point = CGPoint(x: 100 - rx * cos(a), y: 100 + (near ? 1 : -1) * ry * sin(a))
                        if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                }
                c.stroke(half, with: orbitInk, lineWidth: width)
            }
            /// The server's light goes round the wide orbit, dimmer behind the globe.
            func light(near: Bool) {
                let a = phase * 0.5 + 1.0, isNear = sin(a) >= 0
                guard isNear == near else { return }
                var c = context
                c.translateBy(x: 100, y: 100); c.rotate(by: .degrees(-16)); c.translateBy(x: -100, y: -100)
                let x = 100 + 94 * cos(a), y = 100 + 26 * sin(a), size = 4 + sin(a)
                c.fill(Path(ellipseIn: CGRect(x: x - size * 1.8, y: y - size * 1.8, width: size * 3.6, height: size * 3.6)), with: .color(.white.opacity(near ? 0.25 : 0.12)))
                c.fill(Path(ellipseIn: CGRect(x: x - size, y: y - size, width: size * 2, height: size * 2)), with: .color(.white.opacity(near ? 1 : 0.6)))
            }
            orbit(94, 26, tilt: -16, near: false, width: 3, opacity: 0.55)
            orbit(82, 17, tilt: 24, near: false, width: 1.5, opacity: 0.35)
            light(near: false)

            var shadow = context
            shadow.addFilter(.shadow(color: .black.opacity(0.4), radius: 14, y: 9))
            shadow.fill(ball, with: .color(colors.dark))
            context.fill(ball, with: .radialGradient(Gradient(stops: [.init(color: colors.light, location: 0), .init(color: colors.bright, location: 0.3), .init(color: colors.middle, location: 0.7), .init(color: colors.dark, location: 1)]),
                                                     center: CGPoint(x: 82.6, y: 75.2), startRadius: 0, endRadius: 99))
            context.fill(ball, with: .radialGradient(Gradient(colors: [colors.dark.opacity(0.7), colors.dark.opacity(0)]), center: CGPoint(x: 100, y: 162), startRadius: 0, endRadius: 74))
            let thin = GraphicsContext.Shading.color(.white.opacity(0.32))
            for (y, rx, ry) in [(76.0, 56.0, 9.0), (100, 62, 13), (124, 56, 9)] {
                // The near side of each parallel
                context.stroke(Path { p in p.addArc(center: .zero, radius: 1, startAngle: .zero, endAngle: .degrees(180), clockwise: false, transform: CGAffineTransform(translationX: 100, y: y).scaledBy(x: rx, y: ry)) }, with: thin, lineWidth: 1.5)
            }
            for m in Motion.meridians(phase) {
                let line = Path { p in
                    for i in 0...24 {
                        let a = Double.pi * Double(i) / 24, point = CGPoint(x: center.x + 62 * m.width * sin(a), y: center.y - 62 * cos(a))
                        if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                }
                context.stroke(line, with: .color(.white.opacity(0.36 * m.strength)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            context.fill(Path(ellipseIn: CGRect(x: 50, y: 48, width: 68, height: 44)), with: gradient([.init(color: .white.opacity(0.5), location: 0), .init(color: .white.opacity(0), location: 1)], CGPoint(x: 84, y: 48), CGPoint(x: 84, y: 92)))
            context.stroke(ball, with: thin, lineWidth: 1.5)
            orbit(94, 26, tilt: -16, near: true, width: 3.5, opacity: 1)
            light(near: true)
            orbit(82, 17, tilt: 24, near: true, width: 1.5, opacity: 0.7)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

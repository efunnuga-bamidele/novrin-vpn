import NovrinUI
import SwiftUI
import VPNCore

/// What a click on the menu-bar globe shows.
struct PopoverView: View {
    @Bindable var model: VPNModel
    let open: () -> Void, quit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let words = model.words, palette = words.mode == .connected ? Palette.teal : Palette(model.settings.colourStyle)
        VStack(spacing: 10) {
            HStack {
                Text("Novrin VPN").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(words.chip.uppercased()).font(.system(size: 10, weight: .bold)).kerning(1).foregroundStyle(palette.bright)
            }
            GlobeView(mode: words.mode).frame(width: 158).padding(.vertical, -8)
            HStack(spacing: 8) { DotView(dot: words.dot); Text(words.shortLine).font(.system(size: 18, weight: .light)).lineLimit(2) }
            if !words.under.isEmpty { Text(words.under).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).multilineTextAlignment(.center) }
            Clock { now in let detail = words.shortDetail(at: now); if !detail.isEmpty { Text(detail).font(.system(size: 12).monospacedDigit()).foregroundStyle(Tone.secondary) } }
            if !words.hint.isEmpty { Text(words.hint).font(.system(size: 12)).foregroundStyle(words.dot == .attention ? Tone.warning : Tone.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            Button { if let action = words.main.action { Task { await model.act(action) } } } label: { Text(words.main.label).frame(maxWidth: .infinity) }
                .buttonStyle(Pill(isMain: true, isLarge: true)).disabled(!words.main.isEnabled).padding(.top, 4)
            if let repair = words.repair { Button(repair.label) { Task { await model.act(.repair) } }.buttonStyle(Pill()).disabled(!repair.isEnabled) }
            NoteView()
            HStack {
                Button("Open Novrin VPN", action: open).buttonStyle(Pill())
                Spacer()
                Button("Quit", action: quit).buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Tone.secondary)
            }
            .padding(.top, 4)
        }
        .padding(16).frame(width: 320)
        .background { Backdrop(palette).padding(-20) }
        .foregroundStyle(.white).environment(\.palette, palette).environment(\.colorScheme, .dark).environment(model).environment(\.isSeen, model.isSeen)
        .animation(calm ? nil : Motion.hero, value: palette)
    }
}

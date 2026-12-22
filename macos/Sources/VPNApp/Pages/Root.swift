import NovrinUI
import SwiftUI
import VPNCore

struct RootView: View {
    @Bindable var model: VPNModel
    @State private var isDropping = false
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let palette = model.words.mode == .connected ? Palette.teal : Palette(model.settings.colourStyle)
        Shell(VPNModel.Page.allCases.map { AppSection($0.rawValue, $0.title, emblem: $0.emblem, palette: palette, atBottom: $0 == .settings) },
              current: Binding { model.page.rawValue } set: { model.page = .init(rawValue: $0) ?? .home }) { id in
            switch VPNModel.Page(rawValue: id) ?? .home {
            case .home: HomePage()
            case .profiles: ProfilesPage()
            case .settings: SettingsPage()
            }
        }
        .animation(calm ? nil : Motion.hero, value: palette)
        .overlay(alignment: .bottom) { NoteView().padding(.bottom, 20) }
        .overlay { if isDropping { DropHere() } }
        .dropDestination(for: URL.self) { files, _ in Task { await model.add(files) }; return true } isTargeted: { isDropping = $0 }
        .environment(model).environment(\.isSeen, model.isSeen)
    }
}

private struct DropHere: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2.5, dash: [10, 8]))
            .background(.black.opacity(0.55), in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { VStack(spacing: 18) { EmblemView(.key).frame(width: 120); Text("Drop a .conf file to import it").font(.system(size: 22, weight: .light)).foregroundStyle(.white) } }
            .padding(18).allowsHitTesting(false).transition(.opacity)
    }
}

/// What the last change came to. A problem stays until it is closed.
struct NoteView: View {
    @Environment(VPNModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        ZStack {
            if let note = model.note {
                HStack(spacing: 10) {
                    Image(systemName: note.isProblem ? "exclamationmark.triangle.fill" : "info.circle.fill").foregroundStyle(note.isProblem ? Tone.warning : Color.ok).accessibilityHidden(true)
                    Text(note.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Button { model.dismissNote() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(Tone.secondary).accessibilityLabel("Close")
                }
                .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(hex: 0x141A38).opacity(0.97), in: .rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Tone.edge))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8).frame(maxWidth: 520).fixedSize(horizontal: false, vertical: true)
                .id(note.id).transition(calm ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .onAppear { AccessibilityNotification.Announcement(note.text).post() }
            }
        }
        .animation(.timingCurve(0.22, 0.9, 0.3, 1, duration: 0.3), value: model.note)
    }
}

import NovrinUI
import SwiftUI
import UniformTypeIdentifiers
import VPNCore

struct HomePage: View {
    @Environment(VPNModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let words = model.words, isFocus = words.mode != .off
        ScrollView {
            VStack(spacing: isFocus ? 14 : 20) {
                hero(words).frame(minHeight: isFocus ? 350 : 330)
                Grid(horizontalSpacing: isFocus ? 10 : 16, verticalSpacing: isFocus ? 10 : 16) {
                    GridRow { profiles(words); killSwitch(words) }
                    GridRow { reconnect(words); server(words) }
                }
            }
            .padding(EdgeInsets(top: 0, leading: 30, bottom: 30, trailing: 30))
            .animation(calm ? nil : Motion.layout, value: isFocus)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func hero(_ words: Words) -> some View {
        HStack(spacing: 34) {
            GlobeView(mode: words.mode).frame(width: 330)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    DotView(dot: words.mode == .connected ? .ok : words.mode == .connecting ? .connecting : .off)
                    Text(words.chip.uppercased()).font(.system(size: 11, weight: .bold)).kerning(1)
                }
                .padding(.horizontal, 12).frame(height: 26).background(.white.opacity(0.1), in: .capsule).overlay(Capsule().strokeBorder(.white.opacity(0.16)))
                Text(words.headline).font(.system(size: 32, weight: .light)).lineLimit(1).minimumScaleFactor(0.6).help(words.headline).accessibilityAddTraits(.isHeader)
                    .contentTransition(.opacity)
                if !words.line.isEmpty { Text(words.line).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                Clock { now in
                    let detail = words.detail(at: now)
                    if !detail.isEmpty { Text(detail).font(.system(size: 13).monospacedDigit()).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                HStack(spacing: 14) {
                    if words.profiles.isEmpty { AddButton(isLarge: true) } else {
                        RoundAction(button: words.main, mode: words.mode) { if let action = words.main.action { Task { await model.act(action) } } }.padding(.leading, -14)
                    }
                    if let repair = words.repair { Button(repair.label) { Task { await model.act(.repair) } }.buttonStyle(Pill()).disabled(!repair.isEnabled) }
                }
                .padding(.top, 8)
            }
            .animation(calm ? nil : .easeOut(duration: 0.3), value: words.headline)
            .frame(maxWidth: 380, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: The four tiles

    private func profiles(_ words: Words) -> some View {
        Button { model.page = .profiles } label: { Tile(title: "Profiles", emblem: .key, tile: words.profilesTile) { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.tertiary) } }
            .buttonStyle(Press(scale: 0.98)).accessibilityLabel("Profiles, \(words.profilesTile.text)")
    }
    private func killSwitch(_ words: Words) -> some View {
        Tile(title: "Kill switch", emblem: .shield, tile: words.killSwitchTile) {
            if let retry = words.retry { Button(retry.label) { Task { await model.act(.retryKillSwitch) } }.buttonStyle(Pill()).disabled(!retry.isEnabled) }
            Toggle("Kill switch", isOn: Binding { words.killSwitchIsOn } set: { on in Task { await model.setKillSwitch(on) } }).toggleStyle(.switch).labelsHidden().disabled(words.busy != nil)
        }
    }
    private func reconnect(_ words: Words) -> some View {
        Tile(title: "Reconnect to my last profile", emblem: .again, tile: words.reconnectTile) {
            Toggle("Reconnect to my last profile", isOn: Binding { words.settings.reconnectLast } set: { model.setReconnect($0) }).toggleStyle(.switch).labelsHidden()
        }
    }
    private func server(_ words: Words) -> some View {
        // The large card already names the server, so the numbers take its place.
        Tile(title: "Server", emblem: .place, tile: words.serverTile) {} numbers: {
            if words.mode == .connected {
                Clock { now in
                    HStack(spacing: 18) {
                        ForEach(words.numbers(at: now)) { row in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.name).font(.system(size: 11)).foregroundStyle(Tone.tertiary)
                                Text(row.value).font(.system(size: 13, weight: .semibold).monospacedDigit()).contentTransition(.numericText())
                            }
                            .lineLimit(1).fixedSize().accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }
}

/// Redraws what counts the seconds, only while it can be seen.
struct Clock<Content: View>: View {
    @ViewBuilder let content: (Date) -> Content
    @Environment(VPNModel.self) private var model
    var body: some View {
        if model.isSeen, model.words.mode == .connected { TimelineView(.periodic(from: .now, by: 1)) { content($0.date) } } else { content(Date()) }
    }
}

struct Tile<Control: View, Numbers: View>: View {
    let title: String, emblem: Emblem, tile: Words.Tile
    @ViewBuilder let control: () -> Control
    /// Shown in place of the tile's line, when there are any.
    @ViewBuilder let numbers: () -> Numbers
    @State private var isOver = false
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            EmblemView(emblem).frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                numbers()
                if Numbers.self == EmptyView.self || tile.dot != .ok { HStack(alignment: .firstTextBaseline, spacing: 7) {
                    if let dot = tile.dot { DotView(dot: dot, size: 7) }
                    Text(tile.text).font(.system(size: 12)).foregroundStyle(tile.dot == .attention ? Tone.warning : Tone.secondary).fixedSize(horizontal: false, vertical: true)
                } }
            }
            Spacer(minLength: 6)
            control()
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 92, maxHeight: .infinity)
        .background(LinearGradient(colors: [.white.opacity(isOver ? 0.17 : 0.13), .white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(isOver ? 0.28 : 0.14)))
        .onHover { isOver = $0 }.animation(Motion.hover, value: isOver)
    }
}

struct AddButton: View {
    var isLarge = false
    @Environment(VPNModel.self) private var model
    var body: some View { Button("Import…") { model.chooseFiles() }.buttonStyle(Pill(isMain: true, isLarge: isLarge)) }
}
extension VPNModel {
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Import a WireGuard profile"; panel.message = "Choose the .conf file your Novrin Server made."; panel.prompt = "Import"
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "conf") ?? .data]
        guard panel.runModal() == .OK else { return }
        Task { await add(panel.urls) }
    }
}

extension Tile where Numbers == EmptyView {
    init(title: String, emblem: Emblem, tile: Words.Tile, @ViewBuilder control: @escaping () -> Control) { self.init(title: title, emblem: emblem, tile: tile, control: control, numbers: { EmptyView() }) }
}

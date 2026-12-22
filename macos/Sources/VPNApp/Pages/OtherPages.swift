import NovrinKit
import NovrinUI
import SwiftUI
import VPNCore

struct ProfilesPage: View {
    @Environment(VPNModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        let rows = model.words.rows
        if rows.isEmpty {
            IntroPage(.key, title: "Profiles", tagline: "A profile is a .conf file made by your Novrin Server PC.",
                      features: ["On that PC, open Novrin VPN → Add a device", "Import the file here, or drop it on this window", "It is locked with a key in your Keychain"]) { AddButton(isLarge: true) }
        } else {
            ScrollView {
                VStack(spacing: 14) {
                    PageHead("Profiles", note: "Each one is a .conf file made by your Novrin Server PC. You can also drop one on this window.").padding(.bottom, 6)
                    ForEach(rows) { row($0) }
                    AddButton(isLarge: true).padding(.top, 10)
                }
                .frame(maxWidth: 640).padding(30).frame(maxWidth: .infinity)
                .animation(calm ? nil : .novrinSlide, value: rows)
            }
        }
    }

    private func row(_ row: Words.ProfileRow) -> some View {
        Tile(title: row.name, emblem: .key, tile: .init(text: row.host.isEmpty ? "Server unknown" : row.host, dot: row.isCurrent ? model.words.mode == .connected ? .ok : .connecting : nil)) {
            if !row.isCurrent { Button("Connect") { model.page = .home; Task { await model.connect(row.name) } }.buttonStyle(Pill(isMain: true)).disabled(!row.canConnect).accessibilityLabel("Connect to \(row.name)") }
            Button("Remove…") { Task { await model.remove(row.name) } }.buttonStyle(Pill()).disabled(!row.canRemove).accessibilityLabel("Remove \(row.name)")
        }
        .transition(calm ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
    }
}

struct SettingsPage: View {
    @Environment(VPNModel.self) private var model
    @State private var needsApproval = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHead("Settings").padding(.bottom, 10)
                Card {
                    SettingRow("Colour style", note: model.settings.colourStyle.name) { swatches }
                    SettingRow("Open at login", note: "Novrin VPN waits in the menu bar") {
                        Toggle("Open at login", isOn: Binding { model.settings.openAtLogin } set: { model.setOpenAtLogin($0); look() }).toggleStyle(.switch).labelsHidden()
                    }
                    if needsApproval { SettingRow("macOS has this switched off", note: "Allow Novrin VPN in System Settings › General › Login Items.") { Button("Open Login Items") { LoginItem.openSettings() }.buttonStyle(Pill()) } }
                    SettingRow("Reconnect to my last profile", note: "Connect uses the profile you used last") {
                        Toggle("Reconnect to my last profile", isOn: Binding { model.settings.reconnectLast } set: { model.setReconnect($0) }).toggleStyle(.switch).labelsHidden()
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Card("Good to know") {
                    VStack(alignment: .leading, spacing: 10) {
                        line("macOS asks for your password to connect, disconnect and change the kill switch.")
                        line("Quitting the app leaves a connected tunnel up, so Disconnect first.")
                        line("Hotel and café sign-in pages don't load while the kill switch is on. Turn it off to sign in, then on again.")
                        line("After changing networks, disconnect and connect again.")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Text("Novrin VPN \(model.version) connects you to your own Novrin Server, at home or away.").font(.system(size: 12)).foregroundStyle(Tone.tertiary)
            }
            .frame(maxWidth: 640).padding(30).frame(maxWidth: .infinity)
        }
        .onAppear(perform: look)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in look() }
    }
    private func look() { needsApproval = LoginItem.needsApproval }
    private func line(_ text: String) -> some View { Text(text).font(.system(size: 13)).foregroundStyle(Tone.secondary).fixedSize(horizontal: false, vertical: true) }

    private var swatches: some View {
        HStack(spacing: 12) {
            ForEach(VPNCore.Settings.Style.allCases, id: \.self) { style in
                let palette = Palette(style), isOn = model.settings.colourStyle == style
                Button { model.setStyle(style) } label: {
                    Circle().fill(LinearGradient(colors: [palette.bright, palette.main, palette.deep], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(.white.opacity(isOn ? 0.95 : 0), lineWidth: 2).padding(-4)).scaleEffect(isOn ? 1.08 : 1).padding(4)
                }
                .buttonStyle(Press(scale: 0.9)).animation(Motion.press, value: isOn).help(style.name).accessibilityLabel(style.name).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Colour style")
    }
}

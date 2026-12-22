import Foundation
import Testing
@testable import VPNCore

/// What the Electron app (2.1.0) answered to the same questions. The root helper has not changed since, so its input must not either.
/// Installing it has: since 2.2.0 every file is checked against the sums in the app.
struct Reference: Decodable, Sendable {
    struct Conf: Decodable, Sendable { let text: String, setconf: String?, args: [String]?, error: String? }
    struct Script: Decodable, Sendable { let args: [String], script: String }
    struct Case: Decodable, Sendable {
        struct Up: Decodable, Sendable { let profile, server: String, since, handshake, rx, tx: Int }
        struct Hero: Decodable, Sendable { let overline, headline, subline, detail: String }
        struct Button: Decodable, Sendable { let label, action: String, disabled: Bool }
        struct Main: Decodable, Sendable { let label, action: String, disabled: Bool, `repair`: Button? }
        struct Tile: Decodable, Sendable { let status, kind: String }
        struct Kill: Decodable, Sendable { let status, kind: String, on, disabled: Bool; struct Retry: Decodable, Sendable { let disabled: Bool }; let retry: Retry? }
        struct Server: Decodable, Sendable { let status, kind: String, rows: [[String]] }
        struct Tiles: Decodable, Sendable { let profiles: Tile, kill: Kill, reconnect: Tile, server: Server }
        struct Compact: Decodable, Sendable { let dot, line, sub, detail, hint: String }
        struct Row: Decodable, Sendable { let name, host: String, current, canConnect, canRemove: Bool }
        let up: Up?, ks: String, dnsSaved: Bool, busy, target: String, list: Int, reconnectLast: Bool, lastProfile: String
        let hero: Hero, action: Main, tiles: Tiles, compact: Compact, rows: [Row], tip: String
    }
    let profiles: [Conf], words: [Case], old, oldPassword, conf: String, names: [[String]], commands: [Script], rules, resources, config: String
    static let shared: Reference = {
        let file = Bundle.module.url(forResource: "Fixtures/reference", withExtension: "json")!
        return try! JSONDecoder().decode(Reference.self, from: Data(contentsOf: file))
    }()
}

private func kind(_ dot: Words.Dot?) -> String {
    switch dot { case .off: "off"; case .ok: "ok"; case .attention: "attn"; case .connecting: "connecting"; case nil: "" }
}

@Test func profilesAreReadAsBefore() throws {
    for one in Reference.shared.profiles {
        do {
            let p = try Profile(one.text)
            #expect(p.setconf == one.setconf, "\(one.text)")
            #expect(try HelperCommand.up(name: "home", profile: p, config: Reference.shared.config, uid: 501) == one.args)
        } catch let refusal as Refusal { #expect(refusal.message == one.error, "\(one.text)") }
    }
}
@Test func theRootCommandIsTheSame() throws {
    let r = Reference.shared.resources
    let sources = ["novrin-vpn-helper": "\(r)/novrin-vpn-helper", "wg": "\(r)/bin/wg", "wireguard-go": "\(r)/bin/wireguard-go"]
    let sums = Dictionary(uniqueKeysWithValues: HelperCommand.tools.map { ($0, String(repeating: "a", count: 64)) })
    func ends(_ script: String) -> [String] { let parts = script.components(separatedBy: "exec /bin/bash "); return [String(script.prefix(80)), parts.count == 2 ? parts[1] : ""] }
    for one in Reference.shared.commands { #expect(try ends(HelperCommand.appleScript(sources, one.args, sums: sums)) == ends(one.script) && ends(one.script)[1] != "") }
    #expect(try HelperCommand.killSwitchOn(rules: "/Users/a/Novrin VPN (1)/r.pf", uid: 501) == Reference.shared.commands[2].args)
    #expect(KillSwitch.rules == Reference.shared.rules)
}
@Test func namesComeFromFiles() {
    for pair in Reference.shared.names { #expect(ProfileStore.name(for: URL(filePath: pair[0])) == pair[1]) }
}
@Test func theWordsAreTheSame() {
    let lists: [[ProfileStore.Entry]] = [[], [.init(name: "home", server: "home.duckdns.org:51820")], [.init(name: "home", server: "home.duckdns.org:51820"), .init(name: "work", server: "[2001:db8::1]:51820")]]
    let now = Date(timeIntervalSince1970: 1000)
    for one in Reference.shared.words {
        let tunnel = one.up.map { Records.Tunnel(profile: $0.profile, server: $0.server, interface: "utun5", since: $0.since, handshake: $0.handshake, received: $0.rx, sent: $0.tx) }
        let kill: Records.Switch = one.ks == "off" ? .off : one.ks == "on" ? .on : .failed(.init(rawValue: one.ks)!)
        let busy: Busy? = switch one.busy { case "connect": .connect(one.target); case "disconnect": .disconnect; case "repair": .repair; case "killswitch": .killSwitch; default: nil }
        var settings = Settings(); settings.reconnectLast = one.reconnectLast; settings.lastProfile = one.lastProfile
        let w = Words(records: Records(tunnel: tunnel, killSwitch: kill, dnsSaved: one.dnsSaved), busy: busy, profiles: lists[one.list], settings: settings)
        #expect([w.chip, w.headline, w.line, w.detail(at: now)] == [one.hero.overline, one.hero.headline, one.hero.subline, one.hero.detail])
        #expect(w.main.label == one.action.label && w.main.isEnabled == !one.action.disabled)
        #expect(w.main.action == (one.action.action == "connect" ? .connect : one.action.action == "disconnect" ? .disconnect : nil))
        #expect(w.repair?.label == one.action.repair?.label && w.repair?.isEnabled == one.action.repair.map { !$0.disabled })
        let t = one.tiles
        #expect([w.profilesTile.text, kind(w.profilesTile.dot), w.killSwitchTile.text, kind(w.killSwitchTile.dot), w.reconnectTile.text, w.serverTile.text, kind(w.serverTile.dot)]
            == [t.profiles.status, t.profiles.kind, t.kill.status, t.kill.kind, t.reconnect.status, t.server.status, t.server.kind])
        #expect(w.killSwitchIsOn == t.kill.on && (w.busy != nil) == t.kill.disabled && w.retry?.isEnabled == t.kill.retry.map { !$0.disabled })
        #expect(w.numbers(at: now).map { [$0.name, $0.value] } == t.server.rows)
        #expect([kind(w.dot), w.shortLine, w.under, w.shortDetail(at: now), w.hint] == [one.compact.dot, one.compact.line, one.compact.sub, one.compact.detail, one.compact.hint])
        #expect(w.rows == one.rows.map { .init(name: $0.name, host: $0.host, isCurrent: $0.current, canConnect: $0.canConnect, canRemove: $0.canRemove) })
        #expect(w.tip == one.tip)
    }
}

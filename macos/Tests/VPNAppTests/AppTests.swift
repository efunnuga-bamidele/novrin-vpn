import AppKit
import CryptoKit
import Foundation
import NovrinKit
import Testing
@testable import VPNApp
@testable import VPNCore

private func key(_ letter: String, _ end: String) -> String { String(repeating: letter, count: 42) + end + "=" }
private let conf = "[Interface]\nPrivateKey = \(key("P", "A"))\nAddress = 10.8.0.2/32\nDNS = 10.8.0.1\n[Peer]\nPublicKey = \(key("Q", "E"))\nAllowedIPs = 0.0.0.0/0\nEndpoint = home.duckdns.org:51820\n"

/// A made-up Mac: it writes down what the helper was asked, and brings a tunnel up or down when it was.
@MainActor private final class FakeMac {
    let home = FileManager.default.temporaryDirectory.appending(path: "novrin-vpn-app-\(UUID().uuidString)")
    var folder: AppFolder { AppFolder(url: home) }
    var asked: [[String]] = [], files: [String] = [], questions: [String] = [], answer = true, failure: (any Error)?, login = false
    var duringHelper: () async -> Void = {}, duringQuestion: () -> Void = {}
    nonisolated let state = Box()
    final class Box: @unchecked Sendable { private let lock = NSLock(); private var inner = Records(); var value: Records { get { lock.withLock { inner } } set { lock.withLock { inner = newValue } } } }
    let secret = SymmetricKey(size: .bits256)

    func model() -> VPNModel {
        let state = state, secret = secret
        return VPNModel(folder: folder, vault: Vault(key: { _ in secret }, oldPassword: { "dGVzdC1wYXNzd29yZC0xMg==" }), mac: MacParts(
            helper: { [self] args in try await helper(args) }, records: { state.value }, setOpenAtLogin: { [self] in login = $0 }, opensAtLogin: { [self] in login },
            confirm: { [self] message, _, _, _ in questions.append(message); duringQuestion(); return answer }), version: "1")
    }
    private func helper(_ args: [String]) async throws {
        asked.append(args)
        if let at = args.firstIndex(where: { $0 == "--conf" || $0 == "--rules" }) {
            files.append(try String(contentsOfFile: args[at + 1], encoding: .utf8))
            #expect(try FileManager.default.attributesOfItem(atPath: args[at + 1])[.posixPermissions] as? Int == 0o600)
        }
        await duringHelper()
        if let failure { throw failure }
        switch args[0] {
        case "up": state.value.tunnel = .init(profile: args[2], server: args[4], interface: "utun9", since: 100, handshake: 1, received: 1, sent: 1)
        case "down": state.value.tunnel = nil; state.value.dnsSaved = false
        case "killswitch-on": state.value.killSwitch = .on
        default: state.value.killSwitch = .off
        }
    }
    func file(_ name: String, _ text: String = conf) -> URL { let u = home.appending(path: "in/" + name); try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try! Data(text.utf8).write(to: u); return u }
    var leftBehind: [String] { (try? FileManager.default.contentsOfDirectory(atPath: home.appending(path: "run").path)) ?? [] }
    deinit { try? FileManager.default.removeItem(at: home) }
}

@MainActor @Suite struct ModelTests {
    @Test func connectAndDisconnect() async {
        let mac = FakeMac(), m = mac.model()
        await m.connect(nil)
        #expect(m.note?.text == "Import a profile first." && mac.asked.isEmpty)
        await m.add([mac.file("home.conf"), mac.file("Work.conf")])
        #expect(m.note?.text == "Imported 2 profiles." && m.profiles.map(\.name) == ["Work", "home"])
        var modeMeanwhile: Words.Mode?
        mac.duringHelper = { modeMeanwhile = m.words.mode; await m.act(.disconnect); await m.setKillSwitch(true) }
        await m.connect("home")
        mac.duringHelper = {}
        #expect(modeMeanwhile == .connecting && mac.asked.count == 1, "one change at a time")
        #expect(m.words.mode == .connected && m.note?.text == "Connected to home." && m.busy == nil)
        #expect(mac.files[0].contains("PrivateKey") && mac.leftBehind.isEmpty, "the key's file is gone again")
        #expect(Settings.load(mac.folder).lastProfile == "home")
        await m.act(.disconnect)
        #expect(mac.asked.last == ["down"] && m.words.mode == .off && m.words.next == "home")
        m.setReconnect(false)
        #expect(m.words.next == "Work")
    }
    @Test func aFailedOrDismissedConnectLeavesNothing() async {
        let mac = FakeMac(), m = mac.model()
        await m.add([mac.file("home.conf")])
        mac.failure = CommandFailure(status: 1, said: "execution error: User canceled. (-128)")
        await m.connect(nil)
        #expect(m.note?.text == "Cancelled." && m.note?.isProblem == false && m.words.mode == .off && m.busy == nil && mac.leftBehind.isEmpty)
        #expect(m.settings.lastProfile.isEmpty)
        mac.failure = CommandFailure(status: 1, said: "novrin-vpn-helper: WireGuard refused \(key("P", "A"))\n")
        await m.connect(nil)
        #expect(m.note?.text == "That did not work: novrin-vpn-helper: WireGuard refused [hidden]" && m.note?.isProblem == true)
    }
    @Test func theKillSwitch() async {
        let mac = FakeMac(), m = mac.model()
        await m.setKillSwitch(true)
        #expect(mac.asked[0].starts(with: ["killswitch-on", "--rules"]) && mac.files == [KillSwitch.rules] && mac.leftBehind.isEmpty)
        #expect(m.words.killSwitchIsOn && m.words.warning == nil)
        await m.setKillSwitch(false)
        #expect(mac.asked[1] == ["killswitch-off"] && !m.words.killSwitchIsOn)
        mac.state.value.killSwitch = .failed(.pfDisabled); m.refresh()
        #expect(m.words.killSwitchIsOn && m.words.retry != nil)
        await m.act(.retryKillSwitch)
        #expect(m.records.killSwitch == .on)
        mac.state.value.dnsSaved = true; m.refresh()
        #expect(m.words.repair != nil)
        await m.act(.repair)
        #expect(m.words.repair == nil && m.note?.text == "Network settings restored.")
    }
    @Test func theEarlierVersionsProfileAsksOnceFirst() async throws {
        let mac = FakeMac()
        let old = try #require(Data(base64Encoded: String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "old-profile.txt"), encoding: .utf8).trimmingCharacters(in: .newlines)))
        try FileManager.default.createDirectory(at: mac.folder.folder("profiles").url, withIntermediateDirectories: true)
        for name in ["home", "work"] { try old.write(to: mac.folder.folder("profiles").file("\(name).conf.enc")) }
        let m = mac.model()
        mac.answer = false
        await m.connect("home")
        #expect(mac.questions.count == 1 && mac.asked.isEmpty && m.note?.text == "Cancelled." && m.busy == nil)
        mac.answer = true
        await m.connect("home")
        #expect(mac.questions.count == 2 && m.words.mode == .connected)
        await m.act(.disconnect); await m.connect("work")
        #expect(mac.questions.count == 2 && m.words.profile == "work")
    }
    @Test func removingAsksAndNeverTakesTheOneInUse() async {
        let mac = FakeMac(), m = mac.model()
        await m.add([mac.file("home.conf")])
        mac.answer = false; await m.remove("home")
        #expect(m.profiles.count == 1)
        // Connected from elsewhere while the question was open
        mac.answer = true; mac.duringQuestion = { mac.state.value.tunnel = .init(profile: "home", server: "s:1", interface: "utun9", since: 1, handshake: 1, received: 1, sent: 1) }
        await m.remove("home")
        #expect(m.profiles.count == 1 && m.note?.text == "Disconnect before removing this profile.")
        await m.remove("home")
        #expect(mac.questions.count == 2, "no question about the one in use")
        mac.duringQuestion = {}; mac.state.value.tunnel = nil
        await m.remove("home")
        #expect(m.profiles.isEmpty)
    }
    @Test func onlyProfilesComeIn() async {
        let mac = FakeMac(), m = mac.model()
        await m.add([mac.file("notes.txt")]); #expect(m.note?.text == "Choose a .conf file to import it.")
        await m.add([mac.file("big.conf", String(repeating: "x", count: 70000))]); #expect(m.note?.text == "big.conf is not a WireGuard profile.")
        try? FileManager.default.createDirectory(at: mac.home.appending(path: "in/folder.conf"), withIntermediateDirectories: true)
        await m.add([mac.home.appending(path: "in/folder.conf")]); #expect(m.note?.text == "folder.conf is not a WireGuard profile.")
        #expect(m.profiles.isEmpty)
    }
    @Test func aStoppedCopysKeyFileIsRemovedAtStart() throws {
        let mac = FakeMac()
        try mac.folder.folder("run").write(Data("PrivateKey".utf8), to: "setconf.conf")
        _ = mac.model()
        #expect(mac.leftBehind.isEmpty)
    }
    @Test func settingsAreKept() {
        let mac = FakeMac(), m = mac.model()
        m.setStyle(.ember); m.setOpenAtLogin(true)
        #expect(mac.login && Settings.load(mac.folder).colourStyle == .ember && mac.model().settings.openAtLogin)
    }
    @Test func theMenuFollowsTheState() async {
        let mac = FakeMac(), m = mac.model()
        #expect(m.words.tip == "Novrin VPN: off.")
        var changes = 0; m.changed = { changes += 1 }
        await m.add([mac.file("home.conf")]); await m.connect(nil)
        #expect(changes >= 3 && m.words.tip == "Novrin VPN: connected to home (home.duckdns.org:51820).")
    }
}

@MainActor @Test func aQuestionNeverKeepsTheAppFromQuitting() {
    let (alert, cancel) = Ask.alert("Remove?", "", "Remove", true)
    #expect(!alert.window.preventsApplicationTerminationWhenModal)
    #expect(cancel.keyEquivalent == "\r" && alert.buttons[0].keyEquivalent.isEmpty)
}

@Test func motionStartsAndEndsWhereItShould() {
    #expect(abs(Motion.OutBack.at(0, 1.7)) < 1e-9 && Motion.OutBack.at(1, 1.7) == 1 && Motion.OutBack.at(0.7, 1.7) > 1.05)
    #expect(Motion.swing(0, seconds: 6) == 0 && abs(Motion.swing(3, seconds: 6) - 1) < 1e-9)
    #expect(Motion.ripple(0, 0)!.scale == 0.95 && Motion.ripple(2.2, 0) == nil && Motion.ripple(0.5, 1) == nil)
    #expect(Motion.meridians(0).count == 6 && Motion.meridians(-1).allSatisfy { abs($0.width) <= 1 })
}

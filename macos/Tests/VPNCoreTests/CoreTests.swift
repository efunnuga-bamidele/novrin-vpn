import CryptoKit
import Foundation
import NovrinKit
import Testing
@testable import VPNCore

final class Scratch: @unchecked Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "novrin-vpn-test-\(UUID().uuidString)")
    init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func write(_ name: String, _ text: String) { try! Data(text.utf8).write(to: url.appending(path: name)) }
    func mode(_ name: String) -> Int { try! FileManager.default.attributesOfItem(atPath: url.appending(path: name).path)[.posixPermissions] as! Int }
}
/// A stand-in for the Keychain that counts how often the earlier version's key is asked for
final class Keys: @unchecked Sendable {
    var key: SymmetricKey?, asked = 0, isRefused = false, password = Reference.shared.oldPassword
    var vault: Vault {
        Vault(key: { [self] create in if key == nil, create { key = SymmetricKey(size: .bits256) }; return key },
              oldPassword: { [self] in asked += 1; if isRefused { throw Refusal("no") }; return password })
    }
}
let conf = Reference.shared.conf
let secret = String(repeating: "P", count: 42) + "A="

@Test func badValuesNeverReachTheHelper() throws {
    func up(name: String = "home", server: String = "h.org:51820", config: String = "/tmp/a.conf", addresses: [String] = ["10.8.0.2/32"], dns: [String] = [], mtu: Int = 0, routes: [String] = ["0.0.0.0/1"],
            endpoints: [Endpoint] = [Endpoint(host: "203.0.113.7", port: 51820)]) throws { _ = try HelperCommand.up(name: name, server: server, config: config, uid: 501, addresses: addresses, dns: dns, mtu: mtu, routes: routes, endpoints: endpoints) }
    try up()
    for bad: () throws -> Void in [{ try up(name: "x';id;'") }, { try up(name: "-rf") }, { try up(name: "home\n") }, { try up(server: "a b:1") }, { try up(server: "h.org:1\n") }, { try up(config: "relative") }, { try up(config: "/a/../etc/passwd") }, { try up(config: "/a/./b") },
                                   { try up(config: "/tmp/$(id)") }, { try up(config: "/tmp/a\n") }, { try up(addresses: ["10.0.0.1/33"]) }, { try up(dns: ["`id`"]) }, { try up(mtu: 100) }, { try up(routes: ["x"]) }, { try up(endpoints: []) },
                                   { try up(endpoints: [Endpoint(host: "bad host;id", port: 1)]) }, { try up(endpoints: [Endpoint(host: "-x", port: 1)]) }, { try up(endpoints: [Endpoint(host: "a.b", port: 0)]) }] {
        #expect(throws: HelperCommand.BadValue.self) { try bad() }
    }
    let sums = Dictionary(uniqueKeysWithValues: HelperCommand.tools.map { ($0, String(repeating: "a", count: 64)) })
    #expect(throws: HelperCommand.BadValue.self) { try HelperCommand.appleScript(["novrin-vpn-helper": "/x/$(id)", "wg": "/x", "wireguard-go": "/x"], ["down"], sums: sums) }
    #expect(throws: HelperCommand.BadValue.self) { try HelperCommand.privileged(["novrin-vpn-helper": "/x", "wg": "/x", "wireguard-go": "/x"], ["down"], sums: sums, path: "/x;id") }
    for bad in [[:], sums.merging(["wg": "a' ; id"]) { $1 }] { #expect(throws: HelperCommand.Damaged.self) { try HelperCommand.appleScript(["novrin-vpn-helper": "/x", "wg": "/x", "wireguard-go": "/x"], ["down"], sums: bad) } }
}

@Test func noMessageHoldsAKey() {
    #expect(Redact.keys("key \(secret).") == "key [hidden].")
    let failed = Words.problem(CommandFailure(status: 1, said: "wg: bad line PrivateKey = \(secret)\n"))
    #expect(failed.text == "That did not work: wg: bad line PrivateKey = [hidden]" && !failed.isCalm)
    let cancelled = Words.problem(CommandFailure(status: 1, said: "execution error: User canceled. (-128)"))
    #expect(cancelled.text == "Cancelled." && cancelled.isCalm)
    #expect(Words.problem(Refusal("Import a profile first.")).text == "Import a profile first.")
}

@Test func recordsAreRead() {
    let run = Scratch(), support = Scratch()
    func read(_ up: Bool = true) -> Records { Records.read(run: run.url, support: support.url) { _ in up } }
    #expect(read() == Records())
    run.write("state", "iface=utun7\nprofile=home\nserver=home.duckdns.org:51820\nsince=100\nendpoint=203.0.113.7:51820\nhostroute=203.0.113.7\n")
    run.write("stats", "handshake=150\nrx=2048\ntx=10\n")
    run.write("killswitch", "state=loaded\n")
    #expect(read() == Records(tunnel: .init(profile: "home", server: "home.duckdns.org:51820", interface: "utun7", since: 100, handshake: 150, received: 2048, sent: 10), killSwitch: .on))
    #expect(read(false).tunnel == nil)
    support.write("dns.saved", "Wi-Fi\tEmpty\n")
    #expect(read(false).dnsSaved)
    run.write("state", "iface=en0\nprofile=home\n")
    #expect(read().tunnel == nil)
    for reason in Records.Reason.allCases { run.write("killswitch", "state=failed\nreason=\(reason.rawValue)\n"); #expect(read().killSwitch == .failed(reason)) }
    for text in ["state=failed\n", "state=failed\nreason=other\n"] { run.write("killswitch", text); #expect(read().killSwitch == .failed(.unknown)) }
    run.write("killswitch", "state=off\n"); #expect(read().killSwitch == .off)
    #expect(Records.interfaceIsUp("lo0") && !Records.interfaceIsUp("utun999"))
}

@Test func settingsKeepWhatMakesSense() throws {
    let place = Scratch(), folder = AppFolder(url: place.url)
    #expect(Settings.load(folder) == Settings())
    place.write("settings.json", #"{"reconnectLast": false, "colourStyle": "ember", "openAtLogin": 1, "lastProfile": "../x", "junk": 1}"#)
    var s = Settings.load(folder)
    #expect(!s.reconnectLast && s.colourStyle == .ember && !s.openAtLogin && s.lastProfile.isEmpty)
    s.lastProfile = "b"; s.reconnectLast = true
    try s.save(folder)
    #expect(Settings.load(folder) == s && place.mode("settings.json") == 0o600)
    #expect(s.pick(["a", "b"]) == "b" && s.pick(["a"]) == "a" && s.pick([]) == nil)
    s.reconnectLast = false; #expect(s.pick(["a", "b"]) == "a")
    place.write("settings.json", "{bad"); #expect(Settings.load(folder) == Settings())
}

@Test func profilesAreLockedAndPrivate() throws {
    let place = Scratch(), keys = Keys(), store = ProfileStore(folder: AppFolder(url: place.url.appending(path: "profiles")), vault: keys.vault)
    #expect(store.list().isEmpty)
    #expect(try store.add("home", conf) == .init(name: "home", server: "home.duckdns.org:51820"))
    #expect(store.list().map(\.server) == ["home.duckdns.org:51820"])
    #expect(place.mode("profiles") == 0o700 && place.mode("profiles/home.profile") == 0o600 && place.mode("profiles/index.json") == 0o600)
    for file in try FileManager.default.contentsOfDirectory(at: store.folder.url, includingPropertiesForKeys: nil) { #expect(try Data(contentsOf: file).range(of: Data(secret.utf8)) == nil) }
    #expect(try store.read("home") == Profile(conf))
    #expect(throws: Refusal("A profile named home already exists. Remove it first, or rename the file.")) { try store.add("Home", conf) }
    #expect(throws: Refusal.self) { try store.add("../x", conf) }
    #expect(throws: Refusal.self) { try store.add("bad", "nope") }
    #expect(store.list().map(\.name) == ["home"])
    // One file cannot stand in for another
    try FileManager.default.copyItem(at: store.folder.file("home.profile"), to: store.folder.file("work.profile"))
    #expect(throws: Vault.damaged) { try store.read("work") }
    try store.remove("home"); try store.remove("work")
    #expect(store.list().isEmpty)
    #expect(throws: Refusal.self) { try store.remove("home") }
    #expect(throws: Refusal.self) { try store.read("../settings") }
}

@Test func importsAtTheSameTimeLoseNothing() async throws {
    let place = Scratch(), keys = Keys(), store = ProfileStore(folder: AppFolder(url: place.url), vault: keys.vault)
    try store.add("first", conf) // makes the key
    let added = await withTaskGroup(of: Bool.self) { group in
        for i in 0..<40 { group.addTask { (try? store.add(i % 2 == 0 ? "same" : "p\(i)", conf)) != nil } }
        return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
    }
    #expect(added == 21, "one of the same name")
    #expect(store.list().count == 22 && store.list().allSatisfy { !$0.server.isEmpty })
}

@Test func aLostIndexOrKeyLosesNoFile() throws {
    let place = Scratch(), keys = Keys(), store = ProfileStore(folder: AppFolder(url: place.url), vault: keys.vault)
    try store.add("home", conf); try store.add("work", conf)
    place.write("index.json", "{bad")
    #expect(store.list().map(\.name) == ["home", "work"])
    try store.add("third", conf)
    #expect(store.list().map(\.server) == ["", "home.duckdns.org:51820", ""])
    keys.key = nil
    #expect(throws: Refusal.self) { try store.read("home") }
    #expect(keys.key == nil, "reading never makes a new key")
}

@Test func theEarlierVersionsProfilesComeOver() throws {
    let place = Scratch(), keys = Keys(), store = ProfileStore(folder: AppFolder(url: place.url), vault: keys.vault), old = Data(base64Encoded: Reference.shared.old)!
    for name in ["home", "work"] { try old.write(to: place.url.appending(path: "\(name).conf.enc")) }
    try Data("v10nonsense".utf8).write(to: place.url.appending(path: "broken.conf.enc"))
    place.write("index.json", #"{"home": {"endpoint": "home.duckdns.org:51820"}, "work": {"endpoint": "w.org:1"}, "broken": {"endpoint": "b.org:1"}}"#)
    #expect(store.list().map(\.name) == ["broken", "home", "work"] && keys.asked == 0)
    #expect(store.isFromEarlier("home"))
    keys.isRefused = true
    #expect(throws: Refusal("no")) { try store.bringOver() }
    #expect(store.isFromEarlier("home"))
    // A wrong key can look right to the old format, which has no check of its own.
    keys.isRefused = false; keys.password = "wrong"
    try store.bringOver()
    #expect(store.isFromEarlier("home"))
    keys.password = Reference.shared.oldPassword
    try store.bringOver()
    #expect(keys.asked == 3)
    #expect(!store.isFromEarlier("home") && !store.isFromEarlier("work") && store.isFromEarlier("broken"))
    #expect(try store.read("work") == Profile(conf))
    #expect(throws: Vault.damaged) { try store.read("broken") }
    #expect(try Data(contentsOf: place.url.appending(path: "home.conf.enc")) == old, "the old file stays for the older version")
    // Imported again in the older version: that one counts
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: place.url.appending(path: "home.conf.enc").path)
    #expect(store.isFromEarlier("home"))
    #expect(throws: Vault.damaged) { try store.read("home") }
    try store.remove("home")
    #expect(!FileManager.default.fileExists(atPath: place.url.appending(path: "home.conf.enc").path))
}

@Test func commandsReportWhatWentWrong() async throws {
    #expect(try await Command.run("/bin/sh", ["-c", "echo $A; cat"], environment: ["A": "x"]) == "x\n")
    await #expect { try await Command.run("/bin/sh", ["-c", "echo no >&2; exit 3"], environment: [:]) } throws: { ($0 as? CommandFailure).map { $0.status == 3 && $0.said == "no\n" } ?? false }
    // More than a pipe holds, on both
    let long = try await Command.run("/bin/sh", ["-c", "head -c 300000 /dev/zero >&2; head -c 300000 /dev/zero"], environment: ["PATH": "/usr/bin:/bin"])
    #expect(long.utf8.count == 300000)
}

@Test func sumsAreRead() {
    #expect(HelperCommand.sums(in: "abc  wg\ndef  wireguard-go\n\nx\n") == ["wg": "abc", "wireguard-go": "def"])
    #expect(HelperCommand.sums.isEmpty, "only build-app.sh puts them in")
}
/// The privileged command itself, run as this user against made-up folders: chown only writes down what it was asked.
@Test func theInstallScriptRunsOnlyTheInstalledHelper() async throws {
    let place = Scratch(), root = place.url.resolvingSymlinksInPath().path, helper = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../resources/novrin-vpn-helper").standardized
    let files = FileManager.default
    for d in ["app", "stubs"] { try files.createDirectory(atPath: "\(root)/\(d)", withIntermediateDirectories: true) }
    place.write("stubs/chown", "#!/bin/bash\necho \"$*\" >> '\(root)/chown.log'\nfor f in \"$@\"; do case \"$f\" in *.new) stat -f %Lp \"$f\" >> '\(root)/modes.log';; esac; done\n")
    try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(root)/stubs/chown")
    try files.copyItem(atPath: helper.path, toPath: "\(root)/app/novrin-vpn-helper")
    try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: "\(root)/app/novrin-vpn-helper") // the app's copy cannot run
    place.write("app/wg", "wg 1"); try files.setAttributes([.posixPermissions: 0o777], ofItemAtPath: "\(root)/app/wg"); place.write("app/wireguard-go", "go 1")
    place.write("env.sh", ": > '\(root)/marker'\n")
    let sources = Dictionary(uniqueKeysWithValues: HelperCommand.tools.map { ($0, "\(root)/app/\($0)") }), bin = "\(root)/Novrin VPN/bin"
    func sum(_ tool: String) throws -> String { SHA256.hash(data: try Data(contentsOf: URL(filePath: sources[tool]!))).map { String(format: "%02x", $0) }.joined() }
    var sums = try Dictionary(uniqueKeysWithValues: HelperCommand.tools.map { ($0, try sum($0)) })
    func run() async throws -> [String] {
        try? files.removeItem(atPath: "\(root)/chown.log")
        let command = try HelperCommand.privileged(sources, ["version"], sums: sums, support: "\(root)/Novrin VPN", path: "\(root)/stubs:/usr/bin:/bin")
        #expect(try await Command.run("/bin/sh", ["-c", "umask 0; " + command], environment: ["BASH_ENV": "\(root)/env.sh", "PATH": "/usr/bin:/bin"]) == "1\n")
        return try String(contentsOfFile: "\(root)/chown.log", encoding: .utf8).split(separator: "\n").map(String.init)
    }
    let folders = "root:wheel \(root)/Novrin VPN \(bin)"
    #expect(try await run() == [folders] + HelperCommand.tools.map { "root:wheel \(bin)/.\($0).new" })
    #expect(try files.contentsOfDirectory(atPath: bin).sorted() == HelperCommand.tools.sorted())
    #expect(try String(contentsOfFile: "\(root)/modes.log", encoding: .utf8).split(separator: "\n").allSatisfy { $0.hasSuffix("00") }, "nobody else can open a copy before it is checked")
    for tool in HelperCommand.tools { #expect(try files.attributesOfItem(atPath: "\(bin)/\(tool)")[.posixPermissions] as? Int == 0o755) }
    #expect(try await run() == [folders], "nothing is installed again when nothing changed")
    // Changed by someone else: what is installed stays and runs, and the changed file is not looked at
    place.write("app/wg", "evil")
    #expect(try await run() == [folders])
    // Changed when it is needed: refused, and nothing of it stays
    place.write("Novrin VPN/bin/wg", "an older one")
    await #expect { _ = try await run() } throws: { ($0 as? CommandFailure)?.said.contains("a file in the app was changed") == true }
    #expect(try String(contentsOfFile: "\(bin)/wg", encoding: .utf8) == "an older one" && files.contentsOfDirectory(atPath: bin).sorted() == HelperCommand.tools.sorted())
    place.write("app/wg", "wg 2"); sums["wg"] = try sum("wg") // a new version of the app
    #expect(try await run() == [folders, "root:wheel \(bin)/.wg.new"])
    #expect(try String(contentsOfFile: "\(bin)/wg", encoding: .utf8) == "wg 2")
    #expect(!files.fileExists(atPath: "\(root)/marker"), "nothing of the caller's environment runs")
}

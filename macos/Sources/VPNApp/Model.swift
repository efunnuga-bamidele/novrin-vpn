import Foundation
import NovrinKit
import VPNCore

/// What the app needs from the Mac. A test copy gives stand-ins for all of it.
struct MacParts: Sendable {
    /// Runs the root helper with these arguments, after macOS's password prompt.
    var helper: @Sendable ([String]) async throws -> Void
    var records: @Sendable () -> Records
    var setOpenAtLogin: @MainActor @Sendable (Bool) throws -> Void
    var opensAtLogin: @MainActor @Sendable () -> Bool
    /// A question with a button; true when the button was chosen.
    var confirm: @MainActor @Sendable (_ message: String, _ detail: String, _ button: String, _ isDangerous: Bool) async -> Bool
}

struct Note: Equatable, Identifiable { let id = UUID(); let text: String, isProblem: Bool }

@MainActor @Observable final class VPNModel {
    enum Page: String, CaseIterable { case home, profiles, settings }

    var page = Page.home
    private(set) var records = Records()
    private(set) var busy: Busy?
    private(set) var profiles: [ProfileStore.Entry] = []
    private(set) var settings: Settings
    private(set) var note: Note?
    /// Whether anyone can see a window. The globe rests while nobody can.
    var isSeen = false { didSet { if isSeen, !oldValue { refresh() }; watch() } }
    let version: String

    private let folder: AppFolder, store: ProfileStore, mac: MacParts
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// Called when what the menu bar shows may have changed
    @ObservationIgnored var changed: () -> Void = {}

    init(folder: AppFolder, vault: Vault, mac: MacParts, version: String) {
        self.folder = folder; self.mac = mac; self.version = version
        store = ProfileStore(folder: folder.folder("profiles"), vault: vault)
        settings = Settings.load(folder)
        // A copy that was stopped while the helper worked can leave a file with a key in it.
        try? FileManager.default.removeItem(at: folder.folder("run").url)
        profiles = store.list()
        refresh()
    }

    var words: Words { Words(records: records, busy: busy, profiles: profiles, settings: settings) }

    func refresh() {
        let now = mac.records()
        if now != records { records = now }
        settings.openAtLogin = mac.opensAtLogin()
        changed(); watch()
    }
    /// The records are read every two seconds while a window is seen, or a tunnel is up or on its way.
    private func watch() {
        guard isSeen || words.mode != .off else { watching?.cancel(); watching = nil; return }
        guard watching == nil else { return }
        watching = Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(300))) != nil { self?.refresh() }
        }
    }

    // MARK: Notes

    func say(_ text: String, isProblem: Bool = false) {
        fading?.cancel()
        note = Note(text: text, isProblem: isProblem)
        guard !isProblem else { return }
        fading = Task { [weak self] in if (try? await Task.sleep(for: .seconds(6))) != nil { self?.note = nil } }
    }
    func dismissNote() { fading?.cancel(); note = nil }
    private func say(_ error: any Error) { let (text, isCalm) = Words.problem(error); say(text, isProblem: !isCalm) }

    // MARK: Changes to the network

    func act(_ action: Words.Action) async {
        switch action {
        case .connect: await connect(nil)
        case .disconnect: await change(.disconnect, HelperCommand.down, "Disconnected.")
        case .repair: await change(.repair, HelperCommand.down, "Network settings restored.")
        case .retryKillSwitch: await setKillSwitch(true)
        }
    }
    func setKillSwitch(_ on: Bool) async {
        await working(.killSwitch) { [self] in
            if on { try await withPrivateFile("killswitch.rules", KillSwitch.rules) { try await self.mac.helper(try HelperCommand.killSwitchOn(rules: $0, uid: getuid())) } }
            else { try await mac.helper(HelperCommand.killSwitchOff) }
            return on ? "Kill switch on: nothing leaves outside the tunnel." : "Kill switch off."
        }
    }
    func connect(_ wanted: String?) async {
        guard busy == nil else { return say(Refusal("Wait for the last change to finish.")) }
        guard let name = wanted ?? words.next else { return say("Import a profile first.", isProblem: true) }
        // Set before the question, so nothing else starts meanwhile
        await working(.connect(name)) { [self] in
            if store.isFromEarlier(name) {
                let isFine = await mac.confirm("Your saved profiles need one permission", "This new version keeps its own key in your Keychain. macOS will ask for your Mac password so it can read the earlier version's key. Choose Always Allow; it is needed only once.", "Continue", false)
                guard isFine else { return "Cancelled." }
                try await offMain { try $0.bringOver() }
            }
            let profile = try await offMain { try $0.read(name) }
            try await withPrivateFile("setconf.conf", profile.setconf) { try await self.mac.helper(try HelperCommand.up(name: name, profile: profile, config: $0, uid: getuid())) }
            settings.lastProfile = name
            try? settings.save(folder)
            return "Connected to \(name)."
        }
    }
    private func change(_ kind: Busy, _ args: [String], _ done: String) async { await working(kind) { [mac] in try await mac.helper(args); return done } }

    private func working(_ kind: Busy, _ work: () async throws -> String) async {
        guard busy == nil else { return say(Refusal("Wait for the last change to finish.")) }
        busy = kind; dismissNote(); changed(); watch()
        let ended: Result<String, any Error>
        do { ended = .success(try await work()) } catch { ended = .failure(error) }
        busy = nil
        refresh()
        switch ended { case .success(let text): say(text); case .failure(let error): say(error) }
    }
    /// The Keychain may wait for a person, which must not hold up the window.
    private func offMain<T: Sendable>(_ work: @escaping @Sendable (ProfileStore) throws -> T) async throws -> T {
        let store = store
        return try await Task.detached { try work(store) }.value
    }
    /// A file only this user can read, gone again as soon as the helper is done with it.
    private func withPrivateFile(_ name: String, _ text: String, _ use: (String) async throws -> Void) async throws {
        let run = folder.folder("run")
        // The whole folder: a write that failed halfway leaves a file of another name.
        defer { try? FileManager.default.removeItem(at: run.url) }
        try run.write(Data(text.utf8), to: name)
        try await use(run.file(name).path)
    }

    // MARK: Profiles and settings

    static func isProfile(_ file: URL) -> Bool { file.pathExtension.lowercased() == "conf" }

    func add(_ files: [URL]) async {
        let wanted = files.filter(Self.isProfile)
        guard !wanted.isEmpty else { return files.isEmpty ? () : say("Choose a .conf file to import it.") }
        var added: [ProfileStore.Entry] = [], problem: (any Error)?
        for file in wanted {
            do {
                added.append(try await offMain { store in
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard info.isRegularFile == true, let size = info.fileSize, size <= 65536 else { throw Refusal("\(file.lastPathComponent) is not a WireGuard profile.") }
                    return try store.add(ProfileStore.name(for: file), String(decoding: try Data(contentsOf: file), as: UTF8.self))
                })
            } catch { problem = error }
        }
        profiles = store.list(); changed()
        if let problem { say(problem) }
        else if added.count == 1 { say("Imported \(added[0].name) (\(added[0].server)).") }
        else { say("Imported \(added.count) profiles.") }
    }
    func remove(_ name: String) async {
        refresh()
        guard words.rows.first(where: { $0.name == name })?.canRemove == true else { return say("Disconnect before removing this profile.", isProblem: true) }
        guard await mac.confirm("Remove \(name)?", "To use it again, import its file again.", "Remove", true) else { return }
        refresh() // it may have been connected while the question was open
        guard words.rows.first(where: { $0.name == name })?.canRemove == true else { return say("Disconnect before removing this profile.", isProblem: true) }
        do { try store.remove(name); say("Removed \(name).") } catch { say(error) }
        profiles = store.list(); changed()
    }

    func setReconnect(_ on: Bool) { settings.reconnectLast = on; save() }
    func setStyle(_ style: Settings.Style) { settings.colourStyle = style; save() }
    func setOpenAtLogin(_ on: Bool) {
        do { try mac.setOpenAtLogin(on) } catch { say(error) }
        settings.openAtLogin = mac.opensAtLogin(); save()
    }
    private func save() { do { try settings.save(folder) } catch { say(error) }; changed() }
}

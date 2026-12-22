import AppKit
import CryptoKit
import NovrinKit
import VPNCore

/// Where the app keeps its files, and what it changes the Mac with.
struct Launch {
    static let show = Notification.Name("org.novrin.vpn.show")
    let folder: AppFolder, vault: Vault
    let helper: @Sendable ([String]) async throws -> Void, records: @Sendable () -> Records
    /// A test copy on a made-up home: it changes nothing on this Mac. Debug builds only.
    let isTrial: Bool

    init() {
        #if DEBUG
        // `build-app.sh` looks for this name: a release build has none of it. A debug build without it does not start.
        let home = ProcessInfo.processInfo.environment["NOVRIN_VPN_TRIAL_HOME"] ?? ""
        precondition(!home.isEmpty, "A debug build works only on a made-up home: set NOVRIN_VPN_TRIAL_HOME.")
        let root = home + "/root", secret = SymmetricKey(data: SHA256.hash(data: Data(home.utf8)))
        folder = AppFolder(url: URL(filePath: home).appending(path: "Support")); isTrial = true
        vault = Vault(key: { _ in secret }, oldPassword: { (try? String(contentsOfFile: home + "/old-password", encoding: .utf8)) ?? "" })
        records = { Records.read(run: URL(filePath: root + "/var/run/novrin-vpn"), support: URL(filePath: root + HelperCommand.support)) { FileManager.default.fileExists(atPath: "\(root)/var/run/wireguard/\($0).sock") } }
        // The real helper, but with stand-ins for every tool that changes something, in a folder of its own.
        helper = { args in
            if FileManager.default.fileExists(atPath: home + "/slow") { try await Task.sleep(for: .seconds(4)) }
            if FileManager.default.fileExists(atPath: home + "/cancel") { throw CommandFailure(status: 1, said: "execution error: User canceled. (-128)") }
            try await Command.run("/bin/bash", [root + HelperCommand.support + "/bin/novrin-vpn-helper"] + args, environment: ["NOVRIN_VPN_TEST_ROOT": root, "PATH": home + "/stubs:/usr/bin:/bin"])
        }
        #else
        folder = AppFolder(app: "Novrin VPN"); vault = .keychain; isTrial = false
        records = { Records.read(run: URL(filePath: "/var/run/novrin-vpn"), support: URL(filePath: HelperCommand.support), isUp: Records.interfaceIsUp) }
        let resources = Bundle.main.resourcePath ?? ""
        helper = { try await HelperCommand.runAsRoot($0, resources: resources) }
        #endif
    }
}

/// One copy of the app per folder. The lock goes when the process does, however it ends.
struct InstanceLock {
    private let file: Int32
    /// Nil when another copy has it.
    init?(_ folder: AppFolder) {
        try? folder.create()
        file = open(folder.file("instance.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        // A folder that cannot be written must not keep the app from opening.
        if file >= 0, flock(file, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK { close(file); return nil }
    }
}

/// Questions where Return and Escape are safe: with a dangerous button, both mean Cancel.
@MainActor enum Ask {
    static func confirm(_ message: String, _ detail: String, _ button: String, _ isDangerous: Bool, on window: NSWindow?) async -> Bool {
        guard let window else { return false }
        let (alert, no) = alert(message, detail, button, isDangerous)
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, event.window === alert.window else { return event }
            no.performClick(nil)
            return nil
        }
        defer { if let escape { NSEvent.removeMonitor(escape) } }
        window.deminiaturize(nil)
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }
    static func alert(_ message: String, _ detail: String, _ button: String, _ isDangerous: Bool) -> (NSAlert, cancel: NSButton) {
        let alert = NSAlert()
        alert.messageText = message; alert.informativeText = detail
        let yes = alert.addButton(withTitle: button), no = alert.addButton(withTitle: "Cancel")
        if isDangerous { alert.alertStyle = .warning; yes.hasDestructiveAction = true; yes.keyEquivalent = ""; no.keyEquivalent = "\r" }
        // Otherwise ⌘Q, the Dock's Quit and logging out do nothing while the question is open.
        alert.window.preventsApplicationTerminationWhenModal = false
        return (alert, no)
    }
}

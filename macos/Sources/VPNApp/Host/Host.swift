import AppKit
import NovrinKit
import NovrinUI
import SwiftUI
import VPNCore

/// Starts the app: it waits in the menu bar and opens as a window.
@MainActor public enum Host {
    private static var app: AppHost?
    public static func run() {
        let launch = Launch()
        guard let lock = InstanceLock(launch.folder) else {
            // Another copy is running: it shows its window, and this one goes.
            DistributedNotificationCenter.default().postNotificationName(Launch.show, object: launch.folder.url.path, userInfo: nil, deliverImmediately: true)
            return
        }
        let host = AppHost(launch, lock)
        app = host // NSApplication does not keep its delegate
        NSApplication.shared.delegate = host
        NSApp.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }
}

@MainActor final class AppHost: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let launch: Launch, lock: InstanceLock
    private(set) var model: VPNModel!, window: NSWindow?, menuBar: MenuBar?
    #if DEBUG
    private var driver: Driver?, trialLogin = false
    #endif

    init(_ launch: Launch, _ lock: InstanceLock) {
        self.launch = launch; self.lock = lock
        super.init()
        var mac = MacParts(helper: launch.helper, records: launch.records, setOpenAtLogin: { try LoginItem.set($0) }, opensAtLogin: { LoginItem.isOn }) { [weak self] message, detail, button, isDangerous in
            self?.show() // a question asked from the menu bar needs somewhere to appear
            return await Ask.confirm(message, detail, button, isDangerous, on: self?.window)
        }
        #if DEBUG
        mac.setOpenAtLogin = { [weak self] in self?.trialLogin = $0 }; mac.opensAtLogin = { [weak self] in self?.trialLogin ?? false }
        #endif
        model = VPNModel(folder: launch.folder, vault: launch.vault, mac: mac, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        NSApp.mainMenu = MainMenu.make(app: "Novrin VPN", extra: [connectionMenu()])
        let menuBar = MenuBar(model, show: { [weak self] in self?.show() }, seen: { [weak self] in self?.look() }, quit: { [weak self] in self?.quit() })
        self.menuBar = menuBar
        model.changed = { [weak menuBar] in menuBar?.update() }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showAgain), name: Launch.show, object: launch.folder.url.path, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        // Opened by a person: they see the window. At login it stays in the menu bar.
        if !atLogin { show() }
        #if DEBUG
        driver = Driver(self, launch.folder.url.path)
        #endif
    }
    @objc private func woke() { model.refresh() }
    @objc private func showAgain() { show() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A change under way is finished first, so its files are cleaned up and nothing is left half done. The tunnel stays up.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.busy != nil else { return .terminateNow }
        Task {
            while model.busy != nil {
                cancelQuestion()
                try? await Task.sleep(for: .milliseconds(100))
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// A window with an open question refuses to quit, so the question is answered with Cancel first.
    func quit() {
        cancelQuestion()
        // Never from inside a task: the app would wait for work that cannot run until it returns.
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
    }
    private func cancelQuestion() { if let window, let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .alertSecondButtonReturn) } }

    // MARK: The window

    func show() {
        menuBar?.close()
        NSApp.setActivationPolicy(.regular)
        let window = window ?? makeWindow()
        self.window = window
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        if !launch.isTrial { NSApp.activate() }
        look()
    }
    private func makeWindow() -> NSWindow {
        let window = AppWindow.make(title: "Novrin VPN", minimum: NSSize(width: 960, height: 640), content: RootView(model: model))
        if UserDefaults.standard.string(forKey: "NSWindow Frame Novrin VPN") == nil { window.setContentSize(NSSize(width: 1040, height: 680)); window.center() }
        window.isRestorable = false; window.tabbingMode = .disallowed; window.delegate = self
        return window
    }
    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil; window?.delegate = nil; window = nil
        NSApp.setActivationPolicy(.accessory)
        look()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) { look() }
    func windowDidMiniaturize(_ notification: Notification) { look() }
    private func look() {
        let isSeen = menuBar?.isOpen == true || window.map { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) } == true
        if model.isSeen != isSeen { model.isSeen = isSeen }
    }

    private func connectionMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Connection")
        menu.addItem(withTitle: "Import…", action: #selector(add), keyEquivalent: "o").target = self
        menu.addItem(.separator())
        for (n, page) in VPNModel.Page.allCases.enumerated() {
            let item = menu.addItem(withTitle: page.title, action: #selector(go), keyEquivalent: page == .settings ? "," : String(n + 1))
            item.target = self; item.tag = n
        }
        let holder = NSMenuItem()
        holder.submenu = menu
        return holder
    }
    @objc private func add() { show(); model.chooseFiles() }
    @objc private func go(_ item: NSMenuItem) { show(); model.page = VPNModel.Page.allCases[item.tag] }
}

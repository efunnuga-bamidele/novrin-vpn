#if DEBUG
import AppKit
import VPNCore

/// Lets a script drive a test copy: it reads commands from the named pipe `drive` in the support folder and writes what it sees to `state.json` there.
@MainActor final class Driver {
    private let app: AppHost, folder: String
    private let source: any DispatchSourceRead

    init?(_ app: AppHost, _ folder: String) {
        self.app = app; self.folder = folder
        let file = open(folder + "/drive", O_RDWR | O_NONBLOCK | O_CLOEXEC)
        var info = stat()
        guard file >= 0, fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFIFO else { if file >= 0 { close(file) }; return nil }
        source = DispatchSource.makeReadSource(fileDescriptor: file, queue: .main)
        source.setEventHandler { [weak self] in
            var bytes = [UInt8](repeating: 0, count: 4096)
            let count = read(file, &bytes, bytes.count)
            guard count > 0 else { return }
            let lines = String(decoding: bytes[..<count], as: UTF8.self).split(separator: "\n").map(String.init)
            MainActor.assumeIsolated { for line in lines { self?.run(line) } }
        }
        source.resume()
        write()
    }
    private func run(_ line: String) {
        let words = line.split(separator: " ", maxSplits: 1).map(String.init), rest = words.count > 1 ? words[1] : "", m = app.model!
        func later(_ work: @escaping @MainActor () async -> Void) { Task { await work(); write() } }
        switch words.first {
        case "go": m.page = .init(rawValue: rest) ?? .home
        case "add": later { await m.add([URL(filePath: rest)]) }
        case "remove": later { await m.remove(rest) }
        case "connect": later { await m.connect(rest.isEmpty ? nil : rest) }
        case "disconnect": later { await m.act(.disconnect) }
        case "repair": later { await m.act(.repair) }
        case "kill": later { await m.setKillSwitch(rest == "on") }
        case "style": Settings.Style(rawValue: rest).map(m.setStyle)
        case "login": m.setOpenAtLogin(rest == "on")
        case "popover": app.menuBar?.toggle()
        case "show": app.show()
        case "close": app.window?.performClose(nil)
        case "size": let n = rest.split(separator: " ").compactMap { Double($0) }; if n.count == 2 { app.window?.setContentSize(NSSize(width: n[0], height: n[1])) }
        case "answer": app.window?.attachedSheet.map { app.window?.endSheet($0, returnCode: rest == "yes" ? .alertFirstButtonReturn : .alertSecondButtonReturn) }
        case "quit": app.quit()
        case "command-q": RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.mainMenu?.items.first?.submenu?.items.last.map { _ = NSApp.sendAction($0.action!, to: $0.target, from: $0) } } }
        default: break
        }
        later { try? await Task.sleep(for: .milliseconds(400)) }
    }
    private func write() {
        let m = app.model!, w = m.words
        let state: [String: Any] = ["window": app.window?.windowNumber ?? 0, "popover": app.menuBar?.popoverWindow ?? 0, "asking": app.window?.attachedSheet != nil, "seen": m.isSeen, "page": m.page.rawValue, "mode": "\(w.mode)", "busy": "\(String(describing: m.busy))",
            "headline": w.headline, "note": m.note?.text ?? "", "tip": w.tip, "profiles": w.profiles.map(\.name), "kill": "\(m.records.killSwitch)", "repair": w.repair?.label ?? "", "menu": app.menuBar?.menu().items.filter { !$0.isSeparatorItem }.map { "\($0.title)\($0.isEnabled ? "" : " (off)")" } ?? [], "dock": NSApp.activationPolicy() == .regular]
        try? JSONSerialization.data(withJSONObject: state, options: [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]).write(to: URL(filePath: folder + "/state.json"), options: .atomic)
    }
}
#endif

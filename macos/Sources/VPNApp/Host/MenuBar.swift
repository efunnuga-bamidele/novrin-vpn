import AppKit
import SwiftUI
import VPNCore

/// The globe in the menu bar: filled while connected. A click opens the popover, a right click the menu.
@MainActor final class MenuBar: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover(), model: VPNModel
    private let show: () -> Void, seen: () -> Void, quit: () -> Void
    private var isFilled: Bool?

    init(_ model: VPNModel, show: @escaping () -> Void, seen: @escaping () -> Void, quit: @escaping () -> Void) {
        self.model = model; self.show = show; self.seen = seen; self.quit = quit
        super.init()
        popover.behavior = .transient; popover.delegate = self; popover.appearance = NSAppearance(named: .darkAqua)
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.setAccessibilityLabel("Novrin VPN")
        update()
    }
    func update() {
        let words = model.words
        if item.button?.toolTip != words.tip { item.button?.toolTip = words.tip; item.button?.setAccessibilityValue(words.chip) }
        let filled = words.mode == .connected
        if filled != isFilled { isFilled = filled; item.button?.image = Self.icon(isFilled: filled) }
    }

    var isOpen: Bool { popover.isShown }
    var popoverWindow: Int { popover.contentViewController?.view.window?.windowNumber ?? 0 }

    @objc private func clicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp else { return toggle() }
        model.refresh()
        guard let button = item.button else { return }
        menu().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }
    func menu() -> NSMenu {
        let words = model.words, menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ isEnabled: Bool, _ action: Words.Action) {
            let item = menu.addItem(withTitle: title, action: #selector(act), keyEquivalent: "")
            item.target = self; item.isEnabled = isEnabled; item.representedObject = action
        }
        menu.addItem(withTitle: "Open Novrin VPN", action: #selector(open), keyEquivalent: "").target = self
        if words.mode == .off { add("Connect", words.main.isEnabled, .connect) } else { add("Disconnect", words.busy == nil, .disconnect) }
        if let repair = words.repair { add(repair.label, repair.isEnabled, .repair) }
        if let retry = words.retry { add("Try the kill switch again", retry.isEnabled, .retryKillSwitch) }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Novrin VPN", action: #selector(leave), keyEquivalent: "").target = self
        return menu
    }
    @objc private func open() { show() }
    @objc private func leave() { quit() }
    @objc private func act(_ item: NSMenuItem) { if let action = item.representedObject as? Words.Action { Task { await model.act(action) } } }

    func close() { popover.performClose(nil) }
    func toggle() {
        if popover.isShown { return popover.performClose(nil) }
        guard let button = item.button else { return }
        let host = NSHostingController(rootView: PopoverView(model: model, open: { [weak self] in self?.close(); self?.show() }, quit: quit))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        seen()
    }
    func popoverDidClose(_ notification: Notification) { popover.contentViewController = nil; seen() }

    static func icon(isFilled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let ball = NSRect(x: 1.75, y: 1.75, width: 14.5, height: 14.5), lines = NSBezierPath()
            lines.appendOval(in: NSRect(x: 5.6, y: 1.75, width: 6.8, height: 14.5))
            lines.move(to: NSPoint(x: 1.75, y: 9)); lines.line(to: NSPoint(x: 16.25, y: 9))
            lines.move(to: NSPoint(x: 9, y: 1.75)); lines.line(to: NSPoint(x: 9, y: 16.25))
            lines.lineWidth = isFilled ? 1.1 : 1.2
            NSColor.black.set()
            if isFilled {
                NSBezierPath(ovalIn: ball.insetBy(dx: -0.6, dy: -0.6)).fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                lines.stroke()
            } else {
                let rim = NSBezierPath(ovalIn: ball); rim.lineWidth = 1.3
                rim.stroke(); lines.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

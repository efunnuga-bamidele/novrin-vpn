import Foundation

/// What the app is doing right now.
public enum Busy: Equatable, Sendable { case connect(String), disconnect, repair, killSwitch }

/// What the window, the popover and the menu bar say. No window here, so all of it can be tested.
public struct Words: Equatable, Sendable {
    public enum Mode: Equatable, Sendable { case off, connecting, connected }
    public enum Dot: Equatable, Sendable { case off, ok, attention, connecting }
    public enum Action: Equatable, Sendable { case connect, disconnect, repair, retryKillSwitch }
    public struct Button: Equatable, Sendable {
        public let label: String, action: Action?, isEnabled: Bool
    }

    public let records: Records, busy: Busy?, profiles: [ProfileStore.Entry], settings: Settings
    public init(records: Records, busy: Busy? = nil, profiles: [ProfileStore.Entry], settings: Settings) { self.records = records; self.busy = busy; self.profiles = profiles; self.settings = settings }

    static let empty = "Add your home server: on your Novrin Server PC open Novrin VPN → Add a device, then import the .conf file it made, or drop it here."
    static let blocking = "The kill switch is blocking the internet until the VPN connects."

    private var target: String? { if case .connect(let name) = busy, records.tunnel == nil { name } else { nil } }
    public var mode: Mode { records.tunnel != nil ? .connected : target != nil ? .connecting : .off }
    public var profile: String { records.tunnel?.profile ?? target ?? "" }
    public var server: String { records.tunnel?.server ?? profiles.first { $0.name == target }?.server ?? "" }
    /// The profile Connect uses
    public var next: String? { settings.pick(profiles.map(\.name)) }
    var isBlocking: Bool { records.killSwitch == .on && mode != .connected }
    public var warning: String? { if case .failed(let why) = records.killSwitch { "Kill switch NOT in force: \(why.text)" } else { nil } }

    // MARK: The large card

    public var chip: String { switch mode { case .connected: "Connected"; case .connecting: "Connecting"; case .off: "Off" } }
    public var headline: String {
        switch mode {
        case .connected: "Connected · \(profile)"
        case .connecting: "Connecting…"
        case .off: profiles.isEmpty ? "No server added yet" : "Not connected"
        }
    }
    public var line: String {
        if mode != .off { return server.isEmpty ? "" : "Exit: \(Self.host(server))" }
        return profiles.isEmpty ? Self.empty : next.map { "Profile: \($0)" } ?? ""
    }
    public func detail(at now: Date) -> String {
        switch mode {
        case .connected: records.tunnel?.since == nil ? "WireGuard" : "WireGuard · connected for \(elapsed(now))"
        case .connecting: "Your Mac asks for your password to start the tunnel."
        case .off: isBlocking ? Self.blocking : ""
        }
    }

    public var main: Button {
        switch mode {
        case .connecting: Button(label: "Connecting…", action: nil, isEnabled: false)
        case .connected: Button(label: busy == .disconnect ? "Disconnecting…" : "Disconnect", action: .disconnect, isEnabled: busy == nil)
        case .off: Button(label: "Connect", action: .connect, isEnabled: busy == nil && next != nil)
        }
    }
    /// Offered while off with DNS servers left to put back
    public var repair: Button? {
        guard mode == .off, records.dnsSaved else { return nil }
        return Button(label: busy == .repair ? "Restoring…" : "Restore network settings", action: .repair, isEnabled: busy == nil)
    }

    // MARK: The tiles

    public struct Tile: Equatable, Sendable {
        public let text: String, dot: Dot?
        public init(text: String, dot: Dot?) { self.text = text; self.dot = dot }
    }
    public var profilesTile: Tile { Tile(text: profiles.isEmpty ? "None yet" : profiles.count == 1 ? "1 profile" : "\(profiles.count) profiles", dot: profiles.isEmpty ? .off : .ok) }
    public var killSwitchTile: Tile {
        if let warning { return Tile(text: warning, dot: .attention) }
        return Tile(text: isBlocking ? "Blocking the internet" : "Blocks the internet if the tunnel drops", dot: isBlocking ? .attention : records.killSwitch == .on ? .ok : .off)
    }
    /// One that failed still shows as on: it was never turned off.
    public var killSwitchIsOn: Bool { records.killSwitch != .off }
    public var retry: Button? { warning == nil ? nil : Button(label: "Try again", action: .retryKillSwitch, isEnabled: busy == nil) }
    public var reconnectTile: Tile { Tile(text: settings.lastProfile.isEmpty ? "Nothing yet" : "Last: \(settings.lastProfile)", dot: nil) }
    public var serverTile: Tile {
        switch mode {
        case .connected: Tile(text: Self.host(server), dot: .ok)
        case .connecting: Tile(text: "Connecting…", dot: .connecting)
        case .off: Tile(text: "Not connected", dot: .off)
        }
    }
    public struct Row: Equatable, Sendable, Identifiable { public let name, value: String; public var id: String { name } }
    public func numbers(at now: Date) -> [Row] {
        guard let t = records.tunnel else { return [] }
        return [Row(name: "Handshake", value: Self.ago(t.handshake, now)), Row(name: "Received", value: Self.bytes(t.received)), Row(name: "Sent", value: Self.bytes(t.sent))]
    }

    // MARK: The popover and the menu bar

    public var dot: Dot { warning != nil ? .attention : mode == .connected ? .ok : mode == .connecting ? .connecting : isBlocking ? .attention : .off }
    public var shortLine: String { mode == .connected ? "Connected" : headline }
    public var under: String {
        if mode == .off { return profiles.isEmpty ? "" : line }
        return profile + (server.isEmpty ? "" : " · exit \(Self.host(server))")
    }
    public func shortDetail(at now: Date) -> String { mode == .connected ? records.tunnel?.since == nil ? "WireGuard" : "WireGuard · \(elapsed(now))" : "" }
    public var hint: String {
        if let warning { return warning }
        return mode != .off ? "" : isBlocking ? Self.blocking : profiles.isEmpty ? "Open Novrin VPN to import a profile." : ""
    }
    public var tip: String {
        let kill = records.killSwitch == .on ? " Kill switch on." : warning.map { " \($0)" } ?? ""
        switch mode {
        case .connected: return "Novrin VPN: connected to \(profile) (\(server)).\(kill)"
        case .connecting: return "Novrin VPN: connecting to \(profile)…\(kill)"
        case .off: return "Novrin VPN: off.\(kill)"
        }
    }

    // MARK: The profiles list

    public struct ProfileRow: Equatable, Sendable, Identifiable {
        public let name, host: String, isCurrent, canConnect, canRemove: Bool
        public var id: String { name }
    }
    public var rows: [ProfileRow] {
        profiles.map { p in
            let current = mode != .off && profile == p.name
            return ProfileRow(name: p.name, host: Self.host(p.server), isCurrent: current, canConnect: mode == .off && busy == nil, canRemove: !current && busy == nil)
        }
    }

    // MARK: Small pieces

    /// "home.example:51820" → "home.example"; an IPv6 address loses its brackets.
    static func host(_ server: String) -> String {
        guard let colon = server.lastIndex(of: ":"), Shape.digits.matches(String(server[server.index(after: colon)...])) else { return server }
        let host = server[..<colon]
        return host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : String(host)
    }
    private func elapsed(_ now: Date) -> String { records.tunnel?.since.map { Self.elapsed($0, now) } ?? "" }
    static func elapsed(_ since: Int, _ now: Date) -> String {
        let s = max(0, Int((now.timeIntervalSince1970 - Double(since)).rounded(.down)))
        return s < 3600 ? String(format: "%02d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
    static func bytes(_ n: Int?) -> String {
        guard let n else { return "" }
        var v = Double(n), unit = 0
        while v >= 1024, unit < 4 { v /= 1024; unit += 1 }
        return unit == 0 ? "\(n) B" : String(format: "%.1f", v) + " " + ["B", "KB", "MB", "GB", "TB"][unit]
    }
    static func ago(_ then: Int?, _ now: Date) -> String {
        guard let then, then != 0 else { return "Not yet" }
        let s = max(0, Int((now.timeIntervalSince1970 - Double(then)).rounded(.down)))
        return s < 60 ? "\(s) s ago" : s < 3600 ? "\(s / 60) min ago" : "\(s / 3600) h ago"
    }

    /// A failed action as a sentence. A dismissed password prompt is no failure, and nothing said here holds a key.
    public static func problem(_ error: any Error) -> (text: String, isCalm: Bool) {
        if let refusal = error as? Refusal { return (refusal.message, false) }
        if let failure = error as? CommandFailure, failure.isCancelled { return ("Cancelled.", true) }
        let said = (error as? CommandFailure)?.said ?? error.localizedDescription
        let detail = Redact.keys(said).trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").suffix(3).joined(separator: " ")
        return (detail.isEmpty ? "That did not work." : "That did not work: \(detail)", false)
    }
}

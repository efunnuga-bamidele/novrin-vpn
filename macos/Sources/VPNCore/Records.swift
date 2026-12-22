import Foundation

/// What the root helper wrote down: the tunnel, its numbers and the kill switch. No keys.
public struct Records: Equatable, Sendable {
    public struct Tunnel: Equatable, Sendable {
        public let profile, server, interface: String
        /// Seconds since 1970
        public let since, handshake, received, sent: Int?
        public init(profile: String, server: String, interface: String, since: Int?, handshake: Int?, received: Int?, sent: Int?) {
            self.profile = profile; self.server = server; self.interface = interface
            self.since = since; self.handshake = handshake; self.received = received; self.sent = sent
        }
    }
    public enum Switch: Equatable, Sendable { case off, on, failed(Reason) }
    /// Why the kill switch could not be put in force when the Mac started.
    public enum Reason: String, Sendable, CaseIterable {
        case pfDisabled = "pf-disabled", noAnchor = "no-anchor", notLoaded = "not-loaded", unknown
        var text: String {
            switch self {
            case .pfDisabled: "the Mac's firewall (pf) is turned off. Another app may have turned it off."
            case .noAnchor: "the Mac's firewall isn't using Apple's rules. Another app may have replaced them."
            case .notLoaded: "the Mac's firewall refused the rules."
            case .unknown: "the reason is unknown."
            }
        }
    }
    public var tunnel: Tunnel?, killSwitch = Switch.off
    /// DNS servers are still to be put back, after a restart or a crash while connected.
    public var dnsSaved = false
    public init(tunnel: Tunnel? = nil, killSwitch: Switch = .off, dnsSaved: Bool = false) { self.tunnel = tunnel; self.killSwitch = killSwitch; self.dnsSaved = dnsSaved }

    /// `run`: the records' folder. `support`: the helper's own. A tunnel counts only while its interface is there.
    public static func read(run: URL, support: URL, isUp: (String) -> Bool) -> Records {
        func values(_ name: String) -> [String: String] {
            var out: [String: String] = [:]
            guard let data = try? Data(contentsOf: run.appending(path: name)) else { return out }
            for line in data.split(separator: 10) {
                guard let equals = line.firstIndex(of: UInt8(ascii: "=")), equals != line.startIndex else { continue }
                out[String(decoding: line[..<equals], as: UTF8.self)] = String(decoding: line[line.index(after: equals)...], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return out
        }
        func number(_ text: String?) -> Int? { text.flatMap { Shape.digits.matches($0) ? Int($0) : nil } }
        var found = Records(dnsSaved: FileManager.default.fileExists(atPath: support.appending(path: "dns.saved").path))
        let state = values("state"), kill = values("killswitch")
        if let name = state["iface"], Shape.tunnel.matches(name), isUp(name) {
            let stats = values("stats")
            found.tunnel = Tunnel(profile: state["profile"] ?? "", server: state["server"] ?? "", interface: name, since: number(state["since"]),
                                  handshake: number(stats["handshake"]), received: number(stats["rx"]), sent: number(stats["tx"]))
        }
        switch kill["state"] {
        case "loaded": found.killSwitch = .on
        case "failed": found.killSwitch = .failed(Reason(rawValue: kill["reason"] ?? "") ?? .unknown)
        default: break
        }
        return found
    }

    public static func interfaceIsUp(_ name: String) -> Bool { if_nametoindex(name) != 0 }
}

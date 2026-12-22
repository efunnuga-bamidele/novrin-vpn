import Foundation

public enum IPFamily: Int, Sendable { case v4 = 4, v6 = 6 }

/// The addresses the app and the root helper both take: IPv6 only in hex and colons, so no "::ffff:1.2.3.4" and no "%zone".
public enum IP {
    public static func family(_ text: String) -> IPFamily? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 4, parts.allSatisfy({ Shape.v4Part.matches($0) && Int($0)! <= 255 }) { return .v4 }
        var address = in6_addr()
        return Shape.v6.matches(text) && inet_pton(AF_INET6, text, &address) == 1 ? .v6 : nil
    }
    /// "10.0.0.2" → "10.0.0.2/32"; nil when it is not an address with a prefix in range.
    public static func range(_ text: String) -> String? {
        guard let g = Shape.cidr.groups(text), let ip = g[1], let family = family(ip) else { return nil }
        let most = family == .v4 ? 32 : 128
        guard let written = g[2] else { return "\(ip)/\(most)" }
        guard written == "0" || written.first != "0", let prefix = Int(written), prefix <= most else { return nil }
        return "\(ip)/\(prefix)"
    }
}

public struct Endpoint: Equatable, Sendable, CustomStringConvertible {
    /// An address or a name. The helper looks names up itself.
    public let host: String, port: Int
    public init(host: String, port: Int) { self.host = host; self.port = port }
    init?(_ text: String) {
        guard let g = Shape.endpoint.groups(text), let host = g[1] ?? g[2], let port = Int(g[3]!), port <= 65535 else { return nil }
        let family = IP.family(host)
        guard g[1] != nil ? family == .v6 : family != nil || Shape.host.matches(host) else { return nil }
        self.init(host: host, port: port)
    }
    public var description: String { IP.family(host) == .v6 ? "[\(host)]:\(port)" : "\(host):\(port)" }
}

/// A WireGuard .conf made by Novrin Server, read and checked. No error here holds a key: it names the line, never its value.
public struct Profile: Equatable, Sendable {
    public struct Peer: Equatable, Sendable {
        var publicKey = "", presharedKey = "", allowed: [String] = [], endpoint: Endpoint?, keepalive = 0
    }
    var privateKey = "", listenPort = 0, peers: [Peer] = []
    public private(set) var addresses: [String] = [], dns: [String] = [], mtu = 0

    static let largest = 65536
    /// wg-quick settings that only run commands or matter on Linux: read and left out.
    private static let ignored: Set<String> = ["table", "preup", "postup", "predown", "postdown", "saveconfig", "fwmark"]

    public init(_ text: String) throws {
        guard text.utf8.count <= Self.largest else { throw Refusal("This file is too large to be a WireGuard file.") }
        enum Section { case interface, peer }
        var section: Section?, interfaces = 0
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        func trim(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: edges) }

        for (n, raw) in text.utf8.split(separator: 10, omittingEmptySubsequences: false).enumerated() {
            let line = trim(String(decoding: raw.prefix { $0 != UInt8(ascii: "#") && $0 != UInt8(ascii: ";") }, as: UTF8.self))
            if line.isEmpty { continue }
            if line.hasPrefix("["), line.hasSuffix("]") {
                switch trim(line.dropFirst().dropLast()).lowercased() {
                case "interface": section = .interface; interfaces += 1
                case "peer": section = .peer; peers.append(Peer())
                default: throw Refusal("Line \(n + 1): unknown section.")
                }
                continue
            }
            guard let section, let equals = line.firstIndex(of: "="), equals != line.startIndex else { throw Refusal("Line \(n + 1) is not a \"Key = value\" line of a section.") }
            let key = trim(line[..<equals]).lowercased(), value = trim(line[line.index(after: equals)...])
            func bad(_ what: String) -> Refusal { Refusal("Line \(n + 1): \(what) is not valid.") }
            func list() -> [String] { value.split(separator: ",").map(trim).filter { !$0.isEmpty } }
            func secret(_ what: String) throws -> String { guard Shape.key.matches(value) else { throw bad(what) }; return value }
            func number(_ what: String, _ range: ClosedRange<Int>) throws -> Int {
                guard Shape.digits.matches(value), let v = Int(value), range.contains(v) else { throw bad(what) }
                return v
            }
            func ranges(_ what: String) throws -> [String] { try list().map { guard let r = IP.range($0) else { throw bad(what) }; return r } }

            switch (section, key) {
            case (.interface, "privatekey"): privateKey = try secret("PrivateKey")
            case (.interface, "address"): addresses += try ranges("Address")
            case (.interface, "dns"):
                guard list().allSatisfy({ IP.family($0) != nil }) else { throw bad("DNS (only addresses are used)") }
                dns += list()
            case (.interface, "mtu"): mtu = try number("MTU", 1280...9000)
            case (.interface, "listenport"): listenPort = try number("ListenPort", 1...65535)
            case (.interface, let k) where Self.ignored.contains(k): break
            case (.peer, "publickey"): peers[peers.count - 1].publicKey = try secret("PublicKey")
            case (.peer, "presharedkey"): peers[peers.count - 1].presharedKey = try secret("PresharedKey")
            case (.peer, "allowedips"): peers[peers.count - 1].allowed += try ranges("AllowedIPs")
            case (.peer, "endpoint"):
                guard let e = Endpoint(value) else { throw bad("Endpoint") }
                peers[peers.count - 1].endpoint = e
            case (.peer, "persistentkeepalive"): peers[peers.count - 1].keepalive = try number("PersistentKeepalive", 0...65535)
            default: throw Refusal("Line \(n + 1): unknown setting.")
            }
        }
        guard interfaces == 1, !privateKey.isEmpty, peers.contains(where: { $0.endpoint != nil }) else {
            throw Refusal("This is not a WireGuard file. Use the file Novrin Server made: it has an [Interface] section with a PrivateKey and a [Peer] section with an Endpoint.")
        }
        guard !addresses.isEmpty else { throw Refusal("The file has no Address for this device.") }
        for i in peers.indices {
            guard !peers[i].publicKey.isEmpty else { throw Refusal("A [Peer] has no PublicKey.") }
            // As on Linux: a full tunnel for IPv4 takes IPv6 too, so IPv6 cannot go around it.
            if peers[i].allowed.contains("0.0.0.0/0"), !peers[i].allowed.contains("::/0") { peers[i].allowed.append("::/0") }
        }
    }

    /// The servers, in the file's order.
    public var endpoints: [Endpoint] { peers.compactMap(\.endpoint) }
    /// The first server, for the profile list.
    public var server: String { endpoints.first?.description ?? "" }

    /// What the helper routes into the tunnel. A default route goes in as two halves, so the Mac's own one stays for reaching the server.
    public var routes: [String] {
        var out: [String] = []
        for route in peers.flatMap(\.allowed) {
            for part in route == "0.0.0.0/0" ? ["0.0.0.0/1", "128.0.0.0/1"] : route == "::/0" ? ["::/1", "8000::/1"] : [route] where !out.contains(part) { out.append(part) }
        }
        return out
    }

    /// The file for `wg setconf`: keys and peers only.
    public var setconf: String {
        var lines = ["[Interface]", "PrivateKey = \(privateKey)"]
        if listenPort > 0 { lines.append("ListenPort = \(listenPort)") }
        for p in peers {
            lines += ["", "[Peer]", "PublicKey = \(p.publicKey)"]
            if !p.presharedKey.isEmpty { lines.append("PresharedKey = \(p.presharedKey)") }
            if !p.allowed.isEmpty { lines.append("AllowedIPs = \(p.allowed.joined(separator: ", "))") }
            if let e = p.endpoint { lines.append("Endpoint = \(e)") }
            if p.keepalive > 0 { lines.append("PersistentKeepalive = \(p.keepalive)") }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

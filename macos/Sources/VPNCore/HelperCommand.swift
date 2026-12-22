import Foundation
import MachO

/// The root helper's command line, and the AppleScript that runs it behind macOS's own password prompt. Every value is
/// checked here, and again by the helper.
public enum HelperCommand {
    struct BadValue: Error, LocalizedError {
        let what: String
        var errorDescription: String? { "\(what) the helper cannot take." }
    }
    struct Damaged: Error, LocalizedError { let errorDescription: String? = "This copy of Novrin VPN is damaged. Download it again." }
    private static func check(_ ok: Bool, _ what: String) throws { if !ok { throw BadValue(what: what) } }
    static func path(_ p: String) throws -> String {
        try check(Shape.path.matches(p) && !p.split(separator: "/").contains { $0 == ".." || $0 == "." }, "A file path")
        return p
    }

    /// `config`: the file for `wg setconf`. `uid`: who owns the files the app passes; the helper refuses anyone else's.
    public static func up(name: String, profile: Profile, config: String, uid: uid_t) throws -> [String] {
        try up(name: name, server: profile.server, config: config, uid: uid, addresses: profile.addresses, dns: profile.dns, mtu: profile.mtu, routes: profile.routes, endpoints: profile.endpoints)
    }
    static func up(name: String, server: String, config: String, uid: uid_t, addresses: [String], dns: [String], mtu: Int, routes: [String], endpoints: [Endpoint]) throws -> [String] {
        try check(Shape.name.matches(name), "A profile name")
        try check(Shape.server.matches(server), "A server")
        var args = ["up", "--profile", name, "--server", server, "--conf", try path(config), "--uid", String(uid)]
        for a in addresses { try check(IP.range(a) != nil, "An address"); args += ["--addr", IP.range(a)!] }
        for d in dns { try check(IP.family(d) != nil, "A DNS server"); args += ["--dns", d] }
        if mtu != 0 { try check((1280...9000).contains(mtu), "An MTU"); args += ["--mtu", String(mtu)] }
        for r in routes { try check(IP.range(r) != nil, "A route"); args += ["--route", IP.range(r)!] }
        try check(!endpoints.isEmpty, "No server address")
        for e in endpoints {
            try check((IP.family(e.host) != nil || Shape.host.matches(e.host)) && (1...65535).contains(e.port), "An endpoint")
            args += ["--endpoint", e.description]
        }
        return args
    }
    /// Also the repair: with no tunnel up it puts back the DNS servers an earlier one left.
    public static let down = ["down"]
    public static func killSwitchOn(rules: String, uid: uid_t) throws -> [String] { ["killswitch-on", "--rules", try path(rules), "--uid", String(uid)] }
    public static let killSwitchOff = ["killswitch-off"]

    // MARK: Running it as root

    /// Where the helper and its tools run from, owned by root. The app's own copies are only ever read: its user can change them.
    public static let support = "/Library/Application Support/Novrin VPN"
    static let rootPath = "/usr/bin:/bin:/usr/sbin:/sbin"
    static let tools = ["novrin-vpn-helper", "wg", "wireguard-go"]

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The SHA-256 of each of the three files, as `build-app.sh` put them into this program itself. Another program of this
    /// user can change the files in the app's folder, but not what the running, signed app holds.
    public static let sums: [String: String] = {
        var size: UInt = 0
        guard let header = _dyld_get_image_header(0), let start = header.withMemoryRebound(to: mach_header_64.self, capacity: 1, { getsectiondata($0, "__TEXT", "__novrin_helper", &size) }) else { return [:] }
        return sums(in: String(decoding: UnsafeBufferPointer(start: start, count: Int(size)), as: UTF8.self))
    }()
    /// Lines of a sum and a name, as `shasum` writes them.
    static func sums(in text: String) -> [String: String] {
        Dictionary(text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ")
            return parts.count == 2 ? (String(parts[1]), String(parts[0])) : nil
        }, uniquingKeysWith: { a, _ in a })
    }

    /// Installs the three files when what is installed is not exactly what this app was made with, then runs the installed
    /// helper. A copy is checked where only root can change it, before it takes its place, and until then nobody else can open it:
    /// a program that had it open could change it after the check.
    static func rootScript(_ sources: [String: String], _ args: [String], sums: [String: String], support: String = support) throws -> String {
        let top = try path(support), bin = top + "/bin"
        let install = try tools.map { tool in
            let from = quote(try path(sources[tool] ?? "")), to = quote("\(bin)/\(tool)"), new = quote("\(bin)/.\(tool).new")
            let sum = sums[tool] ?? ""
            guard Shape("[0-9a-f]{64}").matches(sum) else { throw Damaged() }
            func isRight(_ file: String) -> String { "[ \"$(shasum -a 256 < \(file) 2>/dev/null)\" = '\(sum)  -' ]" }
            return "{ \(isRight(to)) || { rm -f \(new) && cp \(from) \(new) && chown root:wheel \(new) && { \(isRight(new)) || { rm -f \(new); echo 'novrin-vpn-helper: a file in the app was changed; download Novrin VPN again' >&2; false; }; } && chmod 0755 \(new) && mv -f \(new) \(to); }; }"
        }
        let steps = ["umask 077", "mkdir -p \(quote(bin))", "chown root:wheel \(quote(top)) \(quote(bin))", "chmod 0755 \(quote(top)) \(quote(bin))"] + install
        return steps.joined(separator: " && ") + " || { echo 'novrin-vpn-helper: could not install the helper' >&2; exit 1; }; exec /bin/bash --noprofile --norc "
            + (["\(bin)/novrin-vpn-helper"] + args).map(quote).joined(separator: " ")
    }
    /// That script in an emptied environment: nothing of the caller's reaches a root shell.
    static func privileged(_ sources: [String: String], _ args: [String], sums: [String: String], support: String = support, path: String = rootPath) throws -> String {
        try check(Shape("/[A-Za-z0-9/._-]*(:/[A-Za-z0-9/._-]*)*").matches(path), "A PATH")
        return "exec /usr/bin/env -i PATH=\(path) HOME=/var/root /bin/sh -c \(quote(try rootScript(sources, args, sums: sums, support: support)))"
    }
    static func appleScript(_ sources: [String: String], _ args: [String], sums: [String: String]) throws -> String {
        let command = try privileged(sources, args, sums: sums).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(command)\" with administrator privileges with prompt \"Novrin VPN needs your password to change the network.\""
    }

    /// Asks for the password and runs the helper. `resources`: the app's Resources folder.
    public static func runAsRoot(_ args: [String], resources: String) async throws {
        let sources = ["novrin-vpn-helper": "\(resources)/novrin-vpn-helper", "wg": "\(resources)/bin/wg", "wireguard-go": "\(resources)/bin/wireguard-go"]
        try await Command.run("/usr/bin/osascript", ["-e", try appleScript(sources, args, sums: sums)], environment: ["PATH": rootPath])
    }
}

/// A program that ended badly, with what it said.
public struct CommandFailure: Error, Sendable {
    public let status: Int32, said: String
    public init(status: Int32, said: String) { self.status = status; self.said = said }
    /// osascript's answer when the password prompt is dismissed.
    public var isCancelled: Bool { said.contains("-128") || said.range(of: "User canceled", options: .caseInsensitive) != nil }
}

public enum Command {
    @discardableResult public static func run(_ program: String, _ args: [String], environment: [String: String]) async throws -> String {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), out = Pipe(), err = Pipe(), ended = DispatchSemaphore(value: 0)
                process.executableURL = URL(filePath: program); process.arguments = args; process.environment = environment
                process.standardInput = FileHandle.nullDevice; process.standardOutput = out; process.standardError = err
                process.terminationHandler = { _ in ended.signal() }
                do { try process.run() } catch { return done.resume(throwing: error) }
                // Both at once: a program stops when a pipe nobody reads is full.
                nonisolated(unsafe) var said = Data()
                let read = DispatchGroup()
                DispatchQueue.global().async(group: read) { said = err.fileHandleForReading.readDataToEndOfFile() }
                let answer = out.fileHandleForReading.readDataToEndOfFile()
                read.wait(); ended.wait()
                if process.terminationReason == .exit, process.terminationStatus == 0 { done.resume(returning: String(decoding: answer, as: UTF8.self)) }
                else { done.resume(throwing: CommandFailure(status: process.terminationStatus, said: String(decoding: said, as: UTF8.self))) }
            }
        }
    }
}

import Foundation
import NovrinKit

/// Imported profiles, each locked in its own file. index.json keeps each one's server, and no key.
///
/// Versions before 2.2 wrote NAME.conf.enc, locked with a key of their own. Those are listed too, and are moved over the
/// first time one is needed. The old file stays until the profile is removed, so going back to an older version works;
/// one imported there again is newer than ours, and is moved over again.
public struct ProfileStore: Sendable {
    public struct Entry: Equatable, Sendable, Identifiable {
        public let name, server: String
        public var id: String { name }
        public init(name: String, server: String) { self.name = name; self.server = server }
    }
    private struct Info: Codable { var endpoint: String }

    let folder: AppFolder, vault: Vault
    public init(folder: AppFolder, vault: Vault) { self.folder = folder; self.vault = vault }

    private static let changing = NSLock()
    private static let new = ".profile", old = ".conf.enc", index = "index.json"
    private func has(_ name: String, _ ending: String) -> Bool { FileManager.default.fileExists(atPath: folder.file(name + ending).path) }

    private func servers() -> [String: Info] {
        guard let data = try? Data(contentsOf: folder.file(Self.index)), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return all.compactMapValues { ($0 as? [String: Any])?["endpoint"] as? String }.mapValues(Info.init)
    }
    private func write(_ servers: [String: Info]) throws {
        try folder.write(try JSONStore<[String: Info]>.encoder.encode(servers), to: Self.index)
    }

    /// The files say which profiles there are; a lost index only loses the server's name in the list.
    public func list() -> [Entry] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? [], servers = servers()
        let names = files.compactMap { f in [Self.new, Self.old].first { f.hasSuffix($0) }.map { String(f.dropLast($0.count)) } }.filter(Shape.name.matches)
        return Set(names).sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }.map { Entry(name: $0, server: servers[$0]?.endpoint ?? "") }
    }

    /// "My Home.conf" → "My_Home"
    public static func name(for file: URL) -> String {
        var base = file.lastPathComponent.precomposedStringWithCanonicalMapping
        if base.lowercased().hasSuffix(".conf") { base = String(base.dropLast(5)) }
        let plain = base.utf16.map { u in Shape.name.matches("_" + String(decoding: [u], as: UTF16.self)) ? String(decoding: [u], as: UTF16.self) : "_" }.joined()
        let name = String(plain.drop { $0 == "." || $0 == "-" }.prefix(48))
        return name.isEmpty ? "profile" : name
    }

    @discardableResult public func add(_ name: String, _ text: String) throws -> Entry {
        guard Shape.name.matches(name) else { throw Refusal("A profile name is 1-48 letters, digits, _ . or -, not starting with . or -.") }
        let profile = try Profile(text)
        // First, because macOS may ask about the Keychain; nothing may change between the check and the writing.
        let sealed = try vault.seal(text, name: name)
        Self.changing.lock(); defer { Self.changing.unlock() }
        // The Mac's disk takes "Home" and "home" for the same file.
        if let there = list().first(where: { $0.name.lowercased() == name.lowercased() }) { throw Refusal("A profile named \(there.name) already exists. Remove it first, or rename the file.") }
        var servers = servers()
        servers[name] = Info(endpoint: profile.server)
        try write(servers)
        try folder.write(sealed, to: name + Self.new)
        return Entry(name: name, server: profile.server)
    }

    public func read(_ name: String) throws -> Profile {
        guard Shape.name.matches(name), has(name, Self.new) || has(name, Self.old) else { throw Refusal("There is no profile named \(name).") }
        // It could not be brought over from the earlier version.
        guard !isFromEarlier(name) else { throw Vault.damaged }
        return try Profile(try vault.open(try Data(contentsOf: folder.file(name + Self.new)), name: name))
    }

    public func remove(_ name: String) throws {
        guard Shape.name.matches(name), has(name, Self.new) || has(name, Self.old) else { throw Refusal("There is no profile named \(name).") }
        Self.changing.lock(); defer { Self.changing.unlock() }
        for ending in [Self.new, Self.old] where has(name, ending) { try FileManager.default.removeItem(at: folder.file(name + ending)) }
        var servers = servers()
        servers[name] = nil
        try write(servers)
    }

    // MARK: From the earlier version

    public func isFromEarlier(_ name: String) -> Bool {
        guard Shape.name.matches(name), let old = written(name, Self.old) else { return false }
        return written(name, Self.new).map { $0 < old } ?? true
    }
    private func written(_ name: String, _ ending: String) -> Date? { (try? FileManager.default.attributesOfItem(atPath: folder.file(name + ending).path))?[.modificationDate] as? Date }
    /// Moves every profile of the earlier version over, so its key is asked for only once. One that is damaged is left as it is.
    public func bringOver() throws {
        let names = list().map(\.name).filter(isFromEarlier)
        guard !names.isEmpty else { return }
        let password = try vault.oldPassword()
        for name in names {
            guard let text = try? Vault.openOld(try Data(contentsOf: folder.file(name + Self.old)), password: password), (try? Profile(text)) != nil else { continue }
            try folder.write(try vault.seal(text, name: name), to: name + Self.new)
        }
    }
}

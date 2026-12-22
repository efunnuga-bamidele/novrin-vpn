import Foundation
import NovrinKit

/// settings.json, the same file as before version 2.2. A value that makes no sense becomes its default.
public struct Settings: Equatable, Sendable, Codable {
    public enum Style: String, CaseIterable, Sendable, Codable { case novrin, violet, emerald, ember }
    public var reconnectLast = true, colourStyle = Style.novrin, openAtLogin = false, lastProfile = ""
    public init() {}

    enum CodingKeys: CodingKey { case reconnectLast, colourStyle, openAtLogin, lastProfile }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(Bool.self, forKey: .reconnectLast) { reconnectLast = v }
        if let v = try? c.decode(Bool.self, forKey: .openAtLogin) { openAtLogin = v }
        if let v = try? c.decode(Style.self, forKey: .colourStyle) { colourStyle = v }
        if let v = try? c.decode(String.self, forKey: .lastProfile), Shape.name.matches(v) { lastProfile = v }
    }

    static let file = "settings.json"
    public static func load(_ folder: AppFolder) -> Settings {
        (try? Data(contentsOf: folder.file(file))).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
    public func save(_ folder: AppFolder) throws { try JSONStore<Settings>(folder: folder, name: Self.file).save(self) }

    /// The profile Connect uses: the last one while that is wanted and it is still there, else the first.
    public func pick(_ names: [String]) -> String? { reconnectLast && names.contains(lastProfile) ? lastProfile : names.first }
}

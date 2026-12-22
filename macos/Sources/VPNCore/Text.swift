import Foundation

/// A sentence for the person using the app. It never holds a key.
public struct Refusal: Error, Equatable, Sendable, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// A pattern the whole text must match. Compared by code unit, so nothing that only looks like an allowed letter gets through.
struct Shape: Sendable {
    private let regex: NSRegularExpression
    init(_ pattern: String) {
        guard let regex = try? NSRegularExpression(pattern: "\\A(?:\(pattern))\\z") else { preconditionFailure("Not a pattern: \(pattern)") }
        self.regex = regex
    }
    func matches(_ text: String) -> Bool { regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil }
    /// The groups of a match; nil for a group that took no part.
    func groups(_ text: String) -> [String?]? {
        let text = text as NSString
        guard let m = regex.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)) else { return nil }
        return (0..<m.numberOfRanges).map { let r = m.range(at: $0); return r.location == NSNotFound ? nil : text.substring(with: r) }
    }

    static let name = Shape("[A-Za-z0-9_][A-Za-z0-9_.-]{0,47}")
    static let host = Shape("[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?")
    static let key = Shape("[A-Za-z0-9+/]{42}[AEIMQUYcgkosw480]=")
    static let v4Part = Shape("0|[1-9][0-9]{0,2}")
    static let v6 = Shape("[0-9A-Fa-f:]{2,39}")
    static let cidr = Shape("([^/]+)(?:/([0-9]{1,3}))?")
    static let endpoint = Shape("(?:\\[([0-9A-Fa-f:.]+)\\]|([^:\\[\\]]+)):([1-9][0-9]{0,4})")
    static let digits = Shape("[0-9]+")
    static let tunnel = Shape("utun[0-9]{1,3}")
    /// The same as the helper's PATH_RE.
    static let path = Shape("/[A-Za-z0-9 ._/+()-]{1,255}")
    static let server = Shape("([A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?|\\[[0-9A-Fa-f:]{2,39}\\]):[1-9][0-9]{0,4}")
}

public enum Redact {
    /// Any WireGuard key in the text becomes [hidden].
    public static func keys(_ text: String) -> String {
        text.replacingOccurrences(of: "[A-Za-z0-9+/]{42,43}=", with: "[hidden]", options: .regularExpression)
    }
}

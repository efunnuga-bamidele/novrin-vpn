import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Locks and unlocks saved profiles.
public struct Vault: Sendable {
    /// The app's own key, made the first time one is needed. `create` false: nil when there is none yet.
    let key: @Sendable (_ create: Bool) throws -> SymmetricKey?
    /// The password versions before 2.2 (Electron) kept in the Keychain. macOS asks the person before it hands it over.
    let oldPassword: @Sendable () throws -> String

    public init(key: @escaping @Sendable (Bool) throws -> SymmetricKey?, oldPassword: @escaping @Sendable () throws -> String) { self.key = key; self.oldPassword = oldPassword }

    public static let keychain = Vault(
        key: { create in
            let item = Item(service: "Novrin VPN profiles", account: "Novrin VPN")
            if let data = try item.read() { return SymmetricKey(data: data) }
            guard create else { return nil }
            let key = SymmetricKey(size: .bits256)
            try item.add(key.withUnsafeBytes { Data($0) }, label: "Novrin VPN profiles")
            return key
        },
        oldPassword: {
            guard let data = try Item(service: "Novrin VPN Safe Storage", account: nil).read() else { throw Refusal("The key for this profile is no longer in your Keychain. Remove the profile, then import its file again.") }
            return String(decoding: data, as: UTF8.self)
        })

    static let damaged = Refusal("The saved profile is damaged. Remove it, then import its file again.")

    /// The profile's name is part of the seal, so one file cannot stand in for another.
    func seal(_ text: String, name: String) throws -> Data {
        guard let key = try key(true), let sealed = try AES.GCM.seal(Data(text.utf8), using: key, authenticating: Data(name.utf8)).combined else { throw Refusal("The profile could not be locked, so it was not saved.") }
        return sealed
    }
    func open(_ data: Data, name: String) throws -> String {
        guard let key = try key(false) else { throw Refusal("The key for this profile is no longer in your Keychain. Remove the profile, then import its file again.") }
        guard let box = try? AES.GCM.SealedBox(combined: data), let text = try? AES.GCM.open(box, using: key, authenticating: Data(name.utf8)) else { throw Self.damaged }
        return String(decoding: text, as: UTF8.self)
    }

    /// Chromium's format on macOS, which Electron's safeStorage uses: "v10", then AES-128-CBC with a key made from the password.
    static func openOld(_ data: Data, password: String) throws -> String {
        guard data.starts(with: Data("v10".utf8)) else { throw damaged }
        let locked = [UInt8](data.dropFirst(3)), salt = Array("saltysalt".utf8), start = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128), text = [UInt8](repeating: 0, count: locked.count + kCCBlockSizeAES128), length = 0
        guard CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, &key, key.count) == kCCSuccess,
              CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), key, key.count, start, locked, locked.count, &text, text.count, &length) == kCCSuccess
        else { throw damaged }
        return String(decoding: text[..<length], as: UTF8.self)
    }

    /// One password item in the login keychain
    private struct Item {
        let service: String, account: String?
        private var query: [CFString: Any] {
            var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
            if let account { q[kSecAttrAccount] = account }
            return q
        }
        func read() throws -> Data? {
            var found: CFTypeRef?
            let status = SecItemCopyMatching(query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = found as? Data else { throw Self.refusal(status) }
            return data
        }
        func add(_ data: Data, label: String) throws {
            let status = SecItemAdd(query.merging([kSecValueData: data, kSecAttrLabel: label]) { $1 } as CFDictionary, nil)
            guard status == errSecSuccess else { throw Self.refusal(status) }
        }
        static func refusal(_ status: OSStatus) -> Refusal {
            switch status {
            case errSecUserCanceled, errSecAuthFailed: Refusal("Without the key from your Keychain, the saved profile can't be read. Try again and choose Always Allow.")
            default: Refusal("Your Keychain could not be used: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")")
            }
        }
    }
}

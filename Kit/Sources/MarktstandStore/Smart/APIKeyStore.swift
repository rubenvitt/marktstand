import Foundation
import Security

/// Hält den Schlüssel aus Protokollen, `dump` und Fehlertexten heraus.
public struct APIKey: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let secret: String

    /// `nil`, wenn der Text kein Schlüssel sein kann. Zeilenumbrüche könnten sonst weitere Kopfzeilen einschleusen.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...512).contains(text.utf8.count), text.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else { return nil }
        secret = text
    }

    public var description: String { "APIKey(verborgen)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

public protocol APIKeyStore: Sendable {
    func key(for service: SmartService) throws -> APIKey?
    /// `nil` entfernt den Schlüssel.
    func set(_ key: APIKey?, for service: SmartService) throws
}

public struct KeychainError: Error { public let status: OSStatus }

/// Schlüsselbund, nur auf diesem Gerät: weder iCloud-Schlüsselbund noch Übertragung auf ein neues Gerät.
public struct KeychainKeyStore: APIKeyStore {
    public init() {}

    static func query(_ service: SmartService) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "dev.rubeen.marktstand.api-key",
            kSecAttrAccount: service.rawValue,
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    static func attributes(_ key: APIKey) -> [CFString: Any] {
        [
            kSecValueData: Data(key.secret.utf8),
            // Nach dem ersten Entsperren lesbar, damit die Warteschlange auch im Hintergrund weiterläuft.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
    }

    public func key(for service: SmartService) throws -> APIKey? {
        var query = Self.query(service)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return APIKey(String(decoding: data, as: UTF8.self))
    }

    public func set(_ key: APIKey?, for service: SmartService) throws {
        let query = Self.query(service)
        guard let key else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let attributes = Self.attributes(key)
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

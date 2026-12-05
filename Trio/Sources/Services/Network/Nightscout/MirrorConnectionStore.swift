import Foundation
import Security

enum MirrorConnectionStore {
    struct Connection: Codable {
        let server: URL
        let token: String
    }
    enum Failure: Error { case keychain(OSStatus), invalidRecord }
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "myTrio") + ".mirror",
            kSecAttrAccount as String: "nightscout-connection-v1",
            kSecAttrSynchronizable as String: false
        ]
    }
    static func save(_ connection: Connection) throws {
        _ = try MirrorReadClient(baseURL: connection.server, token: connection.token)
        let data = try JSONEncoder().encode(connection)
        let status = SecItemUpdate(query as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure.keychain(added) }
        } else if status != errSecSuccess {
            throw Failure.keychain(status)
        }
    }
    static func load() throws -> Connection? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = result as? Data else { throw Failure.invalidRecord }
        let connection = try JSONDecoder().decode(Connection.self, from: data)
        _ = try MirrorReadClient(baseURL: connection.server, token: connection.token)
        return connection
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure.keychain(status)
        }
    }
}

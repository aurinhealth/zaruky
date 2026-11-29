import CryptoKit
import Foundation
import Security

/// The user's own e-mail address for receipts: anything forwarded to it lands in the app.
/// The server side is the Cloudflare Worker in `Server/inbox`; it keeps a forwarded receipt
/// only until the app has downloaded it.
///
/// The app makes a random secret once and keeps it in iCloud Keychain, so all of the user's
/// devices share one address. The address is derived from the secret (the Worker does the
/// same), and every request carries the secret, so knowing the address is not enough to read it.
enum InboxService {
    /// Off until the domain is bought and the Worker runs (see Server/inbox/README.md).
    /// While off, the address isn't shown anywhere and the app never calls the server.
    static let isAvailable = false

    /// Must match MAIL_DOMAIN in Server/inbox/wrangler.toml.
    static let domain = "warrantyguard.com"
    static let baseURL = URL(string: "https://inbox.warrantyguard.com")!

    /// Shown in the store screenshots and the simulator demo.
    static let demoAddress = "k7m2x9qp4h@\(domain)"

    struct Item: Decodable, Identifiable, Hashable {
        let id: String
        /// pdf, jpg, png, heic, webp or html (the receipt was the text of the e-mail).
        let type: String
        let size: Int
        let subject: String
        let from: String
        let filename: String
        let received: String
    }

    enum InboxError: Error { case server(Int), notConfigured }

    // MARK: Address

    /// True once the user has opened their address; only then does the app check for e-mails.
    static var isSetUp: Bool { isAvailable && secret() != nil }

    /// The address, without making one.
    static var address: String? {
        if DemoMode.isOn { return demoAddress }
        return secret().map { "\(inboxID(for: $0))@\(domain)" }
    }

    /// Makes the address on first use and registers it with the server.
    @discardableResult
    static func setUp() async throws -> String {
        if DemoMode.isOn { return demoAddress }
        let secret = secret() ?? makeSecret()
        try await register(secret)
        return "\(inboxID(for: secret))@\(domain)"
    }

    /// A new address, e.g. when the old one gets spam. Receipts still waiting at the old one are deleted.
    static func replaceAddress() async throws -> String {
        if let old = secret() {
            _ = try await request("DELETE", "/v1/inbox", secret: old)
            UserDefaults.standard.removeObject(forKey: registeredKey(old))
        }
        deleteSecret()
        return try await setUp()
    }

    // MARK: Receipts waiting on the server

    static func pending() async throws -> [Item] {
        guard isAvailable, let secret = secret() else { return [] }
        try await register(secret)
        let data = try await request("GET", "/v1/items", secret: secret)
        struct List: Decodable { let items: [Item] }
        return try JSONDecoder().decode(List.self, from: data).items
    }

    static func download(_ item: Item) async throws -> Data {
        guard let secret = secret() else { throw InboxError.notConfigured }
        return try await request("GET", "/v1/items/\(item.id)", secret: secret)
    }

    /// Deletes a receipt from the server. False when another of the user's devices already took it.
    static func remove(_ item: Item) async throws -> Bool {
        guard let secret = secret() else { throw InboxError.notConfigured }
        do {
            _ = try await request("DELETE", "/v1/items/\(item.id)", secret: secret)
            return true
        } catch InboxError.server(404) {
            return false
        }
    }

    // MARK: Id

    /// 32 characters without look-alikes (no l, o, 0, 1); 5 bits each.
    static let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")

    /// The first 50 bits of SHA-256(secret) as 10 characters. Same as `inboxId` in Server/inbox/src/mail.js.
    static func inboxID(for secret: String) -> String {
        let digest = SHA256.hash(data: Data(secret.utf8))
        var out = ""
        var value: UInt32 = 0
        var bits = 0
        for byte in digest {
            value = (value << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 && out.count < 10 {
                out.append(alphabet[Int((value >> UInt32(bits - 5)) & 31)])
                bits -= 5
            }
            if out.count == 10 { break }
            value &= (1 << UInt32(bits)) - 1
        }
        return out
    }

    // MARK: Server

    private static func register(_ secret: String) async throws {
        let key = registeredKey(secret)
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        _ = try await request("POST", "/v1/inbox", secret: secret)
        UserDefaults.standard.set(true, forKey: key)
    }

    private static func registeredKey(_ secret: String) -> String { "inbox.registered.\(inboxID(for: secret))" }

    private static func request(_ method: String, _ path: String, secret: String) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw InboxError.server(status) }
        return data
    }

    // MARK: Keychain (synced through iCloud Keychain)

    private static let service = "cz.zaruky.app.inbox"
    private static let account = "secret"

    private static func secret() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func makeSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let secret = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: true,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: Data(secret.utf8),
        ]
        SecItemAdd(item as CFDictionary, nil)
        return secret
    }

    private static func deleteSecret() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

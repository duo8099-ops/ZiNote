import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct DeepSeekCredentials {
    static let local = Self(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NoteFlow", isDirectory: true))

    let directory: URL
    var useSecureEnclave = SecureEnclave.isAvailable
    var name = "DeepSeek"
    private var vaultURL: URL { directory.appendingPathComponent("Credentials/\(name).vault") }
    private var localKeyURL: URL { directory.appendingPathComponent("Protection/\(name).key") }

    func scoped(to name: String) -> Self {
        var credentials = self
        credentials.name = name
        return credentials
    }

    private struct Envelope: Codable {
        enum Protection: String, Codable { case secureEnclave, local }
        let version = 1
        var protection: Protection
        var ciphertext: Data
        var wrappedKey: Data?
        var peerPublicKey: Data?

        enum CodingKeys: String, CodingKey { case version, protection, ciphertext, wrappedKey, peerPublicKey }

        init(protection: Protection, ciphertext: Data, wrappedKey: Data? = nil, peerPublicKey: Data? = nil) {
            self.protection = protection
            self.ciphertext = ciphertext
            self.wrappedKey = wrappedKey
            self.peerPublicKey = peerPublicKey
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard try values.decode(Int.self, forKey: .version) == version else { throw Failure.unreadable }
            protection = try values.decode(Protection.self, forKey: .protection)
            ciphertext = try values.decode(Data.self, forKey: .ciphertext)
            wrappedKey = try values.decodeIfPresent(Data.self, forKey: .wrappedKey)
            peerPublicKey = try values.decodeIfPresent(Data.self, forKey: .peerPublicKey)
        }
    }

    enum Failure: LocalizedError {
        case missing, unreadable, cannotSave

        var errorDescription: String? {
            switch self {
            case .missing: "请先在「设置 → AI 功能」保存 API Key。"
            case .unreadable: "无法读取已保存的 API Key，请在「设置 → AI 功能」重新保存。"
            case .cannotSave: "无法加密保存 API Key，请重试。"
            }
        }
    }

    var isConfigured: Bool { FileManager.default.fileExists(atPath: vaultURL.path) }

    func load() throws -> String {
        guard isConfigured else { throw Failure.missing }
        do {
            let envelope = try PropertyListDecoder().decode(Envelope.self, from: Data(contentsOf: vaultURL))
            return try decrypt(envelope)
        } catch {
            throw Failure.unreadable
        }
    }

    func save(_ apiKey: String) throws {
        guard !apiKey.isEmpty else { throw Failure.missing }
        let plaintext = Data(apiKey.utf8)
        do {
            let envelope: Envelope
            if useSecureEnclave {
                guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                                                  .privateKeyUsage, nil) else { throw Failure.cannotSave }
                let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access, authenticationContext: Self.noninteractive())
                let peer = P256.KeyAgreement.PrivateKey().publicKey
                let secret = try enclave.sharedSecretFromKeyAgreement(with: peer)
                let ciphertext = try seal(plaintext, using: Self.deriveKey(secret))
                envelope = Envelope(protection: .secureEnclave, ciphertext: ciphertext,
                                    wrappedKey: enclave.dataRepresentation, peerPublicKey: peer.x963Representation)
            } else {
                let key = try softwareKey(createIfMissing: true)
                envelope = Envelope(protection: .local, ciphertext: try seal(plaintext, using: key))
            }
            // Verify the sealed record can be reopened before replacing a working credential.
            guard try decrypt(envelope) == apiKey else { throw Failure.cannotSave }
            try preparePrivateFolder(for: vaultURL)
            try PropertyListEncoder().encode(envelope).write(to: vaultURL, options: .atomic)
        } catch {
            throw Failure.cannotSave
        }
    }

    func remove() throws {
        if isConfigured { try FileManager.default.removeItem(at: vaultURL) }
        if FileManager.default.fileExists(atPath: localKeyURL.path) {
            try FileManager.default.removeItem(at: localKeyURL)
        }
    }

    private func decrypt(_ envelope: Envelope) throws -> String {
        let key: SymmetricKey
        switch envelope.protection {
        case .secureEnclave:
            guard let wrappedKey = envelope.wrappedKey, let publicBytes = envelope.peerPublicKey else { throw Failure.unreadable }
            let enclave = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: wrappedKey,
                                                                         authenticationContext: Self.noninteractive())
            let peer = try P256.KeyAgreement.PublicKey(x963Representation: publicBytes)
            key = Self.deriveKey(try enclave.sharedSecretFromKeyAgreement(with: peer))
        case .local:
            key = try softwareKey(createIfMissing: false)
        }
        let opened = try AES.GCM.open(AES.GCM.SealedBox(combined: envelope.ciphertext), using: key)
        guard let apiKey = String(data: opened, encoding: .utf8), !apiKey.isEmpty else { throw Failure.unreadable }
        return apiKey
    }

    private func seal(_ plaintext: Data, using key: SymmetricKey) throws -> Data {
        guard let box = try AES.GCM.seal(plaintext, using: key).combined else { throw Failure.cannotSave }
        return box
    }

    private func softwareKey(createIfMissing: Bool) throws -> SymmetricKey {
        if createIfMissing, !FileManager.default.fileExists(atPath: localKeyURL.path) {
            let generated = SymmetricKey(size: .bits256)
            let bytes = generated.withUnsafeBytes { Data($0) }
            try preparePrivateFolder(for: localKeyURL)
            do {
                try bytes.write(to: localKeyURL, options: .withoutOverwriting)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                // Another application instance created the key first.
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: localKeyURL.path)
        }
        let bytes = try Data(contentsOf: localKeyURL)
        guard bytes.count == 32 else { throw Failure.unreadable }
        return SymmetricKey(data: bytes)
    }

    private func preparePrivateFolder(for file: URL) throws {
        let folder = file.deletingLastPathComponent()
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        try FileManager.default.setAttributes(attributes, ofItemAtPath: folder.path)
    }

    private static func deriveKey(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("NoteFlow.DeepSeek.v1".utf8),
                                       sharedInfo: Data("API credential encryption".utf8), outputByteCount: 32)
    }

    private static func noninteractive() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }
}

// The previous releases used the file-based login keychain. These calls run only
// from the migration/cleanup buttons and explicitly disallow its authentication dialogs.
enum LegacyDeepSeekCredential {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "NoteFlow.DeepSeek",
        kSecAttrAccount as String: "api-key"
    ]

    static func migrate(to credentials: DeepSeekCredentials) throws -> Bool {
        let key: String = try withoutDialogs {
            var request = query
            request[kSecReturnData as String] = true
            var item: CFTypeRef?
            guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data, let key = String(data: data, encoding: .utf8),
                  !key.isEmpty else { throw Unavailable() }
            return key
        }
        try credentials.save(key)
        guard try credentials.load() == key else { throw DeepSeekCredentials.Failure.cannotSave }
        return remove()
    }

    static func remove() -> Bool {
        (try? withoutDialogs {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }) ?? false
    }

    struct Unavailable: LocalizedError {
        var errorDescription: String? { "无法静默读取旧密钥。请重新粘贴一次 API Key。" }
    }

    private static func withoutDialogs<T>(_ action: () throws -> T) throws -> T {
        var previous = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { throw Unavailable() }
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try action()
    }
}

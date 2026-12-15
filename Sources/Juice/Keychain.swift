import Foundation
import Security
import LocalAuthentication

/// Juice's own Keychain drawer. Nothing else reads or writes here.
///
/// The Claude token is *never* stored in a file, never logged, and never leaves
/// this machine except in the Authorization header to api.anthropic.com.
enum Keychain {
    static let service = "Juice"
    static let anthropicAccount = "anthropic-oauth-token"

    enum ReadResult: Equatable {
        case token(String), missing, blocked
    }

    // Automatic checks must never put a Keychain dialog in front of the user.
    static func read(account: String, interactive: Bool = false,
                     lookup: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching) -> ReadResult {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        // The file-based login Keychain ignores LAContext alone. These calls
        // are synchronous on the main thread, including the command-line tools.
        var previous: DarwinBoolean = false
        if !interactive {
            guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
                  SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { return .blocked }
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        var item: CFTypeRef?
        let status = lookup(query as CFDictionary, &item)
        if !interactive && SecKeychainSetUserInteractionAllowed(previous.boolValue) != errSecSuccess { return .blocked }
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else { return .blocked }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? .blocked : .token(trimmed)
    }

    @discardableResult
    static func write(account: String, value: String, addOnly: Bool = false) -> Bool {
        let data = Data(value.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if !addOnly {
            let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if status != errSecItemNotFound { return status == errSecSuccess }
        }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

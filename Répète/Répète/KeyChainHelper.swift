import Foundation
import Security
import LocalAuthentication

class KeychainHelper {
    static let shared = KeychainHelper()
    private init() {}
    
    // MARK: - Standard Save / Read / Delete (non-biometric)
    
    func save(_ data: Data, service: String, account: String) -> Bool {
        let query = [
            kSecClass as String       : kSecClassGenericPassword as String,
            kSecAttrService as String  : service,
            kSecAttrAccount as String  : account,
            kSecValueData as String    : data
        ] as [String : Any]

        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }
    
    func read(service: String, account: String) -> Data? {
        let query = [
            kSecClass as String       : kSecClassGenericPassword as String,
            kSecAttrService as String  : service,
            kSecAttrAccount as String  : account,
            kSecReturnData as String   : kCFBooleanTrue!,
            kSecMatchLimit as String   : kSecMatchLimitOne
        ] as [String : Any]

        var dataTypeRef: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)
        if status == errSecSuccess {
            return dataTypeRef as? Data
        }
        return nil
    }
    
    func delete(service: String, account: String) -> Bool {
        let query = [
            kSecClass as String       : kSecClassGenericPassword as String,
            kSecAttrService as String  : service,
            kSecAttrAccount as String  : account
        ] as [String : Any]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess
    }
    
    func exists(service: String, account: String) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true // Prevents main thread deadlock!
        
        let query = [
            kSecClass as String       : kSecClassGenericPassword as String,
            kSecAttrService as String  : service,
            kSecAttrAccount as String  : account,
            kSecUseAuthenticationContext as String : context
        ] as [String : Any]
        
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        // If it's errSecInteractionNotAllowed or errSecAuthFailed, it means the item DOES exist!
        return status != errSecItemNotFound
    }
    
    // MARK: - Biometric-Backed Save
    /// Saves data protected by kSecAccessControl (.userPresence).
    /// Reading this item will require Touch ID or the device passcode.
    @discardableResult
    func saveWithBiometrics(_ data: Data, service: String, account: String) -> Bool {
        var cfError: Unmanaged<CFError>?
        guard let accessControl = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .userPresence,
            &cfError
        ) else {
            print("Failed to create biometric access control: \(cfError.debugDescription)")
            return false
        }

        // Delete any existing item first
        let deleteQuery = [
            kSecClass as String       : kSecClassGenericPassword as String,
            kSecAttrService as String  : service,
            kSecAttrAccount as String  : account
        ] as [String : Any]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery = [
            kSecClass as String              : kSecClassGenericPassword as String,
            kSecAttrService as String         : service,
            kSecAttrAccount as String         : account,
            kSecAttrAccessControl as String   : accessControl,
            kSecValueData as String           : data
        ] as [String : Any]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status != errSecSuccess {
            print("Biometric Keychain save failed with status: \(status)")
        }
        return status == errSecSuccess
    }
    
    // MARK: - Biometric-Backed Async Read
    /// Reads a biometric-protected Keychain item asynchronously.
    /// macOS will display a system Touch ID / Password prompt automatically.
    /// Result is delivered on the main thread.
    func readWithBiometrics(service: String, account: String, prompt: String, completion: @escaping (Data?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let context = LAContext()
            context.localizedReason = prompt

            let query = [
                kSecClass as String                     : kSecClassGenericPassword as String,
                kSecAttrService as String                : service,
                kSecAttrAccount as String                : account,
                kSecReturnData as String                 : kCFBooleanTrue!,
                kSecMatchLimit as String                 : kSecMatchLimitOne,
                kSecUseAuthenticationContext as String   : context
            ] as [String : Any]

            var dataTypeRef: AnyObject?
            let status = withExtendedLifetime(context) {
                SecItemCopyMatching(query as CFDictionary, &dataTypeRef)
            }

            DispatchQueue.main.async {
                if status == errSecSuccess, let data = dataTypeRef as? Data {
                    completion(data)
                } else {
                    print("Biometric Keychain read failed or was cancelled. Status: \(status)")
                    completion(nil)
                }
            }
        }
    }
}


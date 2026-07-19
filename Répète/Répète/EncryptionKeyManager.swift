import Foundation
import CryptoKit
import LocalAuthentication

class EncryptionKeyManager {
    static let shared = EncryptionKeyManager()
    private init() {}
    
    private let serviceName = "com.yourname.ClipboardApp"
    private let accountName = "DatabaseEncryptionKey"
    
    // MARK: - Session Key (in-memory, wiped on lock)
    
    /// The active master key held in memory during an unlocked session.
    /// This is set after successful biometric authentication and cleared on lock.
    private(set) var activeMasterKey: SymmetricKey?
    
    /// Returns true if the session is currently unlocked and the key is in memory.
    var sessionIsActive: Bool { activeMasterKey != nil }
    
    // MARK: - Session Management
    
    /// Unlocks the session by reading the master key from the biometric-protected Keychain.
    /// macOS will show a Touch ID / Password prompt exactly once.
    /// On success, the key is stored in memory for the session duration.
    func unlockSession(completion: @escaping (Bool) -> Void) {
        // If already unlocked (e.g. key is in memory), skip the Keychain prompt.
        if activeMasterKey != nil {
            completion(true)
            return
        }
        
        // First, ensure the master key exists in the Keychain (generate if first launch).
        ensureMasterKeyExists()
        
        // Prompt for Touch ID via LocalAuthentication instead of at the Keychain level to avoid Sandbox restrictions
        let context = LAContext()
        var evaluateError: NSError?
        
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &evaluateError) {
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Unlock your Répète clipboard history") { success, error in
                DispatchQueue.main.async {
                    if success {
                        self.loadStandardKey(completion: completion)
                    } else {
                        print("Biometric authentication failed: \(String(describing: error))")
                        completion(false)
                    }
                }
            }
        } else {
            // Fallback if biometrics are unavailable on the device
            self.loadStandardKey(completion: completion)
        }
    }
    
    private func loadStandardKey(completion: @escaping (Bool) -> Void) {
        if var keyData = KeychainHelper.shared.read(service: serviceName, account: accountName) {
            self.activeMasterKey = SymmetricKey(data: keyData)
            
            // SECURITY: Zero out the temporary Data buffer from memory
            _ = keyData.withUnsafeMutableBytes { ptr in
                ptr.initializeMemory(as: UInt8.self, repeating: 0)
            }
            
            completion(true)
        } else {
            print("Failed to read standard key from Keychain.")
            completion(false)
        }
    }
    
    /// Locks the session by wiping the master key from memory.
    /// After this, decryption is blocked until unlockSession() is called again.
    func lockSession() {
        activeMasterKey = nil
    }
    
    // MARK: - Private Key Persistence
    
    /// Ensures a master key exists in the Keychain. Generates and saves one if it does not.
    /// Called before the first unlock attempt so we don't attempt to read a non-existent item.
    private func ensureMasterKeyExists() {
        if KeychainHelper.shared.read(service: serviceName, account: accountName) == nil {
            let newKey = SymmetricKey(size: .bits256)
            var newKeyData = newKey.withUnsafeBytes { Data($0) }
            let success = KeychainHelper.shared.save(newKeyData, service: serviceName, account: accountName)
            
            // SECURITY: Zero out the temporary Data buffer
            _ = newKeyData.withUnsafeMutableBytes { ptr in
                ptr.initializeMemory(as: UInt8.self, repeating: 0)
            }
            
            if success {
                print("Generated and stored new standard master key.")
            } else {
                print("Failed to save new master key to Keychain.")
            }
        }
    }
    
    // MARK: - Initial Setup
    
    /// Initializes the key silently for the onboarding process without prompting for biometrics.
    func initializeKeyForOnboarding(completion: @escaping (Bool) -> Void) {
        if activeMasterKey != nil {
            completion(true)
            return
        }
        ensureMasterKeyExists()
        loadStandardKey(completion: completion)
    }
    
    // MARK: - Mnemonic / Sync Key Support
    
    func getMnemonic() -> String? {
        guard let masterKey = activeMasterKey else { return nil }
        return SyncKeyManager.shared.generateMnemonic(from: masterKey)
    }
    
    func importKey(from mnemonic: String) -> Bool {
        guard let derivedKey = SyncKeyManager.shared.deriveKey(from: mnemonic) else {
            return false
        }
        var keyData = derivedKey.withUnsafeBytes { Data($0) }
        _ = KeychainHelper.shared.delete(service: serviceName, account: accountName)
        let saved = KeychainHelper.shared.saveWithBiometrics(keyData, service: serviceName, account: accountName)
        
        // SECURITY: Zero out the temporary Data buffer
        _ = keyData.withUnsafeMutableBytes { ptr in
            ptr.initializeMemory(as: UInt8.self, repeating: 0)
        }
        
        if saved {
            // Load the new imported key into the active session immediately.
            activeMasterKey = derivedKey
        }
        return saved
    }
}


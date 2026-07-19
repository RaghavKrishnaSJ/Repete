import Foundation
import CryptoKit

// 1. Data Model for the Clipboard History Index (Plaintext metadata)
struct ClipboardMetadata: Codable, Identifiable {
    let id: UUID
    var timestamp: Date
    var sizeBytes: Int
    let type: String // "text", "image", etc.
    var priority: String // "high", "medium", "low" (kept for compatibility)
    
    // Tier-based encryption fields
    var tier: Int
    var category: String
    var encryptionDetails: String
    var fileName: String
    var selfDestructAt: Date?
    var isManuallyEncrypted: Bool?

    enum CodingKeys: String, CodingKey {
        case id, timestamp, sizeBytes, type, priority, tier, category, encryptionDetails, fileName, selfDestructAt, isManuallyEncrypted
    }

    init(id: UUID, timestamp: Date, sizeBytes: Int, type: String, priority: String, tier: Int, category: String, encryptionDetails: String, fileName: String, selfDestructAt: Date? = nil, isManuallyEncrypted: Bool? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.sizeBytes = sizeBytes
        self.type = type
        self.priority = priority
        self.tier = tier
        self.category = category
        self.encryptionDetails = encryptionDetails
        self.fileName = fileName
        self.selfDestructAt = selfDestructAt
        self.isManuallyEncrypted = isManuallyEncrypted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        timestamp = try container.decode(Date.self, forKey: .timestamp)
        sizeBytes = try container.decode(Int.self, forKey: .sizeBytes)
        type = try container.decode(String.self, forKey: .type)
        priority = try container.decode(String.self, forKey: .priority)
        
        tier = try container.decodeIfPresent(Int.self, forKey: .tier) ?? 3 // Default Tier 3
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "General Data"
        encryptionDetails = try container.decodeIfPresent(String.self, forKey: .encryptionDetails) ?? "Standard AES-256-GCM database encryption at rest."
        fileName = try container.decodeIfPresent(String.self, forKey: .fileName) ?? "\(id.uuidString).enc"
        selfDestructAt = try container.decodeIfPresent(Date.self, forKey: .selfDestructAt)
        isManuallyEncrypted = try container.decodeIfPresent(Bool.self, forKey: .isManuallyEncrypted)
    }
}

class ClipboardStorageManager {
    static let shared = ClipboardStorageManager()
    private init() {}
    
    private let fileManager = FileManager.default
    
    // Application directory to save local data
    private var storageDirectory: URL {
        let paths = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        let appSupportDir = paths[0].appendingPathComponent("SecureClipboardV2", isDirectory: true)
        // Ensure the directory exists
        try? fileManager.createDirectory(at: appSupportDir, withIntermediateDirectories: true, attributes: nil)
        return appSupportDir
    }
    
    private var indexFileUrl: URL {
        return storageDirectory.appendingPathComponent("history_index.json")
    }
    
    // MARK: - Metadata Index Management
    
    func pruneExpiredItems() {
        guard let data = try? Data(contentsOf: indexFileUrl),
              let index = try? JSONDecoder().decode([ClipboardMetadata].self, from: data) else {
            return
        }
        let now = Date()
        let expired = index.filter { $0.selfDestructAt != nil && $0.selfDestructAt! <= now }
        if !expired.isEmpty {
            let newIndex = index.filter { $0.selfDestructAt == nil || $0.selfDestructAt! > now }
            for item in expired {
                let fileUrl = storageDirectory.appendingPathComponent(item.fileName)
                try? fileManager.removeItem(at: fileUrl)
            }
            saveIndex(newIndex)
            print("Purged \(expired.count) expired self-destructed items.")
        }
    }
    
    func loadIndex() -> [ClipboardMetadata] {
        pruneExpiredItems()
        guard let data = try? Data(contentsOf: indexFileUrl),
              let index = try? JSONDecoder().decode([ClipboardMetadata].self, from: data) else {
            return []
        }
        return index.sorted(by: { $0.timestamp > $1.timestamp }) // Sorted newest first
    }
    
    func saveIndex(_ index: [ClipboardMetadata]) {
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexFileUrl)
        }
    }
    
    func deleteItem(id: UUID) {
        var index = loadIndex()
        if let indexToRemove = index.firstIndex(where: { $0.id == id }) {
            let item = index[indexToRemove]
            let fileUrl = storageDirectory.appendingPathComponent(item.fileName)
            try? fileManager.removeItem(at: fileUrl)
            index.remove(at: indexToRemove)
            saveIndex(index)
        }
    }
    
    func purgeAllData() {
        let index = loadIndex()
        for item in index {
            let fileUrl = storageDirectory.appendingPathComponent(item.fileName)
            try? fileManager.removeItem(at: fileUrl)
        }
        try? fileManager.removeItem(at: indexFileUrl)
    }
    
    // MARK: - V2 Clean Slate Migration
    
    /// Deletes all clipboard data encrypted with old static keys.
    /// This runs only once (guarded by a UserDefaults flag) and ensures a fresh start
    /// with the new biometric-backed, session-derived key system.
    func performCleanSlateMigrationIfNeeded() {
        let migrationKey = "hasPerformedV2Migration"
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }
        
        print("Performing V2 clean slate migration: removing all legacy-encrypted data.")
        purgeAllData()
        
        // Also delete the old non-biometric Keychain key so a fresh biometric-backed key is generated.
        _ = KeychainHelper.shared.delete(service: "com.yourname.ClipboardApp", account: "DatabaseEncryptionKey")
        
        UserDefaults.standard.set(true, forKey: migrationKey)
        print("V2 migration complete. All old data cleared.")
    }
    

    
    func saveItem(payloadDict: [String: Data], priority: String = "medium", manualTier: EncryptionTier? = nil) {
        let id = UUID()
        
        guard let payloadData = try? PropertyListEncoder().encode(payloadDict) else {
            print("Failed to serialize payload dictionary")
            return
        }
        
        // 1. Classify the item or use the manually specified tier
        var extractedText = ""
        if let utf8Data = payloadDict["public.utf8-plain-text"], let str = String(data: utf8Data, encoding: .utf8) {
            extractedText = str
        }
        
        let classification = ClassificationEngine.shared.classify(text: extractedText)
        let selectedTier = manualTier ?? classification.tier
        var category = extractedText.isEmpty ? "General Data" : classification.category
        
        // Find filename extension for mapping
        var matchedExt = ""
        if let filenameData = payloadDict["public.original-filename"], let filename = String(data: filenameData, encoding: .utf8) {
            matchedExt = (filename as NSString).pathExtension.lowercased()
        }
        
        if matchedExt.isEmpty, let fileUrlData = payloadDict["public.file-url"] ?? payloadDict["org.cocoa.pasteboard.file-url"],
           let fileUrlString = String(data: fileUrlData, encoding: .utf8) {
            let cleanStr = fileUrlString.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: cleanStr) {
                matchedExt = url.pathExtension.lowercased()
            } else {
                matchedExt = (cleanStr as NSString).pathExtension.lowercased()
            }
        }
        
        if matchedExt.isEmpty, !extractedText.isEmpty {
            let cleanStr = extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanStr.hasPrefix("file://") {
                if let url = URL(string: cleanStr) {
                    matchedExt = url.pathExtension.lowercased()
                }
            } else if cleanStr.hasPrefix("/") {
                matchedExt = (cleanStr as NSString).pathExtension.lowercased()
            }
        }
        
        // Snippet matching to map extensions according to data_type_classification reference rules
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "ico", "heic", "heif", "avif", "jfif"]
        let audioExtensions = ["mp3", "wav", "aac", "flac", "ogg", "oga", "m4a", "wma", "aiff", "aif", "alac", "opus", "amr", "caf"]
        let videoExtensions = ["mp4", "m4v", "mov", "avi", "mkv", "webm", "flv", "wmv", "mpeg", "mpg", "3gp", "ogv", "ts"]
        let docExtensions = ["txt", "doc", "docx", "pdf", "rtf", "pages", "md", "markdown", "epub", "mobi"]
        
        // Sniff representations in pasteboard bundle
        var isImageBundle = false
        for key in payloadDict.keys {
            let lowerKey = key.lowercased()
            if lowerKey.contains("image") || lowerKey.contains("png") || lowerKey.contains("jpeg") || lowerKey.contains("tiff") {
                isImageBundle = true
            }
        }
        
        if isImageBundle || imageExtensions.contains(matchedExt) {
            category = "Images"
        } else if audioExtensions.contains(matchedExt) {
            category = "Audio"
        } else if videoExtensions.contains(matchedExt) {
            category = "Video"
        } else if docExtensions.contains(matchedExt) {
            category = "Documents"
        }
        
        var primaryType = "text"
        if category == "Images" {
            primaryType = "image"
        } else if extractedText.isEmpty {
            primaryType = "file"
        }
        
        // 2. Perform the tier-based encryption
        let (encryptedData, details) = EncryptionTiers.shared.encrypt(payload: payloadData, tier: selectedTier)
        
        // 3. Define tier-based filename (e.g. pqc_encrypted_A4D2.pqc)
        let shortId = String(id.uuidString.prefix(6))
        let tierNamePrefix = selectedTier.name.lowercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
        let fileName = "\(tierNamePrefix)_encrypted_\(shortId).\(selectedTier.fileExtension)"
        
        // Auto-assign self-destruct for credentials / OTPs / tokens
        var selfDestructAt: Date? = nil
        if category == "Credentials" || category == "OTP / Security Code" || category == "AWS Credentials" || category == "GitHub Token" {
            selfDestructAt = Date().addingTimeInterval(60.0) // 60 seconds lifetime
        }
        
        do {
            // 4. Save encrypted file to disk
            let fileUrl = storageDirectory.appendingPathComponent(fileName)
            try encryptedData.write(to: fileUrl)
            
            // 5. Update and save the index file
            var index = loadIndex()
            let newMeta = ClipboardMetadata(
                id: id,
                timestamp: Date(),
                sizeBytes: payloadData.count,
                type: primaryType,
                priority: priority,
                tier: selectedTier.rawValue,
                category: category,
                encryptionDetails: details,
                fileName: fileName,
                selfDestructAt: selfDestructAt,
                isManuallyEncrypted: manualTier != nil
            )
            index.append(newMeta)
            saveIndex(index)
            
            print("Successfully encrypted (\(selectedTier.name)) and stored multi-format item locally: \(fileName)")
            
            // 6. Upload the encrypted blob to the cloud for multi-device sync
            SyncManager.shared.uploadPayload(id: id, encryptedDataCombined: encryptedData, metadata: newMeta)
            
        } catch {
            print("Encryption failed: \(error)")
        }
    }

    // MARK: - Read & Decrypt Item
    
    func decryptItem(metadata: ClipboardMetadata, completion: @escaping ([String: Data]?) -> Void) {
        let fileUrl = storageDirectory.appendingPathComponent(metadata.fileName)
        guard let encryptedData = try? Data(contentsOf: fileUrl) else {
            print("Encrypted file not found at: \(fileUrl.path)")
            completion(nil)
            return
        }
        
        guard let tier = EncryptionTier(rawValue: metadata.tier) else {
            print("Unknown encryption tier: \(metadata.tier)")
            completion(nil)
            return
        }
        
        // Perform tier-based decryption
        EncryptionTiers.shared.decrypt(data: encryptedData, tier: tier) { decryptedData in
            guard let data = decryptedData else {
                completion(nil)
                return
            }
            
            // 1. Try to deserialize the new multi-format dictionary
            if let dict = try? PropertyListDecoder().decode([String: Data].self, from: data) {
                completion(dict)
            } else {
                // 2. Legacy Fallback: Old data was stored simply as raw UTF-8 text strings
                let legacyDict: [String: Data] = ["public.utf8-plain-text": data]
                completion(legacyDict)
            }
        }
    }
    
    // MARK: - Update / Edit Item
    
    func editItem(id: UUID, newText: String) {
        var index = loadIndex()
        guard let itemIdx = index.firstIndex(where: { $0.id == id }) else {
            print("Item to edit not found in index.")
            return
        }
        
        let metadata = index[itemIdx]
        let fileUrl = storageDirectory.appendingPathComponent(metadata.fileName)
        
        // 1. Fetch current payload so we keep other non-text clipboard formats intact
        decryptItem(metadata: metadata) { currentPayload in
            var updatedPayload = currentPayload ?? [:]
            updatedPayload["public.utf8-plain-text"] = newText.data(using: .utf8) ?? Data()
            
            // 2. Re-serialize property list
            guard let updatedData = try? PropertyListEncoder().encode(updatedPayload) else { return }
            
            guard let tierObj = EncryptionTier(rawValue: metadata.tier) else { return }
            
            // 3. Re-encrypt with the same tier
            let (encryptedData, details) = EncryptionTiers.shared.encrypt(payload: updatedData, tier: tierObj)
            
            do {
                // 4. Overwrite file
                try encryptedData.write(to: fileUrl)
                
                // 5. Update index metadata
                index[itemIdx].sizeBytes = updatedData.count
                index[itemIdx].encryptionDetails = details
                self.saveIndex(index)
                
                // 6. Push to sync manager
                SyncManager.shared.uploadPayload(id: id, encryptedDataCombined: encryptedData, metadata: index[itemIdx])
                
                print("Item updated successfully: \(metadata.fileName)")
            } catch {
                print("Failed to save edited item payload: \(error)")
            }
        }
    }
}

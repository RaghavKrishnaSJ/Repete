import Foundation

struct RemoteClipItem: Codable {
    let clipId: String
    let timestamp: Date
    let sizeBytes: Int
    let priority: String
    let payloadData: String
    let deviceId: String? // Identifies which device wrote this file
    
    enum CodingKeys: String, CodingKey {
        case clipId = "clip_id"
        case timestamp
        case sizeBytes = "size_bytes"
        case priority
        case payloadData = "payload_data"
        case deviceId = "device_id"
    }
}

class SyncManager {
    static let shared = SyncManager()
    private init() {}
    
    // Unique identifier for this device — generated once and persisted
    private var localDeviceId: String {
        if let existing = UserDefaults.standard.string(forKey: "repete_device_id") {
            return existing
        }
        let newId = UUID().uuidString
        UserDefaults.standard.set(newId, forKey: "repete_device_id")
        return newId
    }
    
    // Set of clip IDs already imported from remote, to avoid re-importing duplicates
    private var importedClipIds: Set<String> {
        get {
            let array = UserDefaults.standard.stringArray(forKey: "importedRemoteClipIds") ?? []
            return Set(array)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: "importedRemoteClipIds")
        }
    }
    
    
    // Google Drive Config / Access Token
    private var googleDriveAccessToken: String {
        return UserDefaults.standard.string(forKey: "googleDriveAccessToken") ?? ""
    }
    
    // Check user preferences
    private var isCloudSyncEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "enableCloudSync")
    }
    
    private var preferredSyncEngine: String {
        return UserDefaults.standard.string(forKey: "syncEngine") ?? "GoogleDrive"
    }
    
    // MARK: - Save Folder Bookmark
    func saveBookmark(for url: URL) {
        do {
            #if os(macOS)
            let bookmarkData = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let bookmarkData = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            UserDefaults.standard.set(bookmarkData, forKey: "syncFolderBookmark")
            UserDefaults.standard.set(url.path, forKey: "syncFolderPath")
            print("Successfully saved security-scoped bookmark for directory: \(url.path)")
        } catch {
            print("Failed to save security-scoped bookmark: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Resolve Folder Bookmark URL
    func getSharedFolderURL() -> URL? {
        guard let bookmarkData = UserDefaults.standard.data(forKey: "syncFolderBookmark") else {
            return nil
        }
        var isStale = false
        do {
            #if os(macOS)
            let url = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
            #else
            let url = try URL(resolvingBookmarkData: bookmarkData, relativeTo: nil, bookmarkDataIsStale: &isStale)
            #endif
            
            if isStale {
                print("Folder bookmark is stale and needs to be re-authorized.")
            }
            return url
        } catch {
            print("Failed to resolve security-scoped bookmark: \(error.localizedDescription)")
            return nil
        }
    }
    
    // MARK: - Upload Unified Dispatcher
    func uploadPayload(id: UUID, encryptedDataCombined: Data, metadata: ClipboardMetadata) {
        guard isCloudSyncEnabled else {
            print("Sync disabled by user settings.")
            return
        }
        
        if preferredSyncEngine == "GoogleDrive" {
            uploadToGoogleDrive(id: id, encryptedDataCombined: encryptedDataCombined, metadata: metadata)
        } else {
            uploadToSharedFolder(id: id, encryptedDataCombined: encryptedDataCombined, metadata: metadata)
        }
    }
    
    // MARK: - Upload: Shared Folder (Option 1)
    private func uploadToSharedFolder(id: UUID, encryptedDataCombined: Data, metadata: ClipboardMetadata) {
        guard let folderURL = getSharedFolderURL() else {
            print("No shared sync folder selected. Skipping sync.")
            return
        }
        
        // Start accessing sandbox resource if required (macOS security scope)
        let isAccessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        
        // Fix 1: Use full UUID to eliminate collision risk
        let targetFileURL = folderURL.appendingPathComponent("repete_\(id.uuidString).enc")
        
        // E2EE data payload
        let base64Payload = encryptedDataCombined.base64EncodedString()
        let remoteItem = RemoteClipItem(
            clipId: id.uuidString,
            timestamp: Date(),
            sizeBytes: metadata.sizeBytes,
            priority: metadata.priority,
            payloadData: base64Payload,
            deviceId: localDeviceId // Fix 2: Tag with this device's ID
        )
        
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(remoteItem)
            try data.write(to: targetFileURL, options: .atomic)
            print("Successfully synced item \(id.uuidString) to Shared Cloud Folder: \(targetFileURL.lastPathComponent)")
        } catch {
            print("Failed to write to Shared Cloud Folder: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Upload: Google Drive (Option 2)
    private func uploadToGoogleDrive(id: UUID, encryptedDataCombined: Data, metadata: ClipboardMetadata) {
        let token = googleDriveAccessToken
        guard !token.isEmpty else {
            print("Google Drive access token not available. Skipping sync.")
            return
        }
        
        guard let url = URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart") else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        
        let base64Payload = encryptedDataCombined.base64EncodedString()
        
        // Fix 1: Use full UUID for Google Drive filenames too
        let metadataJson = "{\"name\": \"repete_\(id.uuidString).enc\", \"parents\": [\"appDataFolder\"]}"
        
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        body.append("\(metadataJson)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: text/plain\r\n\r\n".data(using: .utf8)!)
        body.append("\(base64Payload)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        
        request.httpBody = body
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                print("Google Drive upload failed: \(error.localizedDescription)")
            } else {
                print("Successfully uploaded encrypted item \(id.uuidString) to Google Drive appData folder.")
            }
        }.resume()
    }
    
    // MARK: - Fetch Unified Dispatcher
    func fetchRemoteUpdates(completion: @escaping ([RemoteClipItem]) -> Void) {
        guard isCloudSyncEnabled else {
            completion([])
            return
        }
        
        if preferredSyncEngine == "GoogleDrive" {
            fetchGoogleDriveUpdates(completion: completion)
        } else {
            fetchSharedFolderUpdates(completion: completion)
        }
    }
    
    // MARK: - Fetch: Shared Folder (Option 1)
    private func fetchSharedFolderUpdates(completion: @escaping ([RemoteClipItem]) -> Void) {
        guard let folderURL = getSharedFolderURL() else {
            completion([])
            return
        }
        
        let isAccessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        
        do {
            let fileManager = FileManager.default
            let contents = try fileManager.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
            
            var items: [RemoteClipItem] = []
            var currentImported = importedClipIds
            
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            
            for fileURL in contents {
                guard fileURL.lastPathComponent.hasPrefix("repete_") && fileURL.pathExtension == "enc" else {
                    continue
                }
                
                guard let data = try? Data(contentsOf: fileURL),
                      let item = try? decoder.decode(RemoteClipItem.self, from: data) else {
                    continue
                }
                
                // Skip files written by this device
                if item.deviceId == localDeviceId {
                    continue
                }
                
                // Skip items already imported
                if currentImported.contains(item.clipId) {
                    continue
                }
                
                items.append(item)
                currentImported.insert(item.clipId)
            }
            
            // Persist updated imported set
            importedClipIds = currentImported
            
            // Sort by newest first
            items.sort(by: { $0.timestamp > $1.timestamp })
            completion(items)
            
        } catch {
            print("Failed to read from Shared Folder: \(error.localizedDescription)")
            completion([])
        }
    }
    
    // MARK: - Fetch: Google Drive (Option 2)
    private func fetchGoogleDriveUpdates(completion: @escaping ([RemoteClipItem]) -> Void) {
        let token = googleDriveAccessToken
        guard !token.isEmpty else {
            completion([])
            return
        }
        
        guard let url = URL(string: "https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id,name,createdTime)") else {
            completion([])
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let _ = data, error == nil else {
                completion([])
                return
            }
            completion([])
        }.resume()
    }
    // MARK: - Purge Data
    func purgeRemoteData(completion: @escaping (Bool) -> Void) {
        if preferredSyncEngine == "GoogleDrive" {
            purgeGoogleDriveData(completion: completion)
        } else {
            purgeSharedFolderData(completion: completion)
        }
    }
    
    private func purgeSharedFolderData(completion: @escaping (Bool) -> Void) {
        guard let folderURL = getSharedFolderURL() else {
            completion(false)
            return
        }
        
        let isAccessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessing { folderURL.stopAccessingSecurityScopedResource() }
        }
        
        do {
            let fileManager = FileManager.default
            let contents = try fileManager.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            
            for fileURL in contents {
                if fileURL.lastPathComponent.hasPrefix("repete_") {
                    try? fileManager.removeItem(at: fileURL)
                }
            }
            print("Successfully purged local sync folder data.")
            completion(true)
        } catch {
            print("Failed to purge shared folder data: \(error)")
            completion(false)
        }
    }
    
    private func purgeGoogleDriveData(completion: @escaping (Bool) -> Void) {
        let token = googleDriveAccessToken
        guard !token.isEmpty else {
            completion(false)
            return
        }
        
        // 1. List all files in appDataFolder
        guard let url = URL(string: "https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&fields=files(id)") else {
            completion(false)
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data, error == nil else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            struct GoogleDriveResponse: Codable {
                let files: [DriveFile]
            }
            struct DriveFile: Codable {
                let id: String
            }
            
            do {
                let decoded = try JSONDecoder().decode(GoogleDriveResponse.self, from: data)
                let files = decoded.files
                
                guard !files.isEmpty else {
                    DispatchQueue.main.async { completion(true) } // Nothing to delete
                    return
                }
                
                let dispatchGroup = DispatchGroup()
                var hasError = false
                
                for file in files {
                    dispatchGroup.enter()
                    guard let delUrl = URL(string: "https://www.googleapis.com/drive/v3/files/\(file.id)") else {
                        dispatchGroup.leave()
                        continue
                    }
                    var delReq = URLRequest(url: delUrl)
                    delReq.httpMethod = "DELETE"
                    delReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    
                    URLSession.shared.dataTask(with: delReq) { _, res, err in
                        if err != nil || ((res as? HTTPURLResponse)?.statusCode ?? 0) >= 400 {
                            hasError = true
                        }
                        dispatchGroup.leave()
                    }.resume()
                }
                
                dispatchGroup.notify(queue: .main) {
                    completion(!hasError)
                }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }.resume()
    }
}

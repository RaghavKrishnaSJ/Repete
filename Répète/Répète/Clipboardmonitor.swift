import Foundation
import Combine

#if os(macOS)
import Cocoa
#elseif os(iOS)
import UIKit
#endif

class ClipboardMonitor: ObservableObject {
    @Published var lastCopiedText: String = ""
    private var cancellables = Set<AnyCancellable>()
    
    #if os(macOS)
    private let pasteboard = NSPasteboard.general
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var timer: Timer?
    private var backgroundActivity: NSObjectProtocol?
    #elseif os(iOS)
    private let pasteboard = UIPasteboard.general
    #endif
    
    init() {
        startMonitoring()
    }
    
    deinit {
        stopMonitoring()
    }
    
    func startMonitoring() {
        #if os(macOS)
        // Disable App Nap to prevent background sleep during clipboard polling
        backgroundActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Répète Clipboard Monitoring"
        )
        
        // macOS Implementation: Poll the pasteboard count
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkMacOSPasteboard()
        }
        #elseif os(iOS)
        // iOS Implementation: Listen to change and activation notifications
        NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)
            .sink { [weak self] _ in
                self?.readiOSPasteboard()
            }
            .store(in: &cancellables)
            
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.readiOSPasteboard()
            }
            .store(in: &cancellables)
        #endif
    }
    
    func stopMonitoring() {
        #if os(macOS)
        timer?.invalidate()
        timer = nil
        
        if let activity = backgroundActivity {
            ProcessInfo.processInfo.endActivity(activity)
            backgroundActivity = nil
        }
        #elseif os(iOS)
        cancellables.removeAll()
        #endif
    }
    
    // MARK: - Platform Specific Methods
    
    private var isWritingInternally = false

    #if os(macOS)
    private func checkMacOSPasteboard() {
        guard !isWritingInternally else { return }
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        
        var payloadDict: [String: Data] = [:]
        if let types = pasteboard.types {
            for type in types {
                if let data = pasteboard.data(forType: type) {
                    payloadDict[type.rawValue] = data
                }
            }
        }
        
        if !payloadDict.isEmpty {
            updateCopiedData(payloadDict)
        }
    }
    #endif
    
    #if os(iOS)
    private func readiOSPasteboard() {
        guard !isWritingInternally else {
            isWritingInternally = false
            return
        }
        var payloadDict: [String: Data] = [:]
        
        // Iterate over all items and all representations to capture raw data universally
        for item in pasteboard.items {
            for (type, value) in item {
                if payloadDict[type] == nil {
                    if let data = value as? Data {
                        payloadDict[type] = data
                    } else if let string = value as? String {
                        payloadDict[type] = string.data(using: .utf8)
                    } else if let url = value as? URL {
                        payloadDict[type] = url.absoluteString.data(using: .utf8)
                    } else if let image = value as? UIImage, let data = image.pngData() {
                        payloadDict[type] = data
                    }
                }
            }
        }
        
        if !payloadDict.isEmpty {
            updateCopiedData(payloadDict)
        }
    }
    #endif
    
    // Write to pasteboard while ignoring the change internally
    func writeToPasteboard(_ payload: [String: Data]) {
        isWritingInternally = true
        #if os(macOS)
        pasteboard.clearContents()
        
        var finalPayload = payload
        
        // Handle Finder File Copy/Paste bridging
        // If it's a file URL, macOS requires NSFilenamesPboardType (which is a PropertyList of strings) to paste files in Finder.
        if let fileUrlData = payload["public.file-url"] ?? payload["org.cocoa.pasteboard.file-url"],
           let fileUrlString = String(data: fileUrlData, encoding: .utf8),
           let url = URL(string: fileUrlString) {
            
            // Standardize path (remove file://)
            let path = url.path
            
            // Write NSFilenamesPboardType (an array of strings property list)
            if let plistData = try? PropertyListSerialization.data(fromPropertyList: [path], format: .xml, options: 0) {
                finalPayload["NSFilenamesPboardType"] = plistData
            }
        }
        
        let types = finalPayload.keys.map { NSPasteboard.PasteboardType($0) }
        pasteboard.declareTypes(types, owner: nil)
        
        for (type, data) in finalPayload {
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType(type))
        }
        
        self.lastChangeCount = pasteboard.changeCount
        isWritingInternally = false
        #elseif os(iOS)
        var items: [[String: Any]] = []
        for (type, data) in payload {
            items.append([type: data])
        }
        UIPasteboard.general.setItems(items, options: [:])
        #endif
    }
    
    // MARK: - Common Handler
    
    private func updateCopiedData(_ payloadDict: [String: Data]) {
        // 1. Save to disk first so the index is updated before UI observes change
        ClipboardStorageManager.shared.saveItem(payloadDict: payloadDict)
        
        DispatchQueue.main.async {
            // 2. Update state to trigger UI observation
            let typesList = payloadDict.keys.joined(separator: ", ")
            self.lastCopiedText = "Captured \(payloadDict.count) formats: \(typesList) - \(Date().timeIntervalSince1970)"
            print("New clipboard item detected (\(self.currentOSName())): \(payloadDict.count) formats bundled.")
        }
    }
    
    private func currentOSName() -> String {
        #if os(macOS)
        return "macOS"
        #elseif os(iOS)
        return "iOS"
        #else
        return "Unknown OS"
        #endif
    }
}


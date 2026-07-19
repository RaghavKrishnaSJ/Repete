import Cocoa
import Carbon

// Structure to hold a shortcut representation
struct ShortcutBinding: Codable, Equatable {
    var keyCode: Int
    var modifierFlags: Int // NSEvent.ModifierFlags rawValues
    
    var carbonModifiers: UInt32 {
        var carbonMods: UInt32 = 0
        let nsFlags = NSEvent.ModifierFlags(rawValue: UInt(modifierFlags))
        if nsFlags.contains(.command) { carbonMods |= UInt32(cmdKey) }
        if nsFlags.contains(.option) { carbonMods |= UInt32(optionKey) }
        if nsFlags.contains(.control) { carbonMods |= UInt32(controlKey) }
        if nsFlags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
        return carbonMods
    }
    
    var displayString: String {
        guard keyCode >= 0 else { return "None" }
        var result = ""
        let nsFlags = NSEvent.ModifierFlags(rawValue: UInt(modifierFlags))
        if nsFlags.contains(.control) { result += "⌃" }
        if nsFlags.contains(.option) { result += "⌥" }
        if nsFlags.contains(.shift) { result += "⇧" }
        if nsFlags.contains(.command) { result += "⌘" }
        
        result += keyName(keyCode: keyCode)
        return result
    }
}

// Global hotkey manager to coordinate system-wide triggers
class GlobalHotkeyManager {
    static let shared = GlobalHotkeyManager()
    
    private var registeredKeys: [String: EventHotKeyRef] = [:]
    private var callbacks: [String: () -> Void] = [:]
    
    private init() {
        setupCarbonEventHandler()
    }
    
    func register(id: String, shortcut: ShortcutBinding, action: @escaping () -> Void) {
        unregister(id: id)
        
        guard shortcut.keyCode >= 0 else { return }
        callbacks[id] = action
        
        let signatureType: OSType = 0x52455045 // "REPE"
        let hotKeyID = EventHotKeyID(signature: signatureType, id: UInt32(id.hashValue & 0xFFFF))
        var hotKeyRef: EventHotKeyRef?
        
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        
        if status == noErr, let ref = hotKeyRef {
            registeredKeys[id] = ref
        }
    }
    
    func unregister(id: String) {
        if let ref = registeredKeys[id] {
            UnregisterEventHotKey(ref)
            registeredKeys.removeValue(forKey: id)
        }
        callbacks.removeValue(forKey: id)
    }
    
    private func setupCarbonEventHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        
        let handler: EventHandlerUPP = { (_, inEvent, _) -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                inEvent,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            
            if status == noErr {
                let manager = GlobalHotkeyManager.shared
                for (id, _) in manager.registeredKeys {
                    let calculatedHash = UInt32(id.hashValue & 0xFFFF)
                    if hotKeyID.id == calculatedHash {
                        if let action = manager.callbacks[id] {
                            DispatchQueue.main.async {
                                action()
                            }
                            return noErr
                        }
                    }
                }
            }
            return OSStatus(eventNotHandledErr)
        }
        
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, nil, nil)
    }
}

// Helpers to turn raw keycodes into readable strings
func keyName(keyCode: Int) -> String {
    switch keyCode {
    case 36: return "↩"
    case 48: return "⇥"
    case 49: return "Space"
    case 51: return "⌫"
    case 53: return "⎋"
    case 123: return "←"
    case 124: return "→"
    case 125: return "↓"
    case 126: return "↑"
    default:
        guard let name = CGKeyCodeToChar(CGKeyCode(keyCode)) else { return "Key:\(keyCode)" }
        return name.uppercased()
    }
}

private func CGKeyCodeToChar(_ key: CGKeyCode) -> String? {
    let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
    let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    let dataRef = unsafeBitCast(layoutData, to: CFData.self)
    let keyLayout = unsafeBitCast(CFDataGetBytePtr(dataRef), to: UnsafePointer<UCKeyboardLayout>.self)
    
    var deadKeys: UInt32 = 0
    var length = 0
    let unicodeString = UnsafeMutablePointer<UniChar>.allocate(capacity: 4)
    
    let result = KBGetLayoutType(Int16(LMGetKbdType()))
    let status = UCKeyTranslate(
        keyLayout,
        key,
        UInt16(kUCKeyActionDown),
        0,
        UInt32(result),
        UInt32(kUCKeyTranslateNoDeadKeysMask),
        &deadKeys,
        4,
        &length,
        unicodeString
    )
    
    if status == noErr && length > 0 {
        return String(utf16CodeUnits: unicodeString, count: length)
    }
    return nil
}

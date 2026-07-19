import SwiftUI

#if os(macOS)
import Cocoa
import Darwin

class AppDelegate: NSObject, NSApplicationDelegate {
    var scryPanel: ScryPanel?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // MARK: - Anti-Debugging (Release builds only)
        // Prevents a debugger from attaching to this process and inspecting memory.
        #if !DEBUG
        preventDebuggerAttach()
        #endif
        
        // MARK: - V2 Clean Slate Migration
        // Clears all legacy-encrypted data on first launch after this update.
        ClipboardStorageManager.shared.performCleanSlateMigrationIfNeeded()
        
        setupGlobalHotkeys()
        setupScryOverlayWindow()
        
        // Listen for notification triggers to toggle Scry window from global hotkeys
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(toggleScryOverlay),
            name: Notification.Name("ToggleScryOverlay"),
            object: nil
        )
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
    
    private func setupGlobalHotkeys() {
        let decoder = JSONDecoder()
        
        // Register App Activation Hotkey
        if let data = UserDefaults.standard.data(forKey: "shortcutOpenApp"),
           let binding = try? decoder.decode(ShortcutBinding.self, from: data) {
            GlobalHotkeyManager.shared.register(id: "openApp", shortcut: binding) {
                NSApp.activate(ignoringOtherApps: true)
                if let window = NSApp.windows.first(where: { !($0 is ScryPanel) }) {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        } else {
            // Default: Option + U (Key code 32)
            let defaultBinding = ShortcutBinding(keyCode: 32, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))
            GlobalHotkeyManager.shared.register(id: "openApp", shortcut: defaultBinding) {
                NSApp.activate(ignoringOtherApps: true)
                if let window = NSApp.windows.first(where: { !($0 is ScryPanel) }) {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }
        
        // Register Scry Overlay Hotkey
        if let data = UserDefaults.standard.data(forKey: "shortcutOpenScry"),
           let binding = try? decoder.decode(ShortcutBinding.self, from: data) {
            GlobalHotkeyManager.shared.register(id: "openScry", shortcut: binding) {
                self.toggleScryOverlay()
            }
        } else {
            // Default: Option + Space (Key code 49)
            let defaultBinding = ShortcutBinding(keyCode: 49, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))
            GlobalHotkeyManager.shared.register(id: "openScry", shortcut: defaultBinding) {
                self.toggleScryOverlay()
            }
        }
        
        // Register Copy Next Stack Item Hotkey
        if let data = UserDefaults.standard.data(forKey: "shortcutCopyNext"),
           let binding = try? decoder.decode(ShortcutBinding.self, from: data) {
            GlobalHotkeyManager.shared.register(id: "copyNext", shortcut: binding) {
                NotificationCenter.default.post(name: Notification.Name("TriggerCopyNextStack"), object: nil)
            }
        } else {
            // Default: Option + C (Key code 8)
            let defaultBinding = ShortcutBinding(keyCode: 8, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))
            GlobalHotkeyManager.shared.register(id: "copyNext", shortcut: defaultBinding) {
                NotificationCenter.default.post(name: Notification.Name("TriggerCopyNextStack"), object: nil)
            }
        }
    }
    
    private func setupScryOverlayWindow() {
        let scryContentView = NSHostingView(rootView: ScrySearchView(onSelect: { item in
            self.scryPanel?.orderOut(nil)
            // Decrypt and copy to clipboard
            ClipboardStorageManager.shared.decryptItem(metadata: item) { payload in
                if let payload = payload {
                    DispatchQueue.main.async {
                        ClipboardMonitor().writeToPasteboard(payload)
                    }
                }
            }
        }, onDismiss: {
            self.scryPanel?.orderOut(nil)
        }))
        
        scryPanel = ScryPanel(contentView: scryContentView)
    }
    
    @objc private func toggleScryOverlay() {
        guard let panel = scryPanel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.center()
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    
    // MARK: - Anti-Debugging
    
    /// Prevents debuggers (e.g. LLDB) from attaching to this process.
    /// Only active in Release builds. Has no effect in development.
    private func preventDebuggerAttach() {
        // PT_DENY_ATTACH = 31
        typealias PtraceFunc = @convention(c) (CInt, pid_t, caddr_t?, CInt) -> CInt
        if let ptraceHandle = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "ptrace") {
            let ptrace = unsafeBitCast(ptraceHandle, to: PtraceFunc.self)
            _ = ptrace(31, 0, nil, 0)
        }
    }
}
#endif

@main
struct ClipboardApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #endif
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                ClipboardHistoryView()
                    .onAppear {
                        #if os(macOS)
                        NSApp.activate(ignoringOtherApps: true)
                        #endif
                    }
            } else {
                OnboardingView(isPresented: Binding(
                    get: { !hasCompletedOnboarding },
                    set: { hasCompletedOnboarding = !$0 }
                ))
                .onAppear {
                    #if os(macOS)
                    NSApp.activate(ignoringOtherApps: true)
                    #endif
                }
            }
        }
    }
}

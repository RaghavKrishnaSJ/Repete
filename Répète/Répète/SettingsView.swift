import SwiftUI
import AuthenticationServices

struct SettingsView: View {
    @Binding var isPresented: Bool
    
    @AppStorage("enableCloudSync") private var enableCloudSync: Bool = true
    @AppStorage("syncEngine") private var syncEngine: String = "GoogleDrive"
    @AppStorage("requireMasterBiometrics") private var requireMasterBiometrics: Bool = true
    
    @State private var syncFolderPath: String = UserDefaults.standard.string(forKey: "syncFolderPath") ?? "No Folder Selected"
    @State private var showIOSDocumentPicker = false
    @State private var googleDriveToken: String = UserDefaults.standard.string(forKey: "googleDriveAccessToken") ?? ""
    @State private var authSession: ASWebAuthenticationSession?
    @State private var isConnectingGoogle = false
    
    // Deletion states
    @State private var clearLocalData: Bool = true
    @State private var clearCloudData: Bool = false
    @State private var isDeletingData: Bool = false
    
    // Global hotkey AppStorage bindings
    @AppStorage("shortcutOpenApp") private var shortcutOpenAppData: Data = try! JSONEncoder().encode(ShortcutBinding(keyCode: 32, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))) // Opt+U
    @AppStorage("shortcutOpenScry") private var shortcutOpenScryData: Data = try! JSONEncoder().encode(ShortcutBinding(keyCode: 49, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))) // Opt+Space
    @AppStorage("shortcutCopyNext") private var shortcutCopyNextData: Data = try! JSONEncoder().encode(ShortcutBinding(keyCode: 8, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue))) // Opt+C
    
    private var mnemonicPhrase: String {
        return EncryptionKeyManager.shared.getMnemonic() ?? "Error retrieving key"
    }
    
    // Decoded bindings helper properties
    private var shortcutOpenApp: Binding<ShortcutBinding> {
        Binding(
            get: { (try? JSONDecoder().decode(ShortcutBinding.self, from: shortcutOpenAppData)) ?? ShortcutBinding(keyCode: 32, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue)) },
            set: {
                if let encoded = try? JSONEncoder().encode($0) {
                    shortcutOpenAppData = encoded
                    GlobalHotkeyManager.shared.register(id: "openApp", shortcut: $0) {
                        NSApp.activate(ignoringOtherApps: true)
                        if let firstWindow = NSApp.windows.first {
                            firstWindow.makeKeyAndOrderFront(nil)
                        }
                    }
                }
            }
        )
    }
    
    private var shortcutOpenScry: Binding<ShortcutBinding> {
        Binding(
            get: { (try? JSONDecoder().decode(ShortcutBinding.self, from: shortcutOpenScryData)) ?? ShortcutBinding(keyCode: 49, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue)) },
            set: {
                if let encoded = try? JSONEncoder().encode($0) {
                    shortcutOpenScryData = encoded
                    GlobalHotkeyManager.shared.register(id: "openScry", shortcut: $0) {
                        NotificationCenter.default.post(name: Notification.Name("ToggleScryOverlay"), object: nil)
                    }
                }
            }
        )
    }
    
    private var shortcutCopyNext: Binding<ShortcutBinding> {
        Binding(
            get: { (try? JSONDecoder().decode(ShortcutBinding.self, from: shortcutCopyNextData)) ?? ShortcutBinding(keyCode: 8, modifierFlags: Int(NSEvent.ModifierFlags.option.rawValue)) },
            set: {
                if let encoded = try? JSONEncoder().encode($0) {
                    shortcutCopyNextData = encoded
                    GlobalHotkeyManager.shared.register(id: "copyNext", shortcut: $0) {
                        NotificationCenter.default.post(name: Notification.Name("TriggerCopyNextStack"), object: nil)
                    }
                }
            }
        )
    }
    
    var body: some View {
        ZStack {
            DesignTokens.chromeBackground.ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Header
                HStack {
                    Text("Settings")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(DesignTokens.textPrimary)
                    Spacer()
                    Button(action: { isPresented = false }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(DesignTokens.textSecondary)
                            .frame(width: 24, height: 24)
                            .background(DesignTokens.inputBackground)
                            .clipShape(Circle())
                            .overlay(
                                Circle().stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                
                Rectangle()
                    .fill(DesignTokens.divider)
                    .frame(height: 0.5)
                
                ScrollView {
                    VStack(spacing: 16) {
                        
                        // MARK: - Cloud Sync
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "cloud")
                                    .font(.system(size: 12))
                                    .foregroundColor(DesignTokens.textSecondary)
                                Text("Cloud sync")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DesignTokens.textPrimary)
                            }
                            
                            HStack {
                                Text("Enable cloud sync")
                                    .font(.system(size: 13))
                                    .foregroundColor(DesignTokens.textPrimary)
                                Spacer()
                                Toggle("", isOn: $enableCloudSync)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                            }
                            
                            if enableCloudSync {
                                Divider().background(DesignTokens.divider)
                                
                                HStack {
                                    Text("Sync provider")
                                        .font(.system(size: 13))
                                        .foregroundColor(DesignTokens.textPrimary)
                                    Spacer()
                                    
                                    Picker("", selection: $syncEngine) {
                                        Text("Shared folder").tag("Folder")
                                        Text("Google Drive").tag("GoogleDrive")
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 200)
                                }
                                
                                if syncEngine == "Folder" {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(syncFolderPath)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(DesignTokens.textSecondary)
                                                .lineLimit(1)
                                            Spacer()
                                            Button("Choose Folder") {
                                                #if os(macOS)
                                                FolderPickerHelper.selectFolder { url in
                                                    if let url = url {
                                                        SyncManager.shared.saveBookmark(for: url)
                                                        syncFolderPath = url.path
                                                    }
                                                }
                                                #else
                                                showIOSDocumentPicker = true
                                                #endif
                                            }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(DesignTokens.accentTeal)
                                        }
                                    }
                                } else {
                                    HStack {
                                        Text(googleDriveToken.isEmpty ? "Google Drive: not connected" : "Google Drive: connected")
                                            .font(.system(size: 11))
                                            .foregroundColor(googleDriveToken.isEmpty ? DesignTokens.accentCrimson : DesignTokens.accentEmerald)
                                        Spacer()
                                        if !googleDriveToken.isEmpty {
                                            Button("Unlink") {
                                                UserDefaults.standard.removeObject(forKey: "googleDriveAccessToken")
                                                googleDriveToken = ""
                                            }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(DesignTokens.accentCrimson)
                                        }
                                    }
                                    
                                     if googleDriveToken.isEmpty {
                                         HStack {
                                             Text("Establish connection")
                                                 .font(.system(size: 13))
                                                 .foregroundColor(DesignTokens.textPrimary)
                                             Spacer()
                                             Toggle("", isOn: Binding(
                                                 get: { !googleDriveToken.isEmpty || isConnectingGoogle },
                                                 set: { newValue in
                                                     if newValue {
                                                         isConnectingGoogle = true
                                                         // Slight async delay allows the toggle switch animation to finish cleanly first!
                                                         DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                                             startGoogleOAuthFlow()
                                                         }
                                                     } else {
                                                         UserDefaults.standard.removeObject(forKey: "googleDriveAccessToken")
                                                         googleDriveToken = ""
                                                         isConnectingGoogle = false
                                                     }
                                                 }
                                             ))
                                             .labelsHidden()
                                             .toggleStyle(.switch)
                                         }
                                     }
                                    
                                    Text("End-to-end encrypted via a hidden appData folder.")
                                        .font(.system(size: 11))
                                        .foregroundColor(DesignTokens.textTertiary)
                                }
                            }
                        }
                        .padding(16)
                        .glassCard()
                        
                        // MARK: - Security
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield")
                                    .font(.system(size: 12))
                                    .foregroundColor(DesignTokens.textSecondary)
                                Text("Security")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DesignTokens.textPrimary)
                            }
                            
                            HStack {
                                Text("Require biometrics to unlock")
                                    .font(.system(size: 13))
                                    .foregroundColor(DesignTokens.textPrimary)
                                Spacer()
                                Toggle("", isOn: $requireMasterBiometrics)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                            }
                            
                            Divider().background(DesignTokens.divider)
                            
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Data Deletion Options")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(DesignTokens.textSecondary)
                                
                                Toggle(isOn: $clearLocalData) {
                                    Text("Clear Local Data")
                                        .font(.system(size: 12))
                                        .foregroundColor(DesignTokens.textPrimary)
                                }
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                
                                Toggle(isOn: $clearCloudData) {
                                    Text("Clear Cloud / Drive Data")
                                        .font(.system(size: 12))
                                        .foregroundColor(DesignTokens.textPrimary)
                                }
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                            }
                            .padding(.vertical, 4)
                            
                            Button(action: {
                                performDataDeletion()
                            }) {
                                HStack {
                                    Spacer()
                                    if isDeletingData {
                                        ProgressView().scaleEffect(0.5).frame(width: 12, height: 12)
                                        Text("Deleting...")
                                            .font(.system(size: 13, weight: .medium))
                                    } else {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12))
                                        Text("Reset app storage")
                                            .font(.system(size: 13, weight: .medium))
                                    }
                                    Spacer()
                                }
                                .foregroundColor(DesignTokens.accentCrimson)
                                .padding(.vertical, 8)
                                .background(DesignTokens.accentCrimson.opacity(0.08))
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(DesignTokens.accentCrimson.opacity(0.25), lineWidth: 0.5)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(isDeletingData || (!clearLocalData && !clearCloudData))
                        }
                        .padding(16)
                        .glassCard()
                        
                        // MARK: - System-Wide Shortcuts
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 12))
                                    .foregroundColor(DesignTokens.textSecondary)
                                Text("System-wide shortcuts")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DesignTokens.textPrimary)
                            }
                            
                            Text("Note: macOS global hotkeys require exactly one character combined with modifier keys (e.g. ⌘+Shift+K). Typing arbitrary phrases is blocked by macOS security.")
                                .font(.system(size: 11))
                                .foregroundColor(DesignTokens.textSecondary)
                                .padding(.bottom, 4)
                            
                            ShortcutRecorderView(label: "Open app window", shortcut: shortcutOpenApp)
                            
                            Divider().background(DesignTokens.divider)
                            
                            ShortcutRecorderView(label: "Open Scry search overlay", shortcut: shortcutOpenScry)
                            
                            Divider().background(DesignTokens.divider)
                            
                            ShortcutRecorderView(label: "Copy next in paste stack", shortcut: shortcutCopyNext)
                        }
                        .padding(16)
                        .glassCard()
                        
                        // MARK: - Trust Overview
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 8) {
                                Image(systemName: "shield.checkered")
                                    .font(.system(size: 12))
                                    .foregroundColor(DesignTokens.textSecondary)
                                Text("Security & trust")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DesignTokens.textPrimary)
                            }
                            
                            HStack {
                                Text("Key storage")
                                    .font(.system(size: 13))
                                    .foregroundColor(DesignTokens.textPrimary)
                                Spacer()
                                Text("macOS Keychain")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(DesignTokens.accentTeal)
                            }
                            
                            Divider().background(DesignTokens.divider)
                            
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(EncryptionTier.allCases, id: \.self) { tier in
                                    HStack {
                                        Text(tier.commonManName)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(DesignTokens.textPrimary)
                                        Spacer()
                                        Text(tier.cryptoTypeLabel)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(DesignTokens.textTertiary)
                                    }
                                }
                            }
                        }
                        .padding(16)
                        .glassCard()
                    }
                    .padding(20)
                }
            }
        }
        .frame(width: 440, height: 520)
        #if os(iOS)
        .sheet(isPresented: $showIOSDocumentPicker) {
            DocumentPicker(onPick: { url in
                SyncManager.shared.saveBookmark(for: url)
                syncFolderPath = url.path
                showIOSDocumentPicker = false
            }, onCancel: {
                showIOSDocumentPicker = false
            })
        }
        #endif
    }
    
    // MARK: - Google Drive OAuth Flow
    private func startGoogleOAuthFlow() {
        let clientID = "707462806027-squdbvr9f942pvsco3c8p9lbseftnj5v.apps.googleusercontent.com"
        let reversedClientID = "com.googleusercontent.apps.707462806027-squdbvr9f942pvsco3c8p9lbseftnj5v"
        let scope = "https://www.googleapis.com/auth/drive.appdata"
        let authURLString = "https://accounts.google.com/o/oauth2/v2/auth?response_type=code&client_id=\(clientID)&redirect_uri=\(reversedClientID):/oauth2redirect&scope=\(scope)"
        
        guard let authURL = URL(string: authURLString) else { return }
        
        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: reversedClientID) { callbackURL, error in
            DispatchQueue.main.async {
                isConnectingGoogle = false
                if let error = error {
                    print("Google OAuth error: \(error.localizedDescription)")
                    return
                }
                
                guard let callbackURL = callbackURL else { return }
                
                // Parse code from url query
                guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                      let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                    return
                }
                
                // Exchange code for token
                let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
                var request = URLRequest(url: tokenURL)
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                let bodyString = "code=\(code)&client_id=\(clientID)&redirect_uri=\(reversedClientID):/oauth2redirect&grant_type=authorization_code"
                request.httpBody = bodyString.data(using: .utf8)
                
                URLSession.shared.dataTask(with: request) { data, response, error in
                    DispatchQueue.main.async {
                        if error != nil {
                            return
                        }
                        guard let data = data,
                              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                              let token = json["access_token"] as? String else {
                            return
                        }
                        
                        UserDefaults.standard.set(token, forKey: "googleDriveAccessToken")
                        self.googleDriveToken = token
                    }
                }.resume()
            }
        }
        
        #if os(macOS)
        session.presentationContextProvider = PresentationAnchorProvider.shared
        #endif
        
        self.authSession = session
        session.start()
    }
    
    private func performDataDeletion() {
        isDeletingData = true
        
        let dispatchGroup = DispatchGroup()
        
        if clearCloudData {
            dispatchGroup.enter()
            SyncManager.shared.purgeRemoteData { _ in
                dispatchGroup.leave()
            }
        }
        
        dispatchGroup.notify(queue: .main) {
            if clearLocalData {
                ClipboardStorageManager.shared.purgeAllData()
            }
            
            // Wipe UI state and close settings sheet
            NotificationCenter.default.post(name: Notification.Name("RefreshClipboardHistory"), object: nil)
            isDeletingData = false
            isPresented = false
        }
    }
}

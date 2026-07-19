import SwiftUI
import AuthenticationServices

struct OnboardingView: View {
    @Binding var isPresented: Bool
    @AppStorage("syncEngine") private var syncEngine: String = "GoogleDrive"
    @AppStorage("enableCloudSync") private var enableCloudSync: Bool = true
    
    @State private var syncFolderPath: String = UserDefaults.standard.string(forKey: "syncFolderPath") ?? ""
    @State private var showIOSDocumentPicker = false
    
    @State private var showPrivacySheet = false
    @State private var importMnemonicText = ""
    @State private var showImportSuccessAlert = false
    @State private var showImportErrorAlert = false
    @State private var showFolderUnavailableAlert = false
    @State private var showGoogleAuthSuccessAlert = false
    @State private var showGoogleAuthErrorAlert = false
    
    @State private var authSession: ASWebAuthenticationSession?
    
    private let clientID = "707462806027-squdbvr9f942pvsco3c8p9lbseftnj5v.apps.googleusercontent.com"
    private let reversedClientID = "com.googleusercontent.apps.707462806027-squdbvr9f942pvsco3c8p9lbseftnj5v"
    
    private var mnemonicPhrase: String {
        return EncryptionKeyManager.shared.getMnemonic() ?? "Error generating phrase"
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // Header Section
            onboardingHeaderView
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    featureSectionView
                    syncConfigurationView
                }
                .padding(.horizontal)
            }
            
            // Action Controls
            actionControlsView
        }
        .frame(minWidth: 400, maxWidth: 500, minHeight: 550, maxHeight: 700)
        .sheet(isPresented: $showPrivacySheet) {
            PrivacyPolicyView(isPresented: $showPrivacySheet)
        }
        .alert("Import Successful", isPresented: $showImportSuccessAlert) {
            Button("OK", role: .cancel) { importMnemonicText = "" }
        } message: {
            Text("Your secure database key has been restored successfully. Your history sync is now active.")
        }
        .alert("Invalid Key", isPresented: $showImportErrorAlert) {
            Button("Retry", role: .cancel) {}
        } message: {
            Text("Please verify your 24-word recovery passphrase and try again.")
        }
        .alert("No Folder Selected", isPresented: $showFolderUnavailableAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please click 'Choose Sync Folder...' to select a local directory inside Dropbox/OneDrive/TeraBox for syncing before continuing.")
        }
        .alert("Google Link Active", isPresented: $showGoogleAuthSuccessAlert) {
            Button("Done", role: .cancel) { isPresented = false }
        } message: {
            Text("Successfully authenticated and linked Google Drive storage folder.")
        }
        .alert("Google Authentication Failed", isPresented: $showGoogleAuthErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Failed to authenticate with Google. Please try again.")
        }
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
    
    // MARK: - Sub-Views to assist Swift compiler type-checking
    
    private var onboardingHeaderView: some View {
        VStack(spacing: 8) {
            Image(systemName: "clipboard.fill")
                .font(.system(size: 48))
                .foregroundColor(.blue)
                .padding(.top, 24)
            
            Text("Welcome to Répète")
                .font(.title)
                .bold()
            
            Text("Your Smart & Secure Clipboard Companion")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
    
    private var featureSectionView: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Feature 1
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "eye.trianglebadge.exclamationmark")
                    .font(.title2)
                    .foregroundColor(.orange)
                    .frame(width: 30)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clipboard Monitoring")
                        .font(.headline)
                    Text("We monitor your clipboard changes locally to automatically identify and secure passwords, links, notes, and records.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            
            // Feature 2
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundColor(.blue)
                    .frame(width: 30)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Zero-Telemetry Processing")
                        .font(.headline)
                    Text("All classification and basic encryption happen 100% on your device. We never harvest, profile, or sell your clipboard contents.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    private var syncConfigurationView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "icloud.and.arrow.up.fill")
                    .font(.title2)
                    .foregroundColor(.purple)
                    .frame(width: 30)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Choose Sync Engine")
                        .font(.headline)
                    Text("Select how you want to keep your clipboard history in sync across your devices.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            
            Toggle("Enable Cloud Sync", isOn: $enableCloudSync)
                .padding(.leading, 42)
                .padding(.top, 4)
            
            if enableCloudSync {
                Picker("Sync Engine", selection: $syncEngine) {
                    Text("Shared Folder (Dropbox, etc.)").tag("Folder")
                    Text("Google Drive").tag("GoogleDrive")
                }
                .pickerStyle(.segmented)
                .padding(.leading, 42)
                .padding(.top, 4)
                
                if syncEngine == "Folder" {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Selected Sync Directory:")
                            .font(.caption)
                            .bold()
                        
                        Text(syncFolderPath.isEmpty ? "No Folder Selected" : syncFolderPath)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(6)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(4)
                        
                        Button("Choose Sync Folder...") {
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
                        .buttonStyle(.bordered)
                    }
                    .padding(.leading, 42)
                    .padding(.top, 4)
                } else {
                    Text("Uses Google Drive. Excellent if you want cross-platform sync. Requires you to sign in to your Google Account.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.leading, 42)
                        .padding(.top, 2)
                }
                
                // Mnemonic Display
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your 24-Word Recovery Key (E2EE)")
                        .font(.subheadline)
                        .bold()
                    
                    Text("Write this down! You will need this passphrase to sync and decrypt your data on another device.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // SECURITY HARDENING: Anti-Phishing Warning (Mitigates Cases 21-30, 39, 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            Text("CRITICAL SECURITY WARNING")
                                .font(.caption).bold()
                                .foregroundColor(.red)
                        }
                        Text("Never share this phrase. Répète developers, Apple, or Google will NEVER ask for it. Anyone who has this phrase has total access to your clipboard vault. Do not store it digitally.")
                            .font(.caption2)
                            .foregroundColor(.red)
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
                    
                    Text(mnemonicPhrase)
                        .font(.system(.body, design: .monospaced))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(6)
                        .textSelection(.enabled)
                    
                    // Option to restore from existing passphrase
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Already have a Recovery Key?")
                            .font(.caption)
                            .bold()
                        
                        HStack {
                            TextField("Enter 24-word key", text: $importMnemonicText)
                                .textFieldStyle(.roundedBorder)
                            
                            Button("Restore") {
                                let cleanedMnemonic = importMnemonicText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if EncryptionKeyManager.shared.importKey(from: cleanedMnemonic) {
                                    showImportSuccessAlert = true
                                } else {
                                    showImportErrorAlert = true
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.leading, 42)
                .padding(.top, 12)
            }
        }
    }
    
    private var actionControlsView: some View {
        VStack(spacing: 12) {
            Button(action: {
                showPrivacySheet = true
            }) {
                Text("Read our Privacy Policy & Security Guarantee")
                    .font(.caption)
                    .foregroundColor(.blue)
                    .underline()
            }
            .buttonStyle(.plain)
                
            HStack(spacing: 12) {
                Button(action: { exit(0) }) {
                    Text("Reject & Exit")
                        .bold()
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red.opacity(0.1))
                        .foregroundColor(.red)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
                
                Button(action: { handleAcceptance() }) {
                    Text("Accept & Continue")
                        .bold()
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
    
    // MARK: - Onboarding Accept Trigger
    private func handleAcceptance() {
        guard enableCloudSync else {
            isPresented = false
            return
        }
        
        if syncEngine == "Folder" {
            if syncFolderPath.isEmpty {
                showFolderUnavailableAlert = true
            } else {
                isPresented = false
            }
        } else if syncEngine == "GoogleDrive" {
            startGoogleOAuthFlow()
        }
    }
    
    // MARK: - Native ASWebAuthenticationSession OAuth Flow
    private func startGoogleOAuthFlow() {
        let scope = "https://www.googleapis.com/auth/drive.appdata"
        let authURLString = "https://accounts.google.com/o/oauth2/v2/auth?response_type=token&client_id=\(clientID)&redirect_uri=\(reversedClientID):/oauth2redirect&scope=\(scope)"
        
        guard let authURL = URL(string: authURLString) else {
            showGoogleAuthErrorAlert = true
            return
        }
        
        let callbackScheme = reversedClientID
        
        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: callbackScheme) { callbackURL, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Google OAuth error: \(error.localizedDescription)")
                    showGoogleAuthErrorAlert = true
                    return
                }
                
                guard let callbackURL = callbackURL else {
                    showGoogleAuthErrorAlert = true
                    return
                }
                
                // Parse access_token from url fragment
                if let fragment = callbackURL.fragment {
                    let parameters = fragment.components(separatedBy: "&")
                    for parameter in parameters {
                        let parts = parameter.components(separatedBy: "=")
                        if parts.count == 2, parts[0] == "access_token" {
                            let token = parts[1]
                            UserDefaults.standard.set(token, forKey: "googleDriveAccessToken")
                            showGoogleAuthSuccessAlert = true
                            return
                        }
                    }
                }
                showGoogleAuthErrorAlert = true
            }
        }
        
        #if os(macOS)
        session.presentationContextProvider = PresentationAnchorProvider.shared
        #endif
        
        self.authSession = session
        session.start()
    }
}

#if os(macOS)
class PresentationAnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = PresentationAnchorProvider()
    
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return NSApplication.shared.windows.first ?? NSWindow()
    }
}
#endif

struct PrivacyPolicyView: View {
    @Binding var isPresented: Bool
    
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Privacy & Security Guarantee")
                    .font(.title2)
                    .bold()
                Spacer()
                Button(action: { isPresented = false }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.gray)
                }
                .buttonStyle(.plain)
            }
            .padding([.top, .horizontal])
            
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Group {
                        Text("1. Zero-Telemetry & Storage Guarantee")
                            .font(.headline)
                        Text("Répète is built with a zero-telemetry architecture. Your clipboard history, decrypted texts, categories, and keys are stored strictly in your local device vault or in your personal private iCloud storage container. We do not run analytic trackers, profile servers, or data collection services.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    
                    Divider()
                    
                    Group {
                        Text("2. Multi-Tier Cryptography")
                            .font(.headline)
                        Text("Our security tiers include state-of-the-art hybrid post-quantum cryptography (ML-KEM-768 + X25519) and end-to-end signal-style double ratchet protocols to protect sensitive notes, codes, and credentials. When an item is locked with 'Bio-Locked' security, it requires FaceID/TouchID verification or your device passcode before the local decryption key can be accessed.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    
                    Divider()
                    
                    Group {
                        Text("3. Clipboard Access Monitoring")
                            .font(.headline)
                        Text("Répète monitors your system clipboard continuously in the background to filter and categorize copied items. This operation is performed completely locally on your hardware. No text payload is uploaded to external endpoints unless you explicitly enable cloud sync options.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal)
            }
            
            Button(action: {
                isPresented = false
            }) {
                Text("Done")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding([.bottom, .horizontal])
        }
        .frame(width: 450, height: 450)
    }
}

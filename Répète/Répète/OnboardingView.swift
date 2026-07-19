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
    
    @State private var mnemonicPhrase: String = "Generating..."
    
    var body: some View {
        ZStack {
            // Background Image and Gradient
            Image("OpeningPage")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .overlay(
                    LinearGradient(
                        colors: [Color.black.opacity(0.8), Color.black.opacity(0.3)],
                        startPoint: .bottom,
                        endPoint: .top
                    )
                )
                .ignoresSafeArea()
            
            // Glass Panel
            VStack(spacing: 0) {
                onboardingHeaderView
                    .padding(.top, 40)
                    .padding(.bottom, 32)
                
                VStack(spacing: 24) {
                    featureRow(icon: "clipboard", title: "Clipboard Monitoring", description: "Securely detects passwords, links and notes locally.")
                    featureRow(icon: "lock.shield", title: "Zero Telemetry", description: "Everything stays on your Mac.")
                    featureRow(icon: "icloud", title: "End-to-End Encryption", description: "Only you can access your clipboard history.")
                }
                .padding(.horizontal, 48)
                
                // Divider
                Spacer().frame(height: 32)
                
                syncConfigurationView
                    .padding(.horizontal, 48)
                
                Spacer().frame(height: 40)
                
                actionControlsView
                    .padding(.horizontal, 48)
                    .padding(.bottom, 40)
            }
            .frame(width: 640)
            .background(
                Color(red: 18/255, green: 18/255, blue: 18/255)
                    .opacity(0.58)
                    .background(.ultraThinMaterial)
            )
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.3), radius: 30, x: 0, y: 15)
        }
        .frame(minWidth: 800, maxWidth: .infinity, minHeight: 750, maxHeight: .infinity)
        .preferredColorScheme(.dark)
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
        .onAppear {
            EncryptionKeyManager.shared.initializeKeyForOnboarding { _ in
                if let phrase = EncryptionKeyManager.shared.getMnemonic() {
                    self.mnemonicPhrase = phrase
                } else {
                    self.mnemonicPhrase = "Error generating phrase"
                }
            }
        }
    }
    
    // MARK: - Sub-Views to assist Swift compiler type-checking
    
    private var onboardingHeaderView: some View {
        VStack(spacing: 8) {
            Image(systemName: "clipboard.fill")
                .font(.system(size: 48))
                .foregroundColor(Color(red: 0.04, green: 0.52, blue: 1.0))
                .padding(.bottom, 8)
            
            Text("Welcome to Répète")
                .font(.system(size: 44, weight: .bold, design: .default))
                .foregroundColor(.white)
            
            Text("Your Smart & Secure Clipboard Companion")
                .font(.system(size: 21, weight: .medium))
                .foregroundColor(Color.white.opacity(0.7))
        }
    }
    
    private func featureRow(icon: String, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.1))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(.white)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                Text(description)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.65))
            }
            Spacer()
        }
    }
    
    private var syncConfigurationView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sync Across Devices")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Keep clipboard history encrypted and synchronized across your devices.")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(Color.white.opacity(0.65))
                }
                Spacer()
                Toggle("", isOn: $enableCloudSync.animation(.spring()))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            
            if enableCloudSync {
                VStack(spacing: 12) {
                    Picker("Sync Engine", selection: $syncEngine) {
                        Text("Google Drive").tag("GoogleDrive")
                        Text("Shared Folder").tag("Folder")
                    }
                    .pickerStyle(.segmented)
                    
                    if syncEngine == "Folder" {
                        HStack {
                            Text(syncFolderPath.isEmpty ? "No Folder Selected" : syncFolderPath)
                                .font(.caption)
                                .foregroundColor(Color.white.opacity(0.65))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Choose...") {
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
                            .controlSize(.small)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
    
    private var actionControlsView: some View {
        VStack(spacing: 16) {
            Button(action: {
                showPrivacySheet = true
            }) {
                Text("Privacy Policy")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color(red: 0.04, green: 0.52, blue: 1.0))
            }
            .buttonStyle(.plain)
            
            HStack(spacing: 16) {
                Button(action: { exit(0) }) {
                    Text("Later")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.clear)
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                
                Button(action: { handleAcceptance() }) {
                    Text("Continue")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color(red: 0.04, green: 0.52, blue: 1.0))
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
            }
        }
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
        let authURLString = "https://accounts.google.com/o/oauth2/v2/auth?response_type=code&client_id=\(clientID)&redirect_uri=\(reversedClientID):/oauth2redirect&scope=\(scope)"
        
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
                
                // Parse code from url query
                guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                      let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                    showGoogleAuthErrorAlert = true
                    return
                }
                
                // Exchange code for token
                let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
                var request = URLRequest(url: tokenURL)
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                let bodyString = "code=\(code)&client_id=\(self.clientID)&redirect_uri=\(self.reversedClientID):/oauth2redirect&grant_type=authorization_code"
                request.httpBody = bodyString.data(using: .utf8)
                
                URLSession.shared.dataTask(with: request) { data, response, error in
                    DispatchQueue.main.async {
                        if error != nil {
                            self.showGoogleAuthErrorAlert = true
                            return
                        }
                        guard let data = data,
                              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                              let token = json["access_token"] as? String else {
                            self.showGoogleAuthErrorAlert = true
                            return
                        }
                        
                        UserDefaults.standard.set(token, forKey: "googleDriveAccessToken")
                        self.showGoogleAuthSuccessAlert = true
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
                    .background(Color.gray)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding([.bottom, .horizontal])
        }
        .frame(width: 450, height: 450)
    }
}

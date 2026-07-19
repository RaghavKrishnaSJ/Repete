import SwiftUI
import LocalAuthentication
import Combine

#if os(macOS)
import Cocoa
#elseif os(iOS)
import UIKit
#endif

// MARK: - Sidebar Navigation Model

enum SidebarItem: Hashable {
    case allItems
    case pinned
    case images
    case links
    case tier(Int)
    case custom(String)
    
    var title: String {
        switch self {
        case .allItems: return "All Items"
        case .pinned: return "Pinned"
        case .images: return "Images"
        case .links: return "Links"
        case .tier(let t):
            return EncryptionTier(rawValue: t)?.commonManName ?? "Unknown"
        case .custom(let name): return name
        }
    }
    
    var icon: String {
        switch self {
        case .allItems: return "list.bullet"
        case .pinned: return "pin.fill"
        case .images: return "photo.on.rectangle"
        case .links: return "link"
        case .tier(let t):
            return EncryptionTier(rawValue: t)?.icon ?? "questionmark.circle"
        case .custom: return "folder.fill"
        }
    }
}

struct ClipboardHistoryView: View {
    // Connect to the clipboard monitor for live copy updates
    @StateObject private var monitor = ClipboardMonitor()
    
    // UI State variables
    @State private var history: [ClipboardMetadata] = []
    @State private var selectedItemPayload: [String: Data]? = nil
    @State private var selectedItemId: UUID? = nil
    @State private var selectedItemMetadata: ClipboardMetadata? = nil
    @State private var requiresVerification: Bool = false
    @State private var decryptedPreviews: [UUID: String] = [:]
    @State private var selfDestructRedrawTrigger: Bool = false
    private let selfDestructTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    @State private var pasteQueue: [ClipboardMetadata] = []
    
    // Sidebar navigation
    @State private var sidebarSelection: SidebarItem = .allItems
    @State private var pinnedItemIds: Set<UUID> = []
    @State private var sidebarWidth: CGFloat = 200.0
    @State private var isResizingSidebar: Bool = false
    
    // Search & Filter State
    @State private var searchText: String = ""
    @State private var selectedTypes: Set<String> = []
    @State private var selectedTiers: Set<Int> = []
    @State private var selectedDateRange: DateRangeOption = .allTime
    @State private var sortOrder: SortOption = .newestFirst
    @State private var showFilterPage: Bool = false
    
    // Onboarding Persistence
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    
    // Decryption / Auth error tracking
    @State private var errorMessage: String? = nil
    @State private var showAuthErrorAlert: Bool = false
    
    // Settings Presentation
    @State private var showSettingsSheet: Bool = false
    
    // Vault Lock States
    @AppStorage("requireMasterBiometrics") private var requireMasterBiometrics: Bool = true
    @State private var isVaultLocked: Bool = true
    
    // Manual Encrypt Data Panel States
    @State private var isEncryptPanelExpanded: Bool = false
    @State private var customTextToEncrypt: String = ""
    @State private var selectedManualTier: EncryptionTier = .pqc
    
    // Hover tracking
    @State private var hoveredItemId: UUID? = nil
    
    // Multi-Selection State
    @State private var isSelectionMode: Bool = false
    @State private var selectedItemsForDeletion: Set<UUID> = []
    
    // Editor State
    @State private var isEditingCurrentPayload: Bool = false
    @State private var editedTextToSave: String = ""
    @State private var showBinaryEditAlert: Bool = false
    
    // User-Customizable Sidebar Options
    @AppStorage("userCustomSidebarItems") private var userCustomSidebarData: Data = try! JSONEncoder().encode(["Images", "Links"])
    @AppStorage("excludedCategories") private var excludedCategoriesData: Data = try! JSONEncoder().encode(Set<String>())
    @State private var showAddSidebarItemField: Bool = false
    @State private var newSidebarItemName: String = ""
    
    private var excludedCategories: Set<String> {
        get { (try? JSONDecoder().decode(Set<String>.self, from: excludedCategoriesData)) ?? [] }
        nonmutating set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                excludedCategoriesData = encoded
            }
        }
    }
    
    private var customSidebarItems: [String] {
        get { (try? JSONDecoder().decode([String].self, from: userCustomSidebarData)) ?? ["Images", "Links"] }
        nonmutating set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                userCustomSidebarData = encoded
            }
        }
    }
    
    // MARK: - Filtered History
    
    var filteredHistory: [ClipboardMetadata] {
        guard !isVaultLocked || !requireMasterBiometrics else { return [] }
        var result = history
        
        // Sidebar-based filtering
        switch sidebarSelection {
        case .allItems:
            break
        case .pinned:
            result = result.filter { pinnedItemIds.contains($0.id) }
        case .images:
            result = result.filter { $0.type == "image" }
        case .links:
            result = result.filter { item in
                if let preview = decryptedPreviews[item.id] {
                    return preview.lowercased().contains("http://") || preview.lowercased().contains("https://")
                }
                return false
            }
        case .tier(let t):
            result = result.filter { $0.tier == t }
        case .custom(let name):
            result = result.filter { $0.category.lowercased() == name.lowercased() }
        }
        
        // Search text
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let query = searchText.lowercased()
            result = result.filter { item in
                if let preview = decryptedPreviews[item.id], preview.lowercased().contains(query) { return true }
                if item.category.lowercased().contains(query) { return true }
                if let tierObj = EncryptionTier(rawValue: item.tier), tierObj.commonManName.lowercased().contains(query) { return true }
                return false
            }
        }
        
        // Sort
        switch sortOrder {
        case .newestFirst: result.sort { $0.timestamp > $1.timestamp }
        case .oldestFirst: result.sort { $0.timestamp < $1.timestamp }
        case .bySecurity: result.sort { $0.tier < $1.tier }
        }
        
        return result
    }
    
    // MARK: - Body
    
    var body: some View {
        ZStack {
            DesignTokens.chromeBackground.ignoresSafeArea()
            
            HStack(spacing: 0) {
                // ═══════════════════════════════════════
                // LEFT SIDEBAR
                // ═══════════════════════════════════════
                sidebar
                    .frame(width: sidebarWidth)
                
                // Resizable Divider Handle
                ZStack {
                    Rectangle()
                        .fill(DesignTokens.divider)
                        .frame(width: 1)
                    
                    Color.clear
                        .frame(width: 6)
                        .contentShape(Rectangle())
                        #if os(macOS)
                        .onHover { inside in
                            if inside {
                                NSCursor.resizeLeftRight.push()
                            } else {
                                NSCursor.pop()
                            }
                        }
                        #endif
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let newWidth = sidebarWidth + value.translation.width
                                    sidebarWidth = max(140, min(350, newWidth))
                                }
                        )
                }
                .frame(width: 6)
                
                // ═══════════════════════════════════════
                // MAIN CONTENT AREA (excl. sidebar)
                // ═══════════════════════════════════════
                VStack(spacing: 0) {
                    contentHeader
                    
                    Rectangle().fill(DesignTokens.divider).frame(height: 1)
                    
                    // Multi-paste queue
                    if !pasteQueue.isEmpty {
                        multiPastePanel
                    }
                    
                    // Encrypt panel (collapsible)
                    if isEncryptPanelExpanded {
                        encryptPanel
                        Rectangle().fill(DesignTokens.divider).frame(height: 1)
                    }
                    
                    // Item list
                    contentList
                    
                    // Detail panel
                    if let payload = selectedItemPayload {
                        Rectangle().fill(DesignTokens.divider).frame(height: 1)
                        detailPanel(payload)
                    }
                    
                    // Footer
                    Rectangle().fill(DesignTokens.divider).frame(height: 1)
                    footerBar
                }
                .background(
                    ZStack {
                        Image("AppBackdrop")
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .opacity(0.85)
                        
                        DesignTokens.panelBackground.opacity(0.7)
                    }
                )
                .clipped()
            }
            .frame(minWidth: 680, minHeight: 480)
            .blur(radius: (isVaultLocked && requireMasterBiometrics) ? 12 : 0)
            
            // Vault locked overlay
            if isVaultLocked && requireMasterBiometrics {
                vaultLockedOverlay
            }
        }
        .onAppear {
            loadPinnedIds()
            if requireMasterBiometrics {
                isVaultLocked = true
            } else {
                isVaultLocked = false
            }
            refreshHistory()
            
            // Listen for global shortcut copy next queue trigger
            NotificationCenter.default.addObserver(
                forName: Notification.Name("TriggerCopyNextStack"),
                object: nil,
                queue: .main
            ) { _ in
                advancePasteQueue()
            }
            
            // Listen for full data refresh (e.g. after wipe)
            NotificationCenter.default.addObserver(
                forName: Notification.Name("RefreshClipboardHistory"),
                object: nil,
                queue: .main
            ) { _ in
                withAnimation {
                    self.history.removeAll()
                    self.decryptedPreviews.removeAll()
                    self.selectedItemId = nil
                    self.selectedItemPayload = nil
                    self.selectedItemMetadata = nil
                    self.requiresVerification = false
                    self.refreshHistory()
                }
            }
            
            #if os(macOS)
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let modifierFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if modifierFlags == [.shift, .option, .command], event.keyCode == 51 {
                    triggerDuressWipe()
                    return nil
                }
                return event
            }
            #endif
        }
        .onChange(of: monitor.lastCopiedText) { oldValue, newValue in
            refreshHistory()
        }
        .onReceive(selfDestructTimer) { _ in
            let index = ClipboardStorageManager.shared.loadIndex()
            if index.count != self.history.count {
                self.history = index
            }
            selfDestructRedrawTrigger.toggle()
        }
        .sheet(isPresented: Binding(
            get: { !hasCompletedOnboarding },
            set: { hasCompletedOnboarding = !$0 }
        )) {
            OnboardingView(isPresented: Binding(
                get: { !hasCompletedOnboarding },
                set: { hasCompletedOnboarding = !$0 }
            ))
        }
        .alert("Authentication Failed", isPresented: $showAuthErrorAlert, actions: {
            Button("OK", role: .cancel) {}
        }, message: {
            if let msg = errorMessage {
                Text(msg)
            }
        })
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView(isPresented: $showSettingsSheet)
        }
        .sheet(isPresented: $showFilterPage) {
            FilterPageView(
                isPresented: $showFilterPage,
                selectedFilter: .constant("All"),
                searchText: $searchText,
                selectedTypes: $selectedTypes,
                selectedTiers: $selectedTiers,
                selectedDateRange: $selectedDateRange,
                sortOrder: $sortOrder,
                availableCategories: frequentlyFilteredCriteria
            )
        }
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: SIDEBAR
    // MARK: ─────────────────────────────────────────
    
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // App branding
            HStack(spacing: 8) {
                AppLogoView(size: 20)
                
                Text("Répète")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(DesignTokens.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 20)
            
            // Scrollable Navigation list to keep items within bounds
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Static core options
                    VStack(alignment: .leading, spacing: 2) {
                        sidebarNavItem(.allItems)
                        sidebarNavItem(.pinned)
                    }
                    
                    // Dynamic categories section based on usage (excluding hidden ones)
                    let dynamicCategories: [String] = {
                        let categories = history.map { $0.category }
                        let counts = categories.reduce(into: [:]) { counts, category in
                            counts[category, default: 0] += 1
                        }
                        let sorted = counts.sorted(by: {
                            if $0.value == $1.value {
                                return $0.key < $1.key
                            }
                            return $0.value > $1.value
                        }).map { $0.key }
                        return sorted.filter { !$0.isEmpty && !excludedCategories.contains($0.lowercased()) }
                    }()
                    
                    if !dynamicCategories.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(dynamicCategories, id: \.self) { category in
                                let sidebarEnum: SidebarItem = {
                                    if category.lowercased() == "images" { return .images }
                                    if category.lowercased() == "links" { return .links }
                                    return .custom(category)
                                }()
                                
                                sidebarNavItem(sidebarEnum, isCustomizable: true)
                            }
                        }
                    }
                    
                    // Tiers section (only show tiers with at least 1 item in history)
                    let activeTiers = EncryptionTier.allCases.filter { tier in
                        history.contains(where: { $0.tier == tier.rawValue })
                    }
                    
                    if !activeTiers.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(activeTiers, id: \.self) { tier in
                                sidebarNavItem(.tier(tier.rawValue))
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }
            
            Spacer()
            
            // Settings button at bottom
            Button(action: { showSettingsSheet = true }) {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                    Text("Settings")
                        .font(.system(size: 13))
                }
                .foregroundColor(DesignTokens.textTertiary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
        }
        .background(
            ZStack {
                Color(red: 0.05, green: 0.05, blue: 0.07)
                
                // Sidebar landscape image — purely decorative background
                Image("SidebarBottomImage")
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .opacity(0.95)
                    .mask(
                        LinearGradient(
                            gradient: Gradient(stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black.opacity(0.15), location: 0.25),
                                .init(color: .black, location: 0.75)
                            ]),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            .clipped()
        )
    }
    
    @ViewBuilder
    private func sidebarNavItem(_ item: SidebarItem, isCustomizable: Bool = false) -> some View {
        let isSelected = sidebarSelection == item
        
        HStack(spacing: 10) {
            Image(systemName: item.icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isSelected ? .white : DesignTokens.textSecondary)
                .frame(width: 18)
            
            Text(item.title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? .white : DesignTokens.textSecondary)
                .lineLimit(1)
            
            Spacer()
            
            // Dynamic item counts for all sidebar items
            let count: Int = {
                switch item {
                case .allItems:
                    return history.count
                case .pinned:
                    return history.filter { pinnedItemIds.contains($0.id) }.count
                case .images:
                    return history.filter { $0.type == "image" }.count
                case .links:
                    return history.filter { item in
                        if let preview = decryptedPreviews[item.id] {
                            return preview.lowercased().contains("http://") || preview.lowercased().contains("https://")
                        }
                        return false
                    }.count
                case .tier(let t):
                    return history.filter { $0.tier == t }.count
                case .custom(let name):
                    return history.filter { $0.category.lowercased() == name.lowercased() }.count
                }
            }()
            
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(isSelected ? .white.opacity(0.7) : DesignTokens.textTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? DesignTokens.accentSteelBlue.opacity(0.45) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            sidebarSelection = item
        }
        .gesture(
            TapGesture(count: 2).onEnded {
                if isCustomizable {
                    var currentExclusions = excludedCategories
                    currentExclusions.insert(item.title.lowercased())
                    excludedCategories = currentExclusions
                    if sidebarSelection == item {
                        sidebarSelection = .allItems
                    }
                }
            }
        )
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: CONTENT HEADER
    // MARK: ─────────────────────────────────────────
    
    private var contentHeader: some View {
        HStack(spacing: 12) {
            if isSelectionMode {
                // Selection Mode Header
                Button(action: {
                    withAnimation {
                        isSelectionMode = false
                        selectedItemsForDeletion.removeAll()
                    }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(DesignTokens.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(DesignTokens.inputBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                
                Text("\(selectedItemsForDeletion.count) Selected")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(DesignTokens.textPrimary)
                
                Spacer()
                
                Button(action: {
                    if selectedItemsForDeletion.count == filteredHistory.count {
                        selectedItemsForDeletion.removeAll()
                    } else {
                        selectedItemsForDeletion = Set(filteredHistory.map { $0.id })
                    }
                }) {
                    Text(selectedItemsForDeletion.count == filteredHistory.count ? "Deselect All" : "Select All")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DesignTokens.accentTeal)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(DesignTokens.accentTeal.opacity(0.1))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                
                Button(action: {
                    deleteSelectedItems()
                }) {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(selectedItemsForDeletion.isEmpty ? DesignTokens.textTertiary : DesignTokens.accentCrimson)
                        .frame(width: 28, height: 28)
                        .background(selectedItemsForDeletion.isEmpty ? DesignTokens.chromeBackground : DesignTokens.inputBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(selectedItemsForDeletion.isEmpty ? DesignTokens.divider : DesignTokens.accentCrimson.opacity(0.4), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .disabled(selectedItemsForDeletion.isEmpty)
                
            } else {
                // Normal Header
                Text(sidebarSelection.title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(DesignTokens.textPrimary)
                
                Spacer()
                
                // Search
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(DesignTokens.textTertiary)
                        .font(.system(size: 11))
                    
                    TextField("Search...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(DesignTokens.textPrimary)
                        .frame(width: 140)
                    
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(DesignTokens.textTertiary)
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(DesignTokens.inputBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                )
                
                // Add / Encrypt button
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isEncryptPanelExpanded.toggle()
                    }
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(DesignTokens.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(DesignTokens.inputBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                
                // Selection Mode Button (Dustbin replacement)
                Button(action: {
                    withAnimation {
                        isSelectionMode = true
                    }
                }) {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(DesignTokens.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(DesignTokens.inputBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
    
    private func deleteSelectedItems() {
        // Delete selected items from storage
        for id in selectedItemsForDeletion {
            ClipboardStorageManager.shared.deleteItem(id: id)
            history.removeAll { $0.id == id }
            decryptedPreviews.removeValue(forKey: id)
            if selectedItemId == id {
                selectedItemId = nil
                selectedItemPayload = nil
                selectedItemMetadata = nil
                requiresVerification = false
            }
        }
        withAnimation {
            isSelectionMode = false
            selectedItemsForDeletion.removeAll()
        }
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: ENCRYPT PANEL
    // MARK: ─────────────────────────────────────────
    
    private var encryptPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("Enter text, password, or data to encrypt...", text: $customTextToEncrypt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundColor(DesignTokens.textPrimary)
                    .padding(8)
                    .background(DesignTokens.inputBackground)
                    .cornerRadius(6)
                
                Picker("", selection: $selectedManualTier) {
                    ForEach(EncryptionTier.allCases, id: \.self) { tier in
                        Text(tier.commonManName).tag(tier)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 170)
            }
            
            HStack(spacing: 10) {
                Button(action: { encryptCustomData() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                        Text("Encrypt Text")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(DesignTokens.accentTeal)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(customTextToEncrypt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                
                #if os(macOS)
                Button(action: { encryptFileFromDisk() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 10))
                        Text("Encrypt File")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(DesignTokens.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(DesignTokens.inputBackground)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                #endif
                
                Spacer()
                
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isEncryptPanelExpanded = false
                    }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DesignTokens.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(DesignTokens.cardBackground.opacity(0.6))
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: MULTI-PASTE PANEL
    // MARK: ─────────────────────────────────────────
    
    private var multiPastePanel: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.3.stack.3d.middle.filled")
                .font(.system(size: 12))
                .foregroundColor(DesignTokens.accentTeal)
            
            Text("Paste Stack (\(pasteQueue.count))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(DesignTokens.accentTeal)
            
            Spacer()
            
            Button(action: { advancePasteQueue() }) {
                HStack(spacing: 3) {
                    Text("Next")
                        .font(.system(size: 10, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(DesignTokens.accentTeal)
                .cornerRadius(5)
            }
            .buttonStyle(.plain)
            
            Button(action: { pasteQueue.removeAll() }) {
                Text("Clear")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(DesignTokens.accentCrimson)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(DesignTokens.accentTeal.opacity(0.04))
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: CONTENT LIST
    // MARK: ─────────────────────────────────────────
    
    private var contentList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filteredHistory) { item in
                    itemRow(item)
                }
            }
            .padding(.vertical, 4)
        }
    }
    
    @ViewBuilder
    private func itemRow(_ item: ClipboardMetadata) -> some View {
        let isHovered = hoveredItemId == item.id
        let isSelected = isSelectionMode ? selectedItemsForDeletion.contains(item.id) : selectedItemId == item.id
        
        HStack(spacing: 14) {
            // Selection Checkbox
            if isSelectionMode {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? DesignTokens.accentTeal : DesignTokens.textTertiary)
                    .font(.system(size: 18))
            }
            
            // Type icon
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(DesignTokens.colorForTier(item.tier).opacity(0.12))
                    .frame(width: 36, height: 36)
                
                Image(systemName: iconForType(item.type))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(DesignTokens.colorForTier(item.tier).opacity(0.8))
            }
            
            // Title + meta
            VStack(alignment: .leading, spacing: 3) {
                Text(itemTitle(item))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DesignTokens.textPrimary)
                    .lineLimit(1)
                
                HStack(spacing: 6) {
                    Text(item.timestamp, style: .time)
                    Text("·")
                    Text(formatSize(item.sizeBytes))
                    
                    // Self-destruct countdown
                    if let expiry = item.selfDestructAt {
                        let remaining = Int(expiry.timeIntervalSince(Date()))
                        if remaining > 0 {
                            Text("·")
                            HStack(spacing: 2) {
                                Image(systemName: "timer")
                                    .font(.system(size: 8))
                                Text("\(remaining)s")
                            }
                            .foregroundColor(DesignTokens.accentCrimson)
                        }
                    }
                }
                .font(.system(size: 11))
                .foregroundColor(DesignTokens.textTertiary)
            }
            
            Spacer()
            
            // Pin indicator
            if pinnedItemIds.contains(item.id) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundColor(DesignTokens.accentAmber)
            }
            
            // Queue button (adds/removes from Multi-Paste Stack)
            if !isSelectionMode && (isHovered || pasteQueue.contains(where: { $0.id == item.id })) {
                Button(action: {
                    toggleQueueItem(item)
                }) {
                    Image(systemName: pasteQueue.contains(where: { $0.id == item.id }) ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 14))
                        .foregroundColor(DesignTokens.accentTeal)
                }
                .buttonStyle(.plain)
                .help("Add/Remove from Multi-Paste Stack")
            }
                
                // Tier badge
                if let tierObj = EncryptionTier(rawValue: item.tier) {
                    Text(tierObj.commonManName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(DesignTokens.colorForTier(item.tier))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(DesignTokens.colorForTier(item.tier).opacity(0.12))
                        )
                        .overlay(
                            Capsule()
                                .stroke(DesignTokens.colorForTier(item.tier).opacity(0.2), lineWidth: 0.5)
                        )
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 0)
                .fill(isSelected ? DesignTokens.accentSteelBlue.opacity(0.1) : (isHovered ? Color.white.opacity(0.03) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelectionMode {
                if selectedItemsForDeletion.contains(item.id) {
                    selectedItemsForDeletion.remove(item.id)
                } else {
                    selectedItemsForDeletion.insert(item.id)
                }
            } else {
                selectItem(item)
            }
        }
        .onHover { hovering in
            hoveredItemId = hovering ? item.id : nil
        }
        .contextMenu {
            Button(action: {
                togglePin(item.id)
            }) {
                Label(pinnedItemIds.contains(item.id) ? "Unpin" : "Pin Item", systemImage: pinnedItemIds.contains(item.id) ? "pin.slash" : "pin")
            }
            
            Button(action: {
                toggleQueueItem(item)
            }) {
                Label(pasteQueue.contains(where: { $0.id == item.id }) ? "Remove from Stack" : "Add to Paste Stack", systemImage: "square.3.stack.3d")
            }
            
            Divider()
            
            Button(role: .destructive, action: {
                deleteItem(item)
            }) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: DETAIL PANEL
    // MARK: ─────────────────────────────────────────
    
    @ViewBuilder
    private func detailPanel(_ payload: [String: Data]?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if requiresVerification {
                verificationPanel
            } else if let unwrappedPayload = payload {
                HStack {
                    Text("Decrypted Payload")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DesignTokens.accentTeal)
                    
                    Spacer()
                    
                    Button(action: { writeToSystemClipboard(unwrappedPayload) }) {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc.fill")
                            .font(.system(size: 10))
                        Text("Copy")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(DesignTokens.accentTeal)
                    .cornerRadius(5)
                }
                .buttonStyle(.plain)
                
                if isEditingCurrentPayload {
                    Button(action: {
                        if let id = selectedItemId {
                            ClipboardStorageManager.shared.editItem(id: id, newText: editedTextToSave)
                            refreshHistory()
                        }
                        isEditingCurrentPayload = false
                    }) {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10))
                            Text("Save")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DesignTokens.accentEmerald)
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    
                    Button(action: {
                        isEditingCurrentPayload = false
                        // Reset back to original text
                        if let originalData = unwrappedPayload["public.utf8-plain-text"], let originalText = String(data: originalData, encoding: .utf8) {
                            editedTextToSave = originalText
                        }
                    }) {
                        Text("Cancel")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(DesignTokens.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(DesignTokens.inputBackground)
                            .cornerRadius(5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(action: {
                        if unwrappedPayload["public.utf8-plain-text"] != nil {
                            isEditingCurrentPayload = true
                        } else {
                            showBinaryEditAlert = true
                        }
                    }) {
                        HStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10))
                            Text("Edit")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(DesignTokens.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DesignTokens.inputBackground)
                        .cornerRadius(5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .alert(isPresented: $showBinaryEditAlert) {
                        Alert(
                            title: Text("Cannot Edit"),
                            message: Text("Binary and media files cannot be edited"),
                            dismissButton: .default(Text("OK"))
                        )
                    }
                }
                
                Button(action: {
                    selectedItemPayload = nil
                    selectedItemId = nil
                    selectedItemMetadata = nil
                    requiresVerification = false
                    isEditingCurrentPayload = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(DesignTokens.textTertiary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
            }
            
            if let utf8Data = unwrappedPayload["public.utf8-plain-text"], let text = String(data: utf8Data, encoding: .utf8) {
                let formatted = formatPlaintext(text)
                let lang = detectLanguage(in: text)
                
                VStack(alignment: .leading, spacing: 3) {
                    if let detectedLang = lang {
                        HStack {
                            Spacer()
                            PillBadge(text: detectedLang, color: DesignTokens.accentSteelBlue, fontSize: 7)
                        }
                    }
                    
                    if isEditingCurrentPayload {
                        TextEditor(text: $editedTextToSave)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(DesignTokens.textPrimary)
                            .padding(6)
                            .frame(maxWidth: .infinity, minHeight: 130, maxHeight: 130)
                            .background(DesignTokens.inputBackground)
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(DesignTokens.accentTeal.opacity(0.5), lineWidth: 1)
                            )
                    } else {
                        ScrollView {
                            Text(formatted)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(DesignTokens.textPrimary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(DesignTokens.inputBackground)
                                .cornerRadius(6)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 130)
                    }
                }
            } else {
                let containsImageKey = unwrappedPayload.keys.contains(where: {
                    let lower = $0.lowercased()
                    return lower.contains("image") || lower.contains("tiff") || lower.contains("png") || lower.contains("jpeg") || lower.contains("gif")
                })
                HStack(spacing: 6) {
                    Image(systemName: containsImageKey ? "photo" : "doc.fill")
                        .font(.system(size: 12))
                    Text(containsImageKey ? "Copied Image Content" : "Copied Document / File Content")
                        .font(.system(size: 12))
                }
                .foregroundColor(DesignTokens.textSecondary)
                .italic()
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DesignTokens.inputBackground)
                .cornerRadius(6)
            }
            }
        }
        .padding(14)
        .background(DesignTokens.cardBackground.opacity(0.5))
    }
    
    private var verificationPanel: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 24))
                .foregroundColor(DesignTokens.accentEmerald)
            
            Text("Verification Required")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(DesignTokens.textPrimary)
            
            Text("This item is protected by DRM or manual encryption. You must verify your identity to view its contents.")
                .font(.system(size: 11))
                .foregroundColor(DesignTokens.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            
            HStack(spacing: 16) {
                Button(action: {
                    if let meta = selectedItemMetadata {
                        performDecryption(item: meta)
                    }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: unlockIconName)
                            .font(.system(size: 11))
                        Text("Verify Identity")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(DesignTokens.accentEmerald)
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                
                Button(action: {
                    selectedItemPayload = nil
                    selectedItemId = nil
                    selectedItemMetadata = nil
                    requiresVerification = false
                }) {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(DesignTokens.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(DesignTokens.inputBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: FOOTER
    // MARK: ─────────────────────────────────────────
    
    private var footerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.checkered")
                .font(.system(size: 9))
                .foregroundColor(DesignTokens.accentTeal.opacity(0.7))
            
            Text("\(history.count) items · Post-Quantum · AES-256 · ChaCha20 · SHA-256")
                .font(.system(size: 10))
                .foregroundColor(DesignTokens.textTertiary)
            
            Spacer()
            
            Button(action: { refreshHistory() }) {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9))
                    Text("Refresh")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundColor(DesignTokens.accentTeal.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: VAULT OVERLAY
    // MARK: ─────────────────────────────────────────
    
    private var vaultLockedOverlay: some View {
        ZStack {
            Color.black.opacity(0.85)
                .ignoresSafeArea()
            
            ZStack {
                // High-resolution landscape background
                Image("VaultBackImage")
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 420, height: 380)
                    .clipped()
                
                // Top-heavy black overlay gradient
                LinearGradient(
                    gradient: Gradient(colors: [
                        .black.opacity(0.65),
                        .black.opacity(0.3),
                        .clear
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                
                VStack(spacing: 24) {
                    // Minimalist keyhole shield icon
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.06))
                            .frame(width: 72, height: 72)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                            )
                        
                        Image(systemName: "lock.shield")
                            .font(.system(size: 26, weight: .light))
                            .foregroundColor(.white.opacity(0.85))
                    }
                    .padding(.top, 20)
                    
                    VStack(spacing: 10) {
                        Text("Vault locked")
                            .font(.system(size: 22, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                        
                        Text("Authenticate to access your\nclipboard history.")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                    }
                    
                    Spacer()
                    
                    // Elegant Blue biometrics unlock button
                    Button(action: { triggerMasterUnlock() }) {
                        HStack(spacing: 8) {
                            Image(systemName: unlockIconName)
                                .font(.system(size: 16))
                            Text("Unlock")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(red: 0.16, green: 0.43, blue: 0.84)) // Sleek system blue
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
            .frame(width: 420, height: 380)
            .cornerRadius(20)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(Color.white.opacity(0.1), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 15)
        }
    }
    
    // MARK: ─────────────────────────────────────────
    // MARK: HELPER METHODS
    // MARK: ─────────────────────────────────────────
    
    private var frequentlyFilteredCriteria: [String] {
        let categories = history.map { $0.category }
        let counts = categories.reduce(into: [:]) { counts, category in
            counts[category, default: 0] += 1
        }
        return counts.sorted(by: { $0.value > $1.value }).map { $0.key }
    }
    
    private func itemTitle(_ item: ClipboardMetadata) -> String {
        if let preview = decryptedPreviews[item.id] {
            return preview
        }
        if item.tier == 5 { return item.encryptionDetails }
        switch item.type {
        case "image": return "Copied image"
        case "file": return "Encrypted document"
        default: return "Encrypted clipboard item"
        }
    }
    
    private func refreshHistory() {
        DispatchQueue.main.async {
            self.history = ClipboardStorageManager.shared.loadIndex()
            self.selfDestructRedrawTrigger.toggle()
        }
        
        let currentHistory = ClipboardStorageManager.shared.loadIndex()
        for item in currentHistory {
            if item.tier != 4 {
                ClipboardStorageManager.shared.decryptItem(metadata: item) { decryptedPayload in
                    if let payload = decryptedPayload {
                        if let utf8Data = payload["public.utf8-plain-text"],
                           let text = String(data: utf8Data, encoding: .utf8) {
                            DispatchQueue.main.async {
                                self.decryptedPreviews[item.id] = text
                                self.selfDestructRedrawTrigger.toggle()
                            }
                        } else {
                            let containsImageKey = payload.keys.contains(where: {
                                let lower = $0.lowercased()
                                return lower.contains("image") || lower.contains("tiff") || lower.contains("png") || lower.contains("jpeg") || lower.contains("gif")
                            })
                            DispatchQueue.main.async {
                                self.decryptedPreviews[item.id] = containsImageKey ? "Copied image" : "Copied document / file"
                                self.selfDestructRedrawTrigger.toggle()
                            }
                        }
                    }
                }
            }
        }
    }
    
    private var unlockIconName: String {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            switch context.biometryType {
            case .none:
                return "lock.fill"
            case .touchID:
                return "touchid"
            case .faceID:
                return "faceid"
            case .opticID:
                return "opticid"
            @unknown default:
                return "touchid"
            }
        }
        return "lock.fill"
    }

    private func triggerMasterUnlock() {
        EncryptionKeyManager.shared.unlockSession { success in
            if success {
                self.isVaultLocked = false
                self.refreshHistory()
            }
        }
    }
    
    private func lockVault() {
        EncryptionKeyManager.shared.lockSession()
        decryptedPreviews.removeAll()
        isVaultLocked = true
        #if os(macOS)
        NSPasteboard.general.clearContents()
        #else
        UIPasteboard.general.items = []
        #endif
    }
    
    private func encryptCustomData() {
        let cleanedText = customTextToEncrypt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedText.isEmpty, let data = cleanedText.data(using: .utf8) else { return }
        ClipboardStorageManager.shared.saveItem(payloadDict: ["public.utf8-plain-text": data], priority: "high", manualTier: selectedManualTier)
        customTextToEncrypt = ""
        isEncryptPanelExpanded = false
        refreshHistory()
    }
    
    #if os(macOS)
    private func encryptFileFromDisk() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Select a file to encrypt"
        panel.prompt = "Encrypt"
        
        if panel.runModal() == .OK, let url = panel.url {
            guard let fileData = try? Data(contentsOf: url) else { return }
            let fileName = url.lastPathComponent
            let uti = url.pathExtension.isEmpty ? "public.data" : "public.\(url.pathExtension.lowercased())"
            let payloadDict: [String: Data] = [
                uti: fileData,
                "public.original-filename": fileName.data(using: .utf8) ?? Data()
            ]
            ClipboardStorageManager.shared.saveItem(payloadDict: payloadDict, priority: "high", manualTier: selectedManualTier)
            refreshHistory()
        }
    }
    #endif
    
    private func selectItem(_ item: ClipboardMetadata) {
        if selectedItemId == item.id {
            selectedItemId = nil
            selectedItemPayload = nil
            selectedItemMetadata = nil
            requiresVerification = false
            isEditingCurrentPayload = false
            editedTextToSave = ""
        } else {
            selectedItemId = item.id
            selectedItemMetadata = item
            
            // Tier 4 (DRM) or manually encrypted (like through the + panel) implies
            // high sensitivity that warrants a verification prompt instead of immediate alert.
            let isManuallyEncrypted = item.isManuallyEncrypted ?? false
            if item.tier == 4 || isManuallyEncrypted {
                requiresVerification = true
                selectedItemPayload = nil
            } else {
                requiresVerification = false
                performDecryption(item: item)
            }
        }
    }
    
    private func performDecryption(item: ClipboardMetadata) {
        ClipboardStorageManager.shared.decryptItem(metadata: item) { decryptedPayload in
            DispatchQueue.main.async {
                if var payload = decryptedPayload {
                    requiresVerification = false
                    selectedItemPayload = payload
                    isEditingCurrentPayload = false
                    
                    // Attempt to extract string representation if not present
                    if payload["public.utf8-plain-text"] == nil {
                        // Look for any data that can be parsed as UTF-8 (ignoring filename keys)
                        if let textData = payload.first(where: { $0.key != "public.original-filename" && $0.key != "public.file-url" })?.value,
                           let textVal = String(data: textData, encoding: .utf8) {
                            payload["public.utf8-plain-text"] = textData
                        }
                    }
                    
                    if let textData = payload["public.utf8-plain-text"], let textVal = String(data: textData, encoding: .utf8) {
                        editedTextToSave = textVal
                    } else {
                        editedTextToSave = ""
                    }
                    
                    selectedItemPayload = payload
                    
                    // Handle manual file encryptions (where we only have raw data and a filename, but no file URL)
                    if item.type == "file" && payload["public.file-url"] == nil {
                        if let fileNameData = payload["public.original-filename"], let fileName = String(data: fileNameData, encoding: .utf8) {
                            // Find the actual file data (not the filename)
                            if let fileData = payload.first(where: { $0.key != "public.original-filename" })?.value {
                                let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Repete_Decrypted")
                                try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                                let tempFileUrl = tempDir.appendingPathComponent(fileName)
                                
                                do {
                                    try fileData.write(to: tempFileUrl, options: .atomic)
                                    if let urlData = tempFileUrl.absoluteString.data(using: .utf8) {
                                        payload["public.file-url"] = urlData
                                        selectedItemPayload?["public.file-url"] = urlData
                                    }
                                } catch {
                                    print("Failed to write temp file for pasting: \(error)")
                                }
                            }
                        }
                    }
                    
                    writeToSystemClipboard(payload)
                } else {
                    // Do not show an intrusive popup if they just canceled FaceID (which returns nil)
                    // Just keep it locked.
                    let isManuallyEncrypted = item.isManuallyEncrypted ?? false
                    requiresVerification = (item.tier == 4 || isManuallyEncrypted)
                }
            }
        }
    }
    
    private func writeToSystemClipboard(_ payload: [String: Data]) {
        monitor.writeToPasteboard(payload)
    }
    
    private func iconForType(_ type: String) -> String {
        switch type {
        case "image": return "photo"
        case "file": return "doc.fill"
        default: return "doc.text.fill"
        }
    }
    
    private func formatSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024.0) }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }
    
    private func toggleQueueItem(_ item: ClipboardMetadata) {
        if pasteQueue.contains(where: { $0.id == item.id }) {
            pasteQueue.removeAll(where: { $0.id == item.id })
        } else {
            pasteQueue.append(item)
            if pasteQueue.count == 1 {
                advancePasteQueue()
            }
        }
    }
    
    private func advancePasteQueue() {
        guard !pasteQueue.isEmpty else { return }
        let nextItem = pasteQueue.removeFirst()
        ClipboardStorageManager.shared.decryptItem(metadata: nextItem) { decryptedPayload in
            if let payload = decryptedPayload {
                DispatchQueue.main.async { writeToSystemClipboard(payload) }
            }
        }
    }
    
    private func togglePin(_ id: UUID) {
        if pinnedItemIds.contains(id) {
            pinnedItemIds.remove(id)
        } else {
            pinnedItemIds.insert(id)
        }
        savePinnedIds()
    }
    
    private func deleteItem(_ item: ClipboardMetadata) {
        var index = ClipboardStorageManager.shared.loadIndex()
        index.removeAll(where: { $0.id == item.id })
        ClipboardStorageManager.shared.saveIndex(index)
        // Remove encrypted file
        let fileManager = FileManager.default
        let storageDir = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SecureClipboardV2", isDirectory: true)
        let fileUrl = storageDir.appendingPathComponent(item.fileName)
        try? fileManager.removeItem(at: fileUrl)
        refreshHistory()
    }
    
    private func loadPinnedIds() {
        if let saved = UserDefaults.standard.stringArray(forKey: "pinnedClipboardItemIds") {
            pinnedItemIds = Set(saved.compactMap { UUID(uuidString: $0) })
        }
    }
    
    private func savePinnedIds() {
        let array = pinnedItemIds.map { $0.uuidString }
        UserDefaults.standard.set(array, forKey: "pinnedClipboardItemIds")
    }
    
    private func formatPlaintext(_ text: String) -> String {
        guard let data = text.data(using: .utf8) else { return text }
        if let jsonObject = try? JSONSerialization.jsonObject(with: data, options: []),
           let prettyPrintedData = try? JSONSerialization.data(withJSONObject: jsonObject, options: .prettyPrinted),
           let prettyPrintedString = String(data: prettyPrintedData, encoding: .utf8) {
            return prettyPrintedString
        }
        return text
    }
    
    private func detectLanguage(in text: String) -> String? {
        let lower = text.lowercased()
        if (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]")) {
            if (try? JSONSerialization.jsonObject(with: text.data(using: .utf8) ?? Data(), options: [])) != nil { return "JSON" }
        }
        if lower.contains("import swiftui") || (lower.contains("func ") && lower.contains("var ")) { return "Swift" }
        if lower.contains("def ") && (lower.contains("import ") || lower.contains("print(")) { return "Python" }
        if lower.contains("import react") || (lower.contains("const ") && lower.contains("function")) { return "JavaScript" }
        if lower.contains("select ") && lower.contains("from ") { return "SQL" }
        if lower.contains("<html>") || lower.contains("</div>") || lower.contains("href=") { return "HTML" }
        if lower.contains("apiversion:") && lower.contains("kind:") { return "YAML" }
        return nil
    }
    
    private func triggerDuressWipe() {
        ClipboardStorageManager.shared.purgeAllData()
        
        #if os(macOS)
        NSPasteboard.general.clearContents()
        #else
        UIPasteboard.general.items = []
        #endif
        
        self.history = []
        self.decryptedPreviews = [:]
        self.selectedItemPayload = nil
        self.selectedItemId = nil
        self.isVaultLocked = true
        self.errorMessage = "Duress wipe executed! All data has been permanently destroyed."
        self.showAuthErrorAlert = true
    }
}

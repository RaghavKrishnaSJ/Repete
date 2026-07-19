import SwiftUI
import Cocoa

// Custom NSPanel subclass for a Spotlight-like centered overlay
class ScryPanel: NSPanel {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isOpaque = false
        self.contentView = contentView
        self.center()
    }
    
    override var canBecomeKey: Bool {
        return true
    }
}

// Spotlight Search View Overlay content
struct ScrySearchView: View {
    @State private var searchText = ""
    @State private var results: [ClipboardMetadata] = []
    @State private var selectedIndex = 0
    @State private var decryptedPreviews: [UUID: String] = [:]
    
    var onSelect: (ClipboardMetadata) -> Void
    var onDismiss: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // Search Input
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16))
                    .foregroundColor(DesignTokens.accentTeal)
                
                TextField("Scry Clipboard Search...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundColor(DesignTokens.textPrimary)
                    .onSubmit {
                        executeSelection()
                    }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(DesignTokens.panelBackground.opacity(0.9))
            
            Rectangle()
                .fill(DesignTokens.divider)
                .frame(height: 1)
            
            // Search Results List
            if results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 24))
                        .foregroundColor(DesignTokens.textTertiary)
                    Text("No secure matches found")
                        .font(.system(size: 12))
                        .foregroundColor(DesignTokens.textTertiary)
                }
                .frame(maxHeight: .infinity)
                .padding(.vertical, 40)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(0..<results.count, id: \.self) { idx in
                                let item = results[idx]
                                resultRow(item: item, isSelected: idx == selectedIndex)
                                    .id(idx)
                                    .onTapGesture {
                                        selectedIndex = idx
                                        executeSelection()
                                    }
                            }
                        }
                    }
                    .onChange(of: selectedIndex) { oldVal, newVal in
                        withAnimation {
                            proxy.scrollTo(newVal, anchor: .center)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(width: 520, height: 320)
        .glassCard(cornerRadius: 14)
        .onAppear {
            performSearch()
            // Hook key events for navigation
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                switch event.keyCode {
                case 125: // Down arrow
                    if !results.isEmpty {
                        selectedIndex = (selectedIndex + 1) % results.count
                    }
                    return nil
                case 126: // Up arrow
                    if !results.isEmpty {
                        selectedIndex = (selectedIndex - 1 + results.count) % results.count
                    }
                    return nil
                case 53: // Escape
                    onDismiss()
                    return nil
                default:
                    return event
                }
            }
        }
        .onChange(of: searchText) { oldValue, newValue in
            performSearch()
        }
    }
    
    @ViewBuilder
    private func resultRow(item: ClipboardMetadata, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: iconForType(item.type))
                .font(.system(size: 13))
                .foregroundColor(DesignTokens.colorForTier(item.tier))
                .frame(width: 24, height: 24)
                .background(DesignTokens.colorForTier(item.tier).opacity(0.12))
                .cornerRadius(6)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(decryptedPreviews[item.id] ?? "Secure Item")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DesignTokens.textPrimary)
                    .lineLimit(1)
                
                Text(item.timestamp, style: .time)
                    .font(.system(size: 10))
                    .foregroundColor(DesignTokens.textTertiary)
            }
            
            Spacer()
            
            if let tierObj = EncryptionTier(rawValue: item.tier) {
                Text(tierObj.commonManName)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(DesignTokens.colorForTier(item.tier))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(DesignTokens.colorForTier(item.tier).opacity(0.1))
                    .cornerRadius(4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? DesignTokens.accentSteelBlue.opacity(0.2) : Color.clear)
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }
    
    private func performSearch() {
        let index = ClipboardStorageManager.shared.loadIndex()
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.results = Array(index.prefix(10))
        } else {
            let query = searchText.lowercased()
            self.results = index.filter { item in
                if let preview = decryptedPreviews[item.id], preview.lowercased().contains(query) { return true }
                if item.category.lowercased().contains(query) { return true }
                return false
            }
        }
        
        // Decrypt matches asynchronously
        for item in results {
            if decryptedPreviews[item.id] == nil && item.tier != 4 {
                ClipboardStorageManager.shared.decryptItem(metadata: item) { payload in
                    if let payload = payload,
                       let data = payload["public.utf8-plain-text"],
                       let text = String(data: data, encoding: .utf8) {
                        DispatchQueue.main.async {
                            self.decryptedPreviews[item.id] = text
                        }
                    }
                }
            }
        }
        
        if selectedIndex >= results.count {
            selectedIndex = max(0, results.count - 1)
        }
    }
    
    private func executeSelection() {
        guard selectedIndex < results.count else { return }
        onSelect(results[selectedIndex])
    }
    
    private func iconForType(_ type: String) -> String {
        switch type {
        case "image": return "photo"
        case "file": return "doc.fill"
        default: return "doc.text.fill"
        }
    }
}

import SwiftUI

struct FilterPageView: View {
    @Binding var isPresented: Bool
    
    // Filter Outputs — bound to the parent view
    @Binding var selectedFilter: String
    @Binding var searchText: String
    @Binding var selectedTypes: Set<String>
    @Binding var selectedTiers: Set<Int>
    @Binding var selectedDateRange: DateRangeOption
    @Binding var sortOrder: SortOption
    
    // Available categories computed from live history
    let availableCategories: [String]
    
    var body: some View {
        ZStack {
            // Background
            DesignTokens.chromeBackground.ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Header
                HStack {
                    Text("Filter & Search")
                        .font(.title2)
                        .bold()
                        .foregroundColor(DesignTokens.textPrimary)
                    
                    Spacer()
                    
                    Button(action: { isPresented = false }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(DesignTokens.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding()
                .background(DesignTokens.panelBackground)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        
                        // MARK: - Search Bar
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Search", systemImage: "magnifyingglass")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            TextField("Search clipboard history...", text: $searchText)
                                .textFieldStyle(.plain)
                                .foregroundColor(DesignTokens.textPrimary)
                                .glassInput()
                        }
                        .padding()
                        .glassCard()
                        
                        // MARK: - Category Filters
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Category", systemImage: "tag.fill")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            FlowLayout(spacing: 8) {
                                chipButton(title: "All", isSelected: selectedFilter == "All") {
                                    selectedFilter = "All"
                                }
                                
                                ForEach(availableCategories, id: \.self) { category in
                                    chipButton(title: category, isSelected: selectedFilter == category) {
                                        selectedFilter = category
                                    }
                                }
                            }
                        }
                        .padding()
                        .glassCard()
                        
                        // MARK: - Content Type Filters
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Content Type", systemImage: "doc.fill")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            HStack(spacing: 8) {
                                typeChip("Text", icon: "doc.text.fill")
                                typeChip("Image", icon: "photo")
                                typeChip("File", icon: "doc.fill")
                            }
                        }
                        .padding()
                        .glassCard()
                        
                        // MARK: - Security Level Filters
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Security Level", systemImage: "shield.fill")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            HStack(spacing: 8) {
                                tierChip(tier: 1, label: "Critical")
                                tierChip(tier: 2, label: "High")
                                tierChip(tier: 3, label: "Medium")
                                tierChip(tier: 4, label: "Low")
                                tierChip(tier: 5, label: "Public")
                            }
                        }
                        .padding()
                        .glassCard()
                        
                        // MARK: - Date Range
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Time Range", systemImage: "clock.fill")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            HStack(spacing: 8) {
                                ForEach(DateRangeOption.allCases, id: \.self) { option in
                                    chipButton(title: option.label, isSelected: selectedDateRange == option) {
                                        selectedDateRange = option
                                    }
                                }
                            }
                        }
                        .padding()
                        .glassCard()
                        
                        // MARK: - Sort Order
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Sort Order", systemImage: "arrow.up.arrow.down")
                                .font(.caption)
                                .bold()
                                .foregroundColor(DesignTokens.textSecondary)
                            
                            HStack(spacing: 8) {
                                ForEach(SortOption.allCases, id: \.self) { option in
                                    chipButton(title: option.label, isSelected: sortOrder == option) {
                                        sortOrder = option
                                    }
                                }
                            }
                        }
                        .padding()
                        .glassCard()
                    }
                    .padding()
                }
                
                // MARK: - Action Bar
                HStack(spacing: 16) {
                    Button(action: {
                        resetFilters()
                    }) {
                        Text("Reset All")
                            .bold()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(DesignTokens.cardBackground)
                            .foregroundColor(DesignTokens.textSecondary)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                    
                    Button(action: {
                        isPresented = false
                    }) {
                        Text("Apply Filters")
                            .bold()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(DesignTokens.accentTeal)
                            .foregroundColor(.black)
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
                .padding()
                .background(DesignTokens.panelBackground)
            }
        }
        .frame(width: 460, height: 560)
    }
    
    // MARK: - Chip Builders
    
    @ViewBuilder
    private func chipButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isSelected ? .black : DesignTokens.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? DesignTokens.accentTeal : DesignTokens.inputBackground)
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? Color.clear : DesignTokens.subtleBorder, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
    }
    
    @ViewBuilder
    private func typeChip(_ type: String, icon: String) -> some View {
        let isSelected = selectedTypes.contains(type.lowercased())
        Button(action: {
            if isSelected {
                selectedTypes.remove(type.lowercased())
            } else {
                selectedTypes.insert(type.lowercased())
            }
        }) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                Text(type)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(isSelected ? .black : DesignTokens.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? DesignTokens.accentTeal : DesignTokens.inputBackground)
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : DesignTokens.subtleBorder, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }
    
    @ViewBuilder
    private func tierChip(tier: Int, label: String) -> some View {
        let isSelected = selectedTiers.contains(tier)
        let tierColor = DesignTokens.colorForTier(tier)
        Button(action: {
            if isSelected {
                selectedTiers.remove(tier)
            } else {
                selectedTiers.insert(tier)
            }
        }) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isSelected ? .white : tierColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? tierColor.opacity(0.7) : tierColor.opacity(0.12))
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? Color.clear : tierColor.opacity(0.3), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
    }
    
    private func resetFilters() {
        selectedFilter = "All"
        searchText = ""
        selectedTypes = []
        selectedTiers = []
        selectedDateRange = .allTime
        sortOrder = .newestFirst
    }
}

// MARK: - Supporting Enums

enum DateRangeOption: String, CaseIterable {
    case lastHour = "lastHour"
    case today = "today"
    case thisWeek = "thisWeek"
    case allTime = "allTime"
    
    var label: String {
        switch self {
        case .lastHour: return "Last Hour"
        case .today: return "Today"
        case .thisWeek: return "This Week"
        case .allTime: return "All Time"
        }
    }
    
    func matches(date: Date) -> Bool {
        let now = Date()
        switch self {
        case .lastHour: return date > now.addingTimeInterval(-3600)
        case .today: return Calendar.current.isDateInToday(date)
        case .thisWeek:
            let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
            return date > weekAgo
        case .allTime: return true
        }
    }
}

enum SortOption: String, CaseIterable {
    case newestFirst = "newestFirst"
    case oldestFirst = "oldestFirst"
    case bySecurity = "bySecurity"
    
    var label: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .oldestFirst: return "Oldest First"
        case .bySecurity: return "By Security Level"
        }
    }
}

// MARK: - Flow Layout (for wrapping chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrange(proposal: proposal, subviews: subviews)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }
    
    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (positions: [CGPoint], size: CGSize) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            totalHeight = y + rowHeight
        }
        
        return (positions, CGSize(width: maxWidth, height: totalHeight))
    }
}

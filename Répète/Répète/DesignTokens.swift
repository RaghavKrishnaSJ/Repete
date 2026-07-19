import SwiftUI

// MARK: - Design Tokens (Centralized Design System)

enum DesignTokens {
    
    // MARK: - Depth Palette (4 near-black tones, darkest → lightest)
    
    /// Window chrome — deepest tone
    static let chromeBackground = Color(red: 0.04, green: 0.04, blue: 0.06)      // ~#0A0A0F
    /// Content panels — mid-dark
    static let panelBackground = Color(red: 0.07, green: 0.07, blue: 0.10)       // ~#12121A
    /// Card surfaces — lighter
    static let cardBackground = Color(red: 0.10, green: 0.10, blue: 0.14)        // ~#1A1A24
    /// Input fields — lightest dark tone
    static let inputBackground = Color(red: 0.13, green: 0.13, blue: 0.18)       // ~#22222E
    
    // MARK: - Accent Colors (Non-generic, curated)
    
    static let accentTeal = Color(red: 0.30, green: 0.78, blue: 0.76)            // Primary accent
    static let accentCrimson = Color(red: 0.85, green: 0.22, blue: 0.28)         // Critical / Tier 1
    static let accentPurple = Color(red: 0.58, green: 0.30, blue: 0.85)          // High / Tier 2
    static let accentSteelBlue = Color(red: 0.35, green: 0.55, blue: 0.82)       // Medium / Tier 3
    static let accentAmber = Color(red: 0.90, green: 0.68, blue: 0.22)           // Low / Tier 4
    static let accentEmerald = Color(red: 0.26, green: 0.76, blue: 0.48)         // Public / Tier 5
    
    // MARK: - Text Colors
    
    static let textPrimary = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.55)
    static let textTertiary = Color.white.opacity(0.35)
    
    // MARK: - Border & Separator
    
    static let subtleBorder = Color.white.opacity(0.08)
    static let divider = Color.white.opacity(0.06)
    
    // MARK: - Tier Color Mapping
    
    static func colorForTier(_ tier: Int) -> Color {
        switch tier {
        case 1: return accentCrimson
        case 2: return accentPurple
        case 3: return accentSteelBlue
        case 4: return accentAmber
        case 5: return accentEmerald
        default: return textSecondary
        }
    }
    
    // MARK: - Security Level Labels
    
    static func securityLevel(for tier: Int) -> String {
        switch tier {
        case 1: return "Critical"
        case 2: return "High"
        case 3: return "Medium"
        case 4: return "Low"
        case 5: return "Public"
        default: return "Unknown"
        }
    }
    
    static func securityLevelColor(for tier: Int) -> Color {
        return colorForTier(tier)
    }
}

// MARK: - Glassmorphic Card Modifier

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(DesignTokens.cardBackground.opacity(0.7))
                    .background(
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .fill(.ultraThinMaterial)
                            .opacity(0.3)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

// MARK: - Glassmorphic Input Field Modifier

struct GlassInputModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(DesignTokens.inputBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(DesignTokens.subtleBorder, lineWidth: 0.5)
            )
    }
}

// MARK: - Pill Badge View

struct PillBadge: View {
    let text: String
    let color: Color
    var fontSize: CGFloat = 9
    
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(color.opacity(0.15))
            )
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.25), lineWidth: 0.5)
            )
    }
}

// MARK: - View Extensions

extension View {
    func glassCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }
    
    func glassInput() -> some View {
        modifier(GlassInputModifier())
    }
}

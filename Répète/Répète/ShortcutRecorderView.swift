import SwiftUI

struct ShortcutRecorderView: View {
    let label: String
    @Binding var shortcut: ShortcutBinding
    
    @State private var isRecording = false
    @State private var draftShortcut: ShortcutBinding? = nil
    @State private var activeMonitor: Any? = nil
    
    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(DesignTokens.textPrimary)
            
            Spacer()
            
            Button(action: {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            }) {
                Text(isRecording ? "Press Keys..." : (draftShortcut?.displayString ?? shortcut.displayString))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(isRecording ? DesignTokens.accentCrimson : (draftShortcut != nil ? DesignTokens.accentEmerald : DesignTokens.textSecondary))
                    .tracking(2.0)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isRecording ? DesignTokens.accentCrimson.opacity(0.12) : DesignTokens.inputBackground)
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isRecording ? DesignTokens.accentCrimson.opacity(0.4) : DesignTokens.subtleBorder, lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            
            if let draft = draftShortcut {
                Button(action: {
                    shortcut = draft
                    draftShortcut = nil
                }) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(DesignTokens.accentEmerald)
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
                
                Button(action: {
                    draftShortcut = nil
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(DesignTokens.textTertiary)
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
            } else if shortcut.keyCode >= 0 {
                Button(action: {
                    shortcut = ShortcutBinding(keyCode: -1, modifierFlags: 0)
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(DesignTokens.textTertiary)
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }
    
    private func startRecording() {
        isRecording = true
        draftShortcut = nil
        activeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            // Ignore single modifier presses (shift/cmd/opt/control alone)
            let keyCode = Int(event.keyCode)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            
            // Exclude escape to cancel recording
            if keyCode == 53 {
                stopRecording()
                return nil
            }
            
            // Make sure some keys are pressed
            self.draftShortcut = ShortcutBinding(keyCode: keyCode, modifierFlags: Int(flags.rawValue))
            stopRecording()
            return nil
        }
    }
    
    private func stopRecording() {
        isRecording = false
        if let monitor = activeMonitor {
            NSEvent.removeMonitor(monitor)
            activeMonitor = nil
        }
    }
}

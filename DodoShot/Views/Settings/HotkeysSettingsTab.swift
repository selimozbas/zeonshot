import SwiftUI
import AppKit

// MARK: - Hotkeys Settings
struct HotkeysSettingsTab: View {
    @Environment(\.settingsManager) private var settingsManager
    @State private var conflicts: [Hotkey] = []
    @State private var accessibilityGranted = AXIsProcessTrusted()

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if !conflicts.isEmpty {
                    ShortcutConflictNotice(conflicts: conflicts) {
                        settingsManager.settings.hotkeys = .optionShift
                    }
                }

                // Shortcuts Section
                SettingsSection(
                    icon: "keyboard",
                    title: L10n.Settings.shortcuts,
                    iconColor: .green
                ) {
                    VStack(spacing: 0) {
                        HotkeyRow(
                            label: L10n.Settings.areaCapture,
                            icon: "rectangle.dashed",
                            iconColor: .purple,
                            hotkey: Bindable(settingsManager).settings.hotkeys.areaCapture
                        )

                        Divider()
                            .padding(.vertical, 12)

                        HotkeyRow(
                            label: L10n.Settings.windowCapture,
                            icon: "macwindow",
                            iconColor: .blue,
                            hotkey: Bindable(settingsManager).settings.hotkeys.windowCapture
                        )

                        Divider()
                            .padding(.vertical, 12)

                        HotkeyRow(
                            label: L10n.Settings.fullscreenCapture,
                            icon: "rectangle.inset.filled",
                            iconColor: .green,
                            hotkey: Bindable(settingsManager).settings.hotkeys.fullscreenCapture
                        )
                    }
                }

                if !accessibilityGranted {
                    PermissionsNotice()
                }
            }
            .padding(20)
        }
        // Both can change in System Settings while this tab is open
        .task {
            while !Task.isCancelled {
                conflicts = SystemShortcutConflicts.current(for: settingsManager.settings.hotkeys)
                accessibilityGranted = AXIsProcessTrusted()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

// MARK: - Shortcut Conflict Notice
struct ShortcutConflictNotice: View {
    let conflicts: [Hotkey]
    let useAlternatives: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.yellow)

                VStack(alignment: .leading, spacing: 4) {
                    Text("macOS is using \(conflicts.map(\.displayString).joined(separator: ", "))")
                        .font(.system(size: 12, weight: .semibold))
                    Text("These shortcuts open the macOS screenshot tool instead of DodoShot. Use different shortcuts, or turn off the Screenshots shortcuts in Keyboard › Keyboard Shortcuts.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button("Use ⌥⇧3, ⌥⇧4, ⌥⇧5", action: useAlternatives)
                    .buttonStyle(.borderedProminent)
                Button("Open Keyboard Shortcuts", action: SystemShortcutConflicts.openKeyboardShortcutSettings)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.yellow.opacity(0.1))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.yellow.opacity(0.3), lineWidth: 1))
        )
    }
}

// MARK: - Hotkey Row
struct HotkeyRow: View {
    let label: String
    let icon: String
    let iconColor: Color
    @Binding var hotkey: Hotkey

    @State private var isRecording = false
    @State private var isHovered = false
    @State private var keyMonitor: Any?

    var body: some View {
        HStack(spacing: 12) {
            // Icon
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(iconColor.opacity(0.12))
                )

            // Label
            Text(label)
                .font(.system(size: 13, weight: .medium))

            Spacer()

            // Hotkey button
            Button(action: { isRecording.toggle() }) {
                HStack(spacing: 4) {
                    if isRecording {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 6, height: 6)
                        Text(L10n.Settings.recording)
                            .foregroundStyle(.orange)
                    } else {
                        Text(hotkey.displayString)
                            .foregroundStyle(.primary)
                    }
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isRecording ? Color.orange.opacity(0.15) : Color.primary.opacity(isHovered ? 0.1 : 0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isRecording ? Color.orange : Color.clear, lineWidth: 1.5)
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovered = hovering
            }
        }
        .onChange(of: isRecording) { _, recording in
            recording ? startRecording() : stopRecording()
        }
        .onDisappear {
            isRecording = false
            stopRecording()
        }
    }

    private func startRecording() {
        HotkeyManager.shared.isSuspended = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // ESC cancels
                isRecording = false
                return nil
            }

            let modifiers = event.modifierFlags.intersection(Hotkey.relevantModifiers)
            // Require ⌘, ⌥ or ⌃ so a plain key press can't become a global shortcut
            guard !modifiers.subtracting(.shift).isEmpty else {
                NSSound.beep()
                return nil
            }

            let key = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
            hotkey = Hotkey(keyCode: event.keyCode, modifiers: modifiers.rawValue, key: key.isEmpty ? "?" : key)
            isRecording = false
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        HotkeyManager.shared.isSuspended = false
    }
}

// MARK: - Permissions Notice
struct PermissionsNotice: View {
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.shield")
                .font(.system(size: 20))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Settings.permissions)
                    .font(.system(size: 12, weight: .medium))

                Text(L10n.Settings.permissionsDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: openAccessibilitySettings) {
                Text(L10n.Settings.openSettings)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.orange)
                    )
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovered = hovering
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.orange.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.orange.opacity(0.2), lineWidth: 1)
                )
        )
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

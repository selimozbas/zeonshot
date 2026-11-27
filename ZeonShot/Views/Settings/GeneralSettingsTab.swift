import SwiftUI
import AppKit

// MARK: - General Settings
struct GeneralSettingsTab: View {
    @Environment(\.captureService) private var captureService
    @Environment(\.settingsManager) private var settingsManager
    @State private var isHoveringPath = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Startup Section
                SettingsSection(
                    icon: "power",
                    title: "Startup",
                    iconColor: .green
                ) {
                    SettingsToggleRow(
                        icon: "arrow.clockwise",
                        title: "Launch at login",
                        description: "Automatically start ZeonShot when you log in",
                        isOn: Binding(
                            get: { settingsManager.settings.launchAtStartup },
                            set: { newValue in
                                settingsManager.settings.launchAtStartup = newValue
                                LaunchAtLoginManager.shared.setEnabled(newValue)
                            }
                        )
                    )

                    SettingsToggleRow(
                        icon: "dock.rectangle",
                        title: "Show in Dock",
                        description: "Show ZeonShot in the Dock and Cmd-Tab switcher. Changes apply on next launch.",
                        isOn: Binding(
                            get: { settingsManager.settings.showInDock },
                            set: { newValue in
                                settingsManager.settings.showInDock = newValue
                            }
                        )
                    )
                }

                // Privacy Section
                SettingsSection(
                    icon: "hand.raised",
                    title: "Privacy",
                    iconColor: .blue
                ) {
                    SettingsToggleRow(
                        icon: "clock.arrow.circlepath",
                        title: "Save capture history",
                        description: "Keep recent captures in memory for quick access",
                        isOn: Binding(
                            get: { settingsManager.settings.saveHistory },
                            set: { newValue in
                                settingsManager.settings.saveHistory = newValue
                                if !newValue {
                                    captureService.clearRecents()
                                }
                            }
                        )
                    )
                }

                // Appearance Section
                SettingsSection(
                    icon: "paintbrush",
                    title: L10n.Settings.appearance,
                    iconColor: .purple
                ) {
                    VStack(spacing: 12) {
                        Text(L10n.Settings.appearanceDescription)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 8) {
                            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                                AppearanceModeButton(
                                    mode: mode,
                                    isSelected: settingsManager.settings.appearanceMode == mode
                                ) {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        settingsManager.settings.appearanceMode = mode
                                    }
                                }
                            }
                        }
                    }
                }

                // Capture Settings Section
                SettingsSection(
                    icon: "camera",
                    title: L10n.Settings.capture,
                    iconColor: .blue
                ) {
                    VStack(spacing: 12) {
                        SettingsToggleRow(
                            icon: "doc.on.clipboard",
                            title: L10n.Settings.autoCopy,
                            description: L10n.Settings.autoCopyDescription,
                            isOn: Bindable(settingsManager).settings.autoCopyToClipboard
                        )

                        Divider()
                            .padding(.horizontal, -16)

                        SettingsToggleRow(
                            icon: "desktopcomputer",
                            title: L10n.Settings.hideDesktopIcons,
                            description: L10n.Settings.hideDesktopIconsDescription,
                            isOn: Bindable(settingsManager).settings.hideDesktopIcons
                        )
                    }
                }

                // Storage Section
                SettingsSection(
                    icon: "folder",
                    title: L10n.Settings.storage,
                    iconColor: .orange
                ) {
                    VStack(spacing: 16) {
                        // Save location
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.Settings.saveLocation)
                                    .font(.system(size: 13, weight: .medium))

                                Text(settingsManager.settings.saveLocation)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            Button(action: chooseSaveLocation) {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder.badge.gearshape")
                                        .font(.system(size: 12))
                                    Text(L10n.Settings.choose)
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color.primary.opacity(isHoveringPath ? 0.1 : 0.06))
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                isHoveringPath = hovering
                            }
                        }

                        Divider()

                        // Image format
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Image format")
                                .font(.system(size: 13, weight: .medium))

                            HStack(spacing: 8) {
                                ForEach(ImageFormat.allCases, id: \.self) { format in
                                    ImageFormatButton(
                                        format: format,
                                        isSelected: settingsManager.settings.imageFormat == format
                                    ) {
                                        settingsManager.settings.imageFormat = format
                                    }
                                }
                            }

                            if settingsManager.settings.imageFormat == .auto {
                                Text("Automatically selects PNG for screenshots with text/UI, JPG for photos")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        // JPG Quality (only show when JPG or Auto is selected)
                        if settingsManager.settings.imageFormat != .png {
                            Divider()

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("JPG quality")
                                        .font(.system(size: 13, weight: .medium))
                                    Spacer()
                                    Text("\(Int(settingsManager.settings.jpgQuality * 100))%")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }

                                Slider(value: Bindable(settingsManager).settings.jpgQuality, in: 0.5...1.0, step: 0.05)
                                    .tint(.orange)

                                HStack {
                                    Text("Smaller file")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("Better quality")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func chooseSaveLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        Task {
            let response = if let window = NSApp.keyWindow {
                await panel.beginSheetModal(for: window)
            } else {
                panel.runModal()
            }
            if response == .OK, let url = panel.url {
                settingsManager.settings.saveLocation = url.path
            }
        }
    }
}

// MARK: - Image Format Button
struct ImageFormatButton: View {
    let format: ImageFormat
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: format.icon)
                    .font(.system(size: 11, weight: .medium))

                Text(format.rawValue)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.orange : Color.primary.opacity(isHovered ? 0.08 : 0.04))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}


// MARK: - Appearance Mode Button
struct AppearanceModeButton: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: mode.icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.1 : 0.06))
                    )

                Text(mode.rawValue)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

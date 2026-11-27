import SwiftUI

// MARK: - AI Settings
struct AISettingsTab: View {
    @Environment(\.settingsManager) private var settingsManager
    @State private var showAPIKey = false
    @State private var isHoveredEye = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // LLM Configuration Section
                SettingsSection(
                    icon: "sparkles",
                    title: L10n.Settings.llmConfig,
                    iconColor: .pink
                ) {
                    VStack(spacing: 16) {
                        // Provider selector
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.Settings.provider)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                ForEach(LLMProvider.allCases, id: \.self) { provider in
                                    ProviderButton(
                                        provider: provider,
                                        isSelected: settingsManager.settings.llmProvider == provider
                                    ) {
                                        settingsManager.settings.llmProvider = provider
                                    }
                                }
                            }
                        }

                        Divider()

                        // API Key field
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.Settings.apiKey)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Group {
                                    if showAPIKey {
                                        TextField(L10n.Settings.apiKeyPlaceholder, text: Bindable(settingsManager).settings.llmApiKey)
                                    } else {
                                        SecureField(L10n.Settings.apiKeyPlaceholder, text: Bindable(settingsManager).settings.llmApiKey)
                                    }
                                }
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.primary.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                                        )
                                )

                                Button(action: { showAPIKey.toggle() }) {
                                    Image(systemName: showAPIKey ? "eye.slash" : "eye")
                                        .font(.system(size: 14))
                                        .foregroundStyle(isHoveredEye ? .primary : .secondary)
                                        .frame(width: 32, height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(Color.primary.opacity(isHoveredEye ? 0.08 : 0.04))
                                        )
                                }
                                .buttonStyle(.plain)
                                .onHover { hovering in
                                    isHoveredEye = hovering
                                }
                            }

                            HStack(spacing: 4) {
                                Image(systemName: "lock.shield")
                                    .font(.system(size: 10))
                                Text(L10n.Settings.apiKeySecure)
                                    .font(.system(size: 10))
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                // AI Features info
                AIFeaturesInfo()
            }
            .padding(20)
        }
    }
}

// MARK: - Provider Button
struct ProviderButton: View {
    let provider: LLMProvider
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var providerIcon: String {
        switch provider {
        case .anthropic: return "sparkle"
        case .openai: return "brain"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: providerIcon)
                    .font(.system(size: 12, weight: .medium))

                Text(provider.rawValue)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.08 : 0.04))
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

// MARK: - AI Features Info
struct AIFeaturesInfo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.blue.opacity(0.12))
                    )

                Text(L10n.Settings.aiFeatures)
                    .font(.system(size: 13, weight: .semibold))
            }

            VStack(alignment: .leading, spacing: 12) {
                FeatureRow(
                    icon: "text.viewfinder",
                    title: L10n.Settings.smartDescriptions,
                    description: L10n.Settings.smartDescriptionsDescription
                )

                FeatureRow(
                    icon: "doc.text.magnifyingglass",
                    title: L10n.Settings.ocrExtraction,
                    description: L10n.Settings.ocrExtractionDescription
                )

                FeatureRow(
                    icon: "sparkles.rectangle.stack",
                    title: L10n.Settings.contentSuggestions,
                    description: L10n.Settings.contentSuggestionsDescription
                )
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.primary.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                    )
            )
        }
    }
}

// MARK: - Feature Row
struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(.blue)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))

                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

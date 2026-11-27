import SwiftUI
import AppKit

// MARK: - About Tab
struct AboutTab: View {
    /// "2.3.0 (5)" from the bundle, so it can't drift from the real build
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }

    @State private var isHoveredGitHub = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            // App icon - use the actual app icon
            ZStack {
                // Glow effect
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.purple.opacity(0.3), Color.blue.opacity(0.1), Color.clear],
                            center: .center,
                            startRadius: 30,
                            endRadius: 70
                        )
                    )
                    .frame(width: 140, height: 140)
                    .blur(radius: 15)

                // App icon from bundle
                if let appIcon = NSImage(named: NSImage.applicationIconName) {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 96)
                } else {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 48, weight: .medium))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.purple, .blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }

            // App name and version
            VStack(spacing: 6) {
                Text("DodoShot")
                    .font(.system(size: 28, weight: .bold))

                Text(L10n.Settings.version(Self.appVersion))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.06))
                    )
            }

            Text(L10n.Settings.tagline)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            // Divider
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 160, height: 1)

            // License and links
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                    Text(L10n.Settings.openSource)
                        .font(.system(size: 11))
                }
                .foregroundStyle(.secondary)

                Button(action: openGitHub) {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.system(size: 12))
                        Text(L10n.Settings.viewOnGitHub)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(isHoveredGitHub ? Color.primary : Color.accentColor)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.accentColor.opacity(isHoveredGitHub ? 0.15 : 0.1))
                    )
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isHoveredGitHub = hovering
                    }
                }
            }

            Spacer()

            // Footer - Made by Dr. Gorkem Cetin
            Text("Made by Dr. Gorkem Cetin")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    private func openGitHub() {
        if let url = URL(string: "https://github.com/bluewave-labs/DodoShot") {
            NSWorkspace.shared.open(url)
        }
    }
}

#Preview {
    SettingsView()
}

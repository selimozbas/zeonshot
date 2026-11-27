import Foundation
import os
import Observation
import AppKit

@Observable
class SettingsManager {
    static let shared = SettingsManager()

    var settings: AppSettings {
        didSet {
            save()
            applyAppearance()
        }
    }

    private let userDefaults = UserDefaults.standard
    private let settingsKey = "DodoShotSettings"

    /// Earlier bundle IDs, newest first: this app before 2.5.0 (still named DodoShot) and the upstream DodoShot
    private static let legacyDomains = ["com.selimozbas.dodoshot", "com.dodoshot.app"]

    private init() {
        // Carry settings over from the old bundle ID once, so an update doesn't reset shortcuts and folders
        if userDefaults.data(forKey: settingsKey) == nil {
            for domain in Self.legacyDomains {
                if let legacy = UserDefaults(suiteName: domain)?.data(forKey: settingsKey) {
                    userDefaults.set(legacy, forKey: settingsKey)
                    break
                }
            }
        }

        var loaded = AppSettings.default
        if let data = userDefaults.data(forKey: settingsKey) {
            do {
                loaded = try JSONDecoder().decode(AppSettings.self, from: data)
            } catch {
                // Keep the unreadable blob so the next save doesn't silently destroy the user's settings
                Logger.app.error("Settings could not be read, using defaults: \(error)")
                userDefaults.set(data, forKey: settingsKey + ".unreadable")
            }
        }

        // Older versions kept API keys in the UserDefaults JSON; move them into the Keychain
        let hadLegacyKeys = !loaded.anthropicApiKey.isEmpty || !loaded.openaiApiKey.isEmpty
        if hadLegacyKeys {
            KeychainStore.set(loaded.anthropicApiKey, for: .anthropic)
            KeychainStore.set(loaded.openaiApiKey, for: .openai)
        }
        loaded.anthropicApiKey = KeychainStore.get(.anthropic)
        loaded.openaiApiKey = KeychainStore.get(.openai)

        self.settings = loaded
        self.storedKeys = [.anthropic: loaded.anthropicApiKey, .openai: loaded.openaiApiKey]
        HotkeyManager.shared.updateBindings(loaded.hotkeys)
        if hadLegacyKeys {
            save()
        }
        applyAppearance()
    }

    private var storedKeys: [LLMProvider: String]

    func save() {
        do {
            userDefaults.set(try JSONEncoder().encode(settings), forKey: settingsKey)
        } catch {
            Logger.app.error("Settings could not be saved: \(error)")
        }
        syncKey(settings.anthropicApiKey, for: .anthropic)
        syncKey(settings.openaiApiKey, for: .openai)
        HotkeyManager.shared.updateBindings(settings.hotkeys)
    }

    private func syncKey(_ key: String, for provider: LLMProvider) {
        guard storedKeys[provider] != key else { return }
        KeychainStore.set(key, for: provider)
        storedKeys[provider] = key
    }

    func reset() {
        settings = .default
        save()
    }

    func applyAppearance() {
        Task {
            switch self.settings.appearanceMode {
            case .system:
                NSApp.appearance = nil
            case .light:
                NSApp.appearance = NSAppearance(named: .aqua)
            case .dark:
                NSApp.appearance = NSAppearance(named: .darkAqua)
            }
        }
    }
}

// MARK: - Keychain

/// Stores LLM API keys as generic passwords so they never land in the preferences plist.
enum KeychainStore {
    private static let service = "com.selimozbas.zeonshot.api-keys"

    private static func query(for provider: LLMProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue
        ]
    }

    static func get(_ provider: LLMProvider) -> String {
        var query = query(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func set(_ value: String, for provider: LLMProvider) {
        let query = query(for: provider)
        guard !value.isEmpty else {
            SecItemDelete(query as CFDictionary)
            return
        }

        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}

import Foundation
import Testing
@testable import ZeonShot

struct SettingsTests {
    @Test func filenameTemplateSubstitutesTokensAndIncrementsCounter() {
        var settings = AppSettings.default
        settings.filenameTemplate = "Shot_{n}_{num}"
        settings.sequentialNumber = 7

        #expect(settings.generateFilename(extension: "png") == "Shot_0007_7.png")
        #expect(settings.sequentialNumber == 8)
    }

    @Test func filenameTemplateFillsDateAndTime() {
        var settings = AppSettings.default
        settings.filenameTemplate = "{date}_{time}"

        let name = settings.generateFilename(extension: "jpg")

        #expect(name.wholeMatch(of: /\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}\.jpg/) != nil)
    }

    @Test func legacySettingsKeepValuesAndFallBackToDefaultHotkeys() throws {
        // Shape written by 1.x: string hotkeys, API key in the JSON, since-removed fields
        let legacy = """
        {
          "llmApiKey": "sk-legacy",
          "llmProvider": "OpenAI",
          "saveLocation": "/tmp/shots",
          "autoCopyToClipboard": false,
          "hideDesktopIcons": true,
          "hotkeys": {"areaCapture": "⌘⇧4", "windowCapture": "⌘⇧5", "fullscreenCapture": "⌘⇧3"},
          "appearanceMode": "Light",
          "launchAtStartup": true,
          "webpQuality": 0.5,
          "defaultAnnotationColor": "blue"
        }
        """

        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(legacy.utf8))

        #expect(settings.saveLocation == "/tmp/shots")
        #expect(settings.autoCopyToClipboard == false)
        #expect(settings.hideDesktopIcons == true)
        #expect(settings.appearanceMode == .light)
        #expect(settings.openaiApiKey == "sk-legacy")
        #expect(settings.anthropicApiKey.isEmpty)
        #expect(settings.hotkeys == .default)
    }

    @Test func encodingLeavesApiKeysOut() throws {
        var settings = AppSettings.default
        settings.anthropicApiKey = "sk-ant-secret"
        settings.openaiApiKey = "sk-openai-secret"

        let json = try #require(String(data: JSONEncoder().encode(settings), encoding: .utf8))

        #expect(!json.contains("secret"))
    }
}

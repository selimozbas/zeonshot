<p align="center">
  <img src="icon.png" alt="ZeonShot Logo" width="120" height="120">
</p>

<h1 align="center">ZeonShot</h1>

<p align="center">
  <strong>A beautiful, open-source screenshot tool for macOS</strong>
</p>

<img width="1306" height="736" alt="image" src="https://github.com/user-attachments/assets/a24b9914-0aab-4a03-993a-144069790290" />

<p align="center">
  <a href="#features">Features</a> •
  <a href="#installation">Installation</a> •
  <a href="#usage">Usage</a> •
  <a href="#keyboard-shortcuts">Shortcuts</a> •
  <a href="#contributing">Contributing</a> •
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-macOS%2026%2B-blue?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/Swift-6-orange?style=flat-square" alt="Swift">
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="License">
</p>

---

## About

ZeonShot is a lightweight, native macOS screenshot application built with SwiftUI. Inspired by CleanShot X, it provides a beautiful and intuitive interface for capturing, annotating, and managing screenshots — completely free and open source.

> **ZeonShot is based on [DodoShot](https://github.com/DodoApps/dodoshot)** (MIT). Main differences:
> - Capture through ScreenCaptureKit (macOS 26+), Swift 6 with strict concurrency
> - Blur and pixelate really hide information in saved images, plus one-click hiding of emails, card numbers, IBANs, keys and phone numbers
> - Crop, spotlight, resize handles, full undo/redo and single-key tool shortcuts in the editor
> - Shortcuts keep working while another app holds Secure Keyboard Entry
> - Signed with a Developer ID and notarized by Apple — no `xattr` workaround needed
>
> It uses its own bundle ID (`com.selimozbas.zeonshot`), so it can be installed next to DodoShot. Projects are saved as `.zeon`; DodoShot's `.dodo` projects open too.

## Features

### Capture modes
- **Area capture** — Select any region of your screen
- **Window capture** — Capture specific application windows
- **Fullscreen capture** — Capture your entire screen
- **Scrolling capture** — Capture long pages by automatically scrolling and stitching

### Floating screenshots
- Pin any screenshot as an always-on-top floating window
- Adjustable opacity for reference images
- Click-through mode — interact with apps beneath the screenshot
- Resize and reposition freely
- Persists across app switches and spaces

### Annotation tools
- **Arrows, rectangles, ellipses, and lines** — Basic shapes
- **Text annotations** — Double-click to edit, optional contrasting background
- **Blur, pixelate, black or white box** — Applied to the actual pixels of the saved image
- **Hide sensitive info** — Finds emails, phone numbers, card numbers, IBANs, IP addresses and API keys with on-device OCR and covers them
- **Highlight** — Marker-style highlight that keeps text readable
- **Spotlight** — Dims everything except the area you want to show
- **Crop** — Non-destructive, applied on export
- **Freehand drawing** — Sketch freely
- **Step counters** — Numbered markers for tutorials (supports 1,2,3 / A,B,C / I,II,III formats)
- **Eraser** — Removes whole annotations
- **Color picker** — Preset colors plus on-canvas color sampling
- **Adjustable stroke width** — Fine-tune line thickness
- **Layer management** — Bring forward, send backward, arrange z-order
- **Undo/redo** — ⌘Z / ⌘⇧Z for every edit, including moves and crops

### Annotation selection and movement
- Select any annotation to modify it
- Drag to reposition, drag the handles to resize
- Change color or stroke width of selected annotations
- Delete selected annotations
- Single-key tool shortcuts: V select, A arrow, R rectangle, O ellipse, L line, T text, B blur, P pixelate, H highlight, D draw, E eraser, N step, S spotlight, C crop

### Measurement tools
- Pixel ruler for measuring on-screen elements
- Color picker to sample any color on screen with hex code copy

### Productivity features
- Auto-copy to clipboard after capture
- Capture history with grid/list views
- Hide desktop icons during capture (without restarting Finder)
- Global keyboard shortcuts
- Customizable backdrop behind screenshots in editor

### AI-powered
- **OCR text extraction** — Extract text from screenshots using Apple's Vision framework (no API key required)

### Privacy
- **No telemetry or analytics** — Your data stays on your device
- No network requests except for optional AI features (when API key is configured)
- Screenshots are stored locally only

### Design
- Native macOS look and feel
- Dark mode support (System/Light/Dark)
- Vibrancy and blur effects
- Smooth animations throughout

## Installation

### Requirements
- macOS 26.0 or later
- Accessibility permission (optional) — lets ZeonShot use ⌘⇧3/4/5 without turning off macOS's screenshot shortcuts
- Screen Recording permission

### Download DMG
1. Download the latest DMG from [Releases](https://github.com/selimozbas/zeonshot/releases)
2. Open the DMG and drag ZeonShot to Applications
3. Launch ZeonShot and allow Screen Recording when asked

The app is signed with a Developer ID and notarized by Apple, so it opens without warnings.

### Build from source
1. Clone the repository:
   ```bash
   git clone https://github.com/selimozbas/zeonshot.git
   cd zeonshot
   ```

2. Open in Xcode:
   ```bash
   open ZeonShot.xcodeproj
   ```

3. Build and run (⌘R)

## Usage

1. Launch ZeonShot — it runs in your menu bar
2. Click the menu bar icon or use keyboard shortcuts
3. Select a capture mode
4. After capture, the annotation editor opens — draw, hide sensitive information, crop, then save or copy
5. Access capture history from the menu bar

## Keyboard shortcuts

| Action | Default shortcut |
|--------|-----------------|
| Area capture | ⌘⇧4 |
| Window capture | ⌘⇧5 |
| Fullscreen capture | ⌘⇧3 |

Shortcuts can be customized in Settings → Hotkeys. macOS uses the same combinations for its own screenshot tool; allow Accessibility (optional) and ZeonShot takes them over, or pick different shortcuts.

## Project structure

```
ZeonShot/
├── ZeonShotApp.swift          # App entry point
├── Models/
│   └── Screenshot.swift       # Data models
├── Views/
│   ├── MenuBarView.swift      # Menu bar interface
│   ├── Capture/               # Capture selection views
│   ├── Overlay/               # Welcome HUD
│   ├── History/               # Capture history panel
│   ├── Annotation/            # Annotation editor
│   ├── Settings/              # Settings window
│   └── Permissions/           # Permission request views
├── Services/
│   ├── ScreenCaptureService.swift
│   ├── ScrollingCaptureService.swift
│   ├── FloatingWindowService.swift
│   ├── MeasurementService.swift
│   ├── SettingsManager.swift
│   ├── HotkeyManager.swift
│   ├── OCRService.swift
│   └── LLMService.swift
└── Resources/
    └── Assets.xcassets
```

## Contributing

Contributions are welcome! Here's how you can help:

1. **Report bugs** — Open an issue describing the problem
2. **Suggest features** — Open an issue with your idea
3. **Submit PRs** — Fork, create a branch, and submit a pull request

### Development setup
1. Fork and clone the repository
2. Open in Xcode 26+
3. Build and run; run the tests with `xcodebuild test -project ZeonShot.xcodeproj -scheme ZeonShot -destination 'platform=macOS'`
4. Make your changes
5. Test thoroughly
6. Submit a PR

### Code style
- Follow Swift API Design Guidelines
- Use SwiftUI for all new views
- Keep views small and composable
- Add MARK comments for organization

## Roadmap

- [ ] Video/GIF recording
- [ ] Cloud sync
- [ ] Custom templates
- [ ] Watermarks
- [ ] Direct sharing to apps
- [ ] Browser extension
- [ ] Command-line interface

## License

ZeonShot is released under the MIT License. See [LICENSE](LICENSE) for details. It is based on DodoShot, © 2025 Bluewave Labs ([DodoApps/dodoshot](https://github.com/DodoApps/dodoshot)); ZeonShot's changes are © 2026 Selim Ozbas.

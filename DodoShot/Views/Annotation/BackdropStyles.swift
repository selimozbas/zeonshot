import SwiftUI
import AppKit

// MARK: - Backdrop Types
enum BackdropType: String, CaseIterable {
    case solid = "Solid"
    case gradient = "Gradient"
    case transparent = "Transparent"

    var icon: String {
        switch self {
        case .solid: return "square.fill"
        case .gradient: return "circle.lefthalf.filled"
        case .transparent: return "checkerboard.rectangle"
        }
    }
}

enum GradientDirection: String, CaseIterable {
    case linear = "Linear"
    case radial = "Radial"

    var icon: String {
        switch self {
        case .linear: return "arrow.down"
        case .radial: return "circle.dotted"
        }
    }
}

// MARK: - Solid Color Palette (20 curated colors)
struct SolidColorPalette {
    static let colors: [Color] = [
        // Row 1 - Neutrals
        Color(hex: "FFFFFF"), // White
        Color(hex: "F5F5F5"), // Light Gray
        Color(hex: "E0E0E0"), // Gray
        Color(hex: "424242"), // Dark Gray
        Color(hex: "212121"), // Almost Black

        // Row 2 - Blues & Purples
        Color(hex: "E3F2FD"), // Light Blue
        Color(hex: "2196F3"), // Blue
        Color(hex: "1565C0"), // Dark Blue
        Color(hex: "7C4DFF"), // Purple
        Color(hex: "4A148C"), // Deep Purple

        // Row 3 - Greens & Teals
        Color(hex: "E8F5E9"), // Light Green
        Color(hex: "4CAF50"), // Green
        Color(hex: "1B5E20"), // Dark Green
        Color(hex: "00BCD4"), // Cyan
        Color(hex: "006064"), // Dark Cyan

        // Row 4 - Warm Colors
        Color(hex: "FFF3E0"), // Light Orange
        Color(hex: "FF9800"), // Orange
        Color(hex: "E65100"), // Dark Orange
        Color(hex: "F44336"), // Red
        Color(hex: "B71C1C"), // Dark Red
    ]
}

// MARK: - Gradient Presets (20 curated gradients)
enum GradientPreset: String, CaseIterable {
    case oceanBlue = "Ocean Blue"
    case sunset = "Sunset"
    case forest = "Forest"
    case lavender = "Lavender"
    case coral = "Coral"
    case midnight = "Midnight"
    case aurora = "Aurora"
    case peach = "Peach"
    case mint = "Mint"
    case rose = "Rose"
    case sky = "Sky"
    case fire = "Fire"
    case grape = "Grape"
    case emerald = "Emerald"
    case golden = "Golden"
    case arctic = "Arctic"
    case berry = "Berry"
    case ocean = "Ocean"
    case dusk = "Dusk"
    case spring = "Spring"

    var colors: [Color] {
        switch self {
        case .oceanBlue: return [Color(hex: "667eea"), Color(hex: "764ba2")]
        case .sunset: return [Color(hex: "f093fb"), Color(hex: "f5576c")]
        case .forest: return [Color(hex: "11998e"), Color(hex: "38ef7d")]
        case .lavender: return [Color(hex: "a18cd1"), Color(hex: "fbc2eb")]
        case .coral: return [Color(hex: "ff9a9e"), Color(hex: "fecfef")]
        case .midnight: return [Color(hex: "232526"), Color(hex: "414345")]
        case .aurora: return [Color(hex: "00c6ff"), Color(hex: "0072ff")]
        case .peach: return [Color(hex: "ffecd2"), Color(hex: "fcb69f")]
        case .mint: return [Color(hex: "a8edea"), Color(hex: "fed6e3")]
        case .rose: return [Color(hex: "ff758c"), Color(hex: "ff7eb3")]
        case .sky: return [Color(hex: "89f7fe"), Color(hex: "66a6ff")]
        case .fire: return [Color(hex: "f12711"), Color(hex: "f5af19")]
        case .grape: return [Color(hex: "8e2de2"), Color(hex: "4a00e0")]
        case .emerald: return [Color(hex: "43cea2"), Color(hex: "185a9d")]
        case .golden: return [Color(hex: "f7971e"), Color(hex: "ffd200")]
        case .arctic: return [Color(hex: "c9d6ff"), Color(hex: "e2e2e2")]
        case .berry: return [Color(hex: "8360c3"), Color(hex: "2ebf91")]
        case .ocean: return [Color(hex: "2193b0"), Color(hex: "6dd5ed")]
        case .dusk: return [Color(hex: "2c3e50"), Color(hex: "fd746c")]
        case .spring: return [Color(hex: "c6ffdd"), Color(hex: "fbd786"), Color(hex: "f7797d")]
        }
    }

    func gradient(direction: GradientDirection) -> some ShapeStyle {
        if direction == .linear {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        } else {
            return AnyShapeStyle(RadialGradient(colors: colors, center: .center, startRadius: 0, endRadius: 400))
        }
    }
}

// MARK: - Color Hex Extension
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    func toHex() -> String {
        guard let components = NSColor(self).cgColor.components else { return "000000" }
        let r = Int(components[0] * 255)
        let g = Int(components.count > 1 ? components[1] * 255 : 0)
        let b = Int(components.count > 2 ? components[2] * 255 : 0)
        return String(format: "%02X%02X%02X", r, g, b)
    }
}

// MARK: - Checkerboard Pattern (for transparent preview)
struct CheckerboardPattern: View {
    let squareSize: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let rows = Int(ceil(size.height / squareSize))
                let cols = Int(ceil(size.width / squareSize))

                for row in 0..<rows {
                    for col in 0..<cols {
                        let isLight = (row + col) % 2 == 0
                        let rect = CGRect(
                            x: CGFloat(col) * squareSize,
                            y: CGFloat(row) * squareSize,
                            width: squareSize,
                            height: squareSize
                        )
                        context.fill(
                            Path(rect),
                            with: .color(isLight ? Color(white: 0.9) : Color(white: 0.7))
                        )
                    }
                }
            }
        }
    }
}

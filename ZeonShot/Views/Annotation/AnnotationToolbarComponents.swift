import SwiftUI
import AppKit

// MARK: - Canvas Background
struct CanvasBackground: View {
    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let gridSize: CGFloat = 20
                let dotRadius: CGFloat = 1

                for x in stride(from: 0, to: size.width, by: gridSize) {
                    for y in stride(from: 0, to: size.height, by: gridSize) {
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)),
                            with: .color(.primary.opacity(0.05))
                        )
                    }
                }
            }
        }
        .background(Color.primary.opacity(0.02))
    }
}

// MARK: - Annotation Tool Button
struct AnnotationToolButton: View {
    let tool: AnnotationType
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var toolColor: Color {
        switch tool {
        case .arrow: return .red
        case .rectangle: return .blue
        case .ellipse: return .green
        case .line: return .orange
        case .text: return .purple
        case .blur: return .gray
        case .pixelate: return .orange
        case .highlight: return .yellow
        case .freehand: return .pink
        case .select: return .blue
        case .erase: return .white
        case .stepCounter: return .red
        case .spotlight: return .yellow
        case .crop: return .teal
        }
    }

    private var toolName: String {
        switch tool {
        case .select: return "Select, move and resize"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Circle"
        case .line: return "Line"
        case .text: return "Text"
        case .blur: return "Blur"
        case .pixelate: return "Pixelate"
        case .highlight: return "Highlight"
        case .freehand: return "Draw"
        case .erase: return "Eraser (removes annotations)"
        case .stepCounter: return "Step"
        case .spotlight: return "Spotlight"
        case .crop: return "Crop"
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isSelected ? .white : (isHovered ? toolColor : .primary.opacity(0.8)))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? toolColor : (isHovered ? toolColor.opacity(0.15) : Color.primary.opacity(0.05)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isSelected ? toolColor : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help("\(toolName) — \(String(tool.shortcutKey).uppercased())")
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Annotation Color Button
struct AnnotationColorButton: View {
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                // Outer ring (selection indicator)
                Circle()
                    .stroke(isSelected ? color : Color.clear, lineWidth: 2)
                    .frame(width: 24, height: 24)

                // Color circle
                Circle()
                    .fill(color)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Circle()
                            .stroke(color == .white ? Color.gray.opacity(0.3) : Color.white.opacity(0.2), lineWidth: 1)
                    )
            }
            .scaleEffect(isHovered ? 1.1 : 1.0)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Stroke Width Button
struct StrokeWidthButton: View {
    let width: CGFloat
    let isSelected: Bool
    let color: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isSelected ? color : Color.primary.opacity(0.6))
                .frame(width: 24, height: width)
                .padding(.vertical, (12 - width) / 2)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? color.opacity(0.2) : (isHovered ? Color.primary.opacity(0.1) : Color.primary.opacity(0.03)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isSelected ? color.opacity(0.5) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help("\(Int(width))px")
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Slider Row
struct SliderRow: View {
    let label: String
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    var format: String = "%.0f"
    var multiplier: CGFloat = 1

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .leading)

            Slider(value: $value, in: range)
                .controlSize(.small)

            Text(String(format: format, value * multiplier))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 35, alignment: .trailing)
        }
    }
}

// MARK: - Toolbar Action Button
struct ToolbarActionButton: View {
    let icon: String
    let label: String
    let isDisabled: Bool
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(
                    isDisabled ? Color.secondary.opacity(0.3) :
                    (isDestructive ? (isHovered ? Color.red : Color.primary.opacity(0.7)) : Color.primary.opacity(0.8))
                )
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isHovered && !isDisabled ? (isDestructive ? Color.red.opacity(0.1) : Color.primary.opacity(0.1)) : Color.primary.opacity(0.03))
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(label)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }
}

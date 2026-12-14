import SwiftUI

// Keep the canvas and text roles consistent with the Zdraft workspace.
enum Ink {
    static let window = adaptive(0xF1F3F6, 0x131923)
    static let paper = Color(nsColor: adaptive(0xFFFFFF, 0x1C2430))
    static let sidebar = Color(nsColor: adaptive(0xF5F7FA, 0x161F2B))
    static let raised = Color(nsColor: adaptive(0xFAFAFC, 0x242F3F))
    static let text = Color(nsColor: adaptive(0x1D2635, 0xEBF0F8))
    static let secondary = Color(nsColor: adaptive(0x414E61, 0xC0CDDE))
    static let muted = Color(nsColor: adaptive(0x616D7D, 0xA2B1C6))
    static let line = Color(nsColor: adaptive(0xE6EAF0, 0x303C4E))
    static let border = Color(nsColor: adaptive(0xD8DEE6, 0x39485C))
    static let blue = Color(nsColor: adaptive(0x215DB3, 0x95BFFF))
    static let soft = Color(nsColor: adaptive(0xDFEAFF, 0x243F65))
    static let accentBorder = Color(nsColor: adaptive(0x91AED9, 0x557AAF))
    static let danger = Color(nsColor: adaptive(0xB83F50, 0xFF8E9A))
    static let green = Color(nsColor: adaptive(0x247B5A, 0x68D3A0))

    private static func adaptive(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }
}

struct BrandTitle: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Ink.blue)
            Text("Ztodo")
                .font(.system(size: 16.5, weight: .semibold))
                .tracking(-0.35)
                .foregroundStyle(Ink.text)
        }
        .padding(.leading, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct TitleControls: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 2) {
            IconButton(workspace.floats ? "pin.fill" : "pin", workspace.floats ? "Unpin window" : "Pin window",
                       color: workspace.floats ? Ink.blue : Ink.secondary) {
                workspace.floats.toggle()
            }
            IconButton("arrow.counterclockwise", "Reset window position and size", action: workspace.resetWindow)
            IconButton("gearshape", "Settings") { workspace.showSettings(.general) }
        }
        .padding(3)
        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(Ink.border) }
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity)
    }
}

struct IconButton: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void
    @State private var hover = false

    init(_ icon: String, _ label: String, color: Color = Ink.secondary, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.color = color
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .background(hover ? Ink.soft : .clear, in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct CheckButton: View {
    let done: Bool
    let title: String
    var small = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : hover ? "checkmark.circle" : "circle")
                .font(.system(size: small ? 14 : 17, weight: .regular))
                .foregroundStyle(done || hover ? Ink.blue : Ink.muted.opacity(0.85))
                .frame(width: small ? 18 : 22, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(done ? "Reopen \(title)" : "Complete \(title)")
        .help(done ? "Mark as open" : "Mark as complete")
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Ink.line).frame(height: 1) }
}

struct ToolLabel: View {
    let icon: String
    let text: String
    var active = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(active ? Ink.blue : Ink.secondary)
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(active ? Ink.soft.opacity(0.8) : Ink.paper, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(active ? Ink.blue.opacity(0.16) : Ink.border) }
        .contentShape(Rectangle())
    }
}

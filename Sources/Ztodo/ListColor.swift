import SwiftUI
import ZtodoCore

enum ListColor: String, CaseIterable {
    case ocean, coral, jade, violet, gold, pink, indigo, slate

    var swatch: Color {
        switch self {
        case .ocean: Ink.pair(0x188FE1, 0x65C6FF)
        case .coral: Ink.pair(0xEE6255, 0xFF917C)
        case .jade: Ink.mint
        case .violet: Ink.pair(0x8E5BE7, 0xBF98FF)
        case .gold: Ink.sun
        case .pink: Ink.pair(0xDE458E, 0xFF93CB)
        case .indigo: Ink.pair(0x5365D8, 0x9DA6FF)
        case .slate: Ink.muted
        }
    }

    fileprivate static func counts(in lists: [TaskList]) -> [Self: Int] {
        lists.reduce(into: [Self: Int]()) { counts, list in
            if let name = list.colorName, let color = Self(rawValue: name) {
                counts[color, default: 0] += 1
            }
        }
    }

    static func suggested(for lists: [TaskList]) -> Self {
        leastUsed(counts(in: lists))
    }

    fileprivate static func leastUsed(_ counts: [Self: Int]) -> Self {
        return allCases.min { counts[$0, default: 0] < counts[$1, default: 0] } ?? .ocean
    }
}

extension TaskList {
    var tint: ListColor { colorName.flatMap(ListColor.init(rawValue:)) ?? .ocean }
}

extension Planner {
    // Assign a stable color once for older lists. Persist it with the next normal edit.
    mutating func assignMissingListColors() {
        var counts = ListColor.counts(in: lists)
        for i in lists.indices where lists[i].colorName == nil {
            let tint = ListColor.leastUsed(counts)
            lists[i].colorName = tint.rawValue
            counts[tint, default: 0] += 1
        }
    }

    func tint(for id: UUID) -> Color {
        lists.first { $0.id == id }?.tint.swatch ?? Ink.blue
    }
}

struct ListMarker: View {
    let color: Color
    var size: CGFloat = 9

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct ListColorPicker: View {
    @Binding var selection: ListColor

    var body: some View {
        HStack(spacing: 6) {
            Text("Color").foregroundStyle(Ink.secondary)
            Spacer()
            ForEach(ListColor.allCases, id: \.self) { color in
                let selected = color == selection
                Button { selection = color } label: {
                    ListMarker(color: color.swatch, size: 21)
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Ink.paper)
                            }
                        }
                        .frame(width: 27, height: 27)
                        .overlay { if selected { Circle().strokeBorder(Ink.text, lineWidth: 1.5) } }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.rawValue.capitalized)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .actionHint("\(color.rawValue.capitalized)\(selected ? " · Selected" : "")")
            }
        }
    }
}

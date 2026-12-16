import SwiftUI
import ZtodoCore

struct RepeatEditor: View {
    private let calendar: Calendar
    private let labels: Calendar
    private let save: (Recurrence?, Day) -> Void
    @State private var draft: RepeatDraft
    @Environment(\.dismiss) private var dismiss

    init(task: Todo, schedule: Schedule, save: @escaping (Recurrence?, Day) -> Void) {
        calendar = schedule.calendar
        labels = schedule.calendar.repeatLabels
        self.save = save
        _draft = State(initialValue: RepeatDraft(task: task, schedule: schedule))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("Repeat", systemImage: "repeat")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Ink.blue)
            VStack(spacing: 5) {
                frequencies([.never, .daily, .weekdays])
                frequencies([.weekly, .monthly, .yearly])
            }
            if draft.rule != .never {
                timing
                switch draft.rule {
                case .weekly, .weekdays: weekly
                case .monthly: monthly
                case .yearly: yearly
                case .daily, .never: EmptyView()
                }
                preview
            } else if draft.original != nil {
                Text("Keep this task and its date. Future repeats will stop.")
                    .font(.callout).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(draft.rule == .never && draft.original != nil ? "Turn Off" : "Save") {
                    save(draft.recurrence, draft.start)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.hasChanges || (draft.rule != .never && draft.preview.isEmpty))
            }
        }
        .padding(16)
        .frame(width: 358)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Ink.text)
        .tint(Ink.blue)
    }

    private func frequencies(_ rules: [RepeatRule]) -> some View {
        HStack(spacing: 5) {
            ForEach(rules, id: \.self) { rule in
                option(rule.rawValue, selected: draft.rule == rule, height: 29) { draft.rule = rule }
            }
        }
    }

    private func option(_ title: String, selected: Bool, height: CGFloat = 26,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: height)
                .foregroundStyle(selected ? Color.white : Ink.secondary)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    if selected { shape.fill(Ink.primaryFill) }
                    else { shape.fill(Ink.paper.opacity(0.75)).overlay { shape.strokeBorder(Ink.border.opacity(0.7)) } }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var timing: some View {
        HStack(spacing: 6) {
            if draft.rule == .weekdays {
                Text("Monday to Friday").foregroundStyle(Ink.secondary)
            } else {
                let unit = switch draft.rule {
                case .weekly: "week"
                case .monthly: "month"
                case .yearly: "year"
                default: "day"
                }
                Stepper(value: $draft.interval, in: 1...99) {
                    Text("Every \(draft.interval) \(unit)\(draft.interval > 1 ? "s" : "")")
                        .monospacedDigit()
                }
                .help("Change how often the task repeats")
                .fixedSize()
            }
            Spacer(minLength: 0)
            DatePicker("From", selection: Binding(
                get: { draft.start.start(in: calendar) },
                set: { draft.start = Day($0, in: calendar) }
            ), displayedComponents: .date)
            .environment(\.calendar, calendar)
            .datePickerStyle(.field)
            .fixedSize()
        }
        .font(.system(size: 12.5, weight: .medium))
    }

    private var weekly: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Repeat on").fontWeight(.medium)
                Spacer()
                if draft.rule == .weekly {
                    Toggle("Multiple days", isOn: Binding(get: { draft.multipleDays },
                                                          set: { draft.allowMultiple($0) }))
                        .toggleStyle(.checkbox)
                }
            }
            .font(.system(size: 12)).foregroundStyle(Ink.secondary)
            HStack(spacing: 4) {
                ForEach(draft.orderedDays, id: \.self) { day in
                    option(labels.shortWeekdaySymbols[day - 1], selected: draft.selectedDays.contains(day),
                           height: 32) { draft.chooseWeekday(day) }
                        .help(labels.weekdaySymbols[day - 1])
                        .accessibilityLabel(labels.weekdaySymbols[day - 1])
                }
            }
        }
    }

    private var monthly: some View {
        VStack(spacing: 9) {
            Picker("Monthly pattern", selection: $draft.monthMode) {
                ForEach(RepeatDraft.MonthMode.allCases, id: \.self) { mode in
                    Text(mode == .date ? "Day of month" : "Weekday").tag(mode)
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(maxWidth: .infinity)
            if draft.monthMode == .date {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<5, id: \.self) { row in
                        GridRow {
                            ForEach((row * 7 + 1)..<min(32, row * 7 + 8), id: \.self) { day in
                                option(String(day), selected: !draft.lastDay && draft.monthlyDay == day) {
                                    draft.monthlyDay = day
                                    draft.lastDay = false
                                }
                                .accessibilityLabel("Day \(day)")
                            }
                            if row == 4 {
                                option("Last day", selected: draft.lastDay) { draft.lastDay = true }
                                    .gridCellColumns(4)
                            }
                        }
                    }
                }
            } else {
                HStack {
                    Picker("Week", selection: $draft.ordinal) {
                        ForEach(RepeatDraft.ordinals, id: \.self) { n in
                            Text(n == -1 ? "Last" : ["First", "Second", "Third", "Fourth"][n - 1]).tag(n)
                        }
                    }
                    Picker("Weekday", selection: $draft.monthlyWeekday) {
                        ForEach(draft.orderedDays, id: \.self) { day in
                            Text(labels.weekdaySymbols[day - 1]).tag(day)
                        }
                    }
                }.labelsHidden().frame(maxWidth: .infinity)
            }
        }
    }

    private var yearly: some View {
        HStack {
            Picker("Month", selection: $draft.yearMonth) {
                ForEach(1...12, id: \.self) { month in
                    Text(labels.monthSymbols[month - 1]).tag(month)
                }
            }
            Picker("Day", selection: Binding(
                get: { min(draft.yearDay, draft.maximumYearDay) }, set: { draft.yearDay = $0 }
            )) {
                ForEach(1...draft.maximumYearDay, id: \.self) { day in Text(String(day)).tag(day) }
            }
            .frame(width: 104)
        }
        .font(.system(size: 12, weight: .medium))
        .frame(maxWidth: .infinity)
    }

    private var preview: some View {
        let dates = draft.preview
        let includeYear = draft.rule == .yearly || (draft.rule == .monthly && draft.interval >= 6)
            || (draft.rule == .weekly && draft.interval >= 26)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Scheduled dates").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.secondary)
            if dates.isEmpty {
                Text("Choose a valid start date.").foregroundStyle(Ink.danger)
            } else {
                HStack(spacing: 3) {
                    ForEach(dates, id: \.self) { day in
                        if day != dates.first {
                            Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(Ink.muted)
                        }
                        let date = day.start(in: calendar)
                        Text(includeYear
                             ? date.formatted(.dateTime.month(.abbreviated).day().year())
                             : date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Ink.blue)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            if draft.rule == .monthly && draft.monthMode == .date && !draft.lastDay && draft.monthlyDay > 28 {
                Text("Shorter months use their last day.").font(.caption).foregroundStyle(Ink.muted)
            } else if draft.rule == .yearly && draft.yearMonth == 2 && draft.yearDay >= 29 {
                Text("Uses Feb 28 in non-leap years.").font(.caption).foregroundStyle(Ink.muted)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 11))
    }
}

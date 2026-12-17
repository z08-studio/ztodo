import SwiftUI
import ZtodoCore

enum WeekViewMode: String, CaseIterable {
    case list = "List"
    case board = "Board"
}

struct WeekHeader: View {
    let week: DateInterval
    @Binding var selection: WeekViewMode

    var body: some View {
        ViewThatFits(in: .horizontal) {
            header(showDates: true, labels: true)
            header(showDates: false, labels: true)
            header(showDates: false, labels: false)
            header(showDates: false, labels: false, narrow: true)
        }
    }

    private func header(showDates: Bool, labels: Bool, narrow: Bool = false) -> some View {
        HStack(spacing: labels ? 10 : 4) {
            Text(narrow ? "This\nWeek" : "This Week")
                .font(.system(size: labels ? 22 : narrow ? 14 : 16, weight: .bold, design: .rounded))
                .fixedSize().accessibilityAddTraits(.isHeader)
            if showDates {
                Text((week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.month().day()))
                    .foregroundStyle(Ink.muted).fixedSize()
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                ForEach(WeekViewMode.allCases, id: \.self) { mode in
                    let active = selection == mode
                    Button { selection = mode } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode == .list ? "list.bullet" : "rectangle.split.3x1")
                            if labels { Text(mode.rawValue) }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(active ? Ink.violet : Ink.secondary)
                        .padding(.horizontal, labels ? 10 : 6)
                        .frame(height: 26)
                        .background {
                            if active {
                                Capsule().fill(Ink.paper)
                                    .shadow(color: Ink.shadow.opacity(0.12), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .actionHint(mode == .list ? "Show this week as a list" : "Show this week in day columns")
                    .accessibilityLabel("\(mode.rawValue) view")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Ink.violet.opacity(0.12), in: Capsule())
            .fixedSize()
        }
    }
}

// Both presentations group the same rows. Only the board shows empty days.
struct WeekColumn: Identifiable {
    let day: Day?
    let open: [PlanEntry]
    let done: [PlanEntry]
    let events: [AgendaEntry]
    var id: Day? { day }

    static func days(in schedule: Schedule) -> [Day?] {
        let calendar = schedule.calendar
        return [nil] + (0..<7).map { offset in
            Day(calendar.date(byAdding: .day, value: offset, to: schedule.week.start)!, in: calendar)
        }
    }

    static func group(schedule: Schedule, open: [PlanEntry], done: [PlanEntry] = [], events: [AgendaEntry] = []) -> [Self] {
        let active = Dictionary(grouping: open) { $0.weekDay(in: schedule) }
        let completed = Dictionary(grouping: done) { $0.weekDay(in: schedule) }
        let agenda = Dictionary(grouping: events) { Day(max($0.start, schedule.week.start), in: schedule.calendar) }
        return days(in: schedule).map { day in
            Self(day: day, open: active[day] ?? [], done: completed[day] ?? [],
                 events: day.flatMap { agenda[$0] } ?? [])
        }
    }

    func contains(_ id: PlanID) -> Bool {
        open.contains { $0.id == id } || done.contains { $0.id == id }
    }
}

struct WeekBoardLayout {
    static let gap: CGFloat = 8
    static let margin: CGFloat = 12
    let width: CGFloat
    let visible: Int
    let lastStart: Int

    init(available: CGFloat, columnCount: Int) {
        let space = max(0, available - 2 * Self.margin)
        visible = max(1, min(columnCount, Int((space + Self.gap) / (164 + Self.gap))))
        width = max(0, (space + Self.gap) / CGFloat(visible) - Self.gap)
        lastStart = max(0, columnCount - visible)
    }

    // The content frame moves underneath the viewport as the user scrolls horizontally.
    func destination(at point: CGPoint, content: CGRect) -> Int? {
        let viewportWidth = (width + Self.gap) * CGFloat(visible) - Self.gap
        guard point.x >= 0, point.x < viewportWidth, content.contains(point) else { return nil }
        let index = Int((point.x - content.minX + Self.gap / 2) / (width + Self.gap))
        return index < lastStart + visible ? index : nil
    }
}

private struct WeekEntryDrag {
    let id: PlanID
    let title: String
    let point: CGPoint
}

struct WeekBoard: View {
    let workspace: Workspace
    let columns: [WeekColumn]
    @Binding var showAgenda: Bool
    let addedEntryID: PlanID?
    let add: (Day?) -> Void
    @State private var leading: Int? = 0
    @Namespace private var boardSpace
    @State private var contentFrame: CGRect = .zero
    @GestureState private var drag: WeekEntryDrag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selected = workspace.selectedRowID.flatMap { id in columns.firstIndex { $0.contains(id) } }
        let firstMatch = columns.firstIndex { !$0.open.isEmpty || (workspace.showCompleted && !$0.done.isEmpty) }
        let eventCount = columns.reduce(0) { $0 + $1.events.count }
        let doneCount = columns.reduce(0) { $0 + $1.done.count }
        GeometryReader { proxy in
            let layout = WeekBoardLayout(available: proxy.size.width, columnCount: columns.count)
            let compact = proxy.size.width < 360
            let target = drag.flatMap { layout.destination(at: $0.point, content: contentFrame) }
            VStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: WeekBoardLayout.gap) {
                        ForEach(columns.indices, id: \.self) { index in
                            DayColumn(workspace: workspace, column: columns[index], showAgenda: showAgenda,
                                      addedEntryID: addedEntryID, add: add) { item in
                                TaskRow(workspace: workspace, entry: item, presentation: .card)
                                    .opacity(drag?.id == item.id ? 0.4 : 1)
                                    .contentShape(Rectangle())
                                    .highPriorityGesture(move(item, layout: layout))
                                    .id(item.id)
                            }
                            .frame(width: layout.width)
                            .overlay {
                                if index == target {
                                    RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.blue, lineWidth: 2)
                                        .allowsHitTesting(false)
                                }
                            }
                            .id(index)
                        }
                    }
                    .scrollTargetLayout()
                    .onGeometryChange(for: CGRect.self) { [boardSpace] in $0.frame(in: .named(boardSpace)) } action: {
                        contentFrame = $0
                    }
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $leading, anchor: .leading)
                .coordinateSpace(name: boardSpace)
                .overlay(alignment: .topLeading) {
                    if let drag {
                        Text(drag.title)
                            .lineLimit(2).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Ink.blue)
                            .padding(10).frame(width: layout.width - 14, alignment: .leading)
                            .background(Ink.paper, in: RoundedRectangle(cornerRadius: 11))
                            .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                            .offset(x: drag.point.x - layout.width / 2, y: drag.point.y - 18)
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
                .padding([.horizontal, .bottom], WeekBoardLayout.margin)
                .onChange(of: selected, initial: true) { _, index in
                    if let index { reveal(index, layout: layout) }
                    else if workspace.isSearching { reveal(firstMatch, layout: layout) }
                }
                .onChange(of: layout.visible) { _, _ in
                    reveal(selected, layout: layout)
                }
                .onChange(of: workspace.query, initial: true) { _, _ in
                    if selected == nil { reveal(firstMatch, layout: layout) }
                }
                .onChange(of: workspace.showCompleted) { _, shown in
                    if shown { reveal(columns.firstIndex { !$0.done.isEmpty }, layout: layout) }
                }
                .onChange(of: addedEntryID) { _, id in
                    if let id { reveal(columns.firstIndex { $0.contains(id) }, layout: layout) }
                }
                if layout.lastStart > 0 || doneCount > 0 || eventCount > 0 {
                    Rule()
                    HStack(spacing: compact ? 4 : 8) {
                        if eventCount > 0 { calendarVisibility(count: eventCount, compact: compact) }
                        if doneCount > 0 {
                            CompletedDisclosure(workspace: workspace, count: doneCount, layout: .board)
                        }
                        Spacer(minLength: 0)
                        if layout.lastStart > 0 {
                            navigation(lastStart: layout.lastStart)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 39)
                }
            }
        }
    }

    private func move(_ item: PlanEntry, layout: WeekBoardLayout) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(boardSpace))
            .updating($drag) { value, state, _ in
                state = WeekEntryDrag(id: item.id, title: item.title, point: value.location)
            }
            .onEnded { value in
                guard let index = layout.destination(at: value.location, content: contentFrame) else { return }
                _ = workspace.moveWeekEntry(item.id, to: columns[index].day)
            }
    }

    private func reveal(_ index: Int?, layout: WeekBoardLayout) {
        let current = min(leading ?? 0, layout.lastStart)
        guard let index else { leading = current; return }
        if index < current { leading = index }
        else if index >= current + layout.visible { leading = index - layout.visible + 1 }
        else { leading = current }
    }

    private func navigation(lastStart: Int) -> some View {
        func go(_ index: Int) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                leading = min(lastStart, max(0, index))
            }
        }
        let current = min(lastStart, leading ?? 0)
        return HStack(spacing: 3) {
            IconButton("chevron.left", current == 0 ? "Already at the first column" : "Previous column") { go(current - 1) }
                .disabled(current == 0)
            Button("Today") {
                if let index = columns.firstIndex(where: { $0.day == workspace.schedule.today }) { go(index) }
            }
            .buttonStyle(.plain).foregroundStyle(Ink.blue).fixedSize()
            .actionHint("Scroll to today’s column")
            IconButton("chevron.right", current == lastStart ? "Already at the last column" : "Next column") { go(current + 1) }
                .disabled(current == lastStart)
        }
    }

    private func calendarVisibility(count: Int, compact: Bool) -> some View {
        Button { showAgenda.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                if !compact { Text("Calendar") }
                Text("\(count)").monospacedDigit()
            }
            .padding(.horizontal, compact ? 4 : 6).frame(height: 24)
            .foregroundStyle(showAgenda ? Ink.blue : Ink.muted)
            .background(showAgenda ? Ink.soft : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .actionHint(showAgenda ? "Hide calendar events" : "Show calendar events")
        .accessibilityLabel("Calendar, \(count)")
        .accessibilityAddTraits(showAgenda ? .isSelected : [])
    }
}

private struct DayColumn<Card: View>: View {
    let workspace: Workspace
    let column: WeekColumn
    let showAgenda: Bool
    let addedEntryID: PlanID?
    let add: (Day?) -> Void
    @ViewBuilder let openCard: (PlanEntry) -> Card

    private var today: Bool { column.day == workspace.schedule.today }
    private var accent: Color {
        if today { return Ink.amber }
        if column.day == nil { return Ink.violet }
        return Ink.secondary
    }

    private var surface: Color {
        if today { return Ink.pair(0xFFF2DF, 0x402F29) }
        if column.day == nil { return Ink.pair(0xF1ECFF, 0x2F2846) }
        return Ink.sidebar
    }

    private var title: String {
        guard let day = column.day else { return "Any day" }
        return day.start(in: workspace.schedule.calendar).formatted(.dateTime.weekday(.wide))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if showAgenda {
                            ForEach(column.events) { event in calendarEntry(event) }
                        }
                        ForEach(column.open) { item in openCard(item) }
                        if !workspace.isSearching {
                            Button { add(column.day) } label: {
                                Label("New task", systemImage: "plus")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 9).frame(height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(accent)
                            .accessibilityLabel("New task, \(title)")
                            .help("New task, \(title)")
                        }
                        if workspace.showCompleted {
                            ForEach(column.done) { item in
                                TaskRow(workspace: workspace, entry: item, presentation: .card).id(item.id)
                            }
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.bottom, 10)
                }
                .onChange(of: workspace.selectedRowID, initial: true) { _, id in
                    if let id, column.contains(id) { scroll.scrollTo(id) }
                }
                .onChange(of: addedEntryID) { _, id in
                    if let id, column.contains(id) { scroll.scrollTo(id) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            if today {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.sun.opacity(0.48)).allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if let day = column.day {
                Text("\(day.day)").monospacedDigit()
                    .frame(width: 24, height: 24)
                    .foregroundStyle(today ? Ink.paper : Ink.secondary)
                    .background(today ? Ink.amber : Ink.paper, in: Circle())
            } else {
                Image(systemName: "calendar").frame(width: 24, height: 24)
                    .background(Ink.violet.opacity(0.12), in: Circle())
            }
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
            Text("\(column.open.count)")
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.muted)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(accent)
        .padding(.leading, 10).padding(.trailing, 12).frame(height: 46)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func calendarEntry(_ event: AgendaEntry) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: event.calendar.color)).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).lineLimit(2).fontWeight(.medium)
                Text(event.allDay ? "All day" : (event.start..<event.end).formatted(.interval.hour().minute()))
                    .monospacedDigit().foregroundStyle(Ink.muted).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 5).padding(.bottom, 6)
        .font(.system(size: 11.5))
        .help("\(event.title) · \(event.calendar.label)")
        .contextMenu {
            Button("Create Follow-up Task…", systemImage: "plus.circle") { workspace.sheet = .followUp(event) }
        }
    }
}

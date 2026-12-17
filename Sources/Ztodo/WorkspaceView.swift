import SwiftUI
import ZtodoCore

struct WorkspaceView: View {
    @Bindable var workspace: Workspace
    @AppStorage("collapsed") private var collapsed = false
    @AppStorage("sidebarWidth") private var width = 224.0
    @AppStorage("taskPanelWidth") private var panelWidth = 0.0

    var body: some View {
        VStack(spacing: 8) {
            if let error = workspace.loadError {
                ContentUnavailableView {
                    Label("Couldn’t open tasks", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Show File") { NSWorkspace.shared.activateFileViewerSelecting([workspace.storage.url]) }
                    Button("Retry") { workspace.retryLoad() }
                }
            } else {
                if let error = workspace.saveError {
                    HStack {
                        Text("Couldn’t save changes. \(error)").foregroundStyle(Ink.danger)
                        Button("Retry") { workspace.flush() }
                    }
                    .font(.callout)
                }
                GeometryReader { proxy in
                    let task = workspace.selectedTask
                    let hasInspector = workspace.showingTaskLibrary || task != nil
                    let columns = WorkspaceColumns(width: proxy.size.width, collapsed: collapsed,
                                                   sidebar: width, panel: hasInspector ? panelWidth : nil)
                    let gap: CGFloat = columns.panel >= 340 ? 10 : 4
                    let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
                    HStack(spacing: 0) {
                        Sidebar(workspace: workspace, collapsed: $collapsed, compact: columns.sidebar < 176)
                            .padding(.trailing, collapsed ? 6 : columns.sidebar < 176 ? 8 : 12)
                            .frame(width: columns.sidebar)
                        TaskBoard(workspace: workspace, width: columns.board, height: proxy.size.height)
                            .frame(width: columns.board)
                            .frame(maxHeight: .infinity)
                            .background(Ink.paper)
                            .clipShape(shape)
                            .shadow(color: Ink.shadow.opacity(0.09), radius: 8, y: 3)
                        if hasInspector {
                            Group {
                                if workspace.showingTaskLibrary {
                                    TaskLibraryPanel(workspace: workspace)
                                } else if let task {
                                    TaskPanel(workspace: workspace, task: task)
                                        .id(task.id)
                                }
                            }
                            .frame(maxHeight: .infinity)
                            .background(InspectorSurface())
                            .clipShape(shape)
                            .overlay { shape.strokeBorder(Ink.highlight.opacity(0.44)).allowsHitTesting(false) }
                            .padding(.leading, gap)
                            .frame(width: columns.panel)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .overlay(alignment: .leading) {
                        if !collapsed && columns.sidebarLimits.lowerBound < columns.sidebarLimits.upperBound {
                            ColumnDivider(preference: $width, current: columns.sidebar,
                                          limits: columns.sidebarLimits, reset: 224, trailing: false)
                                .offset(x: columns.sidebar - 10)
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if hasInspector && columns.panelLimits.lowerBound < columns.panelLimits.upperBound {
                            ColumnDivider(preference: $panelWidth, current: columns.panel,
                                          limits: columns.panelLimits, reset: 0, trailing: true)
                                .offset(x: 4 + gap / 2 - columns.panel)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .background(WorkspaceBackdrop())
        .foregroundStyle(Ink.text)
        .tint(Ink.blue)
        .sheet(item: $workspace.sheet) { sheet in
            SheetView(workspace: workspace, sheet: sheet)
        }
        .onAppear { workspace.calendars.refresh(for: workspace.schedule.week) }
        .onChange(of: workspace.schedule) { _, schedule in workspace.calendars.refresh(for: schedule.week) }
        .onReceive(Timer.publish(every: 300, on: .main, in: .common).autoconnect()) { _ in
            if !workspace.calendars.selected.isEmpty {
                workspace.calendars.refresh(for: workspace.schedule.week, ifOlderThan: 60)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in workspace.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in workspace.refreshDay() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            workspace.refreshDay()
            workspace.calendars.refresh(for: workspace.schedule.week, ifOlderThan: 30)
        }
    }
}

// Clamp only the displayed widths. Closing the inspector restores the preferred sidebar.
struct WorkspaceColumns {
    let sidebar: CGFloat
    let board: CGFloat
    let panel: CGFloat
    let sidebarLimits: ClosedRange<CGFloat>
    let panelLimits: ClosedRange<CGFloat>

    init(width: CGFloat, collapsed: Bool, sidebar preferred: CGFloat, panel requested: CGFloat?) {
        let minimumBoard: CGFloat = 240
        let minimumPanel: CGFloat = 304
        let available = max(0, width)
        let reserve = requested == nil ? 440 : minimumBoard + minimumPanel
        let maxSidebar = min(320, max(0, available - reserve))
        sidebarLimits = min(176, maxSidebar)...maxSidebar
        sidebar = collapsed ? min(44, available) : min(maxSidebar, max(sidebarLimits.lowerBound, preferred))
        let remaining = available - sidebar
        let maxPanel = min(640, max(0, remaining - minimumBoard))
        panelLimits = min(minimumPanel, maxPanel)...maxPanel
        if let requested {
            let target = requested > 0 ? requested : min(480, (remaining * 0.48).rounded())
            panel = min(maxPanel, max(panelLimits.lowerBound, target))
        } else {
            panel = 0
        }
        board = remaining - panel
    }
}

private struct ColumnDivider: View {
    @Binding var preference: Double
    let current: CGFloat
    let limits: ClosedRange<CGFloat>
    let reset: CGFloat
    let trailing: Bool
    @State private var initial: CGFloat?
    @State private var hovering = false

    var body: some View {
        Capsule().fill(hovering || initial != nil ? Ink.blue : Ink.secondary.opacity(0.22))
            .frame(width: 2, height: 34)
            .frame(width: 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                guard hovering != inside else { return }
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .onDisappear { if hovering { NSCursor.pop(); hovering = false } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if initial == nil { initial = current }
                    let delta = value.translation.width * (trailing ? -1 : 1)
                    preference = min(limits.upperBound, max(limits.lowerBound, (initial ?? current) + delta))
                }
                .onEnded { _ in initial = nil })
            .onTapGesture(count: 2) { preference = reset }
            .help("Drag to resize. Double-click to reset.")
    }
}

private struct Sidebar: View {
    let workspace: Workspace
    @Binding var collapsed: Bool
    let compact: Bool

    private var calendarHint: String {
        workspace.calendars.accountErrors.isEmpty
            ? "Manage calendars" : "Some calendars couldn’t refresh · Open Calendar settings"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if !collapsed {
                    heading("Planner")
                    Spacer(minLength: 0)
                }
                IconButton("sidebar.left", collapsed ? "Show lists" : "Collapse lists") {
                    collapsed.toggle()
                }
            }
            .padding(.horizontal, collapsed ? 0 : 9)
            .frame(height: 42)
            ScrollView {
                VStack(spacing: 3) {
                    row(.today, "sun.max.fill", Ink.sun)
                    row(.week, "calendar", Ink.violet)
                    row(.tasks, "tray.fill", Ink.blue)
                    HStack(spacing: 4) {
                        if !collapsed {
                            heading("Lists")
                            Spacer(minLength: 0)
                        }
                        IconButton("plus", "New list (⇧⌘N)") { workspace.sheet = .list(nil) }
                    }
                    .padding(.horizontal, collapsed ? 0 : 9)
                    .padding(.top, collapsed ? 4 : 17)
                    .padding(.bottom, 4)
                    ForEach(workspace.planner.lists) { list in
                        row(.list(list.id), "circle.fill", list.tint.swatch)
                            .contextMenu {
                                Button("Edit List…") { workspace.sheet = .list(list) }
                                Button("Delete List…", role: .destructive) { workspace.sheet = .removeList(list) }
                            }
                    }
                    if !collapsed && workspace.planner.lists.isEmpty {
                        Button { workspace.sheet = .list(nil) } label: {
                            Label("New list", systemImage: "plus")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Ink.secondary)
                    }
                }
                .padding(.vertical, 3)
            }
            Button { workspace.showSettings(.calendars) } label: {
                HStack(spacing: compact ? 5 : 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Ink.danger).frame(width: 18)
                    if !collapsed {
                        Text("Calendars").lineLimit(1).minimumScaleFactor(0.9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !workspace.calendars.accountErrors.isEmpty {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Ink.danger)
                        } else if !workspace.calendars.enabled.isEmpty {
                            Text("\(workspace.calendars.enabled.count)").monospacedDigit()
                        } else {
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                }
                .padding(.horizontal, collapsed ? 0 : compact ? 9 : 13)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .actionHint(calendarHint)
            .accessibilityLabel(calendarHint)
            .foregroundStyle(Ink.secondary)
            .glassControl(radius: 19)
            .padding(.top, 10)
            .padding(.bottom, 2)
        }
        .font(.system(size: 13, weight: .medium))
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Ink.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ section: SectionID, _ icon: String, _ tint: Color) -> some View {
        let open = workspace.planner.entries(in: section, schedule: workspace.schedule).filter { !$0.isDone }
        let steps = open.count { $0.step != nil }
        let tasks = open.count - steps
        let summary = switch section {
        case .tasks: "All tasks across lists"
        case .today, .week: "\(tasks) open \(tasks == 1 ? "task" : "tasks"), \(steps) open \(steps == 1 ? "step" : "steps")"
        case .list: "\(tasks) open \(tasks == 1 ? "task" : "tasks")"
        }
        let shortcut: String? = switch section {
        case .today: "⌘1"
        case .week: "⌘2"
        case .tasks: "⌘3"
        case .list: nil
        }
        return NavRow(title: workspace.title(for: section), icon: icon, tint: tint, isList: section.listID != nil,
                      count: open.count, summary: summary, shortcut: shortcut,
                      collapsed: collapsed, compact: compact, selected: workspace.section == section) {
            workspace.select(section)
        }
    }
}

struct NavRow: View {
    let title: String
    let icon: String
    let tint: Color
    var isList = false
    var count: Int?
    let summary: String
    var shortcut: String?
    var collapsed = false
    var compact = false
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: compact ? 4 : 10) {
                if collapsed && isList {
                    Text(title.prefix(1))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(width: 23, height: 23)
                        .background(tint.opacity(0.18), in: Circle())
                        .overlay(alignment: .bottomTrailing) {
                            ListMarker(color: tint, size: 7)
                                .overlay { Circle().stroke(Ink.paper, lineWidth: 1) }
                        }
                } else {
                    Image(systemName: icon)
                        .font(.system(size: isList ? 10 : 16, weight: .medium))
                        .foregroundStyle(tint)
                        .frame(width: 19)
                }
                if !collapsed {
                    Text(title).lineLimit(1)
                        .font(.system(size: compact ? 12.5 : 13.5, weight: selected ? .semibold : .medium))
                        .minimumScaleFactor(0.9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let count, count > 0 {
                        Text("\(count)").font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(selected ? Ink.text : Ink.secondary)
                            .padding(.horizontal, compact ? 3 : 5).frame(minWidth: 20, minHeight: 20)
                            .background(selected ? tint.opacity(0.17) : .clear, in: Capsule())
                            .fixedSize()
                    }
                }
            }
            .padding(.horizontal, collapsed ? 0 : compact ? 6 : 10)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .frame(height: isList ? 34 : 38)
            .foregroundStyle(selected ? Ink.text : Ink.secondary)
            .background {
                if selected {
                    Color.clear.glassControl(radius: 13)
                } else if hover {
                    RoundedRectangle(cornerRadius: 12).fill(Ink.paper.opacity(0.4))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .actionHint((shortcut.map { "\(title) (\($0))" } ?? title) + " · " + summary)
        .accessibilityLabel(title)
        .accessibilityValue(count.map { "\($0) open" } ?? "")
        .accessibilityHint(summary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

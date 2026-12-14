import EventKit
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
                    let columns = WorkspaceColumns(width: proxy.size.width, collapsed: collapsed,
                                                   sidebar: width, panel: task == nil ? nil : panelWidth)
                    HStack(spacing: 0) {
                        Sidebar(workspace: workspace, collapsed: $collapsed, compact: columns.sidebar < 176)
                            .frame(width: columns.sidebar)
                            .background(Ink.sidebar)
                        TaskBoard(workspace: workspace, compact: columns.board < 310)
                            .frame(width: columns.board)
                        if let task {
                            TaskPanel(workspace: workspace, task: task)
                                .id(task.id)
                                .frame(width: columns.panel)
                                .background(Ink.raised)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .background(Ink.paper)
                    .overlay(alignment: .leading) {
                        if collapsed || columns.sidebarLimits.lowerBound == columns.sidebarLimits.upperBound {
                            Rectangle().fill(Ink.border).frame(width: 1).offset(x: columns.sidebar - 1)
                        } else {
                            ColumnDivider(preference: $width, current: columns.sidebar,
                                          limits: columns.sidebarLimits, reset: 224, trailing: false)
                                .offset(x: columns.sidebar - 4)
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if task != nil {
                            if columns.panelLimits.lowerBound == columns.panelLimits.upperBound {
                                Rectangle().fill(Ink.border).frame(width: 1).offset(x: -columns.panel)
                            } else {
                                ColumnDivider(preference: $panelWidth, current: columns.panel,
                                              limits: columns.panelLimits, reset: 0, trailing: true)
                                    .offset(x: 4 - columns.panel)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.border) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .background(Color(nsColor: Ink.window))
        .foregroundStyle(Ink.text)
        .tint(Ink.blue)
        .sheet(item: $workspace.sheet) { sheet in
            SheetView(workspace: workspace, sheet: sheet)
        }
        .onAppear { workspace.calendars.refresh(for: workspace.schedule.week) }
        .onChange(of: workspace.schedule) { _, schedule in workspace.calendars.refresh(for: schedule.week) }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)) { _ in
                workspace.calendars.refresh(for: workspace.schedule.week)
            }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in workspace.refreshDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in workspace.refreshDay() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            workspace.refreshDay()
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
        Rectangle().fill(hovering || initial != nil ? Ink.blue : Ink.border)
            .frame(width: 1)
            .frame(width: 8)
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                IconButton(collapsed ? "chevron.right" : "chevron.left", collapsed ? "Show lists" : "Collapse lists") {
                    collapsed.toggle()
                }
                if !collapsed {
                    Text("Lists").font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    IconButton("plus", "New list (⇧⌘N)") { workspace.sheet = .list(nil) }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            Rule()
            ScrollView {
                VStack(spacing: 3) {
                    row(.today, "sun.max")
                    row(.week, "calendar")
                    row(.tasks, "tray")
                    Rule().padding(.vertical, 8)
                    ForEach(workspace.planner.lists) { list in
                        row(.list(list.id), "list.bullet")
                            .contextMenu {
                                Button("Rename List…") { workspace.sheet = .list(list) }
                                Button("Delete List…", role: .destructive) { workspace.sheet = .removeList(list) }
                            }
                    }
                    if collapsed {
                        IconButton("plus", "New list") { workspace.sheet = .list(nil) }
                    } else if workspace.planner.lists.isEmpty {
                        Button { workspace.sheet = .list(nil) } label: {
                            Label("New list", systemImage: "plus")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Ink.muted)
                    }
                }
                .padding(.horizontal, collapsed ? 5 : 8)
                .padding(.vertical, 9)
            }
            Rule()
            Button { workspace.showSettings(.calendars) } label: {
                HStack(spacing: compact ? 5 : 8) {
                    Image(systemName: "calendar.badge.clock").frame(width: 17)
                    if !collapsed {
                        Text("Calendars").lineLimit(1).minimumScaleFactor(0.9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !workspace.calendars.enabled.isEmpty {
                            Text("\(workspace.calendars.enabled.count)").monospacedDigit()
                        } else {
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                }
                .padding(.horizontal, collapsed ? 0 : compact ? 14 : 18)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Manage calendars")
            .accessibilityLabel("Manage calendars")
            .foregroundStyle(Ink.secondary)
        }
        .font(.system(size: 12.5, weight: .medium))
    }

    private func row(_ section: SectionID, _ icon: String) -> some View {
        let count = workspace.planner.items.filter {
            !$0.isDone && $0.belongs(to: section, schedule: workspace.schedule)
        }.count
        return NavRow(title: workspace.title(for: section), icon: icon, count: count, collapsed: collapsed,
                      compact: compact, selected: workspace.section == section) { workspace.select(section) }
    }
}

private struct NavRow: View {
    let title: String
    let icon: String
    let count: Int
    let collapsed: Bool
    let compact: Bool
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: compact ? 5 : 8) {
                Image(systemName: icon).frame(width: 17)
                if !collapsed {
                    Text(title).lineLimit(1)
                        .minimumScaleFactor(0.9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if count > 0 {
                        Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                            .fixedSize()
                            .foregroundStyle(selected ? Ink.blue : Ink.muted)
                    }
                }
            }
            .padding(.horizontal, collapsed ? 0 : compact ? 6 : 10)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .frame(height: 34)
            .foregroundStyle(selected ? Ink.blue : Ink.secondary)
            .background(selected ? Ink.soft.opacity(0.7) : hover ? Ink.border.opacity(0.4) : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Ink.blue).frame(width: 2).padding(.vertical, 7) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue("\(count) open")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

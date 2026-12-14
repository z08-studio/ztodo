import EventKit
import SwiftUI
import ZtodoCore

struct WorkspaceView: View {
    @Bindable var workspace: Workspace
    @AppStorage("collapsed") private var collapsed = false
    @AppStorage("sidebarWidth") private var width = 224.0
    @State private var dragWidth: Double?
    @State private var overDivider = false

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
                    let maximum = min(320, max(176, proxy.size.width - 440))
                    let resolved = collapsed ? 44 : min(maximum, max(176, width))
                    HStack(spacing: 0) {
                        Sidebar(workspace: workspace, collapsed: $collapsed)
                            .frame(width: resolved)
                            .background(Ink.sidebar)
                            .overlay(alignment: .trailing) {
                                Rectangle().fill(overDivider ? Ink.blue : Ink.border).frame(width: 1)
                            }
                        TaskBoard(workspace: workspace)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Ink.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.border) }
                    .overlay(alignment: .leading) {
                        if !collapsed {
                            Color.clear.frame(width: 8).contentShape(Rectangle())
                                .onHover { inside in
                                    overDivider = inside
                                    if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                                }
                                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .onChanged { value in
                                        if dragWidth == nil { dragWidth = resolved }
                                        width = min(maximum, max(176, (dragWidth ?? resolved) + value.translation.width))
                                    }
                                    .onEnded { _ in dragWidth = nil })
                                .onTapGesture(count: 2) { width = 224 }
                                .offset(x: resolved - 4)
                        }
                    }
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

private struct Sidebar: View {
    let workspace: Workspace
    @Binding var collapsed: Bool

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
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock").frame(width: 17)
                    if !collapsed {
                        Text("Calendars")
                        Spacer()
                        if !workspace.calendars.enabled.isEmpty {
                            Text("\(workspace.calendars.enabled.count)").monospacedDigit()
                        } else {
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                }
                .padding(.horizontal, collapsed ? 0 : 18)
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
                      selected: workspace.section == section) { workspace.select(section) }
    }
}

private struct NavRow: View {
    let title: String
    let icon: String
    let count: Int
    let collapsed: Bool
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 17)
                if !collapsed {
                    Text(title).lineLimit(1)
                    Spacer(minLength: 4)
                    if count > 0 {
                        Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                            .foregroundStyle(selected ? Ink.blue : Ink.muted)
                    }
                }
            }
            .padding(.horizontal, collapsed ? 0 : 10)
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

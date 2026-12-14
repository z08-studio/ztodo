import EventKit
import SwiftUI
import ZtodoCore

struct SettingsView: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 12) {
            Picker("Settings", selection: $workspace.settingsPage) {
                Text("General").tag(SettingsPage.general)
                Text("Calendars").tag(SettingsPage.calendars)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 245)
            if workspace.settingsPage == .general {
                Form {
                    Section {
                        Picker("Appearance", selection: $workspace.appearance) {
                            ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Week starts on", selection: $workspace.firstWeekday) {
                            Text("Monday").tag(2)
                            Text("Sunday").tag(1)
                        }
                        Toggle("Pin above other windows", isOn: $workspace.floats)
                        LabeledContent("Window size and position") {
                            Button("Reset Window") { workspace.resetWindow() }
                        }
                    }
                    Section("Keyboard shortcuts") {
                        LabeledContent("New task", value: "⌘N")
                        LabeledContent("New list", value: "⇧⌘N")
                        LabeledContent("Find in list", value: "⌘F")
                        LabeledContent("Today, This Week, Tasks", value: "⌘1, ⌘2, ⌘3")
                        LabeledContent("Reset window", value: "⌥⌘0")
                    }
                }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
            } else {
                CalendarSettings(workspace: workspace)
            }
        }
        .padding(.vertical, 14)
        .frame(width: 490, height: 510)
        .background(Color(nsColor: Ink.window))
        .tint(Ink.blue)
    }
}

private struct CalendarSettings: View {
    let workspace: Workspace
    private var model: Calendars { workspace.calendars }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Google Calendar & Outlook Calendar").font(.headline)
                Text("Add Google or Microsoft Exchange in Internet Accounts and enable Calendars. Choose the calendars you want to see in Today and This Week.")
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Internet Accounts…") {
                        openSettings("com.apple.Internet-Accounts-Settings.extension")
                    }
                    Button("Open Calendar") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                    }
                    Spacer()
                    IconButton("arrow.clockwise", "Refresh calendars") { model.refresh(for: workspace.schedule.week) }
                }
            }
            .padding(14)
            .background(Ink.paper, in: RoundedRectangle(cornerRadius: 8))
            if let error = model.error {
                Text(error).font(.callout).foregroundStyle(Ink.danger)
            }
            if model.allowed {
                Text("Show in Ztodo").font(.headline)
                if model.choices.isEmpty {
                    Text("No calendars found. Check that the account appears in Apple Calendar.")
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(model.choices) { calendar in
                                Toggle(isOn: Binding(get: { model.selected.contains(calendar.id) },
                                                     set: { model.select(calendar.id, enabled: $0, for: workspace.schedule.week) })) {
                                    HStack(spacing: 7) {
                                        Circle().fill(Color(cgColor: calendar.color)).frame(width: 8, height: 8)
                                        Text(calendar.name).lineLimit(1)
                                        Spacer()
                                        if !calendar.writable {
                                            Image(systemName: "lock").help("Read only")
                                        }
                                        Text(calendar.source).lineLimit(1).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }.padding(12)
                    }
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: 8))
                }
                Text("Events stay in Calendar. Ztodo adds an event only when you confirm a copy.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Calendar access").font(.headline)
                Text("Allow full access to display events from selected calendars and add a scheduled task or step when you choose.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.authorization == .denied || model.authorization == .restricted {
                    Button("Open Calendar Privacy Settings…") {
                        openSettings("com.apple.preference.security?Privacy_Calendars")
                    }
                } else {
                    Button("Allow Calendar Access…") {
                        Task { await model.request(for: workspace.schedule.week) }
                    }.buttonStyle(.borderedProminent).disabled(model.prompting)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .onAppear { model.refresh(for: workspace.schedule.week) }
    }

    private func openSettings(_ page: String) {
        if let url = URL(string: "x-apple.systempreferences:\(page)"), NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }
}

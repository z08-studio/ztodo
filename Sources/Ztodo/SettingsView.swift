import AuthenticationServices
import SwiftUI
import ZtodoCore

private extension SettingsPage {
    var title: String {
        switch self {
        case .general: "General"
        case .calendars: "Calendars"
        case .timer: "Timer"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Customize your workspace and task completion sound."
        case .calendars: "Choose which calendars appear in Today and This Week."
        case .timer: "Customize the countdown in Today and choose how to get alerts."
        }
    }

    var icon: (name: String, color: Color) {
        switch self {
        case .general: ("slider.horizontal.3", Ink.blue)
        case .calendars: ("calendar.badge.clock", Ink.danger)
        case .timer: ("timer", Ink.green)
        }
    }
}

struct SettingsView: View {
    @Bindable var workspace: Workspace
    @FocusState private var focusedPage: SettingsPage?
    private var surface = SurfacePreference()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)
                .accessibilityElement(children: .contain)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(workspace.settingsPage.title)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Text(workspace.settingsPage.subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Ink.muted)
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(Ink.paper)
                .accessibilityElement(children: .contain)
                Rule()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        content
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 13))
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                }
                .id(workspace.settingsPage)
            }
            .background(Ink.raised)
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .padding([.trailing, .bottom], 12)
        }
        .background(WorkspaceBackdrop())
        .foregroundStyle(Ink.text)
        .tint(Ink.blue)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BrandMark(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Settings").font(.system(size: 14, weight: .semibold))
                    Text(AppBrand.name).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
            }
            .padding(.leading, 6)
            .frame(height: 72)
            Text("Preferences")
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(Ink.muted)
                .padding(.leading, 8).padding(.top, 8).padding(.bottom, 7)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 3) {
                ForEach(SettingsPage.allCases, id: \.self) { page in
                    NavRow(title: page.title, icon: page.icon.name, tint: page.icon.color,
                           summary: page.subtitle, selected: page == workspace.settingsPage) {
                        workspace.settingsPage = page
                    }
                    .focused($focusedPage, equals: page)
                    .focusEffectDisabled()
                }
            }
            .onChange(of: workspace.settingsPage, initial: true) { _, page in
                focusedPage = page
            }
            .onMoveCommand { direction in
                guard direction == .up || direction == .down else { return }
                let pages = SettingsPage.allCases
                guard let index = pages.firstIndex(of: workspace.settingsPage) else { return }
                let next = index + (direction == .up ? -1 : 1)
                guard pages.indices.contains(next) else { return }
                workspace.settingsPage = pages[next]
            }
            Spacer()
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var content: some View {
        switch workspace.settingsPage {
        case .general: general
        case .calendars: CalendarSettings(workspace: workspace)
        case .timer: TimerSettings(model: workspace.timer)
        }
    }

    @ViewBuilder private var general: some View {
        SettingsGroup("Workspace") {
            LabeledContent("Appearance") {
                Picker("Appearance", selection: $workspace.appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if surface.available {
                Toggle("Translucent panels", isOn: surface.$enabled)
            } else {
                LabeledContent("Translucent panels", value: "Off in Accessibility")
            }
            LabeledContent("Week starts on") {
                Picker("Week starts on", selection: $workspace.firstWeekday) {
                    Text("Monday").tag(2)
                    Text("Sunday").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Toggle("Play a sound when completing a task", isOn: $workspace.taskCompletionSoundEnabled)
            Toggle("Pin above other windows", isOn: $workspace.floats)
            LabeledContent("Window size and position") {
                Button("Reset Window") { workspace.resetWindow() }
            }
        }
        SettingsGroup("Keyboard shortcuts") {
            shortcut("New task", keys: "⌘N")
            shortcut("New list", keys: "⇧⌘N")
            shortcut("Find in list", keys: "⌘F")
            shortcut("Today, This Week, Tasks", keys: "⌘1, ⌘2, ⌘3")
            shortcut("Reset window", keys: "⌥⌘0")
        }
    }

    private func shortcut(_ title: String, keys: String) -> some View {
        LabeledContent(title, value: keys)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(title)
            .accessibilityValue(keys)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Ink.secondary)
                .accessibilityAddTraits(.isHeader)
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            VStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
                    .overlay(alignment: .bottom) { Rule().allowsHitTesting(false) }
            }
            .labeledContentStyle(SettingsLabelStyle())
            .padding(.horizontal, 13)
            .background(Ink.paper, in: shape)
            .overlay { shape.strokeBorder(Ink.border.opacity(0.7)).allowsHitTesting(false) }
        }
    }
}

private struct SettingsLabelStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            configuration.content
        }
    }
}

extension WebAuthenticationSession {
    @MainActor func authenticateCalendar(_ url: URL, scheme: String) async throws -> URL {
        do {
            return try await authenticate(using: url, callbackURLScheme: scheme)
        } catch ASWebAuthenticationSessionError.canceledLogin {
            throw CancellationError()
        }
    }
}

private struct CalendarSettings: View {
    let workspace: Workspace
    private var model: Calendars { workspace.calendars }
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var setup: CalendarProvider?
    @State private var disconnect: CalendarAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup("Calendar accounts") {
                providerRow(.google)
                providerRow(.outlook)
            }
            .overlay(alignment: .topTrailing) {
                HStack {
                    if model.refreshing { ProgressView().controlSize(.small) }
                    if !model.accounts.isEmpty {
                        IconButton("arrow.clockwise", "Refresh calendars") { model.refresh(for: workspace.schedule.week) }
                    }
                }
                .offset(y: -4)
            }
            if let error = model.error {
                Text(error).foregroundStyle(Ink.danger).fixedSize(horizontal: false, vertical: true)
            } else if model.accounts.isEmpty {
                Text("Sign in to see meetings in Today and This Week. Calendar access starts as read-only.")
                    .foregroundStyle(Ink.muted)
            }
            if !model.accounts.isEmpty {
                SettingsGroup("Show in \(AppBrand.name)") {
                    ForEach(model.accounts) { account in
                        accountSection(account).padding(.vertical, 12)
                    }
                }
            }
            Label("Selected calendars refresh every five minutes. Only confirmed copies send a title and time to your calendar. Notes stay on this Mac.",
                  systemImage: "lock")
                .font(.callout).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { model.refresh(for: workspace.schedule.week, ifOlderThan: 30) }
        .sheet(item: $setup) { provider in
            ClientIDSettings(provider: provider, model: model)
        }
        .alert("Disconnect account?", isPresented: Binding(get: { disconnect != nil },
                                                           set: { if !$0 { disconnect = nil } }),
               presenting: disconnect) { account in
            Button("Cancel", role: .cancel) {}
            Button("Disconnect", role: .destructive) {
                Task { await model.disconnect(account, for: workspace.schedule.week) }
            }
        } message: { account in
            if account.provider == .google {
                Text("Remove \(account.name) from this Mac and revoke this app’s Google access? Other devices using this app may need to sign in again. Calendar events stay in Google.")
            } else {
                Text("Remove \(account.name) and its credentials from this Mac? Events stay in Outlook. You can revoke access separately in your Microsoft account.")
            }
        }
    }

    private func providerRow(_ provider: CalendarProvider) -> some View {
        let configured = model.clientIDs[provider] != nil
        let connected = model.accounts.contains { $0.provider == provider }
        return HStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(provider == .google ? Ink.green : Ink.blue)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(provider.title).fontWeight(.medium)
                if !configured {
                    Text("Set a client ID to enable sign-in.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.connecting == provider {
                ProgressView().controlSize(.small)
                Text("Signing in…").foregroundStyle(.secondary)
            } else if configured {
                if !connected {
                    IconButton("slider.horizontal.3", "Edit \(provider.title) sign-in settings") { setup = provider }
                }
                Button(connected ? "Add Account…" : "Sign In…") { signIn(.connect(provider)) }
            } else {
                Button("Set Up…") { setup = provider }
            }
        }
        .padding(.vertical, 12)
        .disabled(model.changingAccount)
    }

    private func signIn(_ authorization: CalendarAuthorization) {
        Task {
            await model.connect(authorization, for: workspace.schedule.week, authenticate: webSession.authenticateCalendar)
        }
    }

    private func accountSection(_ account: CalendarAccount) -> some View {
        let calendars = model.choices.filter { $0.account.id == account.id }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(account.name)
                    Text(account.provider.title + (account.canExport ? " · Can add events" : " · Read only"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.accountErrors[account.id] != nil {
                    Button("Sign In…") { signIn(.reconnect(account)) }.controlSize(.small)
                }
                if model.disconnecting == account.id {
                    ProgressView().controlSize(.small)
                    Text("Disconnecting…").foregroundStyle(.secondary)
                } else {
                    Button("Disconnect…") { disconnect = account }.controlSize(.small)
                }
            }.disabled(model.changingAccount)
            if let message = model.accountErrors[account.id] {
                Text(message).font(.callout).foregroundStyle(Ink.danger).fixedSize(horizontal: false, vertical: true)
            } else if calendars.isEmpty && !model.refreshing {
                Text("No calendars found.").foregroundStyle(.secondary)
            }
            ForEach(calendars) { calendar in
                Toggle(isOn: Binding(get: { model.selected.contains(calendar.id) },
                                     set: { model.select(calendar.id, enabled: $0, for: workspace.schedule.week) })) {
                    HStack(spacing: 7) {
                        Circle().fill(Color(cgColor: calendar.color)).frame(width: 8, height: 8)
                        Text(calendar.name).lineLimit(1)
                        Spacer()
                        if !calendar.writable {
                            Image(systemName: "lock")
                                .actionHint("Read-only calendar · You can view events but can’t add them")
                                .accessibilityLabel("Read-only calendar")
                        }
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
    }
}

private struct ClientIDSettings: View {
    let provider: CalendarProvider
    let model: Calendars
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    private var clientID: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set up \(provider.title)").font(.title3.bold())
            if provider == .google {
                Text("Enable the Google Calendar API and create an iOS OAuth client for this bundle ID.")
                Link("Open Google Cloud", destination: URL(string: "https://console.cloud.google.com/auth/clients")!)
            } else {
                Text("Register an iOS/macOS app in Microsoft Entra for personal and work accounts. Use delegated Calendars.ReadBasic for viewing and Calendars.ReadWrite for optional exports.")
                Link("Open Microsoft Entra", destination: URL(string: "https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade")!)
            }
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Bundle ID", value: "studio.z08.ztodo")
                if provider == .outlook {
                    LabeledContent("Redirect URI", value: "msauth.studio.z08.ztodo://auth")
                }
            }.textSelection(.enabled).font(.callout)
            VStack(alignment: .leading, spacing: 5) {
                Text(provider == .google ? "OAuth client ID" : "Application (client) ID").fontWeight(.medium)
                TextField(provider == .google ? "…apps.googleusercontent.com" : "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
                          text: $value)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                if !clientID.isEmpty && !provider.accepts(clientID) {
                    Text("Check the format of the client ID.").foregroundStyle(Ink.danger).font(.caption)
                }
                Text("Use only the public client ID. Never paste a client secret.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.configure(provider, clientID: clientID)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!provider.accepts(clientID))
            }
        }
        .onAppear { value = model.clientIDs[provider] ?? "" }
        .padding(20).frame(width: 420)
    }
}

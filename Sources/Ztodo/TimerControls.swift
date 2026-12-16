import SwiftUI

struct TimerInputField: View {
    static let helpText = "Type 25 for a new 25-minute timer or +5 to extend this one, then press Return."

    let model: CountdownModel
    @Binding var input: String
    @FocusState.Binding var focused: Bool
    let width: CGFloat
    let submit: () -> Void
    let cancel: () -> Void

    private var prompt: String {
        if focused { return width >= 200 ? "25 to set, +5 to add" : "25 or +5" }
        if model.active { return width >= 156 ? "New timer or +5" : "25 or +5" }
        return width >= 156 ? "Enter minutes" : "Minutes"
    }

    private var actionTitle: String {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("+") { return "Add" }
        if model.active { return "New" }
        return model.preferences.startOnEntry ? "Start" : "Set"
    }

    var body: some View {
        HStack(spacing: 5) {
            if width >= 160 {
                Image(systemName: "timer")
                    .foregroundStyle(focused ? Ink.blue : Ink.muted)
                    .accessibilityHidden(true)
                    .onTapGesture { focused = true }
            }
            TextField("Set or add minutes", text: $input, prompt: Text(prompt).foregroundColor(Ink.muted))
                .textFieldStyle(.plain)
                .focused($focused)
                .onExitCommand(perform: cancel)
                .onSubmit(submit)
            if input.isEmpty && focused {
                Button(action: cancel) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.muted)
                        .frame(width: 20, height: 24).contentShape(Rectangle())
                }
                .accessibilityLabel("Cancel time entry")
            } else if !input.isEmpty {
                Button(action: submit) {
                    HStack(spacing: 4) {
                        Text(actionTitle)
                        if width >= 155 { Image(systemName: "return") }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Ink.blue)
                    .padding(.horizontal, 7).frame(height: 21)
                    .background(Ink.soft, in: Capsule())
                }
                .fixedSize()
                .accessibilityHint(Self.helpText)
            } else if width >= 145 {
                Image(systemName: "return")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.muted)
                    .frame(width: 20).accessibilityHidden(true)
                    .onTapGesture { focused = true }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .help(Self.helpText)
    }
}

struct TimerSettings: View {
    @Bindable var model: CountdownModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsGroup("Countdown") {
                Toggle("Start when a time is entered", isOn: $model.preferences.startOnEntry)
                Toggle("Remember countdown when quitting", isOn: $model.preferences.remember)
                Toggle("Keep Mac awake during countdown", isOn: $model.preferences.preventSleep)
            }
            Text("In Today, click the countdown to enter a time. \(TimerInputField.helpText)")
                .font(.system(size: 12)).foregroundStyle(Ink.muted)
        }
        SettingsGroup("Display") {
            Toggle("Show remaining time in menu bar", isOn: $model.preferences.showMenuBar)
            Toggle("Show remaining time on Dock icon", isOn: $model.preferences.showDock)
        }
        SettingsGroup("When time is up") {
            Picker("Sound", selection: $model.preferences.sound) {
                Text("None").tag("")
                ForEach(["Glass", "Hero", "Ping", "Pop", "Submarine"], id: \.self) { Text($0).tag($0) }
            }
            if !model.preferences.sound.isEmpty {
                slider("Volume", value: $model.preferences.volume, range: 0...1)
                Toggle("Repeat sound until dismissed", isOn: $model.preferences.loop)
            }
            Toggle("Bounce Dock icon", isOn: $model.preferences.bounce)
            Toggle("Show a macOS notification", isOn: $model.preferences.notify)
            if let error = model.notificationError {
                Text(error).font(.callout).foregroundStyle(Ink.danger)
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        let percent = value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))
        return LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: value, in: range) { Text(title) }
                    .labelsHidden()
                    .accessibilityValue(percent)
                    .frame(maxWidth: 182)
                Text(percent)
                    .monospacedDigit()
                    .foregroundStyle(Ink.muted)
                    .frame(width: 42, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

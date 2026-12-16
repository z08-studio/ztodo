import SwiftUI

struct TimerInputField: View {
    static let examples = "50 mins or +5mins"
    static let helpText = "Type 50 mins to set the timer or +5mins to add time, then press Return."

    let model: CountdownModel
    @Binding var input: String
    @Binding var invalid: Bool
    @FocusState.Binding var focused: Bool
    var compact = false

    var body: some View {
        TextField(compact ? "50 mins" : Self.examples, text: $input)
            .textFieldStyle(.plain)
            .focused($focused)
            .accessibilityLabel("Set or add minutes")
            .help(Self.helpText)
            .onChange(of: input) { _, _ in invalid = false }
            .onExitCommand {
                clear()
                focused = false
            }
            .onSubmit {
                guard !input.isEmpty else { return }
                guard model.submit(input) else {
                    invalid = true
                    focused = true
                    return
                }
                clear()
                focused = false
            }
    }

    private func clear() {
        input = ""
        invalid = false
    }
}

struct TimerPresets: View {
    let model: CountdownModel
    let onSelect: () -> Void

    var body: some View {
        let history = model.durations
        if !history.suggested.isEmpty {
            Section("Your times") { choices(history.suggested) }
        }
        Section("Presets") { choices(history.otherPresets) }
        if model.active && !model.finished {
            Divider()
            Button("Add 5 Minutes") { model.addFiveMinutes() }
                .disabled(!model.canAddFiveMinutes)
        }
    }

    private func choices(_ values: [Int]) -> some View {
        ForEach(values, id: \.self) { seconds in
            Button(TimerDurations.spoken(seconds)) {
                model.chooseDuration(seconds)
                onSelect()
            }
        }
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

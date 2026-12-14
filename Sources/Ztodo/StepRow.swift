import SwiftUI
import ZtodoCore

struct StepRow: View {
    let workspace: Workspace
    @Binding var item: Todo
    @Binding var step: Step
    @State private var notesVisible = false
    @State private var showTime = false
    @State private var confirmDelete = false
    @FocusState private var notesFocused: Bool

    private var index: Int? { item.steps.firstIndex { $0.id == step.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                CheckButton(done: step.isDone, title: step.title, small: true) {
                    step.isDone.toggle()
                    workspace.checkVisibility(item.id)
                }
                TitleEditor(title: $step.title, placeholder: "Step name")
                    .strikethrough(step.isDone)
                    .foregroundStyle(step.isDone ? Ink.muted : Ink.text)
                    .padding(.leading, 2)
                IconButton("note.text", "Step notes", color: notesVisible || !step.notes.isEmpty ? Ink.blue : Ink.muted) {
                    notesVisible.toggle()
                    notesFocused = notesVisible
                }
                IconButton(step.time == nil ? "clock" : "clock.fill", "Set execution time",
                           color: step.time == nil ? Ink.muted : Ink.blue) { showTime = true }
                    .popover(isPresented: $showTime) {
                        StepTimePicker(schedule: workspace.schedule, day: item.day, time: step.time) {
                            step.time = $0
                            workspace.checkVisibility(item.id)
                        }
                    }
                options
            }
            if let date = step.time {
                HStack(spacing: 5) {
                    Button { showTime = true } label: {
                        Label(workspace.timeLabel(date), systemImage: "clock")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.blue)
                    }
                    .buttonStyle(.plain)
                    CalendarButton(workspace: workspace, title: step.title, date: date, allDay: false)
                }
                .padding(.leading, 25)
            }
            if notesVisible {
                TextField("Add step notes", text: $step.notes, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .lineLimit(1...10)
                    .focused($notesFocused)
                    .padding(7)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).stroke(Ink.border) }
                    .padding(.leading, 25)
                    .accessibilityLabel("Step notes")
            }
        }
        .padding(.vertical, 3)
        .alert("Delete this step?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Step", role: .destructive) {
                item.steps.removeAll { $0.id == step.id }
                workspace.checkVisibility(item.id)
            }
        } message: { Text(step.title) }
        .onAppear { notesVisible = !step.notes.isEmpty }
    }

    private var options: some View {
        Menu {
            if let index {
                Button("Move Up") { item.moveStep(step.id, to: index - 1) }.disabled(index == 0)
                Button("Move Down") { item.moveStep(step.id, to: index + 1) }.disabled(index == item.steps.count - 1)
                Divider()
            }
            Button("Delete Step…", role: .destructive) { confirmDelete = true }
        } label: {
            Image(systemName: "ellipsis").frame(width: 20, height: 20)
        }
        .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize().help("Step options")
    }
}

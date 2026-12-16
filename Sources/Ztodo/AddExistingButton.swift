import SwiftUI

struct AddExistingButton: View {
    let workspace: Workspace
    let width: CGFloat

    var body: some View {
        let showTitle = width >= 450
        let showing = workspace.showingTaskLibrary
        Button(action: workspace.toggleTaskLibrary) {
            HStack(spacing: 5) {
                Image(systemName: "tray.and.arrow.down")
                if showTitle { Text("From Tasks") }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(showing ? Ink.paper : Ink.blue)
            .padding(.horizontal, showTitle ? 11 : 0)
            .frame(minWidth: 30, minHeight: 32)
            .background(showing ? Ink.blue : Ink.soft, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize()
        .actionHint(showing ? "Close From Tasks (Esc)" : "Open the task library to add tasks or steps")
        .accessibilityLabel("From Tasks")
        .accessibilityAddTraits(showing ? .isSelected : [])
    }
}

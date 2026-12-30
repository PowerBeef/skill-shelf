import SwiftUI

struct EditorSheet: View {
    @Environment(ShelfModel.self) private var model
    @Bindable var draft: Draft
    @State private var failure: String?
    @State private var isConfirmingDiscard = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(draft.file.path).font(.system(.title2, design: .serif, weight: .semibold))
                Text(draft.skill.id).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(20)
            TextEditor(text: $draft.text)
                .font(.body.monospaced())
                .lineSpacing(3)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.background)
                .overlay(alignment: .top) { Divider() }
                .overlay(alignment: .bottom) { Divider() }
                .accessibilityLabel("Text of \(draft.file.path)")
            HStack(spacing: 12) {
                if let message = failure ?? draft.warning {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.primary, .orange)
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    if draft.hasChanges { isConfirmingDiscard = true } else { model.draft = nil }
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s")
                    .disabled(!draft.hasChanges)
            }
            .padding(16)
        }
        .frame(minWidth: 640, idealWidth: 820, minHeight: 440, idealHeight: 620)
        .interactiveDismissDisabled(draft.hasChanges)
        // The app asks about unsaved changes itself when it quits.
        .presentationPreventsAppTermination(false)
        .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard) {
            Button("Discard Changes", role: .destructive) { model.draft = nil }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private func save() {
        Task {
            do { try await model.save(draft) } catch { failure = error.localizedDescription }
        }
    }
}

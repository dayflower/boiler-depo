import SwiftUI

@main
struct BoilerDepoApp: App {
    @State private var model = LibraryModel()
    @AppStorage("appleSiliconOnly") private var appleSiliconOnly = true

    var body: some Scene {
        Window("BoilerDepo", id: "library") {
            LibraryView(model: model)
        }
        .defaultSize(width: 860, height: 600)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Find") { focusSearchField() }
                    .keyboardShortcut("f")
            }
            CommandGroup(after: .toolbar) {
                Button("Reload Library") { Task { await model.reload() } }
                    .keyboardShortcut("r")
                Toggle("Apple Silicon Only", isOn: $appleSiliconOnly)
                    .keyboardShortcut("a", modifiers: [.command, .shift])
            }
        }
    }

    /// `searchable(isPresented:)` stays true after focus leaves the field, so it cannot focus
    /// the field a second time.
    private func focusSearchField() {
        NSApp.windows.lazy
            .compactMap { $0.toolbar?.items.lazy.compactMap { $0 as? NSSearchToolbarItem }.first }
            .first?.beginSearchInteraction()
    }
}

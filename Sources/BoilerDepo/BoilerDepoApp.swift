import SwiftUI

@main
struct BoilerDepoApp: App {
    @State private var model = LibraryModel()

    var body: some Scene {
        Window("BoilerDepo", id: "library") {
            LibraryView(model: model)
        }
        .defaultSize(width: 860, height: 600)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Reload Library") { Task { await model.reload() } }
                    .keyboardShortcut("r")
            }
        }
    }
}

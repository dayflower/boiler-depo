import BoilerDepoCore
import SwiftUI

struct LibraryView: View {
    @Bindable var model: LibraryModel
    @AppStorage("appleSiliconOnly") private var appleSiliconOnly = true
    @State private var searchText = ""

    private var visibleGames: [Game] {
        model.games.filter { game in
            (!appleSiliconOnly || model.bundle(for: game)?.isLaunchable == true)
                && game.matches(searchText)
        }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20, alignment: .top)],
                alignment: .leading, spacing: 24
            ) {
                ForEach(visibleGames) { GameCell(game: $0, model: model) }
            }
            .padding(20)
        }
        .overlay { emptyState }
        .frame(minWidth: 480, minHeight: 360)
        .searchable(text: $searchText, prompt: "Search games")
        .toolbar {
            Toggle("Apple Silicon Only", isOn: $appleSiliconOnly)
                .toggleStyle(.checkbox)
                .fixedSize()
                .padding(.horizontal, 8)
            Button("Reload", systemImage: "arrow.clockwise") { Task { await model.reload() } }
                .disabled(model.isLoading)
        }
        .task { await model.reload() }
        .alert(
            model.alert?.title ?? "",
            isPresented: Binding(
                get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })
        ) {
        } message: {
            Text(model.alert?.message ?? "")
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let error = model.loadError {
            ContentUnavailableView(
                "Steam Library Not Found", systemImage: "exclamationmark.triangle",
                description: Text(error))
        } else if model.isLoading && model.games.isEmpty {
            ProgressView()
        } else if model.games.isEmpty {
            ContentUnavailableView(
                "No Installed Games", systemImage: "gamecontroller",
                description: Text("Install games with Steam, then reload."))
        } else if visibleGames.isEmpty {
            if searchText.isEmpty {
                ContentUnavailableView(
                    "No Apple Silicon Games", systemImage: "cpu",
                    description: Text("Turn off Apple Silicon Only to see all installed games."))
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

private struct GameCell: View {
    let game: Game
    let model: LibraryModel

    private var bundle: AppBundle? { model.bundle(for: game) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await model.launch(game) }
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    cover
                    Text(game.displayName).font(.headline).lineLimit(2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canLaunch(game))
            // Outside the button, so warnings stay readable when it is disabled.
            status
        }
        .contentShape(Rectangle())
        .help(helpText)
        .contextMenu { menu }
    }

    private var cover: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                if let artwork = game.artwork, let image = NSImage(contentsOf: artwork) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if let bundle {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: bundle.url.path))
                        .resizable().scaledToFit().padding(24)
                } else {
                    Image(systemName: "gamecontroller").font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.launchingIDs.contains(game.appID) {
                    ProgressView().padding().background(.regularMaterial, in: .circle)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let bundle, bundle.supportsAppleSilicon || bundle.supportsIntel {
                HStack(spacing: 4) {
                    if bundle.supportsAppleSilicon { Tag(text: "Apple Silicon", color: .green) }
                    if bundle.supportsIntel { Tag(text: "Intel", color: .blue) }
                }
            }
            if let warning {
                Label(warning.text, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var warning: (text: String, detail: String)? {
        guard game.isFullyInstalled else {
            return ("Not fully installed", "Finish the installation in Steam, then reload.")
        }
        guard let bundle else {
            return ("No app found", "The install folder contains no .app bundle.")
        }
        switch bundle.issue {
        case .damaged:
            return ("Damaged app", "Info.plist or the executable is missing.")
        case .notMachO:
            return (
                "Script or unknown format",
                "The supported architectures could not be determined. It may not run."
            )
        case .librariesWithoutARM64(let names):
            return (
                "Intel-only libraries",
                "It may not run. No Apple Silicon version of: " + names.joined(separator: ", ")
            )
        case nil:
            return nil
        }
    }

    private var helpText: String {
        if let warning { return warning.detail }
        return bundle?.isLaunchable == true
            ? "Launch \(game.displayName)" : "This game requires an Intel Mac or Rosetta."
    }

    @ViewBuilder private var menu: some View {
        Button("Launch") { Task { await model.launch(game) } }
            .disabled(!model.canLaunch(game))
        if game.bundles.count > 1 {
            Picker(
                "App to Launch",
                selection: Binding(
                    get: { bundle?.id },
                    set: { id in
                        if let choice = game.bundles.first(where: { $0.id == id }) {
                            model.select(choice, for: game)
                        }
                    })
            ) {
                ForEach(game.bundles) { Text($0.relativePath).tag(Optional($0.id)) }
            }
        }
        Divider()
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([bundle?.url ?? game.installDirectory])
        }
    }
}

private struct Tag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: .capsule)
    }
}

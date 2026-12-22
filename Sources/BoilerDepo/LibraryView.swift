import BoilerDepoCore
import SwiftUI

struct LibraryView: View {
    @Bindable var model: LibraryModel
    @AppStorage("appleSiliconOnly") private var appleSiliconOnly = true
    @State private var searchText = ""
    @State private var gamepad = GamepadInput()
    @State private var selectedID: Game.ID?
    @State private var columnCount = 1
    /// The game whose action panel is open.
    @State private var actionsGameID: Game.ID?
    @State private var actionIndex = 0
    @FocusState private var isGridFocused: Bool

    private nonisolated static let columnWidth = 162.0
    private nonisolated static let columnSpacing = 8.0

    private var visibleGames: [Game] {
        model.games.filter { game in
            (!appleSiliconOnly || model.bundle(for: game)?.isLaunchable == true)
                && game.matches(searchText)
        }
    }

    /// Falls back to the first game when the chosen one is filtered out or uninstalled.
    private var selectedGame: Game? {
        visibleGames.first { $0.id == selectedID } ?? visibleGames.first
    }

    private var actionsGame: Game? {
        visibleGames.first { $0.id == actionsGameID }
    }

    var body: some View {
        grid
            .overlay { emptyState }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let selectedGame { statusBar(for: selectedGame) }
            }
            .overlay {
                if let alert = model.alert {
                    ActionPanel(
                        title: alert.title, message: alert.message,
                        actions: [PanelAction(id: "ok", title: "OK") { model.alert = nil }],
                        selection: 0, perform: perform, dismiss: { model.alert = nil })
                } else if let actionsGame {
                    ActionPanel(
                        title: actionsGame.displayName, actions: actions(for: actionsGame),
                        selection: actionIndex, perform: perform, dismiss: { actionsGameID = nil })
                }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($isGridFocused)
            .onKeyPress(phases: [.down, .repeat], action: handleKey)
            .frame(minWidth: 480, minHeight: 360)
            .searchable(text: $searchText, prompt: "Search games")
            .onSubmit(of: .search) { isGridFocused = true }
            .toolbar {
                Toggle("Apple Silicon Only", isOn: $appleSiliconOnly)
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .padding(.horizontal, 8)
                Button("Reload", systemImage: "arrow.clockwise") { Task { await model.reload() } }
                    .disabled(model.isLoading)
            }
            .task {
                isGridFocused = true
                await model.reload()
            }
            .task {
                await gamepad.run { command in
                    isGridFocused = true
                    handle(command)
                }
            }
            .onChange(of: model.alert != nil) { _, isPresented in
                guard isPresented else { return }
                actionsGameID = nil
                isGridFocused = true
            }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    // A fixed count instead of adaptive columns, because moving up and down
                    // needs to know it.
                    columns: Array(
                        repeating: GridItem(
                            .flexible(minimum: Self.columnWidth, maximum: 202),
                            spacing: Self.columnSpacing, alignment: .top),
                        count: columnCount),
                    alignment: .leading, spacing: 12
                ) {
                    ForEach(visibleGames) { game in
                        GameCell(
                            game: game, model: model, isSelected: game.id == selectedGame?.id,
                            isFocused: isGridFocused
                        ) {
                            selectedID = game.id
                            isGridFocused = true
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Int.self) { geometry in
                    GridNavigation.columnCount(
                        width: geometry.size.width, minimum: Self.columnWidth,
                        spacing: Self.columnSpacing)
                } action: {
                    columnCount = $0
                }
                .padding(14)
            }
            .onChange(of: selectedID) { _, id in
                // Not animated: a move during the animation would scroll to a wrong offset.
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func statusBar(for game: Game) -> some View {
        HStack(spacing: 12) {
            Text(model.detail(for: game)).lineLimit(2).foregroundStyle(.secondary)
            Spacer()
            if let symbols = gamepad.symbols {
                HStack(spacing: 12) {
                    if actionsGame == nil && model.alert == nil {
                        Label("Launch", systemImage: symbols.activate)
                        Label("Actions", systemImage: symbols.menu)
                        Label("Filter", systemImage: symbols.toggleFilter)
                    } else {
                        Label("Select", systemImage: symbols.activate)
                        Label("Close", systemImage: symbols.back)
                    }
                }
                .labelStyle(.titleAndIcon)
                .fixedSize()
            }
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else {
            return .ignored
        }
        let command: InputCommand
        switch press.key {
        case .upArrow: command = .move(.up)
        case .downArrow: command = .move(.down)
        case .leftArrow: command = .move(.left)
        case .rightArrow: command = .move(.right)
        case .return: command = .activate
        case .space: command = .menu
        case .escape where actionsGame != nil || model.alert != nil: command = .back
        default: return .ignored
        }
        // Only movement repeats while a key is held.
        if press.phase == .repeat {
            guard case .move = command else { return .handled }
        }
        handle(command)
        return .handled
    }

    private func handle(_ command: InputCommand) {
        if model.alert != nil {
            if command == .activate || command == .back { model.alert = nil }
            return
        }
        if let actionsGame {
            handle(command, in: actions(for: actionsGame))
            return
        }
        switch command {
        case .move(let direction):
            let games = visibleGames
            guard let index = games.firstIndex(where: { $0.id == selectedGame?.id }) else { return }
            let destination = GridNavigation.destination(
                from: index, direction: direction, columns: columnCount, count: games.count)
            selectedID = games[destination].id
        case .activate:
            if let selectedGame { Task { await model.launch(selectedGame) } }
        case .menu:
            actionIndex = 0
            actionsGameID = selectedGame?.id
        case .toggleFilter:
            appleSiliconOnly.toggle()
        case .back:
            break
        }
    }

    private func handle(_ command: InputCommand, in actions: [PanelAction]) {
        switch command {
        case .move(.up): actionIndex = max(actionIndex - 1, 0)
        case .move(.down): actionIndex = min(actionIndex + 1, actions.count - 1)
        case .activate:
            if actions.indices.contains(actionIndex) { perform(actions[actionIndex]) }
        case .back, .menu: actionsGameID = nil
        case .move, .toggleFilter: break
        }
    }

    private func perform(_ action: PanelAction) {
        guard action.isEnabled else { return }
        actionsGameID = nil
        action.perform()
    }

    private func actions(for game: Game) -> [PanelAction] {
        var actions = [
            PanelAction(id: "launch", title: "Launch", isEnabled: model.canLaunch(game)) {
                Task { await model.launch(game) }
            }
        ]
        if game.bundles.count > 1 {
            let selected = model.bundle(for: game)?.id
            actions += game.bundles.map { bundle in
                PanelAction(
                    id: "bundle:" + bundle.id, title: "Use " + bundle.relativePath,
                    isChecked: bundle.id == selected
                ) {
                    model.select(bundle, for: game)
                }
            }
        }
        actions.append(
            PanelAction(id: "finder", title: "Show in Finder") { model.showInFinder(game) })
        actions.append(
            PanelAction(id: "reload", title: "Reload Library", isEnabled: !model.isLoading) {
                Task { await model.reload() }
            })
        return actions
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
    let isSelected: Bool
    let isFocused: Bool
    let onSelect: () -> Void

    private var bundle: AppBundle? { model.bundle(for: game) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                onSelect()
                Task { await model.launch(game) }
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    cover
                    Text(game.displayName).font(.headline).lineLimit(2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The grid handles the keyboard, so the buttons must not take focus from it.
            .focusable(false)
            .disabled(!model.canLaunch(game))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            // Outside the button, so warnings stay readable when it is disabled.
            status
        }
        // Leaves room for the selection border when the cell is scrolled to an edge.
        .padding(6)
        .contentShape(Rectangle())
        .help(model.detail(for: game))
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
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(isFocused ? Color.accentColor : .secondary, lineWidth: 3)
                        .padding(-5)
                }
            }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let bundle, bundle.supportsAppleSilicon || bundle.supportsIntel {
                HStack(spacing: 4) {
                    if bundle.supportsAppleSilicon { Tag(text: "Apple Silicon", color: .green) }
                    if bundle.supportsIntel { Tag(text: "Intel", color: .blue) }
                }
            }
            if let warning = model.warning(for: game) {
                Label(warning.text, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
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
            model.showInFinder(game)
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

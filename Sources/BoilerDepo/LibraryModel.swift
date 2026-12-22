import AppKit
import BoilerDepoCore
import Observation

@MainActor @Observable
final class LibraryModel {
    struct Alert {
        let title: String
        let message: String
    }

    private static let overridesKey = "bundleOverrides"

    private(set) var games: [Game] = []
    private(set) var loadError: String?
    private(set) var isLoading = false
    private(set) var launchingIDs: Set<Int> = []
    var alert: Alert?

    /// Bundle paths chosen by the user, keyed by app ID.
    private var overrides =
        UserDefaults.standard.dictionary(forKey: overridesKey) as? [String: String] ?? [:]

    func reload() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            games = try await Task.detached { try SteamLibrary().scan() }.value
            loadError = nil
        } catch {
            games = []
            loadError = error.localizedDescription
        }
    }

    func bundle(for game: Game) -> AppBundle? {
        game.selectedBundle(preferredPath: overrides[String(game.appID)])
    }

    func select(_ bundle: AppBundle, for game: Game) {
        overrides[String(game.appID)] = bundle.relativePath
        UserDefaults.standard.set(overrides, forKey: Self.overridesKey)
    }

    func warning(for game: Game) -> (text: String, detail: String)? {
        guard game.isFullyInstalled else {
            return ("Not fully installed", "Finish the installation in Steam, then reload.")
        }
        guard let bundle = bundle(for: game) else {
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

    /// Explains the game's warning, or what launching it needs.
    func detail(for game: Game) -> String {
        if let warning = warning(for: game) { return warning.detail }
        return bundle(for: game)?.isLaunchable == true
            ? "Launch \(game.displayName)" : "This game requires an Intel Mac or Rosetta."
    }

    func showInFinder(_ game: Game) {
        NSWorkspace.shared.activateFileViewerSelecting([
            bundle(for: game)?.url ?? game.installDirectory
        ])
    }

    func canLaunch(_ game: Game) -> Bool {
        game.isFullyInstalled && bundle(for: game)?.isLaunchable == true
            && !launchingIDs.contains(game.appID)
    }

    func launch(_ game: Game) async {
        guard canLaunch(game), let bundle = bundle(for: game) else { return }
        launchingIDs.insert(game.appID)
        let requestDate = Date.now
        let application: NSRunningApplication
        do {
            application = try await GameLauncher.launch(bundle, appID: game.appID)
            launchingIDs.remove(game.appID)
        } catch {
            launchingIDs.remove(game.appID)
            alert = Alert(
                title: "Could not launch \(game.displayName)", message: error.localizedDescription)
            return
        }

        // Games that need the Steam client usually quit within a few seconds. Compare with the
        // launch time instead of counting checks: the game may have been running already, and
        // macOS can delay the checks while this app is in the background. Games that do not use
        // AppKit have no launch date, and opening them may not return until they quit.
        let deadline = (application.launchDate ?? requestDate).addingTimeInterval(3)
        while Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(250))
            guard Date.now < deadline else { return }
            if application.isTerminated {
                alert = Alert(
                    title: "\(game.displayName) quit right after launch",
                    message: "It may need the Steam client. Start Steam, sign in, and try again.")
                return
            }
        }
    }
}

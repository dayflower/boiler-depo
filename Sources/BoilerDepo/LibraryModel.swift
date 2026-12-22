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

    func canLaunch(_ game: Game) -> Bool {
        game.isFullyInstalled && bundle(for: game)?.isLaunchable == true
            && !launchingIDs.contains(game.appID)
    }

    func launch(_ game: Game) async {
        guard canLaunch(game), let bundle = bundle(for: game) else { return }
        launchingIDs.insert(game.appID)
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

        // Games that need the Steam client usually quit within a few seconds.
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(500))
            if application.isTerminated {
                alert = Alert(
                    title: "\(game.displayName) quit right after launch",
                    message: "It may need the Steam client. Start Steam, sign in, and try again.")
                return
            }
        }
    }
}

import AppKit
import BoilerDepoCore

@MainActor
enum GameLauncher {
    /// Launches a bundle directly, or brings it to the front if it is already running.
    static func launch(_ bundle: AppBundle, appID: Int) async throws -> NSRunningApplication {
        let url = bundle.url.resolvingSymlinksInPath()
        if let running = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleURL?.resolvingSymlinksInPath() == url
        }) {
            running.activate()
            return running
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.architecture = CPU_TYPE_ARM64
        // Tools shipped with a game can share its bundle identifier. Without this,
        // macOS may activate a running tool instead of starting the game.
        configuration.createsNewApplicationInstance = true
        // These are the variables Steam itself sets, so the game can identify itself.
        configuration.environment = [
            "SteamAppId": String(appID),
            "SteamGameId": String(appID),
        ]
        return try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

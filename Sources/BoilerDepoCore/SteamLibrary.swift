import Foundation

public struct Game: Identifiable, Equatable, Sendable {
    public let appID: Int
    /// The name in the install manifest, normally English.
    public let name: String
    /// The name in the user's language, if Steam has one.
    public let localizedName: String?
    public let installDirectory: URL
    public let isFullyInstalled: Bool
    public let artwork: URL?
    /// Candidate bundles, most likely main app first.
    public let bundles: [AppBundle]

    public var id: Int { appID }
    public var displayName: String { localizedName ?? name }

    /// Matches either name, so games can be found in English as well.
    public func matches(_ query: String) -> Bool {
        query.isEmpty || displayName.localizedStandardContains(query)
            || name.localizedStandardContains(query)
    }

    /// The bundle to launch: the user's choice if it still exists, otherwise the best guess.
    public func selectedBundle(preferredPath: String?) -> AppBundle? {
        bundles.first { $0.relativePath == preferredPath } ?? bundles.first
    }
}

public struct SteamLibrary: Sendable {
    public let root: URL
    /// Steam's name for the user's language, such as `japanese`.
    public let language: String

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Steam")
    }

    public init(root: URL = Self.defaultRoot, language: String = Self.currentLanguage) {
        self.root = root
        self.language = language
    }

    public static var currentLanguage: String {
        steamLanguage(for: Locale.preferredLanguages.first ?? "en")
    }

    static func steamLanguage(for identifier: String) -> String {
        let language = Locale.Language(identifier: identifier)
        let code = language.languageCode?.identifier ?? "en"
        // Steam's names mostly match the English language names, with these exceptions.
        switch code {
        case "ko": return "koreana"
        case "zh": return language.script == .hanTraditional ? "tchinese" : "schinese"
        case "pt" where language.region == .brazil: return "brazilian"
        case "nb", "nn": return "norwegian"
        default:
            return Locale(identifier: "en").localizedString(forLanguageCode: code)?.lowercased()
                ?? "english"
        }
    }

    public func scan() throws -> [Game] {
        let steamApps = root.appendingPathComponent("steamapps")
        // Report a missing or unreadable main library instead of showing an empty list.
        _ = try FileManager.default.contentsOfDirectory(atPath: steamApps.path)

        var installs: [Int: Manifest] = [:]
        for folder in libraryFolders() {
            for file in manifestFiles(in: folder) {
                guard let manifest = manifest(from: file, steamApps: folder) else { continue }
                if installs[manifest.appID] == nil { installs[manifest.appID] = manifest }
            }
        }
        let details = AppInfoCache.load(
            from: root.appendingPathComponent("appcache/appinfo"), appIDs: Set(installs.keys))
        return installs.values
            .map { game(from: $0, info: details[$0.appID] ?? AppInfo()) }
            .sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
    }

    /// The `steamapps` directories of all libraries, including those on other volumes.
    func libraryFolders() -> [URL] {
        let main = root.appendingPathComponent("steamapps")
        let index = try? VDFParser.parse(
            contentsOf: main.appendingPathComponent("libraryfolders.vdf"))
        let paths =
            index?["libraryfolders"]?.entries.compactMap { entry -> String? in
                guard Int(entry.key) != nil else { return nil }
                // Older clients store the path directly as the value.
                return entry.value["path"]?.stringValue ?? entry.value.stringValue
            } ?? []

        var seen: Set<String> = []
        return ([main] + paths.map { URL(fileURLWithPath: $0).appendingPathComponent("steamapps") })
            .filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
    }

    private struct Manifest {
        let appID: Int
        let name: String
        let installDirectory: URL
        let isFullyInstalled: Bool
    }

    private func manifestFiles(in steamApps: URL) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: steamApps, includingPropertiesForKeys: nil)
        return (files ?? []).filter {
            $0.lastPathComponent.hasPrefix("appmanifest_") && $0.pathExtension == "acf"
        }
    }

    private func manifest(from file: URL, steamApps: URL) -> Manifest? {
        guard let state = try? VDFParser.parse(contentsOf: file)["AppState"],
            let appID = state["appid"]?.stringValue.flatMap(Int.init),
            let installDir = state["installdir"]?.stringValue,
            !installDir.isEmpty, !installDir.split(separator: "/").contains("..")
        else { return nil }

        let flags = state["StateFlags"]?.stringValue.flatMap(Int.init) ?? 0
        return Manifest(
            appID: appID,
            name: state["name"]?.stringValue ?? installDir,
            installDirectory: steamApps.appendingPathComponent("common")
                .appendingPathComponent(installDir),
            isFullyInstalled: flags & 4 != 0)
    }

    private func game(from manifest: Manifest, info: AppInfo) -> Game {
        Game(
            appID: manifest.appID,
            name: manifest.name,
            localizedName: info.localizedNames[language],
            installDirectory: manifest.installDirectory,
            isFullyInstalled: manifest.isFullyInstalled,
            artwork: artwork(for: manifest.appID),
            bundles: AppBundleFinder.find(
                in: manifest.installDirectory, gameName: manifest.name,
                steamPaths: info.macBundlePaths))
    }

    private func artwork(for appID: Int) -> URL? {
        let directory = root.appendingPathComponent("appcache/librarycache/\(appID)")
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: nil)
        else { return nil }

        // Files may be localized, as in `library_600x900_japanese.jpg`.
        let covers = enumerator.compactMap { $0 as? URL }
            .filter {
                $0.lastPathComponent.hasPrefix("library_600x900")
                    && ["jpg", "png"].contains($0.pathExtension.lowercased())
            }
            .sorted { $0.path < $1.path }
        func cover(named name: String) -> URL? {
            covers.first { $0.deletingPathExtension().lastPathComponent == name }
        }
        return cover(named: "library_600x900_\(language)")
            ?? cover(named: "library_600x900")
            ?? cover(named: "library_600x900_english")
            ?? covers.first
    }
}

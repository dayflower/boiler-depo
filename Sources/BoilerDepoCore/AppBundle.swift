import Foundation

/// Something about an app bundle that may keep it from running.
public enum BundleIssue: Equatable, Sendable {
    /// `Info.plist` or the executable it names is missing.
    case damaged
    /// The executable is a script or an unknown format, so its architectures are unknown.
    case notMachO
    /// The executable supports arm64, but these bundled libraries do not.
    case librariesWithoutARM64([String])
}

public struct AppBundle: Identifiable, Equatable, Sendable {
    public let url: URL
    /// Path relative to the game's install directory.
    public let relativePath: String
    /// Architectures of the main executable.
    public let architectures: Set<CPUArchitecture>
    public let issue: BundleIssue?

    public var id: String { relativePath }
    public var supportsAppleSilicon: Bool { architectures.contains(.arm64) }
    public var supportsIntel: Bool {
        architectures.contains(.x86_64) || architectures.contains(.i386)
    }
    /// Whether the app may run without Rosetta. A script gets the benefit of the doubt.
    public var isLaunchable: Bool { supportsAppleSilicon || issue == .notMachO }
}

enum AppBundleInspector {
    static func inspect(
        _ bundle: URL
    ) -> (architectures: Set<CPUArchitecture>, issue: BundleIssue?) {
        let contents = bundle.appendingPathComponent("Contents")
        guard
            let data = try? Data(contentsOf: contents.appendingPathComponent("Info.plist")),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
            let executableName = plist["CFBundleExecutable"] as? String
        else { return ([], .damaged) }

        let executable = contents.appendingPathComponent("MacOS")
            .appendingPathComponent(executableName)
        guard FileManager.default.fileExists(atPath: executable.path) else {
            return ([], .damaged)
        }
        guard let architectures = MachO.architectures(of: executable) else {
            return ([], .notMachO)
        }
        guard architectures.contains(.arm64) else { return (architectures, nil) }
        let libraries = librariesWithoutARM64(in: bundle)
        return (architectures, libraries.isEmpty ? nil : .librariesWithoutARM64(libraries))
    }

    private static func librariesWithoutARM64(in bundle: URL) -> [String] {
        guard
            let enumerator = FileManager.default.enumerator(
                at: bundle, includingPropertiesForKeys: [.isRegularFileKey])
        else { return [] }

        var names: Set<String> = []
        for case let url as URL in enumerator {
            guard isLibraryCandidate(url, in: bundle),
                (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                let architectures = MachO.architectures(of: url),
                !architectures.contains(.arm64)
            else { continue }
            names.insert(url.lastPathComponent)
        }
        return names.sorted()
    }

    /// Avoids opening every asset file in bundles that can hold many thousands of them.
    private static func isLibraryCandidate(_ url: URL, in bundle: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "dylib", "so":
            return true
        case "":
            let inner = url.path.dropFirst(bundle.path.count)
            return [".framework/", ".bundle/", ".app/"].contains { inner.contains($0) }
        default:
            return false
        }
    }
}

enum AppBundleFinder {
    private static let maximumDepth = 4

    /// Finds app bundles in an install directory, most likely main app first.
    ///
    /// Bundles that Steam itself launches (`steamPaths`) come before guesses based on names.
    static func find(
        in installDirectory: URL, gameName: String, steamPaths: [String] = []
    ) -> [AppBundle] {
        let bundles = bundleURLs(in: installDirectory, prefix: "", depth: 1)
            .map { ($0, score($0.path, installDirectory: installDirectory, gameName: gameName)) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.path < $1.0.path }
            .map { item, _ in
                let result = AppBundleInspector.inspect(item.url)
                return AppBundle(
                    url: item.url, relativePath: item.path,
                    architectures: result.architectures, issue: result.issue)
            }

        let known = steamPaths.compactMap { path in
            bundles.first { $0.relativePath.caseInsensitiveCompare(path) == .orderedSame }
        }
        // Some games have separate Intel and Apple Silicon apps, so prefer one that can run.
        guard let main = known.first(where: \.isLaunchable) ?? known.first
        else { return bundles }
        return [main] + bundles.filter { $0.id != main.id }
    }

    private static func bundleURLs(
        in directory: URL, prefix: String, depth: Int
    ) -> [(url: URL, path: String)] {
        guard depth <= maximumDepth,
            let children = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                options: .skipsHiddenFiles)
        else { return [] }

        return children.flatMap { child -> [(url: URL, path: String)] in
            // Symbolic links report false here, so the search cannot leave the install directory.
            guard (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            else { return [] }
            let path = prefix + child.lastPathComponent
            if child.pathExtension.lowercased() == "app" { return [(child, path)] }
            return bundleURLs(in: child, prefix: path + "/", depth: depth + 1)
        }
    }

    private static func score(_ path: String, installDirectory: URL, gameName: String) -> Int {
        let components = path.split(separator: "/")
        let name = normalize(String(components.last?.dropLast(4) ?? ""))
        let targets = [gameName, installDirectory.lastPathComponent].map(normalize)

        var score = -components.count
        if targets.contains(name) {
            score += 100
        } else if !name.isEmpty,
            targets.contains(where: { !$0.isEmpty && ($0.contains(name) || name.contains($0)) })
        {
            score += 50
        }
        return score
    }

    private static func normalize(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}

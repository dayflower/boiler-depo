import Foundation
import Testing

@testable import BoilerDepoCore

@Suite struct VDFTests {
    @Test func parsesNestedObjectsEscapesAndComments() throws {
        let node = try VDFParser.parse(
            "// comment\r\n\"Root\"\r\n{\r\n\t\"Name\"\t\"A \\\"B\\\" \\\\ C\"\r\n\tplain 42\r\n}\r\n"
        )
        #expect(node["root"]?["name"]?.stringValue == #"A "B" \ C"#)
        #expect(node["root"]?["plain"]?.stringValue == "42")
    }

    @Test(arguments: ["\"a\" {", "\"a\"", "\"a", "}", "\"a\" }"])
    func rejectsMalformedInput(source: String) {
        #expect(throws: VDFError.self) { try VDFParser.parse(source) }
    }
}

@Suite struct MachOTests {
    @Test func readsThinHeaders() {
        #expect(MachO.architectures(inHeader: thin(.arm64)) == [.arm64])
        #expect(MachO.architectures(inHeader: thin(.x86_64)) == [.x86_64])
    }

    @Test func readsUniversalHeaders() {
        #expect(MachO.architectures(inHeader: universal) == [.arm64, .x86_64])
    }

    @Test func rejectsOtherFiles() {
        #expect(MachO.architectures(inHeader: Data()) == nil)
        #expect(MachO.architectures(inHeader: Data("#!/bin/sh\n".utf8)) == nil)
        // Java class file, version 52
        #expect(
            MachO.architectures(inHeader: Data([0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 0])) == nil)
        #expect(MachO.architectures(inHeader: universal.prefix(12)) == nil)
    }
}

@Suite struct AppInfoTests {
    @Test func readsRequestedApps() throws {
        let shard = [UInt8](appInfoShard())
        #expect(
            try AppInfoCache.parse(shard, appIDs: [1]) == [
                1: AppInfo(
                    localizedNames: ["japanese": "ゲーム"], macBundlePaths: ["bin/Real.app"])
            ])
        #expect(try AppInfoCache.parse(shard, appIDs: [3]).isEmpty)
    }

    @Test func survivesDamagedFiles() {
        let shard = [UInt8](appInfoShard())
        for length in 0..<shard.count {
            #expect(throws: (any Error).self) {
                try AppInfoCache.parse(Array(shard.prefix(length)), appIDs: [1])
            }
        }
        // Any single corrupt byte may lose data, but must not crash.
        for index in shard.indices {
            var damaged = shard
            damaged[index] = 0xFF
            _ = try? AppInfoCache.parse(damaged, appIDs: [1])
        }
    }
}

@Suite final class SteamLibraryTests {
    let temporary = FileManager.default.temporaryDirectory
        .appendingPathComponent("BoilerDepoTests-\(UUID().uuidString)")
    var root: URL { temporary.appendingPathComponent("Steam") }

    deinit { try? FileManager.default.removeItem(at: temporary) }

    @Test func classifiesGames() throws {
        try addGame(1, "Native", files: ["Native.app": universal])
        try addGame(2, "Intel", files: ["Intel.app": thin(.x86_64)])
        try addGame(3, "Mixed", files: ["Mixed.app": thin(.arm64)])
        try write(
            thin(.x86_64),
            to: "Steam/steamapps/common/Mixed/Mixed.app/Contents/Frameworks/libold.dylib")
        try addGame(4, "Script", files: ["Script.app": Data("#!/bin/sh\n".utf8)])
        try addGame(5, "Windows", files: [:])

        try addGame(6, "Damaged", files: ["Damaged.app": universal])
        try FileManager.default.removeItem(
            at: root.appendingPathComponent(
                "steamapps/common/Damaged/Damaged.app/Contents/MacOS/main"))

        let games = Dictionary(uniqueKeysWithValues: try scan().map { ($0.name, $0) })
        func bundle(_ name: String) throws -> AppBundle {
            try #require(games[name]?.bundles.first)
        }
        #expect(try bundle("Native").architectures == [.arm64, .x86_64])
        #expect(try bundle("Native").issue == nil)
        #expect(try bundle("Native").isLaunchable)
        #expect(try bundle("Intel").architectures == [.x86_64])
        #expect(try bundle("Intel").issue == nil)
        #expect(try !bundle("Intel").isLaunchable)
        #expect(try bundle("Mixed").architectures == [.arm64])
        #expect(try bundle("Mixed").issue == .librariesWithoutARM64(["libold.dylib"]))
        #expect(try bundle("Mixed").isLaunchable)
        #expect(try bundle("Script").architectures.isEmpty)
        #expect(try bundle("Script").issue == .notMachO)
        #expect(try bundle("Script").isLaunchable)
        #expect(try bundle("Damaged").issue == .damaged)
        #expect(try !bundle("Damaged").isLaunchable)
        #expect(games["Windows"]?.bundles.isEmpty == true)
    }

    @Test func prefersMainAppAndHonorsOverride() throws {
        try addGame(
            1, "Some Game",
            files: ["Mod Uploader.app": universal, "bin/SomeGame.app": universal])
        let game = try #require(try scan().first)
        #expect(game.selectedBundle(preferredPath: nil)?.relativePath == "bin/SomeGame.app")
        #expect(
            game.selectedBundle(preferredPath: "Mod Uploader.app")?.relativePath
                == "Mod Uploader.app")
        #expect(game.selectedBundle(preferredPath: "Gone.app")?.relativePath == "bin/SomeGame.app")
    }

    @Test func readsAdditionalLibrariesAndSkipsBrokenManifests() throws {
        try addGame(1, "First", files: [:])
        try addGame(2, "Second", library: "Other", flags: 2, files: [:])
        try write(Data("\"AppState\" {".utf8), to: "Steam/steamapps/appmanifest_9.acf")
        let other = temporary.appendingPathComponent("Other").path
        try write(
            Data(
                #""libraryfolders" { "0" { "path" "\#(root.path)" } "1" { "path" "\#(other)" } }"#
                    .utf8),
            to: "Steam/steamapps/libraryfolders.vdf")

        let games = try scan()
        #expect(games.map(\.name) == ["First", "Second"])
        #expect(games.map(\.isFullyInstalled) == [true, false])
    }

    @Test func picksLocalizedArtwork() throws {
        try addGame(1, "Game", files: [:])
        for suffix in ["", "_japanese"] {
            try write(Data(), to: "Steam/appcache/librarycache/1/library_600x900\(suffix).jpg")
        }
        #expect(try scan().first?.artwork?.lastPathComponent == "library_600x900_japanese.jpg")
    }

    @Test func usesLocalizedNameAndSteamLaunchPath() throws {
        try addGame(1, "Game", files: ["Game.app": universal, "bin/Real.app": universal])
        try write(appInfoShard(), to: "Steam/appcache/appinfo/appinfo_00.vdf")
        let game = try #require(try scan().first)
        #expect(game.displayName == "ゲーム")
        #expect(game.matches("ゲーム") && game.matches("game") && !game.matches("other"))
        #expect(game.bundles.map(\.relativePath) == ["bin/Real.app", "Game.app"])
    }

    @Test func prefersLaunchableAppAmongSteamPaths() throws {
        try addGame(1, "Game", files: ["bin/Real.app": thin(.x86_64), "ARM.app": universal])
        try write(
            appInfoShard(macPaths: ["bin\\Real.app", "ARM.app"]),
            to: "Steam/appcache/appinfo/appinfo_00.vdf")
        #expect(try scan().first?.bundles.first?.relativePath == "ARM.app")
    }

    @Test func fallsBackWhenAppInfoIsUnreadable() throws {
        try addGame(1, "Game", files: ["Game.app": universal])
        try write(Data("broken".utf8), to: "Steam/appcache/appinfo/appinfo_00.vdf")
        let game = try #require(try scan().first)
        #expect(game.displayName == "Game")
        #expect(game.bundles.first?.relativePath == "Game.app")
    }

    @Test(arguments: [
        ("ja-JP", "japanese"), ("en-US", "english"), ("ko-KR", "koreana"),
        ("zh-Hans-CN", "schinese"), ("zh-Hant-TW", "tchinese"), ("pt-BR", "brazilian"),
        ("pt-PT", "portuguese"),
    ])
    func mapsLanguages(identifier: String, expected: String) {
        #expect(SteamLibrary.steamLanguage(for: identifier) == expected)
    }

    @Test func reportsMissingSteam() {
        #expect(throws: (any Error).self) { try scan() }
    }

    private func scan() throws -> [Game] {
        try SteamLibrary(root: root, language: "japanese").scan()
    }

    private func addGame(
        _ id: Int, _ name: String, library: String = "Steam", flags: Int = 4, files: [String: Data]
    ) throws {
        let steamApps = "\(library)/steamapps"
        try write(
            Data(
                #""AppState" { "appid" "\#(id)" "name" "\#(name)" "installdir" "\#(name)" "StateFlags" "\#(flags)" }"#
                    .utf8),
            to: "\(steamApps)/appmanifest_\(id).acf")
        for (path, executable) in files {
            let contents = "\(steamApps)/common/\(name)/\(path)/Contents"
            let plist = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleExecutable": "main"], format: .xml, options: 0)
            try write(plist, to: "\(contents)/Info.plist")
            try write(executable, to: "\(contents)/MacOS/main")
        }
    }

    private func write(_ data: Data, to path: String) throws {
        let url = temporary.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}

private func thin(_ architecture: CPUArchitecture) -> Data {
    Data([0xCF, 0xFA, 0xED, 0xFE, architecture == .arm64 ? 0x0C : 0x07, 0, 0, 1])
}

private let universal: Data = {
    func slice(_ cpu: UInt8) -> [UInt8] { [1, 0, 0, cpu] + [UInt8](repeating: 0, count: 16) }
    return Data([0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 2] + slice(0x07) + slice(0x0C))
}()

/// Builds a shard with app 2 (which has a variable-length entry) followed by app 1.
private func appInfoShard(
    macPaths: [String] = ["bin\\Real.app\\Contents\\MacOS\\Real"]
) -> Data {
    func number(_ value: Int) -> [UInt8] {
        withUnsafeBytes(of: UInt32(value).littleEndian) { [UInt8]($0) }
    }
    var keys: [String] = []
    func key(_ name: String) -> [UInt8] {
        if !keys.contains(name) { keys.append(name) }
        return number(keys.firstIndex(of: name)!)
    }
    func object(_ name: String, _ children: [UInt8]) -> [UInt8] {
        [0] + key(name) + children + [8]
    }
    func string(_ name: String, _ value: String) -> [UInt8] {
        [1] + key(name) + [UInt8](value.utf8) + [0]
    }
    func option(_ index: Int, _ path: String, system: String) -> [UInt8] {
        object(
            String(index),
            string("executable", path) + object("config", string("oslist", system)))
    }
    func app(_ id: Int) -> [UInt8] {
        let options =
            option(0, "Game.exe", system: "windows")
            + macPaths.enumerated().flatMap { option($0.offset + 1, $0.element, system: "macos") }
        let content =
            [2] + key("appid") + number(id)
            + object("common", object("name_localized", string("japanese", "ゲーム")))
            + object("config", object("launch", options))
        return [UInt8](repeating: 0xAA, count: 20) + object("appinfo", content) + [8]
    }

    var entries: [UInt8] = []
    var data: [UInt8] = []
    for (id, suffix) in [(2, "JP"), (1, "")] {
        let content = app(id)
        entries += number(id) + number(data.count) + number(content.count)
        entries += [UInt8](repeating: 0, count: 67) + [UInt8](suffix.utf8) + [0]
        data += content
    }
    let strings: [UInt8] = keys.flatMap { (name: String) -> [UInt8] in Array(name.utf8) + [0] }
    let fields: [Int] = [
        0x0756_442A, 1, 0, 256, 2, entries.count, keys.count, strings.count, data.count,
    ]
    var result = Data()
    for field in fields { result.append(contentsOf: number(field)) }
    result.append(contentsOf: [UInt8](repeating: 0, count: 8))
    result.append(contentsOf: entries)
    result.append(contentsOf: strings)
    result.append(contentsOf: data)
    return result
}

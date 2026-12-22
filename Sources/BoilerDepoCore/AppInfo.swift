import Foundation

/// Details about an app from Steam's local metadata cache.
struct AppInfo: Equatable, Sendable {
    /// Names keyed by Steam's language name, such as `japanese`.
    var localizedNames: [String: String] = [:]
    /// Relative paths of the app bundles that Steam launches on macOS.
    var macBundlePaths: [String] = []
}

/// Reads `appcache/appinfo/appinfo_XX.vdf`.
///
/// The format is undocumented and was worked out from real files. All integers are little-endian:
///
///     header   magic, universe, shard, shard count, entry count, entry table size,
///              string count, string table size, data size (UInt32 each), 8-byte checksum
///     entries  app ID, data offset, data size (UInt32 each), 67 more bytes, C string
///     strings  C strings, referenced by index as keys
///     data     per app: 20-byte hash, then binary KeyValues
///
/// Anything unexpected makes the affected file or app be skipped, since callers can do without it.
enum AppInfoCache {
    private static let magic: UInt32 = 0x0756_442A
    private static let headerSize = 44
    private static let fixedEntrySize = 79
    private static let hashSize = 20
    private static let maximumDepth = 64

    private enum FormatError: Error { case invalid }

    static func load(from directory: URL, appIDs: Set<Int>) -> [Int: AppInfo] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)
        var result: [Int: AppInfo] = [:]
        for file in files ?? [] where file.pathExtension == "vdf" {
            // An app's shard is not derived from its ID in a known way, so check every file.
            guard result.count < appIDs.count else { break }
            guard let data = try? Data(contentsOf: file),
                let apps = try? parse([UInt8](data), appIDs: appIDs)
            else { continue }
            result.merge(apps) { first, _ in first }
        }
        return result
    }

    static func parse(_ bytes: [UInt8], appIDs: Set<Int>) throws -> [Int: AppInfo] {
        var reader = Reader(bytes: bytes[...])
        guard try reader.uint32() == magic else { throw FormatError.invalid }
        try reader.skip(12)
        let entryCount = Int(try reader.uint32())
        let entriesSize = Int(try reader.uint32())
        try reader.skip(4)
        let stringsSize = Int(try reader.uint32())
        let dataSize = Int(try reader.uint32())
        let stringsStart = headerSize + entriesSize
        let dataStart = stringsStart + stringsSize
        guard dataStart + dataSize == bytes.count else { throw FormatError.invalid }

        reader = Reader(bytes: bytes[headerSize..<stringsStart])
        var matches: [(appID: Int, range: Range<Int>)] = []
        for _ in 0..<entryCount {
            let appID = Int(try reader.uint32())
            let start = dataStart + Int(try reader.uint32())
            let size = Int(try reader.uint32())
            try reader.skip(fixedEntrySize - 12)
            _ = try reader.string()
            guard size >= hashSize, start + size <= bytes.count else { throw FormatError.invalid }
            if appIDs.contains(appID) {
                matches.append((appID, start + hashSize..<start + size))
            }
        }
        guard reader.bytes.isEmpty else { throw FormatError.invalid }
        guard !matches.isEmpty else { return [:] }

        reader = Reader(bytes: bytes[stringsStart..<dataStart])
        var keys: [String] = []
        while !reader.bytes.isEmpty { keys.append(try reader.string()) }

        var result: [Int: AppInfo] = [:]
        for match in matches {
            var reader = Reader(bytes: bytes[match.range])
            guard let entries = try? parseEntries(&reader, keys: keys, depth: 0),
                let root = VDFNode.object(entries)["appinfo"],
                root["appid"]?.stringValue == String(match.appID)
            else { continue }
            result[match.appID] = info(from: root)
        }
        return result
    }

    private static func parseEntries(
        _ reader: inout Reader, keys: [String], depth: Int
    ) throws -> [VDFNode.Entry] {
        guard depth < maximumDepth else { throw FormatError.invalid }
        var entries: [VDFNode.Entry] = []
        while true {
            let type = try reader.byte()
            if type == 8 { return entries }
            let index = Int(try reader.uint32())
            guard keys.indices.contains(index) else { throw FormatError.invalid }
            let value: VDFNode
            switch type {
            case 0:
                value = .object(try parseEntries(&reader, keys: keys, depth: depth + 1))
            case 1:
                value = .string(try reader.string())
            case 2:
                value = .string(String(try reader.uint32()))
            default:
                // No other type occurs in the files examined.
                throw FormatError.invalid
            }
            entries.append(.init(key: keys[index], value: value))
        }
    }

    private static func info(from root: VDFNode) -> AppInfo {
        var info = AppInfo()
        for entry in root["common"]?["name_localized"]?.entries ?? [] {
            if let name = entry.value.stringValue, !name.isEmpty {
                info.localizedNames[entry.key.lowercased()] = name
            }
        }
        for option in root["config"]?["launch"]?.entries ?? [] {
            let config = option.value["config"]
            let systems = config?["oslist"]?.stringValue?.split(separator: ",") ?? []
            let type = option.value["type"]?.stringValue ?? ""
            guard systems.contains("macos"),
                ["", "none", "default"].contains(type),
                (config?["betakey"]?.stringValue ?? "").isEmpty,
                let executable = option.value["executable"]?.stringValue,
                let path = bundlePath(ofExecutable: executable)
            else { continue }
            info.macBundlePaths.append(path)
        }
        return info
    }

    /// Turns `Dir\Game.app\Contents\MacOS\Game` into `Dir/Game.app`.
    private static func bundlePath(ofExecutable path: String) -> String? {
        let components = path.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").filter { $0 != "." }
        guard let index = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") })
        else { return nil }
        return components[...index].joined(separator: "/")
    }

    private struct Reader {
        var bytes: ArraySlice<UInt8>

        mutating func skip(_ count: Int) throws {
            guard bytes.count >= count else { throw FormatError.invalid }
            bytes.removeFirst(count)
        }

        mutating func byte() throws -> UInt8 {
            guard let value = bytes.popFirst() else { throw FormatError.invalid }
            return value
        }

        mutating func uint32() throws -> UInt32 {
            guard bytes.count >= 4 else { throw FormatError.invalid }
            defer { bytes.removeFirst(4) }
            return bytes.prefix(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
        }

        mutating func string() throws -> String {
            guard let end = bytes.firstIndex(of: 0) else { throw FormatError.invalid }
            defer { bytes = bytes[(end + 1)...] }
            return String(decoding: bytes[..<end], as: UTF8.self)
        }
    }
}

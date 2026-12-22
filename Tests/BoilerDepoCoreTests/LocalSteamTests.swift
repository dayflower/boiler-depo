import Foundation
import Testing

@testable import BoilerDepoCore

/// Checks the undocumented format against the Steam cache on this Mac, where there is one.
@Suite struct LocalSteamTests {
    static let directory = SteamLibrary.defaultRoot.appendingPathComponent("appcache/appinfo")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: directory.path)))
    func parsesEveryLocalShard() throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: Self.directory, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "vdf" }
        for file in files {
            #expect(throws: Never.self, "\(file.lastPathComponent)") {
                try AppInfoCache.parse([UInt8](Data(contentsOf: file)), appIDs: [1_404_850])
            }
        }
    }
}

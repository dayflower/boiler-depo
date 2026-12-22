import Foundation

public enum CPUArchitecture: Hashable, Sendable {
    case arm64
    // swift-format-ignore: AlwaysUseLowerCamelCase
    case x86_64
    case i386
    case other(UInt32)

    init(cpuType: UInt32) {
        switch cpuType {
        case 0x0100_000C: self = .arm64
        case 0x0100_0007: self = .x86_64
        case 0x0000_0007: self = .i386
        default: self = .other(cpuType)
        }
    }
}

public enum MachO {
    /// Returns the architectures in a Mach-O file, or `nil` if it is not Mach-O.
    public static func architectures(of url: URL) -> Set<CPUArchitecture>? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4096) else { return nil }
        return architectures(inHeader: header)
    }

    static func architectures(inHeader data: Data) -> Set<CPUArchitecture>? {
        let bytes = [UInt8](data)
        func bigEndian(_ offset: Int) -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            return bytes[offset..<offset + 4].reduce(0) { $0 << 8 | UInt32($1) }
        }

        guard let magic = bigEndian(0), let second = bigEndian(4) else { return nil }
        switch magic {
        case 0xCFFA_EDFE, 0xCEFA_EDFE:  // Thin, little-endian
            return [CPUArchitecture(cpuType: second.byteSwapped)]
        case 0xFEED_FACE, 0xFEED_FACF:  // Thin, big-endian (PowerPC)
            return [CPUArchitecture(cpuType: second)]
        case 0xCAFE_BABE, 0xCAFE_BABF:  // Universal
            // Java class files share this magic; their version number is larger than any slice count.
            guard (1...30).contains(second) else { return nil }
            let entrySize = magic == 0xCAFE_BABF ? 32 : 20
            var result: Set<CPUArchitecture> = []
            for index in 0..<Int(second) {
                guard let type = bigEndian(8 + index * entrySize) else { return nil }
                result.insert(CPUArchitecture(cpuType: type))
            }
            return result
        default:
            return nil
        }
    }
}

import Foundation

/// Byte-level repairs for game files that break outside Google's protected
/// environment. Every patch verifies its expected original bytes before
/// writing, so a file that does not match is skipped rather than damaged.
enum VersionPatches {
    struct Patch: Equatable, Sendable {
        let name: String
        let relativePath: String
        let offset: Int
        let expected: [UInt8]
        let replacement: [UInt8]

        init(name: String, relativePath: String, offset: Int, expected: String, replacement: String) {
            self.name = name
            self.relativePath = relativePath
            self.offset = offset
            self.expected = Patch.bytes(expected)
            self.replacement = Patch.bytes(replacement)
            precondition(self.expected.count == self.replacement.count, "patch lengths differ")
        }

        static func bytes(_ hex: String) -> [UInt8] {
            var out = [UInt8]()
            var i = hex.startIndex
            while i < hex.endIndex {
                out.append(UInt8(hex[i...].prefix(2), radix: 16)!)
                i = hex.index(i, offsetBy: 2)
            }
            return out
        }
    }

    static func patches(for versionName: String) -> [Patch] {
        switch versionName {
        case "1.26.70.3": return table126703
        case "1.26.71.1": return table126711
        default: return []
        }
    }

    /// Applies a version's patches to files under `folder` and returns the
    /// names of the patches applied. Missing files and byte mismatches are
    /// skipped; only I/O errors throw.
    static func apply(into folder: URL, versionName: String) throws -> [String] {
        try apply(patches(for: versionName), into: folder)
    }

    static func apply(_ patches: [Patch], into folder: URL) throws -> [String] {
        var applied = [String]()
        var byPath = [String: [Patch]]()
        for patch in patches {
            byPath[patch.relativePath, default: []].append(patch)
        }
        for (path, list) in byPath.sorted(by: { $0.key < $1.key }) {
            let url = folder.appendingPathComponent(path)
            guard let reader = try? FileHandle(forReadingFrom: url),
                  let writer = try? FileHandle(forWritingTo: url) else { continue }
            defer { try? reader.close(); try? writer.close() }
            for patch in list {
                reader.seek(toFileOffset: UInt64(patch.offset))
                let current = (try? reader.read(upToCount: patch.expected.count)) ?? Data()
                guard current == Data(patch.expected) else { continue }
                writer.seek(toFileOffset: UInt64(patch.offset))
                try writer.write(contentsOf: Data(patch.replacement))
                applied.append(patch.name)
            }
        }
        return applied
    }

    // libpairipcore.so: stub out the autoprotect VM entry points so the
    // protected code never runs. libminecraftpe.so: a telemetry descriptor
    // ships with garbage id and parent fields; id 4 is the one missing from
    // the descriptor family, matching the 1.26.66.1 counterpart.
    private static let table126703: [Patch] = [
        Patch(name: "pairipcore ExecuteProgram stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x6B92C, expected: "ffc302d1", replacement: "c0035fd6"),
        Patch(name: "pairipcore JNI_OnLoad stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x8A060, expected: "ffc303d1fd7b09a9fc6f0aa9", replacement: "c00080522000a072c0035fd6"),
        Patch(name: "pairipcore JNI_OnUnload stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x89D30, expected: "fe57bea9", replacement: "c0035fd6"),
        Patch(name: "minecraftpe telemetry descriptor", relativePath: "lib/arm64-v8a/libminecraftpe.so",
              offset: 0x140E8A50,
              expected: "0000000000000000875aef7cbe5aa29911894710ea8e3fced7c3ff5f03cfc675592bcfab74c79b22b2256f83cfb66df94f1c5961b8ae7b4e7e785ecd3d8d484dfee098e38f89356ffc2a778a817a51bd20fbf1b5355ae9618c474897d7499f57",
              replacement: "000000000000000004000000040000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"),
    ]

    // Same two repairs as 1.26.70.3. This build moves the libpairipcore entry
    // points but keeps their prologues byte for byte, and ships the same
    // corrupted ClientInstance telemetry descriptor at a new offset.
    private static let table126711: [Patch] = [
        Patch(name: "pairipcore ExecuteProgram stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x69EA8, expected: "ffc302d1", replacement: "c0035fd6"),
        Patch(name: "pairipcore JNI_OnLoad stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x88400, expected: "ffc303d1fd7b09a9fc6f0aa9", replacement: "c00080522000a072c0035fd6"),
        Patch(name: "pairipcore JNI_OnUnload stub", relativePath: "lib/arm64-v8a/libpairipcore.so",
              offset: 0x880C8, expected: "fe57bea9", replacement: "c0035fd6"),
        Patch(name: "minecraftpe telemetry descriptor", relativePath: "lib/arm64-v8a/libminecraftpe.so",
              offset: 0x1410FC10,
              expected: "0000000000000000feb95c9c5d13636eb8949a013013bf0d55362494ef03769e4a44315c366eac1f8e1cfa87968475b6ef0b0f6742272d29c55cc9e3832e24712f1fa9f89f972f8a76e1ea141cfc7edf4f06503d8201f8780ed0b49102c03035",
              replacement: "000000000000000004000000040000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"),
    ]
}
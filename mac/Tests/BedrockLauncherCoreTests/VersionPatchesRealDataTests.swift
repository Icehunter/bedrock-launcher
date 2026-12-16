import Foundation
import Testing
@testable import BedrockLauncherCore

/// One-off verification: a fresh copy of each patched version's real files,
/// un-patched, plus VersionPatches must reproduce byte-for-byte what the live
/// install runs.
@Suite struct VersionPatchesRealDataTests {
    let base = URL(fileURLWithPath: "/Users/icehunter/Library/Application Support/BedrockLauncher/versions")

    @Test(arguments: ["1.26.70.3", "1.26.71.1"])
    func freshInstallPlusPatchesEqualsLiveFiles(versionName: String) throws {
        let live = base.appendingPathComponent("\(versionName)/lib/arm64-v8a")
        let fm = FileManager.default
        guard fm.fileExists(atPath: live.appendingPathComponent("libminecraftpe.so").path),
              fm.fileExists(atPath: live.appendingPathComponent("libpairipcore.so.orig").path) else {
            return // version data not on this machine
        }
        let work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let libdir = work.appendingPathComponent("lib/arm64-v8a", isDirectory: true)
        try fm.createDirectory(at: libdir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        try fm.copyItem(at: live.appendingPathComponent("libminecraftpe.so"),
                        to: libdir.appendingPathComponent("libminecraftpe.so"))
        try fm.copyItem(at: live.appendingPathComponent("libpairipcore.so.orig"),
                        to: libdir.appendingPathComponent("libpairipcore.so"))

        // rewind the descriptor patch on the minecraftpe copy
        let desc = VersionPatches.patches(for: versionName).first { $0.relativePath.hasSuffix("libminecraftpe.so") }!
        let url = libdir.appendingPathComponent("libminecraftpe.so")
        let writer = try FileHandle(forWritingTo: url)
        writer.seek(toFileOffset: UInt64(desc.offset))
        try writer.write(contentsOf: Data(desc.expected))
        try writer.close()

        let applied = try VersionPatches.apply(into: work, versionName: versionName)
        #expect(applied.count == 4)

        // both patched copies must equal the live install byte for byte
        for name in ["libminecraftpe.so", "libpairipcore.so"] {
            let a = try Data(contentsOf: libdir.appendingPathComponent(name))
            let b = try Data(contentsOf: live.appendingPathComponent(name))
            #expect(a == b, "\(name) differs from the live install")
        }
    }
}
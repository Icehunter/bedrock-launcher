import Foundation
import Testing
@testable import BedrockLauncherCore

@Suite struct VersionPatchesTests {
    let fm = FileManager.default
    let work: URL
    let versions: URL

    init() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        versions = work.appendingPathComponent("versions", isDirectory: true)
        try fm.createDirectory(at: versions, withIntermediateDirectories: true)
    }

    /// Creates a file of `size` bytes whose contents are all zero except for
    /// the regions written through the returned handle's helpers below.
    func makeSparse(_ path: String, size: Int) throws -> URL {
        let url = work.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        handle.seek(toFileOffset: UInt64(size - 1))
        try handle.write(contentsOf: Data([0]))
        return url
    }

    func write(_ data: Data, at offset: Int, in url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        handle.seek(toFileOffset: UInt64(offset))
        try handle.write(contentsOf: data)
    }

    @Test func unknownVersionsHaveNoPatches() {
        #expect(VersionPatches.patches(for: "1.2.3").isEmpty)
        #expect(VersionPatches.patches(for: "1.26.66.1").isEmpty)
        #expect(VersionPatches.patches(for: "").isEmpty)
    }

    @Test func patchTableIsWellFormed() {
        let patches = VersionPatches.patches(for: "1.26.70.3")
        #expect(!patches.isEmpty)
        for patch in patches {
            #expect(patch.expected.count == patch.replacement.count)
            #expect(patch.offset >= 0)
            #expect(patch.relativePath.hasPrefix("lib/arm64-v8a/"))
        }
    }

    @Test func appliesPatchesThatMatch() throws {
        let patches = VersionPatches.patches(for: "1.26.70.3")
        var sizes = [String: Int]()
        for patch in patches {
            sizes[patch.relativePath] = max(sizes[patch.relativePath] ?? 0, patch.offset + patch.expected.count)
        }
        var files = [String: URL]()
        for (path, size) in sizes {
            let url = try makeSparse(path, size: size)
            files[path] = url
            for patch in patches where patch.relativePath == path {
                try write(Data(patch.expected), at: patch.offset, in: url)
            }
        }
        let applied = try VersionPatches.apply(into: work, versionName: "1.26.70.3")
        #expect(applied.count == patches.count)
        for patch in patches {
            #expect(applied.contains(patch.name))
            let handle = try FileHandle(forReadingFrom: files[patch.relativePath]!)
            defer { try? handle.close() }
            handle.seek(toFileOffset: UInt64(patch.offset))
            let read = try handle.read(upToCount: patch.replacement.count)
            let current = try #require(read)
            #expect(current == Data(patch.replacement))
        }
    }

    @Test func skipsPatchesWhoseBytesDoNotMatch() throws {
        let url = work.appendingPathComponent("a.bin")
        try Data(repeating: 0, count: 16).write(to: url)
        try write(Data([0xbe, 0xef]), at: 2, in: url)
        let good = VersionPatches.Patch(name: "good", relativePath: "a.bin", offset: 2,
                                        expected: "beef", replacement: "dead")
        let bad = VersionPatches.Patch(name: "bad", relativePath: "a.bin", offset: 8,
                                       expected: "cafe", replacement: "f00d")
        let applied = try VersionPatches.apply([good, bad], into: work)
        #expect(applied == ["good"])
        let current = try Data(contentsOf: url)
        #expect(current[2...3] == Data([0xde, 0xad]))
        #expect(current[8...11] == Data([0, 0, 0, 0]))
    }

    @Test func skipsMissingFile() throws {
        let patch = VersionPatches.Patch(name: "ghost", relativePath: "nope.bin", offset: 0,
                                         expected: "aa", replacement: "bb")
        #expect(try VersionPatches.apply([patch], into: work).isEmpty)
    }

    @Test func skipsOffsetPastEndOfFile() throws {
        let url = work.appendingPathComponent("small.bin")
        try Data(repeating: 0xAA, count: 4).write(to: url)
        let patch = VersionPatches.Patch(name: "far", relativePath: "small.bin", offset: 100,
                                         expected: "aa", replacement: "bb")
        #expect(try VersionPatches.apply([patch], into: work).isEmpty)
        #expect(try Data(contentsOf: url) == Data(repeating: 0xAA, count: 4))
    }

    @Test func installSucceedsWhenPatchedVersionBytesDoNotMatch() throws {
        let apks = try APKFixture.set(in: work, name: "1.26.70.3")
        let v = try VersionInstaller.install(apks: apks, versionsFolder: versions)
        #expect(v.name == "1.26.70.3")
        #expect(fm.fileExists(atPath: v.folder.appendingPathComponent("lib/arm64-v8a/libminecraftpe.so").path))
    }
}
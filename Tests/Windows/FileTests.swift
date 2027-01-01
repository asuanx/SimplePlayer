#if os(Windows)
import Foundation

// Windows-only stand-ins for the Apple document provider APIs. Exercise the
// app's reference, header and subtitle logic using isolated synthetic files.
// These tests cannot verify security scope grants or iCloud coordination.
private let scratch = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)

extension URL {
    enum BookmarkOption { case minimalBookmark, withoutUI }
    static var applicationSupportDirectory: URL { scratch }

    func bookmarkData(options: BookmarkOption, includingResourceValuesForKeys: [URLResourceKey]?,
                      relativeTo: URL?) throws -> Data {
        Data(absoluteString.utf8)
    }

    init(resolvingBookmarkData data: Data, options: BookmarkOption, relativeTo: URL?,
         bookmarkDataIsStale stale: inout Bool) throws {
        stale = data.first == 0
        let payload = stale ? data.dropFirst() : data[...]
        guard let url = URL(string: String(decoding: payload, as: UTF8.self)),
              url.isFileURL else { throw Failure.permission }
        self = url
    }

    func startAccessingSecurityScopedResource() -> Bool { true }
    func stopAccessingSecurityScopedResource() {}
}

extension URLResourceValues {
    enum DownloadStatus { case notDownloaded }
    var ubiquitousItemDownloadingStatus: DownloadStatus? { nil }
}

struct NSFileCoordinator {
    enum ReadingOptions { case withoutChanges }
    init(filePresenter: Any?) {}
    func coordinate(readingItemAt url: URL, options: ReadingOptions, error: inout NSError?,
                    byAccessor read: (URL) -> Void) {
        read(url)
    }
}

@main struct LocalFileTests {
    private struct Mismatch: Error { let line: Int }

    static func main() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: scratch) }
        func check(_ success: Bool, line: Int = #line) throws {
            if !success { throw Mismatch(line: line) }
        }

        let movie = scratch.appendingPathComponent("clip.MP4")
        let header = Data([0, 0, 0, 16]) + Data("ftypisom0000".utf8)
        try header.write(to: movie)
        var ref = try FileRef.make(movie)
        let original = ref.bookmark
        ref.bookmark = Data([0]) + (original ?? Data())
        let reopened = try LocalFiles.video(ref: ref)
        try check(reopened.refreshedBookmark)
        try check(reopened.ref.bookmark == original && reopened.ref.key == ref.key)
        let fresh = try LocalFiles.video(ref: reopened.ref)
        try check(!fresh.refreshedBookmark)

        let subtitle = scratch.appendingPathComponent("clip.zh.SRT")
        try Data("1\n00:00:01,000 --> 00:00:02,000\n测试".utf8).write(to: subtitle)
        let folder = try LocalFiles.folder(scratch)
        var outdated = folder
        outdated.bookmark = Data([0]) + (folder.bookmark ?? Data())
        let absent = try LocalFiles.autoMatch(outdated, video: "other.MP4")
        try check(absent.match == nil && absent.refreshedFolder?.bookmark == folder.bookmark)
        let found = try LocalFiles.autoMatch(outdated, video: "clip.MP4")
        guard let match = found.match else { throw Mismatch(line: #line) }
        try check(match.bookmark == folder.bookmark && found.refreshedFolder?.child == nil)
        let imported = try LocalFiles.subtitle(nil, ref: match, preferred: nil)
        try check(imported.choices.first?.timeline.cues.first?.start == 1000)
        try check(imported.ref.child == subtitle.lastPathComponent)

        try Data(repeating: 0, count: 16).write(to: movie)
        do {
            _ = try LocalFiles.video(ref: reopened.ref)
            throw Mismatch(line: #line)
        } catch Failure.corrupt {}
        // Plain text starting with 'G' (0x47) must not be mistaken for MPEG-TS.
        let fakeTS = scratch.appendingPathComponent("note.ts")
        try Data("Greeting text file pretending to be a video stream".utf8).write(to: fakeTS)
        do {
            _ = try LocalFiles.video(fakeTS, copy: false)
            throw Mismatch(line: #line)
        } catch Failure.corrupt {}
        // Valid repeating MPEG-TS (188-byte) and M2TS (192-byte) sync headers pass.
        var validTS = Data(repeating: 0, count: 376)
        validTS[0] = 0x47
        validTS[188] = 0x47
        try validTS.write(to: fakeTS)
        let openedTS = try LocalFiles.video(fakeTS, copy: false)
        try check(openedTS.fileSizeBytes == 376)
        let validM2TS = scratch.appendingPathComponent("stream.m2ts")
        var m2tsBytes = Data(repeating: 0, count: 384)
        m2tsBytes[4] = 0x47
        m2tsBytes[196] = 0x47
        try m2tsBytes.write(to: validM2TS)
        let openedM2TS = try LocalFiles.video(validM2TS, copy: false)
        try check(openedM2TS.fileSizeBytes == 384)
        // Copying, listing, and deleting local copies work cleanly with canonical directory checks.
        let copied = try LocalFiles.video(fakeTS, copy: true)
        try check(copied.ref.relative != nil)
        let items = try LocalFiles.localCopyItems()
        try check(items.contains(where: { $0.url.lastPathComponent == copied.ref.relative && $0.size == 376 }))
        try LocalFiles.deleteCopy(copied.access.url)
        try check(!manager.fileExists(atPath: copied.access.url.path))
        do {
            try LocalFiles.deleteCopy(movie)
            throw Mismatch(line: #line)
        } catch Failure.permission {}
        try check(manager.fileExists(atPath: movie.path))
        print("Synthetic file checks passed (Windows provider stand-ins)")
    }
}
#endif

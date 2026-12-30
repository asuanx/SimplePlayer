import Foundation

struct FileRef: Codable {
    var bookmark: Data?
    var relative: String?
    var child: String?
    var name: String
    var key: String

    static func make(_ url: URL, copied: Bool = false) throws -> Self {
        let relative = copied ? url.lastPathComponent : nil
        let data = copied ? nil : try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return Self(bookmark: data, relative: relative, name: url.lastPathComponent,
                    key: relative.map { "copy/" + $0 } ?? PlaybackRules.key(url))
    }

    func resolve() throws -> URL {
        if let relative { return LocalFiles.copies.appendingPathComponent(relative) }
        guard let bookmark else { throw Failure.permission }
        var stale = false
        do {
            return try URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale)
        } catch { throw Failure.permission }
    }
}

final class Access {
    let root: URL
    let url: URL
    private let scoped: Bool
    init(_ source: URL, child: String? = nil) {
        root = source
        scoped = source.startAccessingSecurityScopedResource()
        url = child.map { source.appendingPathComponent($0) } ?? source
    }
    deinit { if scoped { root.stopAccessingSecurityScopedResource() } }

    func read<T>(_ work: (URL) throws -> T) throws -> T {
        try Task.checkCancellation()
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey])
        if values?.ubiquitousItemDownloadingStatus == .notDownloaded { throw Failure.cloud }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordination: NSError?
        var result: Result<T, Error>?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordination) { actual in
            result = Result { try work(actual) }
        }
        guard let result else { throw values?.isUbiquitousItem == true ? Failure.cloud : Failure.permission }
        return try result.get()
    }
}

struct OpenVideo {
    let access: Access
    let ref: FileRef
}

struct ImportedText {
    let ref: FileRef
    let choices: [DecodedSubtitle]
}

struct LocalCopy: Identifiable, Hashable {
    let url: URL
    let name: String
    let size: Int64
    var id: URL { url }
}

enum LocalFiles {
    static var copies: URL { URL.applicationSupportDirectory.appending(path: "Media", directoryHint: .isDirectory) }

    static func copyDisplayName(_ url: URL) -> String {
        let name = url.lastPathComponent
        if name.count > 37,
           UUID(uuidString: String(name.prefix(36))) != nil,
           name[name.index(name.startIndex, offsetBy: 36)] == "-" {
            return String(name.dropFirst(37))
        }
        return name
    }

    static func localCopies() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: copies.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { UUID(uuidString: String($0.lastPathComponent.prefix(36))) != nil }
            .sorted { copyDisplayName($0).localizedStandardCompare(copyDisplayName($1)) == .orderedAscending }
    }

    static func localCopyItems() throws -> [LocalCopy] {
        try localCopies().map { url in
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return LocalCopy(url: url, name: copyDisplayName(url), size: max(0, size))
        }
    }

    static func deleteCopy(_ url: URL) throws {
        guard url.deletingLastPathComponent().standardizedFileURL == copies.standardizedFileURL else {
            throw Failure.permission
        }
        try FileManager.default.removeItem(at: url)
    }

    static func video(_ url: URL, copy: Bool) throws -> OpenVideo {
        let access = Access(url)
        return try access.read { file in
            guard ["mp4","m4v","mov","mkv","avi","webm","ts","mpg","mpeg","3gp","flv","m2ts","wmv"].contains(file.pathExtension.lowercased()) else { throw Failure.invalidType }
            let source = try FileHandle(forReadingFrom: file)
            defer { try? source.close() }
            let header = [UInt8](try source.read(upToCount: 4096) ?? Data())
            guard header.count >= 16 else { throw Failure.corrupt }
            let tag = String(decoding: header[4..<8], as: UTF8.self)
            let known = ["ftyp","moov","mdat","wide","free","skip","pnot"].contains(tag)
                || header.starts(with: [0x1a,0x45,0xdf,0xa3])
                || (header.starts(with: "RIFF".utf8) && header[8..<12].elementsEqual("AVI ".utf8))
                || header.starts(with: [0,0,1]) || header.starts(with: "FLV".utf8)
                || header.starts(with: [0x30,0x26,0xb2,0x75]) || header[0] == 0x47 || header[4] == 0x47
            guard known else { throw Failure.corrupt }
            if !copy {
                let local = url.deletingLastPathComponent().standardizedFileURL == copies.standardizedFileURL
                var ref = try FileRef.make(url, copied: local)
                if local { ref.name = copyDisplayName(url) }
                return OpenVideo(access: access, ref: ref)
            }
            var folder = copies
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            let target = folder.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
            guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw Failure.storage }
            do {
                let out = try FileHandle(forWritingTo: target)
                defer { try? out.close() }
                try source.seek(toOffset: 0)
                while let chunk = try source.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                    try Task.checkCancellation()
                    try out.write(contentsOf: chunk)
                }
                try out.synchronize()
                var ref = try FileRef.make(target, copied: true)
                ref.name = url.lastPathComponent
                return OpenVideo(access: Access(target), ref: ref)
            } catch {
                try? FileManager.default.removeItem(at: target)
                if error is CancellationError { throw error }
                throw Failure.storage
            }
        }
    }

    static func folder(_ url: URL) throws -> FileRef {
        let access = Access(url)
        return try access.read { file in
            guard try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw Failure.invalidType }
            return try FileRef.make(url)
        }
    }

    static func auto(_ folder: FileRef, video: String) throws -> FileRef? {
        let access = Access(try folder.resolve())
        return try access.read { dir in
            let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            guard let match = PlaybackRules.match(files, video: URL(fileURLWithPath: video)) else { return nil }
            var ref = folder
            ref.child = match.lastPathComponent
            ref.name = match.lastPathComponent
            ref.key = PlaybackRules.key(match)
            return ref
        }
    }

    static func subtitle(_ url: URL?, ref: FileRef?, preferred: Charset?, allCandidates: Bool = false) throws -> ImportedText {
        let root: URL
        if let url { root = url } else if let ref { root = try ref.resolve() } else { throw Failure.permission }
        let access = Access(root, child: ref?.child)
        return try access.read { file in
            guard PlaybackRules.subtitleTypes.contains(file.pathExtension.lowercased()) else { throw Failure.invalidType }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            guard try handle.seekToEnd() <= 32 * 1024 * 1024 else { throw SubtitleFailure.oversized }
            try handle.seek(toOffset: 0)
            let options = try DecodedSubtitle.read(try handle.readToEnd() ?? Data(), preferred: preferred, allCandidates: allCandidates)
            return ImportedText(ref: try ref ?? FileRef.make(root), choices: options)
        }
    }
}

func readOffMain<T>(_ work: @escaping () throws -> T) async throws -> T {
    let job = Task.detached(priority: .userInitiated) { try work() }
    return try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
}

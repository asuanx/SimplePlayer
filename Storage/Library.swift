import Foundation
#if canImport(SwiftData)
import SwiftData
#endif
#if canImport(Observation)
import Observation
#endif

struct Entry: Codable, Identifiable {
    var id = UUID()
    var video: FileRef
    var position = 0
    var duration = 0
    var updated = Date()
    var finished = false
    var subtitle: FileRef?
    var charset: Charset?
    var disabled = false
    var offset = 0
    var order = LineOrder.automatic
    var playbackRate: Double? = nil
    var audioTrackID: Int? = nil
    var audioTrackName: String? = nil
    var fillScreen: Bool? = nil
    var audioDelayMs: Int? = nil
    var continuing: Bool { !finished && position > 0 }
}

struct CaptionStyle: Codable, Equatable {
    var size = 20.0
    var foreground = [1.0, 1.0, 1.0]
    var stroke = 0.8
    var outline = [0.0, 0.0, 0.0]
    var opacity = 0.0
    var elevation = 0.0
    var spacing = 3.0
    var mode = Reading.originalFirst
}

enum CaptionStylePreset: String, CaseIterable, Identifiable {
    case standard, highContrast, cinemaYellow, softBackdrop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "标准白字"
        case .highContrast: return "黑底高对比"
        case .cinemaYellow: return "影院暖黄"
        case .softBackdrop: return "柔和轻底"
        }
    }

    private var spec: (foreground: [Double], outline: [Double], stroke: Double, opacity: Double) {
        switch self {
        case .standard:
            return ([1.0, 1.0, 1.0], [0.0, 0.0, 0.0], 0.8, 0.0)
        case .highContrast:
            return ([1.0, 1.0, 1.0], [0.0, 0.0, 0.0], 0.4, 0.75)
        case .cinemaYellow:
            return ([1.0, 0.90, 0.35], [0.0, 0.0, 0.0], 1.2, 0.0)
        case .softBackdrop:
            return ([0.96, 0.96, 0.98], [0.0, 0.0, 0.0], 0.0, 0.45)
        }
    }

    func apply(to style: inout CaptionStyle) {
        let target = spec
        style.foreground = target.foreground
        style.outline = target.outline
        style.stroke = target.stroke
        style.opacity = target.opacity
    }

    static func matching(_ style: CaptionStyle) -> CaptionStylePreset? {
        func close(_ a: [Double], _ b: [Double]) -> Bool {
            guard a.count == 3, b.count == 3 else { return false }
            return abs(a[0] - b[0]) <= 0.02 && abs(a[1] - b[1]) <= 0.02 && abs(a[2] - b[2]) <= 0.02
        }
        return allCases.first { preset in
            let target = preset.spec
            return close(style.foreground, target.foreground)
                && close(style.outline, target.outline)
                && abs(style.stroke - target.stroke) <= 0.02
                && abs(style.opacity - target.opacity) <= 0.02
        }
    }
}

#if canImport(SwiftData)
@Model final class Watch {
    @Attribute(.unique) var id: UUID
    var data: Data
    init(id: UUID, data: Data) {
        self.id = id
        self.data = data
    }
}

@Model final class EncodingChoice {
    @Attribute(.unique) var fileKey: String
    var charset: String
    init(key: String, charset: Charset) {
        fileKey = key
        self.charset = charset.rawValue
    }
}

@MainActor @Observable final class Library {
    private var context: ModelContext?
    var entries: [Entry] = []
    var failed = false

    convenience init(inMemory: Bool = false) {
        self.init(config: ModelConfiguration(isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none))
    }

    init(config: ModelConfiguration) {
        do {
            let container = try ModelContainer(for: Watch.self, EncodingChoice.self, configurations: config)
            let db = ModelContext(container)
            let rows = try db.fetch(FetchDescriptor<Watch>())
            let decoder = JSONDecoder()
            entries = rows.compactMap { try? decoder.decode(Entry.self, from: $0.data) }
                .sorted { $0.updated > $1.updated }
            context = db
        } catch { failed = true }
    }

    func charset(for key: String) -> Charset? {
        guard let context else { return nil }
        let query = FetchDescriptor<EncodingChoice>(predicate: #Predicate { $0.fileKey == key })
        guard let found = try? context.fetch(query).first else { return nil }
        return Charset(rawValue: found.charset)
    }

    func rememberCharset(_ encoding: Charset, for key: String) {
        guard let context else { return }
        do {
            let query = FetchDescriptor<EncodingChoice>(predicate: #Predicate { $0.fileKey == key })
            if let row = try context.fetch(query).first { row.charset = encoding.rawValue }
            else { context.insert(EncodingChoice(key: key, charset: encoding)) }
            try context.save()
        } catch { context.rollback(); failed = true }
    }

    func save(_ value: Entry) {
        guard let context else { failed = true; return }
        do {
            let data = try JSONEncoder().encode(value)
            let id = value.id
            let query = FetchDescriptor<Watch>(predicate: #Predicate { $0.id == id })
            if let row = try context.fetch(query).first { row.data = data }
            else { context.insert(Watch(id: id, data: data)) }
            try context.save()
            var updated = entries
            updated.removeAll { $0.id == value.id }
            updated.append(value)
            updated.sort { $0.updated > $1.updated }
            entries = updated
        } catch { context.rollback(); failed = true }
    }

    func setFinished(_ id: UUID, finished: Bool) {
        guard var entry = entries.first(where: { $0.id == id }) else { return }
        entry.finished = finished
        entry.position = finished ? max(entry.position, entry.duration) : 0
        save(entry)
    }

    func removeByVideoKey(_ key: String) {
        let ids = entries.filter { $0.video.key == key }.map(\.id)
        for id in ids { remove(id) }
    }

    func remove(_ id: UUID? = nil) {
        guard let context else { failed = true; return }
        do {
            if let targetID = id {
                if let key = entries.first(where: { $0.id == targetID })?.subtitle?.key,
                   !entries.contains(where: { $0.id != targetID && $0.subtitle?.key == key }) {
                    let query = FetchDescriptor<EncodingChoice>(predicate: #Predicate { $0.fileKey == key })
                    for row in try context.fetch(query) { context.delete(row) }
                }
                let watchQuery = FetchDescriptor<Watch>(predicate: #Predicate { $0.id == targetID })
                for row in try context.fetch(watchQuery) { context.delete(row) }
                try context.save()
                var updated = entries
                updated.removeAll { $0.id == targetID }
                entries = updated
            } else {
                try context.delete(model: EncodingChoice.self)
                try context.delete(model: Watch.self)
                try context.save()
                entries = []
            }
        } catch { context.rollback(); failed = true }
    }
}
#endif

#if canImport(Observation)
@MainActor @Observable final class Preferences {
    private let defaults: UserDefaults
    var history: Bool { didSet { defaults.set(!history, forKey: "noHistory") } }
    var gestures: Bool { didSet { defaults.set(!gestures, forKey: "noGestures") } }
    var lock: Bool { didSet { defaults.set(lock, forKey: "lock") } }
    var rate: Double {
        didSet {
            let valid = PlaybackRules.clampPlaybackRate(rate)
            if !rate.isFinite || abs(rate - valid) > 0.0001 { rate = valid }
            else { defaults.set(valid, forKey: "rate") }
        }
    }
    var skipInterval: Int {
        didSet {
            let valid = PlaybackRules.clampSkipInterval(skipInterval)
            if skipInterval != valid { skipInterval = valid }
            else { defaults.set(valid, forKey: "skipInterval") }
        }
    }
    var longPressSpeed: Double {
        didSet {
            let valid = PlaybackRules.clampLongPressSpeed(longPressSpeed)
            if abs(longPressSpeed - valid) > 0.001 { longPressSpeed = valid }
            else { defaults.set(valid, forKey: "longPressSpeed") }
        }
    }
    var showRemainingTime: Bool { didSet { defaults.set(showRemainingTime, forKey: "showRemainingTime") } }
    var rememberVideoSettings: Bool { didSet { defaults.set(!rememberVideoSettings, forKey: "noRememberVideoSettings") } }
    var folder: FileRef? { didSet { defaults.set(folder.flatMap { try? JSONEncoder().encode($0) }, forKey: "folder") } }
    var style: CaptionStyle { didSet { defaults.set(try? JSONEncoder().encode(style), forKey: "style") } }

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        history = !d.bool(forKey: "noHistory")
        gestures = !d.bool(forKey: "noGestures")
        lock = d.bool(forKey: "lock")
        rate = PlaybackRules.clampPlaybackRate(d.object(forKey: "rate") as? Double ?? 1)
        skipInterval = PlaybackRules.clampSkipInterval(d.object(forKey: "skipInterval") as? Int ?? 10)
        longPressSpeed = PlaybackRules.clampLongPressSpeed(d.object(forKey: "longPressSpeed") as? Double ?? 2.0)
        showRemainingTime = d.bool(forKey: "showRemainingTime")
        rememberVideoSettings = !d.bool(forKey: "noRememberVideoSettings")
        folder = d.data(forKey: "folder").flatMap { try? JSONDecoder().decode(FileRef.self, from: $0) }
        style = d.data(forKey: "style").flatMap { try? JSONDecoder().decode(CaptionStyle.self, from: $0) } ?? CaptionStyle()
    }

    func reset() {
        style = CaptionStyle()
        rate = 1
        skipInterval = 10
        longPressSpeed = 2.0
        showRemainingTime = false
        rememberVideoSettings = true
        gestures = true
        folder = nil
    }
}
#endif

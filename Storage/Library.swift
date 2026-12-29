import Foundation
import SwiftData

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
    var continuing: Bool { !finished && position > 0 }
}

@Model final class Watch {
    @Attribute(.unique) var id: UUID
    var data: Data
    init(id: UUID, data: Data) {
        self.id = id
        self.data = data
    }
}

@MainActor @Observable final class Library {
    private var context: ModelContext?
    var entries: [Entry] = []
    var failed = false

    init(inMemory: Bool = false) {
        do {
            let config = ModelConfiguration(isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
            let container = try ModelContainer(for: Watch.self, configurations: config)
            let db = ModelContext(container)
            context = db
            entries = try db.fetch(FetchDescriptor<Watch>()).map { try JSONDecoder().decode(Entry.self, from: $0.data) }
                .sorted { $0.updated > $1.updated }
        } catch { failed = true }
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
            entries.removeAll { $0.id == value.id }
            entries.insert(value, at: 0)
        } catch { context.rollback(); failed = true }
    }

    func remove(_ id: UUID? = nil) {
        guard let context else { failed = true; return }
        do {
            for row in try context.fetch(FetchDescriptor<Watch>()) where id == nil || row.id == id {
                context.delete(row)
            }
            try context.save()
            entries.removeAll { id == nil || $0.id == id }
        } catch { context.rollback(); failed = true }
    }
}

struct CaptionStyle: Codable, Equatable {
    var size = 23.0
    var foreground = [1.0, 1.0, 1.0]
    var stroke = 1.6
    var outline = [0.0, 0.0, 0.0]
    var opacity = 0.18
    var elevation = 0.0
    var spacing = 3.0
    var mode = Reading.originalFirst
}

@MainActor @Observable final class Preferences {
    private let defaults = UserDefaults.standard
    var history: Bool { didSet { defaults.set(!history, forKey: "noHistory") } }
    var gestures: Bool { didSet { defaults.set(!gestures, forKey: "noGestures") } }
    var lock: Bool { didSet { defaults.set(lock, forKey: "lock") } }
    var rate: Double { didSet { defaults.set(rate, forKey: "rate") } }
    var folder: FileRef? { didSet { defaults.set(folder.flatMap { try? JSONEncoder().encode($0) }, forKey: "folder") } }
    var style: CaptionStyle { didSet { defaults.set(try? JSONEncoder().encode(style), forKey: "style") } }

    init() {
        let d = UserDefaults.standard
        history = !d.bool(forKey: "noHistory")
        gestures = !d.bool(forKey: "noGestures")
        lock = d.bool(forKey: "lock")
        rate = d.object(forKey: "rate") as? Double ?? 1
        folder = d.data(forKey: "folder").flatMap { try? JSONDecoder().decode(FileRef.self, from: $0) }
        style = d.data(forKey: "style").flatMap { try? JSONDecoder().decode(CaptionStyle.self, from: $0) } ?? CaptionStyle()
    }
}

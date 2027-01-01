import SwiftUI
import UniformTypeIdentifiers

enum Pick: String, Identifiable {
    case video, copy, allVideo, subtitle, allText, folder
    var id: String { rawValue }
    var types: [UTType] {
        switch self {
        case .folder: return [.folder]
        case .allText, .allVideo: return [.item]
        case .video, .copy: return [.movie, .video] + ["mkv", "avi", "webm", "m4v", "ts", "flv", "m2ts", "wmv", "mpg", "mpeg", "3gp"].compactMap { UTType(filenameExtension: $0) }
        case .subtitle: return [.text] + PlaybackRules.subtitleTypes.compactMap { UTType(filenameExtension: $0) }
        }
    }
}

struct FilePicker: UIViewControllerRepresentable {
    let kind: Pick
    let selected: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    init(_ kind: Pick, selected: @escaping (URL) -> Void) { self.kind = kind; self.selected = selected }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var owner: FilePicker
        init(_ owner: FilePicker) { self.owner = owner }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { owner.dismiss() }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            owner.dismiss()
            if let url = urls.first { owner.selected(url) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: kind.types, asCopy: false)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        context.coordinator.owner = self
    }
}

private struct Copies: View {
    let library: Library
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var files: [LocalCopy]?
    @State private var failed = false
    @State private var pendingDelete: LocalCopy?
    @State private var deleteError: String?
    @State private var query = ""
    @State private var searchEnabled = false

    private var totalBytes: Int64 {
        (files ?? []).reduce(0) { $0 + $1.size }
    }

    private var visibleFiles: [LocalCopy] {
        guard let files else { return [] }
        return files.filter { PlaybackRules.matchesSearch(name: $0.name, query: query) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let files {
                    if files.isEmpty {
                        ContentUnavailableView("没有本机副本", systemImage: "folder")
                    } else if searchEnabled {
                        copiesList(files)
                            .searchable(text: $query, prompt: "搜索本机副本")
                    } else {
                        copiesList(files)
                    }
                } else if failed {
                    ContentUnavailableView("无法读取副本，请检查存储空间", systemImage: "exclamationmark.triangle")
                } else { ProgressView() }
            }
            .navigationTitle("本机副本")
            .toolbar { Button("完成") { dismiss() } }
            .confirmationDialog(
                "删除此本机副本？删除后无法恢复，原「文件」中的视频不受影响。",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { item in
                Button("删除副本", role: .destructive) { remove(item) }
            }
            .alert("无法删除副本", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button("好", role: .cancel) { deleteError = nil }
            } message: { Text(deleteError ?? "") }
            .task {
                do {
                    let loaded = try await readOffMain { try LocalFiles.localCopyItems() }
                    searchEnabled = loaded.count >= 5
                    files = loaded
                } catch { failed = true }
            }
            .onChange(of: files?.isEmpty == true) { _, empty in
                if empty && !query.isEmpty { query = "" }
            }
        }
    }

    @ViewBuilder private func copiesList(_ allFiles: [LocalCopy]) -> some View {
        if visibleFiles.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                Section {
                    ForEach(visibleFiles) { file in
                        Button { open(file.url) } label: {
                            HStack(spacing: 12) {
                                Text(file.name)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("删除", role: .destructive) { pendingDelete = file }
                        }
                    }
                } footer: {
                    Text("共 \(allFiles.count) 个视频，占用 \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))。左划可删除副本以释放空间。")
                }
            }
        }
    }

    private func remove(_ item: LocalCopy) {
        pendingDelete = nil
        Task {
            do {
                try await readOffMain { try LocalFiles.deleteCopy(item.url) }
                files?.removeAll { $0.id == item.id }
                library.removeByVideoKey("copy/" + item.url.lastPathComponent)
            } catch {
                deleteError = Failure.storage.localizedDescription
            }
        }
    }
}

struct Home: View {
    let session: Session
    let privacy: Privacy
    @Binding var showing: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var picker: Pick?
    @State private var settings = false
    @State private var confirm = false
    @State private var copies = false
    @State private var query = ""
    #if DEBUG && targetEnvironment(simulator)
    @State private var launchedFixture = false
    #endif

    private var entries: [Entry] { session.prefs.history ? session.library.entries : [] }
    private var filteredEntries: [Entry] {
        entries.filter { PlaybackRules.matchesSearch(name: $0.video.name, query: query) }
    }
    private var emptyDescription: LocalizedStringKey {
        if !session.prefs.history {
            return textSize.isAccessibilitySize ? "播放记录已关闭" : "播放记录已关闭。从「文件」打开，随时添加字幕。"
        }
        return textSize.isAccessibilitySize ? "可添加字幕" : "从「文件」打开，随时添加字幕。"
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("本地视频")
                        } icon: {
                            Image(systemName: "play.rectangle.on.rectangle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.tint)
                        }
                    } description: {
                        Text(emptyDescription)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } actions: {
                        Button("选择视频") { picker = .video }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .accessibilityIdentifier("chooseVideo")
                        #if DEBUG && targetEnvironment(simulator)
                        if ProcessInfo.processInfo.environment["SYNTHETIC_VIDEO"] != nil && !launchedFixture {
                            Button("打开合成样片") { launchFixture() }
                                .accessibilityIdentifier("openFixture")
                        }
                        #endif
                    }
                } else {
                    Group {
                        if filteredEntries.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ContentUnavailableView.search(text: query)
                        } else {
                            List {
                                rows("继续播放", filteredEntries.filter(\.continuing))
                                rows("最近播放", filteredEntries.filter { !$0.continuing })
                            }
                        }
                    }
                    .searchable(text: $query, prompt: "搜索历史记录")
                }
            }
            .navigationTitle("播放器")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button("选择视频") { picker = .video }
                        Button("显示所有文件") { picker = .allVideo }
                        Button("复制到应用") { confirm = true }
                        Button("查看本机副本") { copies = true }
                    } label: { Label("打开视频", systemImage: "folder.badge.plus") }
                    .accessibilityIdentifier("openMenu")
                    Button { settings = true } label: { Label("设置", systemImage: "gearshape") }
                        .accessibilityIdentifier("settings")
                }
            }
            .confirmationDialog("复制会额外占用与视频等量的本机存储空间，清空历史不会删除副本。", isPresented: $confirm, titleVisibility: .visible) {
                Button("选择并复制") { picker = .copy }
            }
            .sheet(item: $picker) { kind in
                FilePicker(kind) { url in
                    session.open(url, copy: kind == .copy)
                    showing = true
                }
            }
            .sheet(isPresented: $copies) {
                Copies(library: session.library) { file in
                    copies = false
                    session.open(file)
                    showing = true
                }
            }
            .sheet(isPresented: $settings) { Settings(session: session, privacy: privacy) }
            .navigationDestination(isPresented: $showing) { Player(session: session) }
            .onChange(of: showing) { _, value in
                if value {
                    settings = false
                    copies = false
                    picker = nil
                    ScreenOrientation.allowPlayerOrientations()
                } else {
                    ScreenOrientation.lockPortrait()
                    session.close()
                }
            }
            .onAppear {
                if !showing { ScreenOrientation.lockPortrait() }
            }
            .onChange(of: entries.isEmpty) { _, empty in
                if empty && !query.isEmpty { query = "" }
            }
            .alert("记录保存失败", isPresented: Binding(get: { session.library.failed }, set: { session.library.failed = $0 })) {
                Button("了解", role: .cancel) { session.library.failed = false }
            } message: { Text("请检查存储空间，重新打开播放器后重试。") }
        }
    }

    @ViewBuilder private func rows(_ title: LocalizedStringKey, _ list: [Entry]) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(list) { entry in
                    Button {
                        session.open(restore: entry)
                        showing = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: entry.finished ? "checkmark.circle.fill" : "play.circle.fill")
                                .font(.title).foregroundStyle(entry.finished ? Color.secondary : Color.accentColor)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.video.name).lineLimit(2).truncationMode(.middle)
                                    .multilineTextAlignment(.leading)
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 8) {
                                        progress(entry)
                                        if entry.subtitle != nil && !entry.disabled {
                                            Image(systemName: "captions.bubble")
                                                .font(.caption)
                                                .accessibilityLabel("已关联字幕")
                                        }
                                        Spacer()
                                        Text(entry.updated, style: .relative)
                                    }
                                    VStack(alignment: .leading) {
                                        HStack(spacing: 6) {
                                            progress(entry)
                                            if entry.subtitle != nil && !entry.disabled {
                                                Image(systemName: "captions.bubble")
                                                    .font(.caption)
                                                    .accessibilityLabel("已关联字幕")
                                            }
                                        }
                                        Text(entry.updated, style: .relative)
                                    }
                                }
                                .font(.subheadline).foregroundStyle(.secondary)
                                if entry.continuing && entry.duration > 0 {
                                    ProgressView(value: Double(min(entry.position, entry.duration)),
                                                 total: Double(entry.duration))
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if entry.continuing {
                            Button {
                                session.open(restore: entry, fromStart: true)
                                showing = true
                            } label: { Label("从头播放", systemImage: "arrow.counterclockwise") }
                        }
                        Button {
                            session.library.setFinished(entry.id, finished: !entry.finished)
                        } label: {
                            Label(entry.finished ? "标为未看完" : "标为已看完",
                                  systemImage: entry.finished ? "arrow.uturn.backward.circle" : "checkmark.circle")
                        }
                        Button(role: .destructive) { session.library.remove(entry.id) } label: {
                            Label("移除", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            session.library.setFinished(entry.id, finished: !entry.finished)
                        } label: {
                            Label(entry.finished ? "标为未看完" : "标为已看完",
                                  systemImage: entry.finished ? "arrow.uturn.backward.circle" : "checkmark.circle")
                        }
                        .tint(entry.finished ? .orange : .green)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("移除", role: .destructive) { session.library.remove(entry.id) }
                    }
                }
            }
        }
    }

    private func progress(_ entry: Entry) -> some View {
        Text(entry.finished ? "已看完" : "\(playbackTime(entry.position)) / \(playbackTime(entry.duration))")
            .monospacedDigit()
    }

    #if DEBUG && targetEnvironment(simulator)
    private func launchFixture() {
        guard !launchedFixture else { return }
        let env = ProcessInfo.processInfo.environment
        guard let name = env["SYNTHETIC_VIDEO"], ["av.mp4", "hevc.mov", "av.mkv", "legacy.avi", "broken.mp4",
                                                    "First Light.mp4", "First Light.mkv", "Daybreak.mp4"].contains(name) else { return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Generated").appendingPathComponent(name)
        launchedFixture = true
        session.open(url, forceVLC: env["FORCE_VLC"] == "1")
        showing = true
    }
    #endif
}

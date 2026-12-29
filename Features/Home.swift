import SwiftUI
import UniformTypeIdentifiers

enum Pick: String, Identifiable {
    case video, copy, allVideo, subtitle, allText, folder
    var id: String { rawValue }
    var types: [UTType] {
        switch self {
        case .folder: return [.folder]
        case .allText, .allVideo: return [.item]
        case .video, .copy: return [.movie, .video] + ["mkv","avi","webm","m4v","ts"].compactMap { UTType(filenameExtension: $0) }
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
        let owner: FilePicker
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
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

private struct Copies: View {
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL]?
    @State private var failed = false
    var body: some View {
        NavigationStack {
            Group {
                if let files {
                    if files.isEmpty {
                        ContentUnavailableView("没有本机副本", systemImage: "folder")
                    } else {
                        List(files, id: \.self) { file in
                            Button(String(file.lastPathComponent.dropFirst(37))) { open(file) }
                                .frame(minHeight: 44)
                        }
                    }
                } else if failed {
                    ContentUnavailableView("无法读取副本，请检查存储空间", systemImage: "exclamationmark.triangle")
                } else { ProgressView() }
            }
            .navigationTitle("本机副本")
            .toolbar { Button("完成") { dismiss() } }
            .task {
                do { files = try await readOffMain { try LocalFiles.localCopies() } }
                catch { failed = true }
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
    #if DEBUG && targetEnvironment(simulator)
    @State private var launchedFixture = false
    #endif

    private var entries: [Entry] { session.prefs.history ? session.library.entries : [] }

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
                        Text(textSize.isAccessibilitySize ? "可添加字幕" : "从「文件」打开，随时添加字幕。")
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } actions: {
                        Button("选择视频") { picker = .video }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .accessibilityIdentifier("chooseVideo")
                    }
                } else {
                    List {
                        rows("继续播放", entries.filter(\.continuing))
                        rows("最近播放", entries.filter { !$0.continuing })
                    }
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
                Copies { file in
                    copies = false
                    session.open(file)
                    showing = true
                }
            }
            .sheet(isPresented: $settings) { Settings(session: session, privacy: privacy) }
            .navigationDestination(isPresented: $showing) { Player(session: session) }
            .onChange(of: showing) { _, value in if !value { session.close() } }
            .alert("记录保存失败", isPresented: Binding(get: { session.library.failed }, set: { session.library.failed = $0 })) {
                Button("了解", role: .cancel) { session.library.failed = false }
            } message: { Text("请检查存储空间，重新打开播放器后重试。") }
            #if DEBUG && targetEnvironment(simulator)
            .task { launchFixture() }
            #endif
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
                                        Spacer()
                                        Text(entry.updated, style: .relative)
                                    }
                                    VStack(alignment: .leading) {
                                        progress(entry)
                                        Text(entry.updated, style: .relative)
                                    }
                                }
                                .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .swipeActions { Button("移除", role: .destructive) { session.library.remove(entry.id) } }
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

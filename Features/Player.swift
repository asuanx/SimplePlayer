import SwiftUI

private enum PlaybackPanel: String, Identifiable {
    case adjustments, captions
    var id: Self { self }
}

struct Player: View {
    @Bindable var session: Session
    @State private var picker: Pick?
    @State private var panel: PlaybackPanel?
    @State private var expanded = false

    private var title: String {
        guard let name = session.entry?.video.name else { return String(localized: "播放") }
        return (name as NSString).deletingPathExtension
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let native = session.engine as? NativeEngine {
                NativeSurface(engine: native, session: session)
                    .id(ObjectIdentifier(native))
            } else if let other = session.engine as? CompatibleEngine {
                CompatiblePlayer(engine: other, session: session, expanded: $expanded)
                    .id(ObjectIdentifier(other))
            }
            if session.phase == .loading {
                ProgressView("正在打开…").tint(.white).allowsHitTesting(false)
            } else if session.phase == .failed {
                Button("重新选择文件") { picker = .allVideo }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            PlaybackNotice(session: session).allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(expanded ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(expanded)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                captionsMenu
                playbackMenu
            }
        }
        .sheet(item: $picker) { kind in
            FilePicker(kind) { url in
                if kind == .subtitle || kind == .allText {
                    session.loadText(url: url)
                } else {
                    session.open(url, restore: session.phase == .failed ? session.source : nil)
                }
            }
        }
        .sheet(item: $panel) { panel in
            switch panel {
            case .adjustments: PlaybackAdjustments(session: session)
            case .captions: CaptionSettings(session: session)
            }
        }
        .sheet(isPresented: Binding(get: { session.pending != nil }, set: { if !$0 { session.pending = nil } })) {
            if let pending = session.pending { EncodingSheet(session: session, item: pending) }
        }
        .alert(session.subtitleIssue ? "字幕未更换" : "无法播放",
               isPresented: Binding(get: { session.issue != nil }, set: { if !$0 { session.issue = nil } })) {
            Button("重新选择文件") {
                picker = session.subtitleIssue ? .allText : .allVideo
                session.subtitleIssue = false
            }
            Button("取消", role: .cancel) { session.subtitleIssue = false }
        } message: { Text(session.issue ?? "") }
        .onChange(of: session.phase) { _, phase in
            if phase == .failed || phase == .loading { expanded = false }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: session.entry?.id, initial: true) { _, id in
            guard id != nil, let name = ProcessInfo.processInfo.environment["SYNTHETIC_VIDEO"] else { return }
            let scenic = ["First Light.mp4", "First Light.mkv", "Daybreak.mp4"].contains(name)
            let file = scenic ? "Lake.srt" : "captions.srt"
            session.loadText(url: Bundle.main.bundleURL.appendingPathComponent("Generated/\(file)"))
        }
        #endif
    }

    private var captionsMenu: some View {
        Menu {
            Section {
                Button {
                    picker = .subtitle
                } label: {
                    Label(session.entry?.subtitle == nil ? "选择字幕" : "更换字幕", systemImage: "folder")
                }
                Button { picker = .allText } label: {
                    Label("显示所有文件", systemImage: "doc")
                }
            }
            if let ref = session.entry?.subtitle {
                Section {
                    Button { session.toggleSubtitle() } label: {
                        Label(session.enabled ? "关闭字幕" : "启用字幕",
                              systemImage: session.enabled ? "eye.slash" : "eye")
                    }
                    if session.active.isEmpty && session.timeline != nil {
                        Button { session.jumpToFirstCaption() } label: {
                            Label("跳到首条", systemImage: "backward.end")
                        }
                    }
                    Button { session.loadText(ref: ref, choose: true) } label: {
                        Label("重新选择编码", systemImage: "character.book.closed")
                    }
                } header: { Text(ref.name) }
            }
            Button { panel = .captions } label: {
                Label("同步和样式", systemImage: "slider.horizontal.3")
            }
        } label: {
            Label("字幕", systemImage: session.enabled ? "captions.bubble.fill" : "captions.bubble")
        }
        .disabled(session.entry == nil)
        .accessibilityValue(session.enabled ? "已开启" : "已关闭")
        .accessibilityIdentifier("captionsMenu")
    }

    private var playbackMenu: some View {
        Menu {
            Section {
                Button { panel = .adjustments } label: {
                    Label("播放调节", systemImage: "slider.horizontal.3")
                }
                Menu {
                    Picker("播放速度", selection: Binding(get: { session.rate }, set: session.setSpeed)) {
                        ForEach(speeds, id: \.self) { speed in Text(speedLabel(speed)).tag(speed) }
                    }.pickerStyle(.inline)
                } label: {
                    Label("播放速度 · \(speedLabel(session.rate))", systemImage: "speedometer")
                }
                if !session.tracks.isEmpty {
                    Menu {
                        Picker("音轨", selection: Binding(get: { session.selected }, set: session.select)) {
                            ForEach(session.tracks) { track in Text(track.name).tag(track.id) }
                        }.pickerStyle(.inline)
                    } label: { Label("音轨", systemImage: "waveform") }
                }
                Toggle(isOn: $session.fill) {
                    Label("填充画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }
            Button { picker = .video } label: { Label("打开其他视频", systemImage: "folder") }
        } label: {
            Label("更多", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("playbackMenu")
    }
}

/// Confirmation has a short lifetime. The complete, actionable details stay
/// available in the captions sheet even when the picture has no current cue.
private struct PlaybackNotice: View {
    let session: Session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.verticalSizeClass) private var vertical
    @State private var confirmed = false
    @State private var mutedNotice = false

    private var event: UUID? {
        session.phase == .loading || session.phase == .failed ? nil : session.captionEvent
    }

    var body: some View {
        VStack(spacing: 6) {
            if session.reading {
                ProgressView("读取字幕…")
            } else if confirmed && session.enabled, let timeline = session.timeline {
                VStack(spacing: 3) {
                    Text(session.entry?.subtitle?.name ?? "").font(.subheadline.weight(.medium))
                        .lineLimit(1).truncationMode(.middle)
                    Text("\(timeline.cues.count) 条 · 首条 \(timestamp(session.firstTime, precise: true)) · 已开启")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("captionReceipt")
            }
            if mutedNotice { Label("视频没有音轨", systemImage: "speaker.slash") }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.black.opacity(confirmed || mutedNotice || session.reading ? 0.66 : 0),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, vertical == .compact ? 2 : 18)
        .task(id: event) {
            confirmed = event != nil
            guard confirmed else { return }
            if voiceOver, let timeline = session.timeline {
                let message = "\(session.entry?.subtitle?.name ?? "")，\(timeline.cues.count) 条，首条 \(timestamp(session.firstTime, precise: true))，已开启"
                UIAccessibility.post(notification: .announcement, argument: message)
            }
            do { try await Task.sleep(for: .seconds(voiceOver ? 7 : 3.5)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { confirmed = false }
        }
        .task(id: session.silent) {
            mutedNotice = session.silent
            guard mutedNotice else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            mutedNotice = false
        }
    }
}

import SwiftUI

private enum PlaybackPanel: String, Identifiable {
    case adjustments, captions
    var id: Self { self }
}

struct Player: View {
    @Bindable var session: Session
    @State private var picker: Pick?
    @State private var reselecting = false
    @State private var panel: PlaybackPanel?
    @State private var expanded = false
    @State private var autoLandscape = false
    @State private var confirmed = false
    @State private var mutedNotice = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.verticalSizeClass) private var verticalSize

    private var event: UUID? {
        session.phase == .loading || session.phase == .failed ? nil : session.captionEvent
    }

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
                ContentUnavailableView {
                    Label("无法播放", systemImage: "exclamationmark.triangle")
                } description: {
                    if let reason = session.failureReason { Text(reason) }
                } actions: {
                    Button("重新选择文件") {
                        reselecting = true
                        picker = .allVideo
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    if session.canRetry {
                        Button("重试") { session.retry() }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(expanded ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(expanded)
        .toolbar {
            if session.reading || (confirmed && session.enabled) || mutedNotice {
                ToolbarItem(placement: .principal) { playbackNotice }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                captionsMenu
                playbackMenu
            }
        }
        .task(id: event) {
            confirmed = event != nil
            guard confirmed else { return }
            if voiceOver, let timeline = session.timeline {
                let message = "\(session.entry?.subtitle?.name ?? "")，\(timeline.cues.count) 条，首条 \(timestamp(session.firstTime, precise: true))，已开启"
                UIAccessibility.post(notification: .announcement, argument: message)
            }
            do { try await Task.sleep(for: .seconds(voiceOver ? 7 : 3.5)) } catch { return }
            confirmed = false
        }
        .task(id: session.silent) {
            mutedNotice = session.silent
            guard mutedNotice else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            mutedNotice = false
        }
        .sheet(item: $picker) { kind in
            FilePicker(kind) { url in
                if kind == .subtitle || kind == .allText {
                    session.loadText(url: url)
                } else {
                    let restoreEntry = reselecting ? session.source : nil
                    reselecting = false
                    session.open(url, restore: restoreEntry)
                }
            }
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
        }
        .sheet(item: $panel) { panel in
            switch panel {
            case .adjustments: PlaybackAdjustments(session: session).preferredColorScheme(.dark)
            case .captions: CaptionSettings(session: session).preferredColorScheme(.dark)
            }
        }
        .sheet(isPresented: Binding(get: { session.pending != nil }, set: { if !$0 { session.pending = nil } })) {
            if let pending = session.pending { EncodingSheet(session: session, item: pending).preferredColorScheme(.dark) }
        }
        .alert(session.subtitleIssue ? (session.timeline == nil ? "无法加载字幕" : "字幕未更换") : "无法播放",
               isPresented: Binding(get: { session.issue != nil }, set: { if !$0 { session.issue = nil } })) {
            Button("重新选择文件") {
                if session.subtitleIssue {
                    picker = .allText
                } else {
                    reselecting = true
                    picker = .allVideo
                }
                session.subtitleIssue = false
            }
            if !session.subtitleIssue && session.canRetry {
                Button("重试") {
                    session.subtitleIssue = false
                    session.retry()
                }
            }
            Button("取消", role: .cancel) { session.subtitleIssue = false }
        } message: { Text(session.issue ?? "") }
        .onChange(of: session.phase) { _, phase in
            if phase == .failed || phase == .loading { expanded = false }
        }
        .onChange(of: expanded) { _, full in
            if full {
                if session.isLandscapeVideo && !ScreenOrientation.isLandscape {
                    autoLandscape = true
                    ScreenOrientation.enterLandscape()
                }
            } else if autoLandscape {
                autoLandscape = false
                ScreenOrientation.restorePortrait()
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: session.entry?.id, initial: true) { _, id in
            guard id != nil, let name = ProcessInfo.processInfo.environment["SYNTHETIC_VIDEO"],
                  session.entry?.video.name == name, session.entry?.subtitle == nil,
                  session.entry?.disabled == false else { return }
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
                    if session.enabled {
                        Menu {
                            Picker("显示方式", selection: Binding(get: { session.prefs.style.mode }, set: { session.prefs.style.mode = $0 })) {
                                ForEach(Reading.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                            }.pickerStyle(.inline)
                        } label: {
                            Label("显示方式 · \(session.prefs.style.mode.rawValue)", systemImage: "text.bubble")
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
                    } label: {
                        Label(session.selectedTrackName.map { "音轨 · \($0)" } ?? "音轨", systemImage: "waveform")
                    }
                }
                Toggle(isOn: $session.fill) {
                    Label("填充画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
                Button {
                    autoLandscape = false
                    if verticalSize == .compact {
                        ScreenOrientation.restorePortrait()
                    } else {
                        ScreenOrientation.enterLandscape()
                    }
                } label: {
                    Label(verticalSize == .compact ? "竖屏观看" : "横屏观看",
                          systemImage: verticalSize == .compact ? "rotate.left" : "rotate.right")
                }
                Menu {
                    Picker("定时停止", selection: Binding(get: { session.sleepTimer }, set: session.setSleepTimer)) {
                        ForEach(SleepTimer.allCases) { option in Text(LocalizedStringKey(option.label)).tag(option) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(session.sleepMenuLabel, systemImage: "moon.zzz")
                }
            }
            if session.engine != nil {
                Button { session.restart() } label: { Label("从头播放", systemImage: "arrow.counterclockwise") }
            }
            Button {
                reselecting = false
                picker = .video
            } label: { Label("打开其他视频", systemImage: "folder") }
        } label: {
            Label("更多", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("playbackMenu")
    }

    // Keep the confirmation in the system title slot, outside the video.
    @ViewBuilder private var playbackNotice: some View {
        if session.reading {
            ProgressView().accessibilityLabel("读取字幕")
        } else if confirmed && session.enabled, let timeline = session.timeline {
            let first = timestamp(session.firstTime, precise: true)
            let time = session.firstTime < 3600000 ? String(first.dropFirst(3)) : first
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    Text(session.entry?.subtitle?.name ?? "").truncationMode(.middle)
                    Text("已开启").foregroundStyle(.secondary).layoutPriority(1)
                }.font(.subheadline.weight(.medium))
                Text("\(timeline.cues.count) 条 · 首条 \(time)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.9)
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("captionReceipt")
        } else if mutedNotice {
            Label("视频没有音轨", systemImage: "speaker.slash")
                .font(.subheadline.weight(.medium)).lineLimit(1)
        }
    }
}

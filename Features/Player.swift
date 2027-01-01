import SwiftUI

private enum PlaybackPanel: String, Identifiable {
    case adjustments, captions, chapters
    var id: Self { self }
}

private enum ActiveSheet: String, Identifiable {
    case adjustments, captions, chapters, encoding
    var id: String { rawValue }
}

struct Player: View {
    @Bindable var session: Session
    @State private var picker: Pick?
    @State private var reselecting = false
    @State private var panel: PlaybackPanel?
    @State private var captionPath: [CaptionRoute] = []
    @State private var expanded = false
    @State private var confirmed = false
    @State private var announcedEvent: UUID?
    @State private var mutedNotice = false
    @State private var containerWidth: CGFloat = 0
    @State private var lastOpenEvent: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var event: UUID? {
        session.phase == .loading || session.phase == .failed ? nil : session.captionEvent
    }

    private var isLandscape: Bool { verticalSize == .compact }
    private var immersive: Bool { (session.engine != nil || session.phase == .loading) && (expanded || isLandscape) }
    private var activeModal: ActiveSheet? {
        if session.pending != nil { return .encoding }
        switch panel {
        case .adjustments: return .adjustments
        case .captions: return .captions
        case .chapters: return .chapters
        case nil: return nil
        }
    }
    private var showSidePanel: Bool { isLandscape && activeModal != nil }
    private var sideDrawerWidth: CGFloat {
        guard containerWidth > 0 else { return 340 }
        let preferred = max(containerWidth * 0.45, 300)
        return min(preferred, max(300, containerWidth * 0.52))
    }

    private var title: String {
        guard let name = session.entry?.video.name else { return String(localized: "播放") }
        return (name as NSString).deletingPathExtension
    }

    private var immersiveNoticeText: String? {
        if session.reading { return String(localized: "正在读取字幕…") }
        if confirmed && session.enabled, let timeline = session.timeline {
            let first = timestamp(session.firstTime, precise: true)
            let time = session.firstTime < 3600000 ? String(first.dropFirst(3)) : first
            return "\(session.entry?.subtitle?.name ?? "") · \(timeline.cues.count) 条 · 首条 \(time)"
        }
        if mutedNotice { return String(localized: "视频没有音轨") }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("playerStage")
                .accessibilityHidden(showSidePanel && voiceOver)
                .ignoresSafeArea(.keyboard)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { containerWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in containerWidth = width }
            }
        }
        .overlay(alignment: .trailing) {
            if showSidePanel {
                SideDrawer(width: sideDrawerWidth, extendsToTopEdge: immersive, onDismiss: dismissDrawer) {
                    drawerContent
                }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showSidePanel)
        .environment(\.colorScheme, .dark)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(immersive ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(immersive)
        .toolbar {
            if !immersive {
                if session.reading || (confirmed && session.enabled) || mutedNotice {
                    ToolbarItem(placement: .principal) { playbackNotice }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    CaptionsMenuView(
                        session: session,
                        onPick: { picker = $0 },
                        onOpenCaptions: { panel = .captions }
                    )
                    PlaybackMenuView(
                        session: session,
                        onOpenPanel: { panel = $0 },
                        onOpenOtherVideo: {
                            reselecting = false
                            picker = .video
                        }
                    )
                }
            }
        }
        .task(id: event) {
            guard let current = event else {
                confirmed = false
                return
            }
            guard announcedEvent != current else {
                confirmed = false
                return
            }
            announcedEvent = current
            confirmed = true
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
        .onChange(of: picker) { _, value in
            if value == nil { reselecting = false }
        }
        .sheet(item: Binding(
            get: { isLandscape ? nil : activeModal },
            set: { newValue in
                if newValue == nil && !isLandscape {
                    dismissActiveModal()
                }
            }
        )) { active in
            portraitSheetContent(active)
                .preferredColorScheme(.dark)
        }
        .alert(session.subtitleIssue ? (session.timeline == nil ? "无法加载字幕" : "字幕未更换") : "无法播放",
               isPresented: Binding(get: { session.issue != nil }, set: {
                   if !$0 {
                       session.issue = nil
                       session.subtitleIssue = false
                   }
               })) {
            Button("重新选择文件") {
                if session.subtitleIssue {
                    picker = .allText
                } else {
                    reselecting = true
                    picker = .allVideo
                }
            }
            if !session.subtitleIssue && session.canRetry {
                Button("重试") {
                    session.retry()
                }
            }
            Button("取消", role: .cancel) {
                session.issue = nil
            }
        } message: { Text(session.issue ?? "") }
        .onDisappear {
            session.endSpeedBoost()
        }
        .onChange(of: showSidePanel) { _, _ in
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
        .onChange(of: isLandscape) { _, _ in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        .onChange(of: session.openEvent, initial: true) { _, newEvent in
            if let previous = lastOpenEvent, previous != newEvent {
                resetPlayerUIForNewVideo()
            }
            lastOpenEvent = newEvent
        }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: session.entry?.id, initial: true) { _, newID in
            guard newID != nil, let name = ProcessInfo.processInfo.environment["SYNTHETIC_VIDEO"],
                  session.entry?.video.name == name, session.entry?.subtitle == nil,
                  session.entry?.disabled == false else { return }
            let scenic = ["First Light.mp4", "First Light.mkv", "Daybreak.mp4"].contains(name)
            let file = scenic ? "Lake.srt" : "captions.srt"
            session.loadText(url: Bundle.main.bundleURL.appendingPathComponent("Generated/\(file)"))
        }
        #endif
        .onChange(of: session.phase) { _, phase in
            if phase == .failed {
                resetPlayerUIForNewVideo()
            }
        }
    }

    private var stage: some View {
        ZStack {
            if let engine = session.engine {
                CompatiblePlayer(
                    engine: engine,
                    session: session,
                    immersive: immersive,
                    panelOpen: showSidePanel,
                    title: title,
                    notice: immersiveNoticeText,
                    onBack: {
                        expanded = false
                        panel = nil
                        captionPath = []
                        ScreenOrientation.lockPortrait()
                        dismiss()
                    },
                    onToggleFullscreen: toggleFullscreen,
                    onDismissPanel: dismissDrawer,
                    onOpenChapters: { panel = .chapters },
                    captionsMenu: { onAction in
                        CaptionsMenuView(
                            session: session,
                            onPick: { picker = $0 },
                            onOpenCaptions: { panel = .captions },
                            onAction: onAction
                        )
                    },
                    playbackMenu: { onAction in
                        PlaybackMenuView(
                            session: session,
                            onOpenPanel: { panel = $0 },
                            onOpenOtherVideo: {
                                reselecting = false
                                picker = .video
                            },
                            onAction: onAction
                        )
                    }
                )
                .id(ObjectIdentifier(engine))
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
    }

    private func resetPlayerUIForNewVideo() {
        expanded = false
        panel = nil
        captionPath = []
        confirmed = false
        announcedEvent = nil
        ScreenOrientation.resetForNewVideo()
    }

    private func toggleFullscreen() {
        if immersive {
            expanded = false
            if ScreenOrientation.isLandscape || ScreenOrientation.isLockedLandscape {
                ScreenOrientation.exitLandscapeToPortrait()
            }
        } else {
            expanded = true
            if session.isLandscapeVideo && !ScreenOrientation.isLandscape {
                ScreenOrientation.enterLandscape()
            }
        }
    }

    private func dismissActiveModal() {
        if session.pending != nil {
            session.pending = nil
        } else {
            panel = nil
            captionPath = []
        }
    }

    private func dismissDrawer() {
        dismissActiveModal()
    }

    @ViewBuilder private var drawerContent: some View {
        if let pending = session.pending {
            EncodingSheet(session: session, item: pending, inDrawer: true, onDismiss: { session.pending = nil })
        } else if let active = panel {
            switch active {
            case .adjustments:
                PlaybackAdjustments(session: session, inDrawer: true, onDismiss: { panel = nil })
            case .captions:
                CaptionSettings(session: session, path: $captionPath, inDrawer: true, onDismiss: {
                    panel = nil
                    captionPath = []
                })
            case .chapters:
                ChapterList(session: session, inDrawer: true, onDismiss: { panel = nil })
            }
        }
    }

    @ViewBuilder private func portraitSheetContent(_ active: ActiveSheet) -> some View {
        switch active {
        case .encoding:
            if let pending = session.pending {
                EncodingSheet(session: session, item: pending)
            }
        case .adjustments:
            PlaybackAdjustments(session: session)
        case .captions:
            CaptionSettings(session: session, path: $captionPath)
        case .chapters:
            ChapterList(session: session)
        }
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

/// Isolate caption menu observation (especially `session.active` and cue navigation flags)
/// so subtitle cue transitions never invalidate `Player.body` or `CompatiblePlayer.body`.
private struct CaptionsMenuView: View {
    let session: Session
    let onPick: (Pick) -> Void
    let onOpenCaptions: () -> Void
    var onAction: () -> Void = {}

    var body: some View {
        Menu {
            Section {
                Button {
                    onPick(.subtitle)
                } label: {
                    Label(session.entry?.subtitle == nil ? "选择字幕" : "更换字幕", systemImage: "folder")
                }
                Button { onPick(.allText) } label: {
                    Label("显示所有文件", systemImage: "doc")
                }
                Button { onOpenCaptions() } label: {
                    Label("同步和样式", systemImage: "slider.horizontal.3")
                }
            }
            if let ref = session.entry?.subtitle {
                Section {
                    Button {
                        session.toggleSubtitle()
                        onAction()
                    } label: {
                        Label(session.enabled ? "关闭字幕" : "启用字幕",
                              systemImage: session.enabled ? "eye.slash" : "eye")
                    }
                    if session.active.isEmpty && session.timeline != nil {
                        Button {
                            session.jumpToFirstCaption()
                            onAction()
                        } label: {
                            Label("跳到首条", systemImage: "backward.end")
                        }
                    }
                    if session.isRepeatingCue || session.currentRepeatRange != nil {
                        Button {
                            session.toggleCueRepeat()
                            onAction()
                        } label: {
                            Label(session.isRepeatingCue ? "停止单句循环" : "循环当前句",
                                  systemImage: session.isRepeatingCue ? "repeat.1.circle.fill" : "repeat.1")
                        }
                    }
                    if session.enabled {
                        Menu {
                            Picker("显示方式", selection: Binding(get: { session.prefs.style.mode }, set: {
                                session.prefs.style.mode = $0
                                onAction()
                            })) {
                                ForEach(Reading.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                            }.pickerStyle(.inline)
                        } label: {
                            Label("显示方式 · \(session.prefs.style.mode.rawValue)", systemImage: "text.bubble")
                        }
                    }
                    if session.enabled && session.timeline != nil {
                        Button {
                            session.jumpToPreviousCaption()
                            onAction()
                        } label: {
                            Label("上一句字幕", systemImage: "chevron.backward.to.line")
                        }
                        .disabled(!session.hasPreviousCue)
                        Button {
                            session.jumpToNextCaption()
                            onAction()
                        } label: {
                            Label("下一句字幕", systemImage: "chevron.forward.to.line")
                        }
                        .disabled(!session.hasNextCue)
                    }
                    Button { session.loadText(ref: ref, choose: true) } label: {
                        Label("重新选择编码", systemImage: "character.book.closed")
                    }
                } header: { Text(ref.name) }
            }
        } label: {
            Label("字幕", systemImage: session.enabled ? "captions.bubble.fill" : "captions.bubble")
        }
        .disabled(session.entry == nil)
        .accessibilityValue(session.enabled ? "已开启" : "已关闭")
        .accessibilityIdentifier("captionsMenu")
    }
}

/// Isolate playback menu observation (`tracks`, `chapters`, `abLoop`, `sleepRemainingMinutes`)
/// from the outer player container.
private struct PlaybackMenuView: View {
    @Bindable var session: Session
    let onOpenPanel: (PlaybackPanel) -> Void
    let onOpenOtherVideo: () -> Void
    var onAction: () -> Void = {}

    private var sleepLabel: String {
        switch session.sleepTimer {
        case .off: return String(localized: "定时停止")
        case .endOfVideo: return String(localized: "定时停止 · 播完当前")
        default:
            let minutes = session.sleepRemainingMinutes ?? session.sleepTimer.rawValue
            return String(localized: "定时停止 · \(minutes) 分钟")
        }
    }

    var body: some View {
        Menu {
            Section {
                Button { onOpenPanel(.adjustments) } label: {
                    Label("播放调节", systemImage: "slider.horizontal.3")
                }
                Menu {
                    Picker("播放速度", selection: Binding(get: { session.rate }, set: {
                        session.setSpeed($0)
                        onAction()
                    })) {
                        ForEach(speeds, id: \.self) { speed in Text(speedLabel(speed)).tag(speed) }
                    }.pickerStyle(.inline)
                } label: {
                    Label("播放速度 · \(speedLabel(session.rate))", systemImage: "speedometer")
                }
                if !session.tracks.isEmpty {
                    Menu {
                        Picker("音轨", selection: Binding(get: { session.selected }, set: {
                            session.select($0)
                            onAction()
                        })) {
                            ForEach(session.tracks) { track in Text(track.name).tag(track.id) }
                        }.pickerStyle(.inline)
                    } label: {
                        Label(session.selectedTrackName.map { "音轨 · \($0)" } ?? "音轨", systemImage: "waveform")
                    }
                }
                if session.chapters.count >= 2 {
                    Button { onOpenPanel(.chapters) } label: {
                        Label("章节（\(session.chapters.count)）", systemImage: "list.bullet.indent")
                    }
                }
                Toggle(isOn: Binding(get: { session.fill }, set: {
                    session.fill = $0
                    onAction()
                })) {
                    Label("填充画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
                Toggle(isOn: Binding(get: { session.looping }, set: {
                    session.looping = $0
                    onAction()
                })) {
                    Label("单曲循环", systemImage: "repeat")
                }
                switch session.abLoop {
                case .off:
                    Button {
                        session.setABPointA()
                        onAction()
                    } label: {
                        Label("设置 A 点", systemImage: "a.circle")
                    }
                    .disabled(session.engine == nil || session.sleepTimer == .endOfVideo)
                case .pointA(let start):
                    Button {
                        _ = session.setABPointB()
                        onAction()
                    } label: {
                        Label("设置 B 点（A: \(playbackTime(start))）", systemImage: "b.circle")
                    }
                    .disabled(session.engine == nil || session.sleepTimer == .endOfVideo)
                    Button(role: .destructive) {
                        session.clearABLoop()
                        onAction()
                    } label: {
                        Label("清除 A 点", systemImage: "xmark.circle")
                    }
                case .active(let range):
                    Button {
                        session.clearABLoop()
                        onAction()
                    } label: {
                        Label("停止 A–B 循环（\(playbackTime(range.lowerBound))–\(playbackTime(range.upperBound))）",
                              systemImage: "repeat.circle.fill")
                    }
                }
                Menu {
                    Picker("定时停止", selection: Binding(get: { session.sleepTimer }, set: {
                        session.setSleepTimer($0)
                        onAction()
                    })) {
                        ForEach(SleepTimer.allCases) { option in Text(LocalizedStringKey(option.label)).tag(option) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(sleepLabel, systemImage: "moon.zzz")
                }
            }
            if session.engine != nil {
                Button {
                    session.restart()
                    onAction()
                } label: { Label("从头播放", systemImage: "arrow.counterclockwise") }
            }
            Button {
                onOpenOtherVideo()
            } label: { Label("打开其他视频", systemImage: "folder") }
        } label: {
            Label("更多", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("playbackMenu")
    }
}

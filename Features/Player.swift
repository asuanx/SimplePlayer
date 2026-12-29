import SwiftUI
import MediaPlayer

struct Volume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsRouteButton = false
        view.accessibilityLabel = "系统音量"
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

struct Player: View {
    @Bindable var session: Session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var picker: Pick?
    @State private var options = false
    @State private var expanded = false
    @State private var scrub: Double?
    @State private var adjusting: Double?
    @State private var tools = false

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if let native = session.engine as? NativeEngine {
                        NativeSurface(engine: native, session: session).id(ObjectIdentifier(native))
                    } else if let other = session.engine as? CompatibleEngine {
                        CompatibleSurface(engine: other, session: session).id(ObjectIdentifier(other))
                    }
                    if session.phase == .loading {
                        ProgressView("正在打开…").tint(.white).foregroundStyle(.white).allowsHitTesting(false)
                    } else if session.phase == .failed {
                        Button("重新选择文件") { picker = .allVideo }.buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if session.engine is CompatibleEngine { alternate }
                if !expanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if session.silent { Label(Failure.noAudio.localizedDescription, systemImage: "speaker.slash") }
                            if session.reading { ProgressView("读取字幕…") }
                            if session.timeline != nil { CaptionInfo(session: session) }
                            controls
                        }.padding(.horizontal).padding(.vertical, 6)
                    }
                    .frame(height: height == .compact ? (tools ? min(120, geo.size.height * 0.4) : 0) : min(geo.size.height * 0.40, 300))
                }
            }
        }
        .navigationTitle(session.entry?.video.name ?? "播放")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(expanded ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(expanded)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button(session.entry?.subtitle == nil ? "选择字幕" : "更换字幕") { picker = .subtitle }
                    Button("显示所有文件") { picker = .allText }
                    if session.entry?.subtitle != nil {
                        Button(session.enabled ? "关闭字幕" : "启用字幕") { session.toggleSubtitle() }
                    }
                    Button("同步和样式") { options = true }
                    if let ref = session.entry?.subtitle {
                        Button("重新选择编码") { session.loadText(ref: ref, choose: true) }
                    }
                    if session.active.isEmpty && session.timeline != nil {
                        Button("跳到首条") { jumpToFirst() }
                    }
                } label: { Label("字幕", systemImage: "captions.bubble") }
                .disabled(session.entry == nil)
                .accessibilityIdentifier("captionsMenu")
                Menu {
                    Picker("播放速度", selection: Binding(get: { session.rate }, set: { session.setSpeed($0) })) {
                        ForEach(speeds, id: \.self) { speed in Text(speedLabel(speed)).tag(speed) }
                    }
                    if !session.tracks.isEmpty {
                        Picker("音轨", selection: Binding(get: { session.selected }, set: { session.select($0) })) {
                            ForEach(session.tracks) { track in Text(track.name).tag(track.id) }
                        }
                    }
                    Toggle("填充画面", isOn: $session.fill)
                    if height == .compact { Toggle("显示辅助控制", isOn: $tools) }
                    Button("打开其他视频") { picker = .video }
                } label: { Label("更多", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(item: $picker) { kind in
            FilePicker(kind) { url in
                if kind == .subtitle || kind == .allText { session.loadText(url: url) }
                else { session.open(url, restore: session.phase == .failed ? session.source : nil) }
            }
        }
        .sheet(isPresented: $options) { CaptionSettings(session: session) }
        .sheet(isPresented: Binding(get: { session.pending != nil }, set: { if !$0 { session.pending = nil } })) {
            if let pending = session.pending { EncodingSheet(session: session, item: pending) }
        }
        .alert(session.subtitleIssue ? "字幕未更换" : "无法播放", isPresented: Binding(get: { session.issue != nil }, set: { if !$0 { session.issue = nil } })) {
            Button("重新选择文件") { picker = session.subtitleIssue ? .allText : .allVideo; session.subtitleIssue = false }
            Button("取消", role: .cancel) { session.subtitleIssue = false }
        } message: { Text(session.issue ?? "") }
        .onChange(of: session.phase) { _, phase in
            if phase == .failed || phase == .loading { expanded = false }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: session.entry?.id, initial: true) { _, id in
            if id != nil && ProcessInfo.processInfo.environment["SYNTHETIC_VIDEO"] != nil {
                session.loadText(url: Bundle.main.bundleURL.appendingPathComponent("Generated/captions.srt"))
            }
        }
        #endif
    }

    private func jumpToFirst() {
        if !session.enabled { session.toggleSubtitle() }
        session.seek(session.firstTime)
    }

    private var alternate: some View {
        VStack(spacing: 0) {
            Slider(value: Binding(get: { scrub ?? Double(min(session.duration, session.position)) }, set: { scrub = $0 }),
                   in: 0...Double(max(1, session.duration)), onEditingChanged: { editing in
                if !editing, let value = scrub { session.seek(Int(value)); scrub = nil }
            })
            .accessibilityLabel("播放进度").disabled(session.duration == 0)
            HStack {
                Button { session.toggle() } label: {
                    Label(session.playing ? "暂停" : "播放", systemImage: session.playing ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                Text(timestamp(Int(scrub ?? Double(session.position)))).monospacedDigit().font(.caption)
                Volume().frame(minWidth: 72, maxWidth: .infinity).frame(height: 44)
                Button { expanded.toggle() } label: {
                    Label(expanded ? "退出全屏" : "全屏", systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
            }
        }.padding(.horizontal).background(.black).foregroundStyle(.white).tint(.white)
    }

    private var controls: some View {
        VStack(spacing: 4) {
            HStack {
                Button { session.seek(session.position - 10000) } label: {
                    Label("后退十秒", systemImage: "gobackward.10").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.accessibilityIdentifier("back10")
                Spacer()
                Text(timestamp(session.position) + " / " + timestamp(session.duration))
                    .monospacedDigit().font(.footnote).minimumScaleFactor(0.6)
                Spacer()
                Button { session.seek(session.position + 10000) } label: {
                    Label("前进十秒", systemImage: "goforward.10").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.accessibilityIdentifier("forward10")
            }
            HStack(spacing: 16) {
                Label("亮度", systemImage: "sun.max").labelStyle(.iconOnly)
                Slider(value: Binding(get: { session.brightness }, set: { session.changeBrightness($0) }))
                    .accessibilityLabel("屏幕亮度")
                Label("系统音量", systemImage: "speaker.wave.2").labelStyle(.iconOnly)
                Volume().frame(height: 44)
            }
            if session.prefs.gestures {
                HStack {
                    gestureArea("双击后退 · 竖滑亮度", delta: -10000)
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { event in
                            if adjusting == nil { adjusting = session.brightness }
                            session.changeBrightness((adjusting ?? 0) - Double(event.translation.height) / 180)
                        }.onEnded { _ in adjusting = nil })
                    gestureArea("双击前进", delta: 10000)
                }
            }
        }
    }

    private func gestureArea(_ label: LocalizedStringKey, delta: Int) -> some View {
        Text(label).font(.caption).frame(maxWidth: .infinity, minHeight: 44)
            .background(Color(uiColor: .secondarySystemBackground))
            .contentShape(Rectangle()).onTapGesture(count: 2) { session.seek(session.position + delta) }
            .accessibilityHidden(true)
    }
}

struct CaptionInfo: View {
    let session: Session
    var body: some View {
        if let line = session.timeline {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.entry?.subtitle?.name ?? "").font(.subheadline.bold()).lineLimit(2)
                Text("\(line.cues.count) 条 · 首条 \(timestamp(session.firstTime, precise: true)) · \(session.enabled ? "已开启" : "已关闭")")
                    .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("captionInfo")
                if line.limitedEffects { Text("已省略绘图、复杂动画或卡拉 OK 效果。").font(.caption) }
                if line.skipped > 0 { Text("已跳过 \(line.skipped) 条无效或空白字幕。").font(.caption) }
                if session.active.isEmpty {
                    Button("跳到首条") {
                        if !session.enabled { session.toggleSubtitle() }
                        session.seek(session.firstTime)
                    }.frame(minHeight: 44)
                }
            }
        }
    }
}

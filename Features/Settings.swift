import SwiftUI

let speeds: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
func speedLabel(_ speed: Double) -> String { speed.formatted() + "×" }

struct Settings: View {
    let session: Session
    @Bindable var privacy: Privacy
    @Environment(\.dismiss) private var dismiss
    @State private var clear = false
    @State private var reset = false
    @State private var folderPicker = false
    @State private var message: String?

    var body: some View {
        @Bindable var prefs = session.prefs
        NavigationStack {
            Form {
                Section {
                    Picker("默认播放速度", selection: $prefs.rate) {
                        ForEach(speeds, id: \.self) { Text(speedLabel($0)).tag($0) }
                    }
                    Toggle("增强手势", isOn: $prefs.gestures)
                } header: { Text("播放") } footer: {
                    if prefs.gestures {
                        Text("在「播放调节」双击左右时间可跳转十秒，左侧上下滑动可调亮度。兼容播放时可直接在画面上操作。")
                    }
                }
                Section {
                    NavigationLink("字幕样式") { StyleEditor(prefs: prefs, cue: nil, order: .automatic) }
                    Button(prefs.folder == nil ? "授权字幕文件夹" : "更换字幕文件夹") { folderPicker = true }
                    if let folder = prefs.folder {
                        Text(folder.name)
                        Button("停止自动匹配", role: .destructive) { prefs.folder = nil }
                    }
                } header: { Text("字幕") } footer: {
                    Text("优先恢复手选字幕。仅在授权文件夹中查找同名或带语言后缀的字幕。")
                }
                Section {
                    Toggle("保存播放记录", isOn: $prefs.history)
                    Button("清空播放记录", role: .destructive) { clear = true }
                        .disabled(session.library.entries.isEmpty)
                        .confirmationDialog("清空记录和字幕关联？源文件与已复制的视频会保留。", isPresented: $clear, titleVisibility: .visible) {
                            Button("清空记录", role: .destructive) { session.library.remove() }
                        }
                    Toggle("应用锁", isOn: Binding(get: { prefs.lock }, set: { value in
                        privacy.verify { prefs.lock = value }
                    })).disabled(privacy.working)
                } header: { Text("隐私") } footer: {
                    Text("关闭记录后停止保存和展示，已有记录可手动清空。应用锁使用设备认证，不加密「文件」中的原始视频。")
                }
                Section("关于") {
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    NavigationLink("第三方许可") { Licenses() }
                    Text("视频、字幕和观看记录仅在本机处理。云端文件由你选择的文件提供方下载。")
                    Button("恢复默认设置", role: .destructive) { reset = true }
                        .confirmationDialog("恢复播放和字幕默认值？记录和应用锁保持不变。", isPresented: $reset, titleVisibility: .visible) {
                            Button("恢复默认", role: .destructive) {
                                prefs.style = CaptionStyle()
                                prefs.rate = 1
                                prefs.gestures = true
                                prefs.folder = nil
                            }
                        }
                }
            }
            .navigationTitle("设置")
            .toolbar { Button("完成") { dismiss() } }
            .sheet(isPresented: $folderPicker) {
                FilePicker(.folder) { url in
                    Task {
                        do { prefs.folder = try await readOffMain { try LocalFiles.folder(url) } }
                        catch { message = Failure.permission.localizedDescription }
                    }
                }
            }
            .alert("未能完成操作", isPresented: Binding(get: { message != nil || privacy.warning != nil }, set: { if !$0 { privacy.warning = nil; message = nil } })) {
                Button("好", role: .cancel) { privacy.warning = nil; message = nil }
            } message: { Text(message ?? privacy.warning ?? "") }
            .onDisappear { privacy.warning = nil }
        }
    }
}

struct Licenses: View {
    @State private var text = ""
    var body: some View {
        ScrollView { Text(text).font(.footnote).textSelection(.enabled).padding() }
            .navigationTitle("第三方许可")
            .task {
                text = (try? await readOffMain {
                    try ["Notices","OFL","LGPL"].map { name in
                        guard let url = Bundle.main.url(forResource: name, withExtension: "txt") else { throw Failure.storage }
                        return try String(contentsOf: url, encoding: .utf8)
                    }.joined(separator: "\n\n")
                }) ?? "未能读取随包许可，请重新安装。"
            }
    }
}

struct EncodingSheet: View {
    let session: Session
    let item: ImportedText
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(item.choices, id: \.charset) { choice in
                        Button {
                            session.accept(item, choice)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(choice.charset.rawValue).font(.headline)
                                    Spacer()
                                    Text("\(choice.timeline.cues.count) 条")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    if session.entry?.charset == choice.charset {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                            .accessibilityLabel("当前编码")
                                    }
                                }
                                Text(choice.timeline.cues.prefix(4).map(\.text).joined(separator: "\n"))
                                    .foregroundStyle(.primary).lineLimit(10)
                            }.frame(minHeight: 44)
                        }
                    }
                } header: {
                    Text("请选择文字显示正确的一项")
                } footer: {
                    if item.choices.count == 1 {
                        Text("仅有一种编码可无错解码此字幕。")
                    }
                }
            }.navigationTitle("字幕编码")
                .toolbar { Button("取消") { session.pending = nil } }
        }
    }
}

private struct CaptionInfo: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let line = session.timeline {
            VStack(alignment: .leading, spacing: 6) {
                Text(session.entry?.subtitle?.name ?? "")
                    .font(.headline).lineLimit(2).truncationMode(.middle)
                Text("\(line.cues.count) 条 · 首条 \(timestamp(session.firstTime, precise: true)) · \(session.enabled ? "已开启" : "已关闭")")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("captionInfo")
                if line.limitedEffects { Text("已省略绘图、复杂动画或卡拉 OK 效果。").font(.footnote) }
                if line.skipped > 0 { Text("已跳过 \(line.skipped) 条无效或空白字幕。").font(.footnote) }
            }
            .padding(.vertical, 4)
            if session.active.isEmpty {
                Button {
                    session.jumpToFirstCaption()
                    dismiss()
                } label: { Label("跳到首条", systemImage: "backward.end") }
            }
        }
    }
}

struct CaptionSettings: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @FocusState private var editingOffset: Bool
    @State private var invalid = false
    @ScaledMetric(relativeTo: .body) private var previewHeight: CGFloat = 112
    var body: some View {
        @Bindable var prefs = session.prefs
        NavigationStack {
            Form {
                if let cue = session.timeline?.cues.first {
                    Section("首条预览") {
                        CaptionPreview(cues: [cue], style: session.prefs.style, order: session.entry?.order ?? .automatic)
                            .frame(minHeight: min(previewHeight, 320)).listRowInsets(EdgeInsets())
                        CaptionInfo(session: session)
                        if let encoding = session.entry?.charset { LabeledContent("编码", value: encoding.rawValue) }
                    }
                }
                Section {
                    Stepper("偏移 \(session.offset) 毫秒", value: Binding(get: { session.offset }, set: session.setOffset),
                            in: -86400000...86400000, step: 100)
                    LabeledContent("手动输入") {
                        TextField("毫秒", text: $input, prompt: Text("0"))
                            .accessibilityIdentifier("offsetInput")
                            .focused($editingOffset)
                            .onChange(of: editingOffset) { _, editing in
                                // The caret can land to the left of a right-aligned
                                // zero. Don't let that zero multiply new input by ten.
                                if editing && input == "0" { input = "" }
                                if !editing && input.isEmpty { input = String(session.offset) }
                            }
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .accessibilityLabel("输入偏移毫秒，可带正负号")
                            .onSubmit { apply() }
                    }
                    HStack {
                        Button("应用偏移") { apply() }.frame(minHeight: 44)
                        Spacer()
                        Button("归零") { editingOffset = false; session.setOffset(0); input = "0" }.frame(minHeight: 44)
                    }.buttonStyle(.borderless)
                    HStack(spacing: 8) {
                        ForEach([-1000, -500, 500, 1000], id: \.self) { delta in
                            let label = delta > 0
                                ? (delta == 1000 ? "+1 秒" : "+0.5 秒")
                                : (delta == -1000 ? "-1 秒" : "-0.5 秒")
                            Button(label) {
                                editingOffset = false
                                session.setOffset(session.offset + delta)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                } header: { Text("同步") } footer: { Text("正数延后，负数提前。每次微调 100 毫秒。") }
                Section {
                    Picker("显示方式", selection: $prefs.style.mode) {
                        ForEach(Reading.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    Picker("双语行序", selection: Binding(get: { session.entry?.order ?? .automatic }, set: session.setOrder)) {
                        ForEach(LineOrder.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    NavigationLink("字幕样式") {
                        StyleEditor(prefs: session.prefs, cue: session.timeline?.cues.first, order: session.entry?.order ?? .automatic)
                    }
                    .accessibilityIdentifier("openCaptionStyle")
                    if session.timeline != nil {
                        NavigationLink("浏览全部字幕") {
                            CaptionBrowser(session: session) { dismiss() }
                        }
                    }
                }
            }
            .navigationTitle("同步和样式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear { input = String(session.offset) }
            .onChange(of: session.offset) { _, value in input = String(value) }
            .alert("请输入一天以内的整数毫秒值", isPresented: $invalid) {
                Button("重新输入") { input = String(session.offset) }
            }
        }
    }
    private func apply() {
        if input.isEmpty && session.offset == 0 {
            editingOffset = false
            input = "0"
            return
        }
        guard let n = captionOffset(from: input) else {
            invalid = true
            return
        }
        editingOffset = false
        input = String(n)
        session.setOffset(n)
    }
}

private struct CaptionBrowser: View {
    let session: Session
    let closeSheet: () -> Void
    @State private var query = ""

    private struct Item: Identifiable {
        let id: Int
        let cue: Cue
        let display: String
        let shiftedStart: Int
    }

    private var items: [Item] {
        guard let cues = session.timeline?.cues else { return [] }
        let mode = session.prefs.style.mode
        let order = session.entry?.order ?? .automatic
        let offset = session.offset
        let all = cues.enumerated().map { index, cue in
            Item(id: index, cue: cue, display: cue.displayed(mode, order: order),
                 shiftedStart: max(0, cue.start + offset))
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.display.localizedCaseInsensitiveContains(trimmed) }
    }

    private var currentIndex: Int? {
        guard let cues = session.timeline?.cues, !cues.isEmpty else { return nil }
        if let active = session.active.first, let exact = cues.firstIndex(of: active) {
            return exact
        }
        let target = session.position - session.offset
        return cues.firstIndex(where: { $0.end > target }) ?? cues.indices.last
    }

    var body: some View {
        let rows = items
        ScrollViewReader { proxy in
            Group {
                if rows.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List(rows) { item in
                        let isCurrent = session.active.contains(item.cue)
                        Button {
                            session.jump(to: item.cue)
                            closeSheet()
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("#\(item.id + 1)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(playbackTime(item.shiftedStart))
                                        .font(.caption.monospacedDigit().weight(.medium))
                                        .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                                }
                                .frame(minWidth: 52, alignment: .leading)
                                Text(item.display)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if isCurrent {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.caption)
                                        .foregroundStyle(.tint)
                                        .accessibilityLabel("当前对白")
                                }
                            }
                            .padding(.vertical, 2)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
            }
            .navigationTitle("全部字幕")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索对白")
            .onAppear {
                if let index = currentIndex {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}

struct StyleEditor: View {
    @Bindable var prefs: Preferences
    let cue: Cue?
    let order: LineOrder
    @State private var reset = false
    @ScaledMetric(relativeTo: .body) private var previewHeight: CGFloat = 146
    @Environment(\.verticalSizeClass) private var verticalSize

    private var viewportHeight: CGFloat {
        verticalSize == .compact ? 96 : min(234, max(120, previewHeight))
    }

    private var strokeBinding: Binding<Double> {
        Binding(
            get: { (prefs.style.stroke * 10).rounded() / 10 },
            set: { prefs.style.stroke = max(0, min(5, ($0 * 10).rounded() / 10)) }
        )
    }

    private func color(_ binding: Binding<[Double]>) -> Binding<Color> {
        Binding(get: { Color(uiColor: UIColor(rgb: binding.wrappedValue)) }, set: { new in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if UIColor(new).getRed(&r, green: &g, blue: &b, alpha: &a) {
                binding.wrappedValue = [
                    min(1, max(0, Double(r))),
                    min(1, max(0, Double(g))),
                    min(1, max(0, Double(b)))
                ]
            }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                CaptionPreview(cues: [cue ?? Cue(start: 0, end: 1, text: "Subtitle preview\n字幕样式预览")],
                               style: prefs.style, order: order)
                    .frame(minHeight: viewportHeight)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: viewportHeight)
            .background(Color(uiColor: .systemGray2))
            Form {
                Section(cue == nil ? "排版示例" : "首条字幕") {
                    Picker("显示方式", selection: $prefs.style.mode) {
                        ForEach(Reading.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    Stepper("字号 \(Int(prefs.style.size))", value: $prefs.style.size, in: 12...54, step: 1)
                    ColorPicker("文字颜色", selection: color($prefs.style.foreground), supportsOpacity: false)
                    ColorPicker("描边颜色", selection: color($prefs.style.outline), supportsOpacity: false)
                    Stepper("描边 \(strokeBinding.wrappedValue.formatted(.number.precision(.fractionLength(0...1))))",
                            value: strokeBinding, in: 0...5, step: 0.2)
                    Stepper("行距 \(Int(prefs.style.spacing))", value: $prefs.style.spacing, in: 0...24, step: 1)
                }
                Section("背景不透明度 · \(Int((prefs.style.opacity * 100).rounded()))%") {
                    Slider(value: $prefs.style.opacity)
                        .accessibilityLabel("背景不透明度")
                        .accessibilityIdentifier("captionOpacity")
                }
                Section {
                    Slider(value: $prefs.style.elevation).accessibilityLabel("字幕位置")
                } header: {
                    let level = Int((prefs.style.elevation * 100).rounded())
                    Text(level == 0 ? "垂直位置 · 自动" : "垂直位置 · \(level)%")
                } footer: {
                    Text("设为自动时，横屏视频在竖屏下会优先将字幕放在底部黑边内。")
                }
                Button("恢复字幕默认值", role: .destructive) { reset = true }
                    .confirmationDialog("恢复字幕默认值？", isPresented: $reset, titleVisibility: .visible) {
                        Button("恢复默认", role: .destructive) { prefs.style = CaptionStyle() }
                    }
            }
        }.navigationTitle("字幕样式").navigationBarTitleDisplayMode(.inline)
    }
}

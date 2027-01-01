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
                    Picker("快进/快退步长", selection: $prefs.skipInterval) {
                        ForEach(PlaybackRules.skipIntervals, id: \.self) { Text("\($0) 秒").tag($0) }
                    }
                    Picker("长按倍速", selection: $prefs.longPressSpeed) {
                        ForEach(PlaybackRules.longPressSpeeds, id: \.self) { Text(speedLabel($0)).tag($0) }
                    }
                    Toggle("增强手势", isOn: $prefs.gestures)
                    Toggle("按视频记忆播放参数", isOn: $prefs.rememberVideoSettings)
                } header: { Text("播放") } footer: {
                    if prefs.gestures {
                        Text("播放时长按画面可临时加速，支持左右双击跳转、中间双击播停、横滑定位、左侧竖滑调亮度和双指缩放。")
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
                                prefs.reset()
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
    var inDrawer = false
    var onDismiss: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    private func close() {
        session.pending = nil
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    var body: some View {
        if inDrawer {
            VStack(spacing: 0) {
                DrawerHeader(title: "字幕编码", actionTitle: "取消", onAction: close)
                listContent
            }
        } else {
            NavigationStack {
                listContent
                    .navigationTitle("字幕编码")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("取消") { close() } }
            }
            .presentationDragIndicator(.visible)
        }
    }

    private var listContent: some View {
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
                                if session.entry?.subtitle?.key == item.ref.key && session.entry?.charset == choice.charset {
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
        }
    }
}

struct ChapterList: View {
    let session: Session
    var inDrawer = false
    var onDismiss: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    private func close() {
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    var body: some View {
        if inDrawer {
            VStack(spacing: 0) {
                DrawerHeader(title: "章节", actionTitle: "完成", onAction: close)
                listContent
            }
        } else {
            NavigationStack {
                listContent
                    .navigationTitle("章节")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { close() } }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }

    private var listContent: some View {
        List(session.chapters) { chapter in
            let isCurrent = chapter.id == session.currentChapterID
            Button {
                session.jumpToChapter(chapter)
                close()
            } label: {
                HStack(spacing: 12) {
                    Text(playbackTime(chapter.startMs))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                        .frame(minWidth: 52, alignment: .leading)
                    Text(chapter.title)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(.tint)
                            .accessibilityLabel("当前章节")
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct CaptionInfo: View {
    let session: Session
    let closeSheet: () -> Void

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
                    closeSheet()
                } label: { Label("跳到首条", systemImage: "backward.end") }
            }
        }
    }
}

enum CaptionRoute: Hashable {
    case style, browser
}

struct CaptionSettings: View {
    let session: Session
    @Binding var path: [CaptionRoute]
    var inDrawer = false
    var onDismiss: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @FocusState private var editingOffset: Bool
    @State private var invalid = false
    @ScaledMetric(relativeTo: .body) private var previewHeight: CGFloat = 112

    private func close() {
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    var body: some View {
        if inDrawer {
            drawerBody
        } else {
            NavigationStack(path: $path) {
                mainForm
                    .navigationTitle("同步和样式")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(for: CaptionRoute.self) { route in
                        switch route {
                        case .style:
                            StyleEditor(prefs: session.prefs, cue: session.timeline?.cues.first,
                                        order: session.entry?.order ?? .automatic)
                        case .browser:
                            CaptionBrowser(session: session, inDrawer: false) { close() }
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { close() } }
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            if editingOffset { Button("应用并收起") { apply() } }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private var drawerBody: some View {
        switch path.last {
        case .style:
            VStack(spacing: 0) {
                DrawerHeader(title: "字幕样式", backTitle: "返回", onBack: { _ = path.popLast() },
                             actionTitle: "完成", onAction: close)
                StyleEditor(prefs: session.prefs, cue: session.timeline?.cues.first,
                            order: session.entry?.order ?? .automatic, liveVideoVisible: true, inDrawer: true)
            }
        case .browser:
            VStack(spacing: 0) {
                DrawerHeader(title: "全部字幕", backTitle: "返回", onBack: { _ = path.popLast() },
                             actionTitle: "完成", onAction: close)
                CaptionBrowser(session: session, inDrawer: true) { close() }
            }
        case nil:
            VStack(spacing: 0) {
                DrawerHeader(title: "同步和样式",
                             actionTitle: editingOffset ? "应用并收起" : "完成",
                             onAction: {
                                 if editingOffset { apply() } else { close() }
                             })
                mainForm
            }
        }
    }

    @ViewBuilder private var mainForm: some View {
        @Bindable var prefs = session.prefs
        Form {
            if let cue = session.timeline?.cues.first {
                Section("首条预览") {
                    CaptionPreview(cues: [cue], style: session.prefs.style, order: session.entry?.order ?? .automatic)
                        .frame(minHeight: inDrawer ? min(previewHeight, 84) : min(previewHeight, 320))
                        .listRowInsets(EdgeInsets())
                    CaptionInfo(session: session, closeSheet: close)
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
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Button("应用偏移") { apply() }.lineLimit(1).frame(minWidth: 44, minHeight: 44)
                        Spacer()
                        Button("归零") { editingOffset = false; session.setOffset(0); input = "0" }
                            .lineLimit(1).frame(minWidth: 44, minHeight: 44)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Button("应用偏移") { apply() }.frame(minWidth: 44, minHeight: 44)
                        Button("归零") { editingOffset = false; session.setOffset(0); input = "0" }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }.buttonStyle(.borderless)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        ForEach([-1000, -500, 500, 1000], id: \.self) { delta in
                            quickOffsetButton(delta, fixedLabel: true)
                        }
                    }
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            quickOffsetButton(-1000, fixedLabel: false)
                            quickOffsetButton(-500, fixedLabel: false)
                        }
                        HStack(spacing: 8) {
                            quickOffsetButton(500, fixedLabel: false)
                            quickOffsetButton(1000, fixedLabel: false)
                        }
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
                if inDrawer {
                    Button {
                        path.append(.style)
                    } label: {
                        HStack {
                            Text("字幕样式").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("openCaptionStyle")
                    if session.timeline != nil {
                        Button {
                            path.append(.browser)
                        } label: {
                            HStack {
                                Text("浏览全部字幕").foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    NavigationLink("字幕样式", value: CaptionRoute.style)
                        .accessibilityIdentifier("openCaptionStyle")
                    if session.timeline != nil {
                        NavigationLink("浏览全部字幕", value: CaptionRoute.browser)
                    }
                }
            }
            if session.timeline != nil {
                CueNavigationSection(session: session)
            }
        }
        .onAppear { input = String(session.offset) }
        .onChange(of: session.offset) { _, value in input = String(value) }
        .alert("请输入一天以内的整数毫秒值", isPresented: $invalid) {
            Button("重新输入") { input = String(session.offset) }
        }
    }

    private func quickOffsetButton(_ delta: Int, fixedLabel: Bool) -> some View {
        let label = delta > 0
            ? (delta == 1000 ? "+1 秒" : "+0.5 秒")
            : (delta == -1000 ? "-1 秒" : "-0.5 秒")
        return Button {
            editingOffset = false
            session.setOffset(session.offset + delta)
        } label: {
            Text(label)
                .lineLimit(1)
                .minimumScaleFactor(fixedLabel ? 1.0 : 0.8)
                .fixedSize(horizontal: fixedLabel, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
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

private struct CueNavigationSection: View {
    let session: Session

    var body: some View {
        Section("对白跳转") {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    cueButton(previous: true, fixedLabel: true)
                    cueButton(previous: false, fixedLabel: true)
                }
                VStack(spacing: 8) {
                    cueButton(previous: true, fixedLabel: false)
                    cueButton(previous: false, fixedLabel: false)
                }
            }
        }
    }

    private func cueButton(previous: Bool, fixedLabel: Bool) -> some View {
        Button {
            if previous { session.jumpToPreviousCaption() }
            else { session.jumpToNextCaption() }
        } label: {
            Label(previous ? "上一句" : "下一句",
                  systemImage: previous ? "chevron.backward.to.line" : "chevron.forward.to.line")
                .lineLimit(1)
                .minimumScaleFactor(fixedLabel ? 1.0 : 0.8)
                .fixedSize(horizontal: fixedLabel, vertical: false)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(previous ? !session.hasPreviousCue : !session.hasNextCue)
    }
}

private struct CaptionBrowser: View {
    let session: Session
    var inDrawer = false
    let closeSheet: () -> Void
    @State private var query = ""
    @State private var cachedItems: [Item] = []
    @State private var filteredItems: [Item] = []
    @State private var buildToken = 0
    @State private var building = false

    struct Item: Identifiable {
        let id: Int
        let cue: Cue
        let display: String
        let shiftedStart: Int
    }

    private struct CacheKey: Equatable {
        let captionEvent: UUID?
        let count: Int
        let firstStart: Int
        let mode: Reading
        let order: LineOrder
        let offset: Int
    }

    private struct FilterKey: Equatable {
        let buildToken: Int
        let query: String
    }

    private var cacheKey: CacheKey {
        CacheKey(
            captionEvent: session.captionEvent,
            count: session.timeline?.cues.count ?? 0,
            firstStart: session.timeline?.cues.first?.start ?? -1,
            mode: session.prefs.style.mode,
            order: session.entry?.order ?? .automatic,
            offset: session.offset
        )
    }

    private var hasQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func currentIndex() -> Int? {
        guard let cues = session.timeline?.cues, !cues.isEmpty else { return nil }
        if let active = session.active.first, let exact = cues.firstIndex(of: active) {
            return exact
        }
        let target = session.position - session.offset
        return cues.firstIndex(where: { $0.end > target }) ?? cues.indices.last
    }

    private static func buildItems(cues: [Cue], mode: Reading, order: LineOrder, offset: Int) async throws -> [Item] {
        let job = Task.detached(priority: .userInitiated) { () throws -> [Item] in
            var output: [Item] = []
            output.reserveCapacity(cues.count)
            for (index, cue) in cues.enumerated() {
                if index & 63 == 0 { try Task.checkCancellation() }
                output.append(Item(
                    id: index,
                    cue: cue,
                    display: cue.displayed(mode, order: order),
                    shiftedStart: max(0, cue.start + offset)
                ))
            }
            return output
        }
        return try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
    }

    private static func filterItems(_ items: [Item], query: String) async throws -> [Item] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        if items.count <= 200 {
            return items.filter { $0.display.localizedCaseInsensitiveContains(trimmed) }
        }
        let job = Task.detached(priority: .userInitiated) { () throws -> [Item] in
            var output: [Item] = []
            for (index, item) in items.enumerated() {
                if index & 63 == 0 { try Task.checkCancellation() }
                if item.display.localizedCaseInsensitiveContains(trimmed) {
                    output.append(item)
                }
            }
            return output
        }
        return try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
    }

    private func align(to cue: Cue) {
        session.alignSubtitle(to: cue)
        if UIAccessibility.isVoiceOverRunning {
            let message = String(localized: "已对齐字幕，当前偏移 \(session.offset) 毫秒")
            UIAccessibility.post(notification: .announcement, argument: message)
        }
        closeSheet()
    }

    var body: some View {
        let rows = filteredItems
        ScrollViewReader { proxy in
            let listArea = VStack(spacing: 0) {
                if inDrawer {
                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            TextField("搜索对白", text: $query)
                                .autocorrectionDisabled()
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("清除搜索")
                            }
                        }
                        .padding(.leading, 10)
                        .padding(.trailing, query.isEmpty ? 10 : 0)
                        .frame(minHeight: 44)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        if !hasQuery && !cachedItems.isEmpty {
                            Button {
                                if let index = currentIndex() {
                                    proxy.scrollTo(index, anchor: .center)
                                }
                            } label: {
                                Label("定位当前", systemImage: "scope")
                                    .labelStyle(.iconOnly)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("locateCurrentCaption")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                Group {
                    if building && cachedItems.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if rows.isEmpty && hasQuery {
                        ContentUnavailableView.search(text: query)
                    } else {
                        List(rows) { item in
                            let canRepeat = PlaybackRules.cueRepeatRange(
                                cues: [item.cue],
                                offset: session.offset,
                                duration: session.duration
                            ) != nil && session.sleepTimer != .endOfVideo
                            CaptionBrowserRow(
                                session: session,
                                item: item,
                                onJump: {
                                    session.jump(to: item.cue)
                                    closeSheet()
                                }
                            )
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    align(to: item.cue)
                                } label: {
                                    Label("对齐至此", systemImage: "arrow.left.and.right")
                                }
                                .tint(.blue)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if canRepeat {
                                    Button {
                                        if session.repeatCue(item.cue) {
                                            closeSheet()
                                        }
                                    } label: {
                                        Label("循环此句", systemImage: "repeat.1")
                                    }
                                    .tint(.indigo)
                                }
                            }
                            .contextMenu {
                                Button {
                                    session.jump(to: item.cue)
                                    closeSheet()
                                } label: {
                                    Label("跳到此句", systemImage: "arrow.right.to.line")
                                }
                                Button {
                                    align(to: item.cue)
                                } label: {
                                    Label("对齐到当前时刻", systemImage: "arrow.left.and.right")
                                }
                                if canRepeat {
                                    Button {
                                        if session.repeatCue(item.cue) {
                                            closeSheet()
                                        }
                                    } label: {
                                        Label("循环此句", systemImage: "repeat.1")
                                    }
                                }
                            }
                            .id(item.id)
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
            .task(id: cacheKey) {
                let targetKey = cacheKey
                guard let cues = session.timeline?.cues, !cues.isEmpty else {
                    cachedItems = []
                    filteredItems = []
                    buildToken += 1
                    building = false
                    return
                }
                let mode = session.prefs.style.mode
                let order = session.entry?.order ?? .automatic
                let offset = session.offset
                building = true
                do {
                    let built = try await Self.buildItems(cues: cues, mode: mode, order: order, offset: offset)
                    guard !Task.isCancelled, cacheKey == targetKey else { return }
                    cachedItems = built
                    if !hasQuery { filteredItems = built }
                    buildToken += 1
                    building = false
                    if !hasQuery, let index = currentIndex() {
                        proxy.scrollTo(index, anchor: .center)
                    }
                } catch {
                    if !Task.isCancelled && cacheKey == targetKey {
                        building = false
                    }
                }
            }
            .task(id: FilterKey(buildToken: buildToken, query: query)) {
                let snapshot = cachedItems
                let currentQuery = query
                do {
                    let matched = try await Self.filterItems(snapshot, query: currentQuery)
                    guard !Task.isCancelled else { return }
                    filteredItems = matched
                } catch {
                    return
                }
            }
            if inDrawer {
                listArea
            } else {
                listArea
                    .navigationTitle("全部字幕")
                    .navigationBarTitleDisplayMode(.inline)
                    .searchable(text: $query, prompt: "搜索对白")
                    .toolbar {
                        if !hasQuery && !cachedItems.isEmpty {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    if let index = currentIndex() {
                                        proxy.scrollTo(index, anchor: .center)
                                    }
                                } label: {
                                    Label("定位当前", systemImage: "scope")
                                }
                                .accessibilityIdentifier("locateCurrentCaption")
                            }
                        }
                    }
            }
        }
    }
}

/// Isolate per-row active cue observation so subtitle updates only refresh the affected rows
/// instead of re-filtering and diffing the entire subtitle list on the main thread.
private struct CaptionBrowserRow: View {
    let session: Session
    let item: CaptionBrowser.Item
    let onJump: () -> Void

    var body: some View {
        let isCurrent = session.active.contains(item.cue)
        Button(action: onJump) {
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
    }
}

struct StyleEditor: View {
    @Bindable var prefs: Preferences
    let cue: Cue?
    let order: LineOrder
    var liveVideoVisible = false
    var inDrawer = false
    @State private var reset = false
    @ScaledMetric(relativeTo: .body) private var previewHeight: CGFloat = 146
    @Environment(\.verticalSizeClass) private var verticalSize

    private var viewportHeight: CGFloat {
        if liveVideoVisible { return 72 }
        return verticalSize == .compact ? 96 : min(234, max(120, previewHeight))
    }

    private var strokeBinding: Binding<Double> {
        Binding(
            get: { (prefs.style.stroke * 10).rounded() / 10 },
            set: { prefs.style.stroke = max(0, min(5, ($0 * 10).rounded() / 10)) }
        )
    }

    private var elevationBinding: Binding<Double> {
        Binding(
            get: { prefs.style.elevation < 0.005 ? 0 : prefs.style.elevation },
            set: { prefs.style.elevation = $0 < 0.005 ? 0 : min(1, $0) }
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

    @ViewBuilder private func presetButton(_ preset: CaptionStylePreset, active: Bool) -> some View {
        let label = Text(LocalizedStringKey(preset.title))
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 44)
        if active {
            Button {
                var updated = prefs.style
                preset.apply(to: &updated)
                prefs.style = updated
            } label: { label }
                .buttonStyle(.borderedProminent)
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("preset_\(preset.rawValue)")
        } else {
            Button {
                var updated = prefs.style
                preset.apply(to: &updated)
                prefs.style = updated
            } label: { label }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("preset_\(preset.rawValue)")
        }
    }

    var body: some View {
        let matchedPreset = CaptionStylePreset.matching(prefs.style)
        let editor = VStack(spacing: 0) {
            ScrollView {
                CaptionPreview(cues: [cue ?? Cue(start: 0, end: 1, text: "Subtitle preview\n字幕样式预览")],
                               style: prefs.style, order: order)
                    .frame(minHeight: viewportHeight)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: viewportHeight)
            .background(Color(uiColor: .systemGray2))
            Form {
                Section("样式预设") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(CaptionStylePreset.allCases) { preset in
                            presetButton(preset, active: matchedPreset == preset)
                        }
                    }
                    .padding(.vertical, 2)
                }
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
                    Slider(value: elevationBinding)
                        .accessibilityLabel("字幕位置")
                        .accessibilityIdentifier("captionElevation")
                } header: {
                    let level = Int((elevationBinding.wrappedValue * 100).rounded())
                    Text(level == 0 ? "垂直位置 · 自动" : "垂直位置 · \(level)%")
                } footer: {
                    Text("自动位置优先使用竖屏下方的黑边。进度条出现或收起时，字幕位置保持不变。")
                }
                Button("恢复字幕默认值", role: .destructive) { reset = true }
                    .confirmationDialog("恢复字幕默认值？", isPresented: $reset, titleVisibility: .visible) {
                        Button("恢复默认", role: .destructive) { prefs.style = CaptionStyle() }
                    }
            }
        }
        if inDrawer {
            editor
        } else {
            editor.navigationTitle("字幕样式").navigationBarTitleDisplayMode(.inline)
        }
    }
}

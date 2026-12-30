import AVKit
import Observation

@MainActor @Observable final class Session {
    enum Phase { case idle, loading, playing, paused, ended, failed }
    let prefs: Preferences
    let library: Library
    private(set) var engine: (any PlaybackEngine)?
    private(set) var entry: Entry?
    private(set) var phase = Phase.idle
    private(set) var position = 0
    private(set) var duration = 0
    private(set) var rate = 1.0
    private(set) var tracks: [SoundTrack] = []
    private(set) var selected = -1
    private(set) var silent = false
    var fill = false
    var issue: String?
    var subtitleIssue = false
    private(set) var failureReason: String?
    var pending: ImportedText?
    private(set) var timeline: Timeline?
    private(set) var active: [Cue] = []
    private(set) var reading = false
    private(set) var captionEvent: UUID?
    private(set) var sleepTimer = SleepTimer.off
    private(set) var sleepDeadline: Date?
    var brightness = Double(UIScreen.main.brightness)
    private var originalBrightness: CGFloat?
    private var access: Access?
    private var generation = UUID()
    private var textGeneration = UUID()
    private var loading: Task<Void, Never>?
    private var importing: Task<Void, Never>?
    private var timer: Timer?
    private var lastSave = Date()
    private var lastTracks = Date.distantPast
    private var usedCompatibility = false
    private var requestedPlay = true
    private var startPosition: Int?
    private var seeking: Int?
    private var seekID = UUID()
    private var seekDate = Date.distantPast
    private var entered = Date()
    private var previousIdle = false
    private let audioRoute = AudioRoute()
    private var interrupted = false
    private var resuming: Task<Void, Never>?
    private var reactivating: UUID?
    private(set) var source: Entry?
    private var lastOpen: (url: URL?, restore: Entry?, copy: Bool, forceVLC: Bool, fromStart: Bool)?

    private var currentScreen: UIScreen {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.screen
            ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
            ?? UIScreen.main
    }

    init(_ prefs: Preferences, _ library: Library) {
        self.prefs = prefs
        self.library = library
        rate = prefs.rate
        previousIdle = UIApplication.shared.isIdleTimerDisabled
    }

    var enabled: Bool { timeline != nil && entry?.disabled == false }
    var offset: Int { entry?.offset ?? 0 }
    var firstTime: Int { PlaybackRules.firstCaptionTime(cues: timeline?.cues ?? [], offset: offset) }
    var playing: Bool { phase == .playing }
    var isLandscapeVideo: Bool {
        guard let size = engine?.videoSize else { return false }
        return PlaybackRules.isLandscape(width: Double(size.width), height: Double(size.height))
    }
    var canRetry: Bool { lastOpen != nil }
    var selectedTrackName: String? { tracks.first(where: { $0.id == selected })?.name }
    var sleepMenuLabel: String {
        switch sleepTimer {
        case .off: return "定时停止"
        case .endOfVideo: return "定时停止 · 播完当前"
        default:
            let minutes = sleepDeadline.map { max(1, Int(ceil($0.timeIntervalSinceNow / 60))) } ?? sleepTimer.rawValue
            return "定时停止 · \(minutes) 分钟"
        }
    }

    func syncBrightness() {
        let current = Double(currentScreen.brightness)
        if abs(brightness - current) > 0.001 { brightness = current }
    }

    func open(_ url: URL? = nil, restore: Entry? = nil, copy: Bool = false, forceVLC: Bool = false, fromStart: Bool = false) {
        if phase != .idle { close() }
        syncBrightness()
        source = restore
        lastOpen = (url, restore, copy, forceVLC, fromStart)
        failureReason = nil
        generation = UUID()
        let key = generation
        phase = .loading
        requestedPlay = true
        rate = prefs.rate
        loading = Task { [weak self] in
            do {
                let opened = try await readOffMain {
                    if let url { return try LocalFiles.video(url, copy: copy) }
                    guard let ref = restore?.video else { throw Failure.permission }
                    return try LocalFiles.video(ref.resolve(), copy: false)
                }
                guard let self, self.generation == key, !Task.isCancelled else { return }
                self.access = opened.access
                var record = restore ?? (self.prefs.history ? self.library.entries.first { $0.video.key == opened.ref.key } : nil)
                    ?? Entry(video: opened.ref)
                let priorName = record.video.name
                record.video = opened.ref
                if restore != nil && record.video.relative != nil { record.video.name = priorName }
                if fromStart { record.position = 0; record.finished = false }
                self.entry = record
                self.source = record
                self.position = PlaybackRules.resume(record.position, finished: record.finished)
                self.duration = record.duration
                try await self.audioRoute.activate()
                guard self.generation == key, !Task.isCancelled else { return }
                if !record.disabled { self.restoreSubtitle() }
                if forceVLC { self.switchOrFail(.format); return }
                let asset = AVURLAsset(url: opened.access.url)
                let protected = try await asset.load(.hasProtectedContent)
                guard !protected else { throw Failure.drm }
                guard try await asset.load(.isPlayable) else { throw Failure.format }
                let video = try await asset.loadTracks(withMediaType: .video)
                guard let first = video.first, try await first.load(.isPlayable) else { throw Failure.format }
                let rawSize = (try? await first.load(.naturalSize)) ?? .zero
                let transform = (try? await first.load(.preferredTransform)) ?? .identity
                let transformed = CGRect(origin: .zero, size: rawSize).applying(transform)
                let displaySize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
                let audio = try await asset.loadTracks(withMediaType: .audio)
                if !audio.isEmpty {
                    var audible = false
                    for track in audio where (try? await track.load(.isPlayable)) == true { audible = true; break }
                    if !audible { throw Failure.format }
                }
                let sound = try? await asset.loadMediaSelectionGroup(for: .audible)
                let text = try? await asset.loadMediaSelectionGroup(for: .legible)
                guard self.generation == key, !Task.isCancelled else { return }
                self.silent = audio.isEmpty
                let native = NativeEngine(asset: asset, audio: sound, text: text, videoSize: displaySize)
                native.wake = { [weak self] in self?.tick(jump: true) }
                self.install(native)
            } catch {
                guard let self, self.generation == key, !Task.isCancelled else { return }
                self.switchOrFail(NativeEngine.classify(error))
            }
        }
    }

    func retry() {
        guard let last = lastOpen else { return }
        if let entry {
            let current = source ?? entry
            open(current.video.relative == nil ? last.url : nil, restore: current, forceVLC: last.forceVLC)
        } else {
            open(last.url, restore: source ?? last.restore, copy: last.copy, forceVLC: last.forceVLC, fromStart: last.fromStart)
        }
    }

    private func install(_ next: any PlaybackEngine) {
        engine = next
        entered = Date()
        startPosition = position
        phase = .loading
        next.speed = Float(rate)
        refreshBoundaries()
        timer?.invalidate()
        let clock = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
        if next is CompatibleEngine {
            if requestedPlay { next.play() }
            else { phase = .paused }
        }
    }

    private func switchOrFail(_ failure: Failure) {
        if PlaybackRules.canSwitch(failure, used: usedCompatibility), let access {
            usedCompatibility = true
            engine?.stop()
            seeking = nil
            seekID = UUID()
            install(CompatibleEngine(url: access.url))
        } else {
            timer?.invalidate()
            engine?.stop()
            engine = nil
            audioRoute.deactivate()
            UIApplication.shared.isIdleTimerDisabled = previousIdle
            phase = .failed
            subtitleIssue = false
            failureReason = failure.localizedDescription
            issue = failure.localizedDescription
        }
    }

    private func tick(jump: Bool = false) {
        guard let engine else { return }
        if let failure = engine.failure { switchOrFail(failure); return }
        (engine as? CompatibleEngine)?.update(fill: fill)
        if engine.ended {
            if phase != .ended {
                phase = .ended
                requestedPlay = false
                seeking = nil
                position = duration
                active = []
                if sleepTimer == .endOfVideo {
                    sleepTimer = .off
                    sleepDeadline = nil
                }
                UIApplication.shared.isIdleTimerDisabled = previousIdle
                save()
            }
            return
        }
        if engine.length > 0 && duration != engine.length { duration = engine.length }
        let now = Date()
        if let deadline = sleepDeadline, now >= deadline {
            sleepTimer = .off
            sleepDeadline = nil
            pause()
            return
        }
        if let resume = startPosition {
            if !requestedPlay, engine is CompatibleEngine {
                if engine.playing { engine.pause() }
                phase = .paused
                return
            }
            if !engine.ready {
                if requestedPlay && Date().timeIntervalSince(entered) > 30 { switchOrFail(.corrupt) }
                return
            }
            startPosition = nil
            engine.speed = Float(rate)
            // Re-apply legible track suppression once AVPlayerItem is ready.
            refreshBoundaries()
            if resume > 0 { seek(resume) }
            if requestedPlay { if !engine.playing { engine.play() } } else { engine.pause() }
        }
        if now.timeIntervalSince(lastTracks) > 1 {
            lastTracks = now
            let current = engine.tracks
            if current != tracks { tracks = current }
            if selected != engine.selected { selected = engine.selected }
            if engine is CompatibleEngine && now.timeIntervalSince(entered) > 3 { silent = current.isEmpty }
        }
        let before = phase
        let running = engine.playing
        if engine is NativeEngine && running && interrupted && reactivating == nil {
            let key = generation
            let attempt = UUID()
            reactivating = attempt
            resuming?.cancel()
            resuming = Task { [weak self] in
                defer { if self?.reactivating == attempt { self?.reactivating = nil } }
                guard let self, !Task.isCancelled else { return }
                do {
                    try await self.audioRoute.activate()
                    guard self.generation == key, self.reactivating == attempt, !Task.isCancelled else { return }
                    self.interrupted = false
                } catch {
                    guard self.generation == key, self.reactivating == attempt, !Task.isCancelled else { return }
                    self.pause()
                    self.subtitleIssue = false
                    self.issue = Failure.audioSession.localizedDescription
                }
            }
        }
        if engine is NativeEngine && seeking == nil {
            requestedPlay = running
            if running && abs(Double(engine.speed) - rate) > 0.001 { rate = Double(engine.speed) }
        }
        if !requestedPlay && running && engine is CompatibleEngine { engine.pause() }
        let state: Phase = running ? .playing : .paused
        if state != before {
            phase = state
            UIApplication.shared.isIdleTimerDisabled = running || previousIdle
        }
        // CompatibleEngine times out against active playback only. Its cached
        // time can predate an entire series of seeks while paused.
        if seeking != nil, engine is NativeEngine, now.timeIntervalSince(seekDate) > 3 { seeking = nil }
        let actual = seeking ?? engine.milliseconds
        if actual != position { position = actual }
        refreshCaptions()
        if jump || (before == .playing && !running) || (running && now.timeIntervalSince(lastSave) >= 5) { save() }
    }

    func toggle() {
        guard let engine else { return }
        if engine.playing { pause(); return }
        requestedPlay = true
        entered = Date()
        if phase == .ended {
            position = 0
            phase = .loading
            refreshCaptions()
            if engine is NativeEngine { seek(0) }
            else { startPosition = 0 }
        }
        if interrupted {
            resuming?.cancel()
            reactivating = nil
            let key = generation
            resuming = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                do {
                    try await self.audioRoute.activate()
                    guard self.generation == key, !Task.isCancelled else { return }
                    self.interrupted = false
                    engine.speed = Float(self.rate)
                    engine.play()
                } catch {
                    guard self.generation == key, !Task.isCancelled else { return }
                    self.issue = Failure.audioSession.localizedDescription
                }
            }
        } else {
            engine.speed = Float(rate)
            engine.play()
        }
    }

    func interruption() {
        interrupted = true
        pause()
    }

    func pause() {
        resuming?.cancel()
        reactivating = nil
        requestedPlay = false
        engine?.pause()
        if phase == .playing { phase = .paused }
        UIApplication.shared.isIdleTimerDisabled = previousIdle
        save()
    }

    func setSpeed(_ speed: Double) {
        rate = speed
        engine?.speed = Float(speed)
    }

    func select(_ id: Int) { engine?.select(id); selected = id }

    func setSleepTimer(_ timer: SleepTimer) {
        sleepTimer = timer
        sleepDeadline = timer.rawValue > 0 ? Date().addingTimeInterval(TimeInterval(timer.rawValue * 60)) : nil
    }

    func restart() {
        guard engine != nil else { return }
        if phase == .ended {
            toggle()
        } else {
            seek(0)
            if !playing { toggle() }
        }
    }

    func seek(_ value: Int) {
        guard let engine else { return }
        let target = PlaybackRules.seek(value, duration: duration)
        if phase == .ended, engine is CompatibleEngine {
            guard duration == 0 || target < duration else { return }
            startPosition = target
            requestedPlay = true
            position = target
            seeking = nil
            seekID = UUID()
            phase = .loading
            entered = Date()
            refreshCaptions()
            engine.play()
            return
        }
        if startPosition != nil {
            guard duration == 0 || target < duration else { return }
            startPosition = target
            position = target
            seeking = nil
            seekID = UUID()
            refreshCaptions()
            return
        }
        if phase == .ended { phase = .paused }
        position = target
        seeking = target
        let request = UUID()
        seekID = request
        seekDate = Date()
        refreshCaptions()
        engine.seek(target) { [weak self, weak engine] finished in
            guard let self, let engine, self.engine === engine, self.seeking == target, self.seekID == request else { return }
            self.seeking = nil
            self.position = engine.milliseconds
            self.refreshCaptions()
            if finished { self.save() }
        }
        if !requestedPlay && seeking != nil && engine is CompatibleEngine { save() }
    }

    func changeBrightness(_ new: Double) {
        let screen = currentScreen
        if originalBrightness == nil { originalBrightness = screen.brightness }
        brightness = min(1, max(0, new))
        screen.brightness = CGFloat(brightness)
    }

    private func save() {
        guard var record = entry, engine != nil, startPosition == nil else { return }
        record.position = position
        record.duration = duration
        record.updated = Date()
        record.finished = phase == .ended
        // Progress has its own observable clock. Saving it must not replace
        // the metadata that drives the open title and action menus.
        source = record
        lastSave = record.updated
        if prefs.history { library.save(record) }
    }

    func close() {
        generation = UUID()
        textGeneration = UUID()
        loading?.cancel()
        importing?.cancel()
        timer?.invalidate()
        timer = nil
        save()
        engine?.stop()
        engine = nil
        access = nil
        if let originalBrightness { currentScreen.brightness = originalBrightness }
        originalBrightness = nil
        brightness = Double(currentScreen.brightness)
        UIApplication.shared.isIdleTimerDisabled = previousIdle
        resuming?.cancel()
        reactivating = nil
        interrupted = false
        audioRoute.deactivate()
        phase = .idle
        entry = nil
        timeline = nil
        captionEvent = nil
        active = []
        pending = nil
        issue = nil
        failureReason = nil
        subtitleIssue = false
        usedCompatibility = false
        silent = false
        reading = false
        seeking = nil
        seekID = UUID()
        startPosition = nil
        sleepTimer = .off
        sleepDeadline = nil
        lastOpen = nil
        tracks = []
        selected = -1
        fill = false
        lastTracks = .distantPast
        position = 0
        duration = 0
    }

    func restoreSubtitle() {
        if let ref = entry?.subtitle { loadText(ref: ref) }
        else if let folder = prefs.folder { loadText(folder: folder) }
    }

    func loadText(url: URL? = nil, ref: FileRef? = nil, folder: FileRef? = nil, choose: Bool = false) {
        importing?.cancel()
        pending = nil
        reading = true
        let key = UUID()
        textGeneration = key
        let name = entry?.video.name ?? ""
        importing = Task { [weak self] in
            defer { if self?.textGeneration == key { self?.reading = false } }
            do {
                var file = ref
                if let folder {
                    guard let match = try await readOffMain({ try LocalFiles.auto(folder, video: name) }) else { return }
                    file = match
                }
                guard let self, self.textGeneration == key, !Task.isCancelled else { return }
                let path = file?.key ?? url.map(PlaybackRules.key)
                let preferred: Charset? = choose || !self.prefs.history ? nil : path.flatMap { self.library.charset(for: $0) }
                let resolved = file
                let result = try await readOffMain {
                    try LocalFiles.subtitle(url, ref: resolved, preferred: preferred, allCandidates: choose)
                }
                guard self.textGeneration == key, !Task.isCancelled else { return }
                if choose {
                    self.pending = result
                } else if self.prefs.history, let saved = self.library.charset(for: result.ref.key),
                          let choice = result.choices.first(where: { $0.charset == saved }) {
                    self.accept(result, choice)
                } else if result.choices.count == 1 { self.accept(result, result.choices[0]) }
                else { self.pending = result }
            } catch {
                guard let self, self.textGeneration == key, !Task.isCancelled else { return }
                guard self.phase != .failed else { return }
                self.subtitleIssue = true
                self.issue = (error as? LocalizedError)?.errorDescription ?? Failure.permission.localizedDescription
            }
        }
    }

    func accept(_ data: ImportedText, _ choice: DecodedSubtitle) {
        entry?.subtitle = data.ref
        entry?.charset = choice.charset
        if prefs.history && entry != nil { library.rememberCharset(choice.charset, for: data.ref.key) }
        entry?.disabled = false
        timeline = choice.timeline
        captionEvent = UUID()
        pending = nil
        refreshBoundaries()
        save()
    }

    func toggleSubtitle() {
        if timeline == nil { restoreSubtitle(); return }
        textGeneration = UUID()
        importing?.cancel()
        reading = false
        entry?.disabled.toggle()
        refreshBoundaries()
        save()
    }

    func jumpToFirstCaption() {
        guard timeline != nil else { return }
        if !enabled { toggleSubtitle() }
        seek(firstTime)
    }

    func jump(to cue: Cue) {
        guard timeline != nil else { return }
        if !enabled { toggleSubtitle() }
        seek(max(0, cue.start + offset))
    }

    func setOrder(_ value: LineOrder) { entry?.order = value; save() }
    func setOffset(_ value: Int) {
        entry?.offset = min(86400000, max(-86400000, value))
        refreshBoundaries()
        save()
    }

    private func refreshBoundaries() {
        let times = enabled ? (timeline?.boundaries.map { $0 + offset } ?? []) : []
        (engine as? NativeEngine)?.observe(times, captions: enabled)
        refreshCaptions()
    }

    private func refreshCaptions() {
        guard PlaybackRules.canShowCaptions(hasEngine: engine != nil,
                                            pendingStart: startPosition != nil,
                                            loading: phase == .loading) else {
            if !active.isEmpty { active = [] }
            return
        }
        let current = enabled ? (timeline?.active(at: position, offset: offset) ?? []) : []
        if active != current { active = current }
    }
}

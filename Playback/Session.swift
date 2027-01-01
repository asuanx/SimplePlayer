import AVFoundation
import CoreMedia
import UIKit
import Observation

private final class NotificationToken {
    private let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}

@MainActor @Observable final class Session {
    enum Phase { case idle, loading, playing, paused, ended, failed }
    let prefs: Preferences
    let library: Library
    private(set) var engine: (any PlaybackEngine)?
    private(set) var entry: Entry?
    private(set) var openEvent = UUID()
    private(set) var phase = Phase.idle
    @ObservationIgnored private(set) var position = 0
    private(set) var displayPosition = 0
    private(set) var duration = 0
    private(set) var hasPreviousCue = false
    private(set) var hasNextCue = false
    private(set) var currentChapterID: Int?
    private(set) var rate = 1.0
    private(set) var isSpeedBoosted = false
    private(set) var boostedRate = 2.0
    var canBoostSpeed: Bool {
        PlaybackRules.boostedSpeed(current: rate, target: prefs.longPressSpeed) != nil
    }
    var looping = false
    private(set) var cueRepeatRange: ClosedRange<Int>?
    private(set) var abLoop = ABLoopState.off
    var isRepeatingCue: Bool { cueRepeatRange != nil }
    var currentRepeatRange: ClosedRange<Int>? {
        guard enabled, engine != nil, sleepTimer != .endOfVideo,
              phase == .playing || phase == .paused else { return nil }
        return PlaybackRules.cueRepeatRange(cues: active, offset: offset, duration: duration)
    }
    private var activeRepeatRange: ClosedRange<Int>? { cueRepeatRange ?? abLoop.range }
    private(set) var chapters: [Chapter] = []
    private(set) var mediaDetails: MediaDetails?
    private(set) var audioDelayMs = 0
    private(set) var tracks: [SoundTrack] = []
    private(set) var selected = -1
    private(set) var silent = false
    var fill = false {
        didSet {
            if fill != oldValue {
                engine?.setFill(fill)
                if !restoringSettings && engine != nil && prefs.rememberVideoSettings {
                    entry?.fillScreen = fill
                    save(forceMetadata: true)
                }
            }
        }
    }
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
    private(set) var sleepRemainingMinutes: Int?
    var brightness = 0.5
    private var originalBrightness: CGFloat?
    private var viewingBrightness: Double?
    private var writingBrightness = false
    @ObservationIgnored private var brightnessObserver: NotificationToken?
    private var access: Access?
    private var openedFileSizeBytes: Int64?
    private var pendingAudioTrack: (id: Int?, name: String?)?
    private var pendingAudioDelayMs: Int?
    private var restoringSettings = false
    private var generation = UUID()
    private var textGeneration = UUID()
    private var loading: Task<Void, Never>?
    private var importing: Task<Void, Never>?
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var lastSave = Date()
    private var lastTracks = Date.distantPast
    private var usedCompatibility = false
    private var requestedPlay = true
    private var explicitlyPaused = false
    private var startPosition: Int?
    private var seeking: Int?
    private var seekID = UUID()
    private var seekDate = Date.distantPast
    private var entered = Date()
    private var previousIdle = false
    private let audioRoute = AudioRoute()
    private let remoteControl = RemoteControl()
    private var rateBeforeBoost: Double?
    private var playbackAllowed = true
    private var cueRepeatArmed = false
    private var cueRepeatSeeking = false
    private var restartingNative = false
    private var startingNative = false
    private var interrupted = false
    private var resuming: Task<Void, Never>?
    private var reactivating: UUID?
    @ObservationIgnored private(set) var source: Entry?
    private var lastOpen: (url: URL?, restore: Entry?, copy: Bool, forceVLC: Bool, fromStart: Bool)?

    private var currentScreen: UIScreen {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
        return scenes.first(where: { $0.activationState == .foregroundActive })?.screen
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })?.screen
            ?? scenes.first?.screen
            ?? UIScreen.main
    }

    init(_ prefs: Preferences, _ library: Library) {
        self.prefs = prefs
        self.library = library
        rate = prefs.rate
        previousIdle = UIApplication.shared.isIdleTimerDisabled
        syncBrightness()
        brightnessObserver = NotificationToken(NotificationCenter.default.addObserver(
            forName: UIScreen.brightnessDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.writingBrightness else { return }
                let current = Double(self.currentScreen.brightness)
                if abs(self.brightness - current) > 0.001 { self.brightness = current }
                if self.originalBrightness != nil && self.viewingBrightness == nil {
                    self.originalBrightness = CGFloat(current)
                }
            }
        })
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
    var supportsAudioDelay: Bool { engine?.supportsAudioDelay == true }
    var skipIntervalMs: Int { PlaybackRules.clampSkipInterval(prefs.skipInterval) * 1000 }
    var mediaInfoSummary: String? {
        guard let engine else { return nil }
        let kind = engine is NativeEngine ? "原生引擎" : "兼容引擎"
        let size = engine.videoSize
        let shortEdge = Int(min(size.width, size.height).rounded())
        return shortEdge > 0 ? "\(shortEdge)p · \(kind)" : kind
    }
    var selectedTrackName: String? { tracks.first(where: { $0.id == selected })?.name }
    var sleepMenuLabel: String {
        switch sleepTimer {
        case .off: return "定时停止"
        case .endOfVideo: return "定时停止 · 播完当前"
        default:
            let minutes = sleepRemainingMinutes ?? sleepTimer.rawValue
            return "定时停止 · \(minutes) 分钟"
        }
    }

    func chapter(at positionMs: Int) -> Chapter? {
        guard let index = PlaybackRules.chapterIndex(at: positionMs, starts: chapters.map(\.startMs)) else { return nil }
        return chapters[index]
    }

    func syncBrightness() {
        let current = Double(currentScreen.brightness)
        if abs(brightness - current) > 0.001 { brightness = current }
    }

    private func writeScreenBrightness(_ value: CGFloat) {
        writingBrightness = true
        currentScreen.brightness = value
        writingBrightness = false
    }

    func setPlaybackAllowed(_ allowed: Bool) {
        playbackAllowed = allowed
    }

    func open(_ url: URL? = nil, restore: Entry? = nil, copy: Bool = false, forceVLC: Bool = false, fromStart: Bool = false) {
        if phase != .idle { close() }
        openEvent = UUID()
        syncBrightness()
        source = restore
        lastOpen = (url, restore, copy, forceVLC, fromStart)
        failureReason = nil
        generation = UUID()
        let key = generation
        phase = .loading
        requestedPlay = playbackAllowed
        explicitlyPaused = !playbackAllowed
        rate = prefs.rate
        loading = Task { [weak self] in
            var probedExtension: String?
            do {
                let opened = try await readOffMain {
                    if let url { return try LocalFiles.video(url, copy: copy) }
                    guard let ref = restore?.video else { throw Failure.permission }
                    return try LocalFiles.video(ref: ref)
                }
                guard let self, self.generation == key, !Task.isCancelled else { return }
                probedExtension = opened.access.url.pathExtension
                self.access = opened.access
                self.openedFileSizeBytes = opened.fileSizeBytes
                var record = restore ?? (self.prefs.history ? self.library.entries.first { $0.video.key == opened.ref.key } : nil)
                    ?? Entry(video: opened.ref)
                let priorName = record.video.name
                record.video = opened.ref
                if restore != nil && record.video.relative != nil { record.video.name = priorName }
                self.entry = record
                self.source = record
                if opened.refreshedBookmark { self.save(forceMetadata: true) }
                self.rate = PlaybackRules.resolvedPlaybackRate(
                    saved: record.playbackRate,
                    defaultRate: self.prefs.rate,
                    remember: self.prefs.rememberVideoSettings
                )
                self.restoringSettings = true
                self.fill = (self.prefs.rememberVideoSettings ? record.fillScreen : nil) ?? false
                self.restoringSettings = false
                if self.prefs.rememberVideoSettings,
                   record.audioTrackID != nil || record.audioTrackName != nil {
                    self.pendingAudioTrack = (id: record.audioTrackID, name: record.audioTrackName)
                } else {
                    self.pendingAudioTrack = nil
                }
                self.pendingAudioDelayMs = self.prefs.rememberVideoSettings ? record.audioDelayMs : nil
                self.setPosition(fromStart ? 0 : PlaybackRules.resume(record.position, finished: record.finished), immediate: true)
                self.duration = record.duration
                if self.playbackAllowed {
                    try await self.audioRoute.activate()
                } else {
                    self.interrupted = true
                }
                guard self.generation == key, !Task.isCancelled else { return }
                if !record.disabled { self.restoreSubtitle() }
                if forceVLC || PlaybackRules.isCompatiblePreferredExtension(opened.access.url.pathExtension) {
                    self.switchOrFail(.format)
                    return
                }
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
                var playableAudio: [AVAssetTrack] = []
                if !audio.isEmpty {
                    for track in audio where (try? await track.load(.isPlayable)) == true {
                        playableAudio.append(track)
                    }
                    if playableAudio.isEmpty { throw Failure.format }
                }
                let sound = try? await asset.loadMediaSelectionGroup(for: .audible)
                let text = try? await asset.loadMediaSelectionGroup(for: .legible)
                let loadedChapters = await Self.loadNativeChapters(from: asset)
                let loadedDetails = await Self.loadNativeMediaDetails(
                    videoTrack: first,
                    audioTracks: playableAudio,
                    displaySize: displaySize,
                    fileSizeBytes: opened.fileSizeBytes
                )
                guard self.generation == key, !Task.isCancelled else { return }
                self.silent = audio.isEmpty
                let native = NativeEngine(asset: asset, audio: sound, text: text,
                                          videoSize: displaySize, chapters: loadedChapters,
                                          mediaDetails: loadedDetails)
                native.wake = { [weak self] jumped in self?.tick(jump: jumped) }
                self.install(native)
            } catch {
                guard let self, self.generation == key, !Task.isCancelled else { return }
                self.switchOrFail(NativeEngine.classify(error, fileExtension: probedExtension))
            }
        }
    }

    func retry() {
        guard let last = lastOpen else { return }
        if let entry {
            let current = source ?? entry
            let keepFromStart = position == 0 && last.fromStart
            open(current.video.relative == nil ? last.url : nil, restore: current,
                 forceVLC: last.forceVLC, fromStart: keepFromStart)
        } else {
            open(last.url, restore: source ?? last.restore, copy: last.copy, forceVLC: last.forceVLC, fromStart: last.fromStart)
        }
    }

    nonisolated private static func fourCCString(bigEndian value: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }

    nonisolated private static func loadNativeMediaDetails(
        videoTrack: AVAssetTrack,
        audioTracks: [AVAssetTrack],
        displaySize: CGSize,
        fileSizeBytes: Int64?
    ) async -> MediaDetails {
        let nominal = (try? await videoTrack.load(.nominalFrameRate)).map { Double($0) }
        let fps = nominal.flatMap { $0.isFinite && $0 > 0 && $0 < 1000 ? $0 : nil }
        var videoCodec: String?
        if let descriptions = try? await videoTrack.load(.formatDescriptions), let first = descriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(first)
            let name = PlaybackRules.codecDisplayName(fourCC: fourCCString(bigEndian: subType))
            if !name.isEmpty { videoCodec = name }
        }
        var audioCodec: String?
        var audioChannels: Int?
        if let track = audioTracks.first,
           let descriptions = try? await track.load(.formatDescriptions),
           let first = descriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(first)
            let name = PlaybackRules.codecDisplayName(fourCC: fourCCString(bigEndian: subType))
            if !name.isEmpty { audioCodec = name }
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee,
               asbd.mChannelsPerFrame > 0 {
                audioChannels = Int(asbd.mChannelsPerFrame)
            }
        }
        return MediaDetails(
            width: max(0, Int(displaySize.width.rounded())),
            height: max(0, Int(displaySize.height.rounded())),
            fps: fps,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            audioChannels: audioChannels,
            fileSizeBytes: fileSizeBytes
        )
    }

    nonisolated private static func loadNativeChapters(from asset: AVURLAsset) async -> [Chapter] {
        guard let locales = try? await asset.load(.availableChapterLocales), !locales.isEmpty else { return [] }
        var groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages)) ?? []
        if groups.isEmpty {
            groups = (try? await asset.loadChapterMetadataGroups(withTitleLocale: locales[0], containingItemsWithCommonKeys: [])) ?? []
        }
        guard groups.count > 1 else { return [] }
        var result: [Chapter] = []
        result.reserveCapacity(groups.count)
        for (index, group) in groups.enumerated() {
            if Task.isCancelled { return [] }
            let startMs = group.timeRange.start.ms
            let titleItem = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle).first
            let loaded = (try? await titleItem?.load(.stringValue))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = loaded.isEmpty ? String(localized: "第 \(index + 1) 章") : loaded
            result.append(Chapter(id: index, title: title, startMs: startMs))
        }
        return result
            .sorted { $0.startMs == $1.startMs ? $0.id < $1.id : $0.startMs < $1.startMs }
            .enumerated()
            .map { Chapter(id: $0.offset, title: $0.element.title, startMs: $0.element.startMs) }
    }

    private func scheduleTimer(interval: TimeInterval?) {
        guard let interval else {
            timer?.invalidate()
            timer = nil
            timerInterval = 0
            return
        }
        if timer != nil && abs(timerInterval - interval) < 0.001 { return }
        timer?.invalidate()
        timerInterval = interval
        let clock = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.tick()
            }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    private func activateRemoteControl() {
        guard playbackAllowed, engine != nil, phase != .idle, phase != .failed else {
            remoteControl.deactivate()
            return
        }
        remoteControl.activate(
            skipInterval: prefs.skipInterval,
            onPlay: { [weak self] in
                guard let self, self.playbackAllowed, self.canHandleRemoteCommand, !self.playing else { return }
                self.toggle()
            },
            onPause: { [weak self] in
                guard let self, self.canHandleRemoteCommand else { return }
                self.pause()
            },
            onToggle: { [weak self] in
                guard let self, self.playbackAllowed, self.canHandleRemoteCommand else { return }
                self.toggle()
            },
            onSkip: { [weak self] deltaMs in
                guard let self, self.playbackAllowed, self.canHandleRemoteCommand else { return }
                self.seek(self.position + deltaMs)
            }
        )
        updateRemoteState()
    }

    private var canHandleRemoteCommand: Bool {
        playbackAllowed && engine != nil && (phase == .playing || phase == .paused || phase == .ended)
    }

    private func updateRemoteState() {
        guard playbackAllowed else { return }
        remoteControl.updateSkipInterval(prefs.skipInterval)
        let activeRate = isSpeedBoosted ? boostedRate : rate
        remoteControl.updatePlayback(playing: playing, rate: activeRate, positionMs: position, durationMs: duration)
    }

    private func syncSleepCountdown(now: Date = Date()) {
        let next: Int?
        if let deadline = sleepDeadline {
            let remaining = deadline.timeIntervalSince(now)
            next = remaining > 0 ? max(1, Int(ceil(remaining / 60))) : nil
        } else {
            next = nil
        }
        if sleepRemainingMinutes != next { sleepRemainingMinutes = next }
    }

    private func clearExpiredSleepTimer(now: Date = Date()) {
        if let deadline = sleepDeadline, now >= deadline {
            sleepTimer = .off
            sleepDeadline = nil
            sleepRemainingMinutes = nil
        }
    }

    private func setPosition(_ value: Int, immediate: Bool = false) {
        let changed = position != value
        if changed { position = value }
        let secondChanged = (value / 1000) != (displayPosition / 1000)
        if immediate || secondChanged {
            if displayPosition != value { displayPosition = value }
        }
        if immediate || secondChanged { syncNavigationIndicators() }
    }

    private func syncNavigationIndicators() {
        let prev = timeline?.previousCue(before: position, offset: offset) != nil
        if hasPreviousCue != prev { hasPreviousCue = prev }
        let next = timeline?.nextCue(after: position, offset: offset) != nil
        if hasNextCue != next { hasNextCue = next }
        let chapterIndex = PlaybackRules.chapterIndex(at: position, starts: chapters.map(\.startMs))
        let chapter = chapterIndex.map { chapters[$0].id }
        if currentChapterID != chapter { currentChapterID = chapter }
    }

    private func applyPendingAudioTrack(from currentTracks: [SoundTrack]) {
        guard let pending = pendingAudioTrack, !currentTracks.isEmpty else { return }
        pendingAudioTrack = nil
        let pairs = currentTracks.map { (id: $0.id, name: $0.name) }
        if let matched = PlaybackRules.matchAudioTrack(tracks: pairs, savedID: pending.id, savedName: pending.name) {
            engine?.select(matched)
            selected = matched
        }
    }

    private func install(_ next: any PlaybackEngine) {
        endSpeedBoost()
        restartingNative = false
        startingNative = false
        cueRepeatSeeking = false
        engine = next
        next.setFill(fill)
        chapters = next.chapters
        tracks = next.tracks
        selected = next.selected
        mediaDetails = next.mediaDetails
        if next.supportsAudioDelay {
            let restored = min(5000, max(-5000, pendingAudioDelayMs ?? 0))
            audioDelayMs = restored
            next.audioDelayMs = restored
        } else {
            audioDelayMs = 0
        }
        if !tracks.isEmpty { applyPendingAudioTrack(from: tracks) }
        entered = Date()
        startPosition = position
        phase = .loading
        next.speed = Float(rate)
        refreshBoundaries()
        if playbackAllowed {
            scheduleTimer(interval: 1.0 / 10)
            activateRemoteControl()
        } else {
            requestedPlay = false
            scheduleTimer(interval: nil)
            remoteControl.deactivate()
        }
        if let compatible = next as? CompatibleEngine {
            if position > 0 && requestedPlay && playbackAllowed {
                compatible.setResumeMute(true)
            }
            if requestedPlay && playbackAllowed { compatible.play() }
            else {
                phase = .paused
                scheduleTimer(interval: playbackAllowed ? 1.0 / 4 : nil)
            }
        }
    }

    private func switchOrFail(_ failure: Failure) {
        resuming?.cancel()
        reactivating = nil
        endSpeedBoost()
        restartingNative = false
        startingNative = false
        cueRepeatSeeking = false
        if PlaybackRules.canSwitch(failure, used: usedCompatibility), let access {
            usedCompatibility = true
            engine?.stop()
            seeking = nil
            seekID = UUID()
            install(CompatibleEngine(url: access.url, fileSizeBytes: openedFileSizeBytes))
        } else {
            cancelAllRepeats()
            importing?.cancel()
            textGeneration = UUID()
            reading = false
            pending = nil
            scheduleTimer(interval: nil)
            remoteControl.deactivate()
            engine?.stop()
            engine = nil
            access = nil
            openedFileSizeBytes = nil
            pendingAudioTrack = nil
            pendingAudioDelayMs = nil
            chapters = []
            mediaDetails = nil
            currentChapterID = nil
            audioDelayMs = 0
            audioRoute.deactivate()
            UIApplication.shared.isIdleTimerDisabled = previousIdle
            phase = .failed
            subtitleIssue = false
            failureReason = failure.localizedDescription
            issue = failure.localizedDescription
        }
    }

    private func finishPlayback() {
        if phase != .ended {
            phase = .ended
            requestedPlay = false
            seeking = nil
            cueRepeatSeeking = false
            restartingNative = false
            startingNative = false
            (engine as? CompatibleEngine)?.setResumeMute(false)
            setPosition(duration, immediate: true)
            active = []
            if sleepTimer == .endOfVideo {
                sleepTimer = .off
                sleepDeadline = nil
                sleepRemainingMinutes = nil
            } else {
                clearExpiredSleepTimer()
            }
            UIApplication.shared.isIdleTimerDisabled = previousIdle
            scheduleTimer(interval: nil)
            save()
            updateRemoteState()
        }
    }

    private func tick(jump: Bool = false) {
        guard let engine else { return }
        if let failure = engine.failure { switchOrFail(failure); return }
        if !playbackAllowed {
            if engine.playing { engine.pause() }
            requestedPlay = false
            return
        }
        engine.poll()
        // Until an explicit resume completes, the paused engine does not reflect user intent.
        if reactivating != nil && interrupted && !engine.playing { return }
        let now = Date()
        if let deadline = sleepDeadline, now >= deadline {
            sleepTimer = .off
            sleepDeadline = nil
            sleepRemainingMinutes = nil
            cancelAllRepeats()
            pause()
            return
        }
        syncSleepCountdown(now: now)
        // A failed restart must not trigger another loop at the same endpoint.
        if seeking != nil, engine is NativeEngine {
            let elapsed = now.timeIntervalSince(seekDate)
            let isCritical = restartingNative || startingNative || (activeRepeatRange != nil && !cueRepeatArmed)
            if (isCritical && elapsed > 5) || elapsed > 10 {
                seeking = nil
                if activeRepeatRange != nil && !cueRepeatArmed { cancelActiveRepeat() }
                if startingNative {
                    startingNative = false
                    if requestedPlay && playbackAllowed { engine.play() } else { engine.pause() }
                } else if restartingNative {
                    pause()
                    finishPlayback()
                    return
                }
            }
        }
        if engine.ended {
            // Rate and time-control KVO may follow an already consumed end event.
            guard phase != .ended, !restartingNative else { return }
            endSpeedBoost()
            if sleepTimer == .endOfVideo || explicitlyPaused || interrupted {
                cancelAllRepeats()
                finishPlayback()
                return
            }
            if let range = activeRepeatRange, cueRepeatArmed, seeking == nil {
                triggerRepeat(range, fromEnded: true)
                return
            }
            if looping {
                restart()
                return
            }
            if activeRepeatRange != nil && !cueRepeatArmed {
                cancelActiveRepeat()
            }
            finishPlayback()
            return
        }
        let currentLength = engine.length
        if currentLength > 0 && duration != currentLength { duration = currentLength }
        if let resume = startPosition {
            if !requestedPlay, engine is CompatibleEngine {
                if engine.playing { engine.pause() }
                phase = .paused
                scheduleTimer(interval: 1.0 / 4)
                return
            }
            if !engine.ready {
                if requestedPlay && Date().timeIntervalSince(entered) > 30 { switchOrFail(.corrupt) }
                return
            }
            startPosition = nil
            let repeatRange = cueRepeatSeeking ? activeRepeatRange : nil
            cueRepeatSeeking = false
            engine.speed = Float(rate)
            // Re-apply legible track suppression once AVPlayerItem is ready.
            refreshBoundaries()
            if let native = engine as? NativeEngine {
                if resume > 0 || repeatRange != nil {
                    startingNative = true
                    let key = generation
                    seekInternal(resume, userInitiated: false, repeatRange: repeatRange) { [weak self, weak native] _ in
                        guard let self, let native, self.engine === native, self.generation == key else { return }
                        self.startingNative = false
                        if self.requestedPlay && self.playbackAllowed {
                            native.speed = Float(self.rate)
                            native.play()
                        } else {
                            native.pause()
                        }
                        self.updateRemoteState()
                    }
                } else if requestedPlay && playbackAllowed {
                    if !native.playing { native.play() }
                } else {
                    native.pause()
                }
            } else if let compatible = engine as? CompatibleEngine {
                if resume > 0 || repeatRange != nil {
                    seekInternal(resume, userInitiated: false, repeatRange: repeatRange) { [weak compatible] _ in
                        compatible?.setResumeMute(false)
                    }
                } else {
                    compatible.setResumeMute(false)
                }
                if requestedPlay && playbackAllowed {
                    if !compatible.playing { compatible.play() }
                } else {
                    compatible.pause()
                }
            }
        }
        if now.timeIntervalSince(lastTracks) > 1 {
            lastTracks = now
            let current = engine.tracks
            if current != tracks { tracks = current }
            if !current.isEmpty { applyPendingAudioTrack(from: current) }
            if selected != engine.selected { selected = engine.selected }
            if engine is CompatibleEngine {
                if now.timeIntervalSince(entered) > 3 { silent = current.isEmpty }
                let currentChapters = engine.chapters
                if currentChapters != chapters {
                    chapters = currentChapters
                    syncNavigationIndicators()
                }
                if mediaDetails == nil, let details = engine.mediaDetails {
                    mediaDetails = details
                }
            }
        }
        let before = phase
        let running = engine.playing
        if engine is NativeEngine && running && interrupted && reactivating == nil {
            let key = generation
            let attempt = UUID()
            reactivating = attempt
            resuming?.cancel()
            resuming = Task { [weak self, weak engine] in
                defer { if self?.reactivating == attempt { self?.reactivating = nil } }
                guard let self, let engine, !Task.isCancelled else { return }
                do {
                    try await self.audioRoute.activate()
                    guard self.generation == key, self.engine === engine,
                          self.reactivating == attempt, !Task.isCancelled else { return }
                    self.interrupted = false
                    if !self.playbackAllowed {
                        self.pause()
                    }
                } catch {
                    guard self.generation == key, self.engine === engine,
                          self.reactivating == attempt, !Task.isCancelled else { return }
                    self.pause()
                    self.subtitleIssue = false
                    self.issue = Failure.audioSession.localizedDescription
                }
            }
        }
        let nativeBuffering = engine is NativeEngine && engine.buffering
        if engine is NativeEngine && seeking == nil && !restartingNative && !startingNative && reactivating == nil && !nativeBuffering {
            requestedPlay = running
            if running && !isSpeedBoosted && abs(Double(engine.speed) - rate) > 0.001 { rate = Double(engine.speed) }
        }
        if !requestedPlay && running && engine is CompatibleEngine {
            engine.pause()
            return
        }
        if running && requestedPlay { explicitlyPaused = false }
        let activePlay = running || (nativeBuffering && requestedPlay)
        let state: Phase = (restartingNative || startingNative) ? .loading : (activePlay ? .playing : .paused)
        if state != before {
            phase = state
            UIApplication.shared.isIdleTimerDisabled = activePlay || previousIdle
            if !activePlay { endSpeedBoost() }
        }
        let actual = seeking ?? engine.milliseconds
        setPosition(actual, immediate: phase != .playing || seeking != nil)
        if let range = activeRepeatRange, cueRepeatArmed, seeking == nil, !restartingNative, !startingNative {
            let activeRate = isSpeedBoosted ? boostedRate : rate
            if PlaybackRules.isOutsideCueRepeatWindow(range: range, position: actual, rate: activeRate) {
                cancelActiveRepeat()
            } else if PlaybackRules.shouldTriggerCueRepeat(range: range, position: actual,
                                                           playing: running, seeking: false, ended: false) {
                triggerRepeat(range, fromEnded: false)
                return
            }
        }
        refreshCaptions()
        let nextInterval: TimeInterval
        if activePlay || (seeking != nil && engine is NativeEngine) {
            nextInterval = 1.0 / 30
        } else if phase == .loading || startPosition != nil || restartingNative || startingNative {
            nextInterval = 1.0 / 10
        } else {
            nextInterval = 1.0 / 4
        }
        scheduleTimer(interval: nextInterval)
        updateRemoteState()
        if jump || (before == .playing && !activePlay) || (running && now.timeIntervalSince(lastSave) >= 5) { save() }
    }

    private func restartNativeEngine(_ native: NativeEngine, to target: Int = 0,
                                     forRepeat repeatRange: ClosedRange<Int>? = nil) {
        guard playbackAllowed else { return }
        if restartingNative && seeking == target { return }
        restartingNative = true
        requestedPlay = true
        entered = Date()
        phase = .loading
        scheduleTimer(interval: 1.0 / 30)
        native.pause()
        refreshCaptions()
        let key = generation
        seekInternal(target, userInitiated: false, repeatRange: repeatRange) { [weak self, weak native] finished in
            guard let self, let native, self.engine === native, self.generation == key else { return }
            self.restartingNative = false
            guard finished else {
                self.finishPlayback()
                return
            }
            guard self.playbackAllowed, self.requestedPlay else {
                self.phase = .paused
                self.scheduleTimer(interval: self.playbackAllowed ? 1.0 / 4 : nil)
                self.updateRemoteState()
                return
            }
            if repeatRange != nil && self.activeRepeatRange == nil {
                self.requestedPlay = false
                self.phase = .paused
                self.scheduleTimer(interval: 1.0 / 4)
                self.updateRemoteState()
                return
            }
            native.speed = Float(self.rate)
            native.play()
            self.updateRemoteState()
        }
    }

    private func activateAudioAndRun(for engine: any PlaybackEngine, fromEnd: Bool, action: @escaping @MainActor () -> Void) {
        resuming?.cancel()
        let attempt = UUID()
        reactivating = attempt
        let key = generation
        resuming = Task { [weak self, weak engine] in
            defer { if self?.reactivating == attempt { self?.reactivating = nil } }
            guard let self, let engine, !Task.isCancelled else { return }
            do {
                try await self.audioRoute.activate()
                guard self.generation == key, self.engine === engine, !Task.isCancelled else { return }
                self.interrupted = false
                guard self.playbackAllowed, self.requestedPlay else {
                    if self.phase == .loading && self.startPosition == nil {
                        self.phase = engine.ended ? .ended : .paused
                    }
                    self.scheduleTimer(interval: self.playbackAllowed && self.phase == .paused ? 1.0 / 4 : nil)
                    return
                }
                action()
            } catch {
                guard self.generation == key, self.engine === engine, !Task.isCancelled else { return }
                self.requestedPlay = false
                self.startPosition = nil
                (engine as? CompatibleEngine)?.setResumeMute(false)
                if self.phase == .loading {
                    self.phase = (fromEnd || engine.ended) ? .ended : .paused
                }
                self.scheduleTimer(interval: self.playbackAllowed && self.phase == .paused ? 1.0 / 4 : nil)
                self.subtitleIssue = false
                self.issue = Failure.audioSession.localizedDescription
                self.updateRemoteState()
            }
        }
    }

    func toggle() {
        guard let engine else { return }
        if engine.playing || (requestedPlay && (startingNative || restartingNative || (engine is NativeEngine && engine.buffering))) {
            pause()
            return
        }
        guard playbackAllowed else { return }
        clearExpiredSleepTimer()
        explicitlyPaused = false
        let fromEnd = phase == .ended || engine.ended
        requestedPlay = true
        entered = Date()
        scheduleTimer(interval: 1.0 / 30)
        if interrupted {
            if fromEnd {
                setPosition(0, immediate: true)
                phase = .loading
                refreshCaptions()
                if !(engine is NativeEngine) { startPosition = 0 }
            }
            activateAudioAndRun(for: engine, fromEnd: fromEnd) { [weak self, weak engine] in
                guard let self, let engine else { return }
                if fromEnd, let native = engine as? NativeEngine {
                    self.restartNativeEngine(native)
                } else {
                    engine.speed = Float(self.rate)
                    engine.play()
                    self.updateRemoteState()
                }
            }
        } else if fromEnd {
            if let native = engine as? NativeEngine {
                restartNativeEngine(native)
            } else {
                setPosition(0, immediate: true)
                startPosition = 0
                phase = .loading
                refreshCaptions()
                engine.speed = Float(rate)
                engine.play()
                updateRemoteState()
            }
        } else {
            engine.speed = Float(rate)
            engine.play()
            updateRemoteState()
        }
    }

    func interruption() {
        interrupted = true
        pause()
    }

    func pause() {
        explicitlyPaused = true
        endSpeedBoost()
        resuming?.cancel()
        reactivating = nil
        restartingNative = false
        startingNative = false
        requestedPlay = false
        (engine as? CompatibleEngine)?.setResumeMute(false)
        engine?.pause()
        if phase == .playing || (phase == .loading && engine != nil && startPosition == nil) { phase = .paused }
        if displayPosition != position { displayPosition = position }
        UIApplication.shared.isIdleTimerDisabled = previousIdle
        if phase == .paused { scheduleTimer(interval: playbackAllowed ? 1.0 / 4 : nil) }
        save()
        updateRemoteState()
    }

    func suspendForBackground() {
        guard playbackAllowed else { return }
        playbackAllowed = false
        suspendBrightnessForBackground()
        remoteControl.deactivate()
        pause()
        scheduleTimer(interval: nil)
        interrupted = true
        audioRoute.deactivate()
    }

    func resumeFromForeground(restoreBrightness: Bool = true) {
        guard !playbackAllowed else { return }
        playbackAllowed = true
        clearExpiredSleepTimer()
        syncSleepCountdown()
        if restoreBrightness {
            resumeBrightnessFromBackground()
        } else {
            originalBrightness = nil
            viewingBrightness = nil
            syncBrightness()
        }
        guard let engine, phase != .idle, phase != .failed else { return }
        activateRemoteControl()
        if seeking != nil && engine is NativeEngine {
            scheduleTimer(interval: 1.0 / 30)
        } else if phase == .loading || startPosition != nil || restartingNative || startingNative {
            scheduleTimer(interval: 1.0 / 10)
        } else if phase == .paused {
            scheduleTimer(interval: 1.0 / 4)
        }
    }

    func setSpeed(_ speed: Double) {
        let clamped = PlaybackRules.clampPlaybackRate(speed)
        rateBeforeBoost = nil
        isSpeedBoosted = false
        rate = clamped
        engine?.speed = Float(clamped)
        if prefs.rememberVideoSettings {
            entry?.playbackRate = clamped
            save(forceMetadata: true)
        }
        updateRemoteState()
    }

    func beginSpeedBoost() {
        guard let engine, playing, !isSpeedBoosted else { return }
        let target = PlaybackRules.clampLongPressSpeed(prefs.longPressSpeed)
        guard let boosted = PlaybackRules.boostedSpeed(current: rate, target: target) else { return }
        rateBeforeBoost = rate
        boostedRate = boosted
        isSpeedBoosted = true
        engine.speed = Float(boosted)
        updateRemoteState()
    }

    func endSpeedBoost() {
        guard let prior = rateBeforeBoost else { return }
        rateBeforeBoost = nil
        isSpeedBoosted = false
        rate = prior
        engine?.speed = Float(prior)
        updateRemoteState()
    }

    func setAudioDelay(_ ms: Int) {
        let clamped = min(5000, max(-5000, ms))
        audioDelayMs = clamped
        engine?.audioDelayMs = clamped
        if prefs.rememberVideoSettings {
            entry?.audioDelayMs = clamped
            save(forceMetadata: true)
        }
    }

    func select(_ id: Int) {
        pendingAudioTrack = nil
        engine?.select(id)
        selected = id
        if prefs.rememberVideoSettings {
            entry?.audioTrackID = id
            entry?.audioTrackName = tracks.first(where: { $0.id == id })?.name
            save(forceMetadata: true)
        }
    }

    func setSleepTimer(_ timer: SleepTimer) {
        if timer == .endOfVideo { cancelAllRepeats() }
        sleepTimer = timer
        sleepDeadline = timer.rawValue > 0 ? Date().addingTimeInterval(TimeInterval(timer.rawValue * 60)) : nil
        syncSleepCountdown()
    }

    func setABPointA() {
        guard engine != nil, sleepTimer != .endOfVideo,
              phase == .playing || phase == .paused else { return }
        cancelCueRepeat()
        abLoop = PlaybackRules.setABPointA(at: position, durationMs: duration)
        cueRepeatArmed = false
        cueRepeatSeeking = false
    }

    @discardableResult
    func setABPointB() -> Bool {
        guard engine != nil, sleepTimer != .endOfVideo,
              phase == .playing || phase == .paused else { return false }
        guard let next = PlaybackRules.setABPointB(from: abLoop, at: position, durationMs: duration) else {
            return false
        }
        cancelCueRepeat()
        abLoop = next
        cueRepeatArmed = true
        cueRepeatSeeking = false
        return true
    }

    func clearABLoop() {
        abLoop = .off
        if cueRepeatRange == nil {
            cueRepeatArmed = false
            cueRepeatSeeking = false
        }
    }

    func toggleCueRepeat() {
        if cueRepeatRange != nil {
            cancelCueRepeat()
            return
        }
        guard let range = currentRepeatRange else { return }
        abLoop = .off
        cueRepeatRange = range
        cueRepeatArmed = true
        cueRepeatSeeking = false
    }

    @discardableResult
    func repeatCue(_ cue: Cue) -> Bool {
        guard engine != nil, sleepTimer != .endOfVideo,
              phase == .playing || phase == .paused else { return false }
        guard let range = PlaybackRules.cueRepeatRange(cues: [cue], offset: offset, duration: duration) else {
            return false
        }
        if !enabled {
            entry?.disabled = false
            refreshBoundaries()
            save(forceMetadata: true)
        }
        abLoop = .off
        cueRepeatRange = range
        cueRepeatArmed = false
        cueRepeatSeeking = false
        seekInternal(range.lowerBound, userInitiated: false, repeatRange: range)
        return true
    }

    private func cancelCueRepeat() {
        cueRepeatRange = nil
        if abLoop.range == nil {
            cueRepeatArmed = false
            cueRepeatSeeking = false
        }
    }

    private func cancelActiveRepeat() {
        if cueRepeatRange != nil {
            cancelCueRepeat()
        } else if abLoop.isActive {
            clearABLoop()
        }
    }

    private func cancelAllRepeats() {
        cueRepeatRange = nil
        abLoop = .off
        cueRepeatArmed = false
        cueRepeatSeeking = false
    }

    private func triggerRepeat(_ range: ClosedRange<Int>, fromEnded: Bool) {
        guard let engine, playbackAllowed else { return }
        cueRepeatArmed = false
        let target = range.lowerBound
        if fromEnded {
            if let native = engine as? NativeEngine {
                restartNativeEngine(native, to: target, forRepeat: range)
                return
            }
            if let compatible = engine as? CompatibleEngine {
                guard duration == 0 || target < duration else {
                    cancelActiveRepeat()
                    return
                }
                startPosition = target
                cueRepeatSeeking = true
                requestedPlay = true
                setPosition(target, immediate: true)
                seeking = nil
                seekID = UUID()
                phase = .loading
                entered = Date()
                scheduleTimer(interval: 1.0 / 30)
                refreshCaptions()
                if target > 0 { compatible.setResumeMute(true) }
                if interrupted {
                    activateAudioAndRun(for: compatible, fromEnd: true) { [weak self, weak compatible] in
                        guard let self, let compatible else { return }
                        compatible.speed = Float(self.rate)
                        compatible.play()
                        self.updateRemoteState()
                    }
                } else {
                    compatible.play()
                    updateRemoteState()
                }
                return
            }
        }
        if let native = engine as? NativeEngine,
           range.upperBound - range.lowerBound < 1200,
           native.playing {
            let key = generation
            native.pause()
            seekInternal(target, userInitiated: false, repeatRange: range) { [weak self, weak native] finished in
                guard let self, let native, self.engine === native, self.generation == key else { return }
                if finished && self.playbackAllowed && self.requestedPlay && self.activeRepeatRange == range {
                    native.speed = Float(self.isSpeedBoosted ? self.boostedRate : self.rate)
                    native.play()
                }
            }
            return
        }
        seekInternal(target, userInitiated: false, repeatRange: range)
    }

    func restart() {
        guard let engine, playbackAllowed else { return }
        endSpeedBoost()
        cancelAllRepeats()
        if startPosition != nil {
            startPosition = 0
            setPosition(0, immediate: true)
            seeking = nil
            seekID = UUID()
            refreshCaptions()
            updateRemoteState()
            return
        }
        if phase == .ended || engine.ended {
            if interrupted {
                toggle()
                return
            }
            if let native = engine as? NativeEngine {
                restartNativeEngine(native)
            } else {
                setPosition(0, immediate: true)
                seeking = nil
                seekID = UUID()
                requestedPlay = true
                entered = Date()
                startPosition = 0
                phase = .loading
                scheduleTimer(interval: 1.0 / 30)
                refreshCaptions()
                engine.speed = Float(rate)
                engine.play()
                updateRemoteState()
            }
        } else {
            seek(0)
            if !playing { toggle() }
        }
    }

    func seek(_ value: Int) {
        seekInternal(value, userInitiated: true)
    }

    private func seekInternal(_ value: Int, userInitiated: Bool,
                              repeatRange: ClosedRange<Int>? = nil,
                              completion: ((Bool) -> Void)? = nil) {
        guard let engine else { return }
        let resumeNativeAfterSeek = userInitiated && startingNative && requestedPlay && playbackAllowed && engine is NativeEngine
        if userInitiated {
            cancelActiveRepeat()
            restartingNative = false
            startingNative = resumeNativeAfterSeek
        }
        let target = PlaybackRules.seek(value, duration: duration)
        if (phase == .ended || engine.ended), let compatible = engine as? CompatibleEngine {
            guard duration == 0 || target < duration else {
                completion?(false)
                return
            }
            startPosition = target
            cueRepeatSeeking = repeatRange != nil
            requestedPlay = playbackAllowed
            setPosition(target, immediate: true)
            seeking = nil
            seekID = UUID()
            phase = .loading
            entered = Date()
            scheduleTimer(interval: playbackAllowed ? 1.0 / 30 : nil)
            refreshCaptions()
            if playbackAllowed {
                if target > 0 { compatible.setResumeMute(true) }
                if interrupted {
                    activateAudioAndRun(for: compatible, fromEnd: true) { [weak self, weak compatible] in
                        guard let self, let compatible else { return }
                        compatible.speed = Float(self.rate)
                        compatible.play()
                        self.updateRemoteState()
                    }
                } else {
                    compatible.play()
                }
            }
            updateRemoteState()
            completion?(true)
            return
        }
        if startPosition != nil {
            guard duration == 0 || target < duration else {
                completion?(false)
                return
            }
            startPosition = target
            setPosition(target, immediate: true)
            seeking = nil
            seekID = UUID()
            refreshCaptions()
            updateRemoteState()
            completion?(true)
            return
        }
        if phase == .ended && !restartingNative { phase = .paused }
        setPosition(target, immediate: true)
        seeking = target
        let request = UUID()
        seekID = request
        seekDate = Date()
        if engine is NativeEngine && playbackAllowed { scheduleTimer(interval: 1.0 / 30) }
        refreshCaptions()
        updateRemoteState()
        engine.seek(target) { [weak self, weak engine] finished in
            guard let self, let engine, self.engine === engine, self.seeking == target, self.seekID == request else { return }
            self.seeking = nil
            let actual = engine.milliseconds
            self.setPosition(actual, immediate: true)
            if resumeNativeAfterSeek {
                self.startingNative = false
                if self.requestedPlay && self.playbackAllowed {
                    engine.speed = Float(self.rate)
                    engine.play()
                }
            }
            if let range = repeatRange, self.activeRepeatRange == range {
                if PlaybackRules.canArmCueRepeat(range: range, actualPosition: actual, seekSucceeded: finished) {
                    self.cueRepeatArmed = true
                } else {
                    self.cancelActiveRepeat()
                }
            }
            self.refreshCaptions()
            self.updateRemoteState()
            if finished && repeatRange == nil { self.save() }
            completion?(finished)
        }
        if !requestedPlay && seeking != nil && engine is CompatibleEngine && repeatRange == nil { save() }
    }

    func changeBrightness(_ new: Double) {
        let clamped = min(1, max(0, new))
        let atBoundary = (clamped == 0 && brightness > 0) || (clamped == 1 && brightness < 1)
        guard originalBrightness == nil || atBoundary || abs(clamped - brightness) > 0.002 else { return }
        if originalBrightness == nil { originalBrightness = currentScreen.brightness }
        brightness = clamped
        writeScreenBrightness(CGFloat(clamped))
    }

    func suspendBrightnessForBackground() {
        guard viewingBrightness == nil, let originalBrightness else { return }
        viewingBrightness = brightness
        writeScreenBrightness(originalBrightness)
    }

    func resumeBrightnessFromBackground() {
        guard phase != .idle else {
            viewingBrightness = nil
            syncBrightness()
            return
        }
        if let viewing = viewingBrightness {
            viewingBrightness = nil
            originalBrightness = currentScreen.brightness
            brightness = min(1, max(0, viewing))
            writeScreenBrightness(CGFloat(brightness))
        } else {
            syncBrightness()
        }
    }

    private func save(forceMetadata: Bool = false) {
        guard let currentEntry = entry else { return }
        if engine != nil && startPosition == nil {
            var record = currentEntry
            record.position = position
            record.duration = duration
            record.finished = phase == .ended
            record.updated = Date()
            // Progress has its own observable clock. Saving it must not replace
            // the metadata that drives the open title and action menus.
            source = record
            lastSave = record.updated
            if prefs.history { library.save(record) }
        } else if forceMetadata {
            var record = source ?? currentEntry
            record.video = currentEntry.video
            record.subtitle = currentEntry.subtitle
            record.charset = currentEntry.charset
            record.disabled = currentEntry.disabled
            record.offset = currentEntry.offset
            record.order = currentEntry.order
            record.playbackRate = currentEntry.playbackRate
            record.audioTrackID = currentEntry.audioTrackID
            record.audioTrackName = currentEntry.audioTrackName
            record.fillScreen = currentEntry.fillScreen
            record.audioDelayMs = currentEntry.audioDelayMs
            source = record
            if prefs.history && library.entries.contains(where: { $0.id == record.id }) {
                library.save(record)
            }
        }
    }

    func close() {
        endSpeedBoost()
        cancelAllRepeats()
        restartingNative = false
        startingNative = false
        generation = UUID()
        textGeneration = UUID()
        loading?.cancel()
        importing?.cancel()
        scheduleTimer(interval: nil)
        save()
        remoteControl.deactivate()
        engine?.stop()
        engine = nil
        access = nil
        openedFileSizeBytes = nil
        pendingAudioTrack = nil
        pendingAudioDelayMs = nil
        if viewingBrightness == nil, let originalBrightness {
            writeScreenBrightness(originalBrightness)
        }
        originalBrightness = nil
        viewingBrightness = nil
        syncBrightness()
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
        sleepRemainingMinutes = nil
        looping = false
        chapters = []
        mediaDetails = nil
        currentChapterID = nil
        hasPreviousCue = false
        hasNextCue = false
        audioDelayMs = 0
        lastOpen = nil
        tracks = []
        selected = -1
        restoringSettings = true
        fill = false
        restoringSettings = false
        lastTracks = .distantPast
        setPosition(0, immediate: true)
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
                    let autoResult: (match: FileRef?, refreshedFolder: FileRef?)
                    do {
                        autoResult = try await readOffMain { try LocalFiles.autoMatch(folder, video: name) }
                    } catch Failure.permission {
                        // Silently skip expired auto-match folders instead of interrupting every video launch.
                        return
                    }
                    guard let self, self.textGeneration == key, !Task.isCancelled else { return }
                    if let refreshed = autoResult.refreshedFolder,
                       self.prefs.folder?.key == folder.key,
                       self.prefs.folder?.bookmark == folder.bookmark {
                        self.prefs.folder = refreshed
                    }
                    guard let match = autoResult.match else { return }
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
        cancelCueRepeat()
        entry?.subtitle = data.ref
        entry?.charset = choice.charset
        if prefs.history && entry != nil { library.rememberCharset(choice.charset, for: data.ref.key) }
        entry?.disabled = false
        timeline = choice.timeline
        captionEvent = UUID()
        pending = nil
        refreshBoundaries()
        save(forceMetadata: true)
    }

    func toggleSubtitle() {
        if timeline == nil { restoreSubtitle(); return }
        textGeneration = UUID()
        importing?.cancel()
        reading = false
        entry?.disabled.toggle()
        if !enabled { cancelCueRepeat() }
        refreshBoundaries()
        save(forceMetadata: true)
    }

    func alignSubtitle(to cue: Cue) {
        guard timeline != nil else { return }
        let aligned = PlaybackRules.alignedSubtitleOffset(cueStart: cue.start, playbackPosition: position)
        if entry?.disabled == true {
            entry?.disabled = false
        }
        setOffset(aligned)
    }

    func jumpToFirstCaption() {
        guard timeline != nil else { return }
        if !enabled { toggleSubtitle() }
        seek(firstTime)
    }

    func jumpToPreviousCaption() {
        guard let cue = timeline?.previousCue(before: position, offset: offset) else { return }
        jump(to: cue)
    }

    func jumpToNextCaption() {
        guard let cue = timeline?.nextCue(after: position, offset: offset) else { return }
        jump(to: cue)
    }

    func jumpToChapter(_ chapter: Chapter) {
        seek(chapter.startMs)
    }

    func jump(to cue: Cue) {
        guard timeline != nil else { return }
        if !enabled { toggleSubtitle() }
        seek(max(0, cue.start + offset))
    }

    func setOrder(_ value: LineOrder) { entry?.order = value; save(forceMetadata: true) }
    func setOffset(_ value: Int) {
        cancelCueRepeat()
        entry?.offset = min(86400000, max(-86400000, value))
        refreshBoundaries()
        save(forceMetadata: true)
    }

    private func refreshBoundaries() {
        let times = enabled ? (timeline?.boundaries.map { $0 + offset } ?? []) : []
        (engine as? NativeEngine)?.observe(times, captions: enabled)
        syncNavigationIndicators()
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
        if active != current {
            active = current
            syncNavigationIndicators()
        }
    }
}

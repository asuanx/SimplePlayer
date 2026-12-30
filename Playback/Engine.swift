import AVKit
import MobileVLCKit

struct SoundTrack: Identifiable, Equatable {
    let id: Int
    let name: String
}

@MainActor protocol PlaybackEngine: AnyObject {
    var milliseconds: Int { get }
    var length: Int { get }
    var playing: Bool { get }
    var speed: Float { get set }
    var ready: Bool { get }
    var failure: Failure? { get }
    var ended: Bool { get }
    var tracks: [SoundTrack] { get }
    var selected: Int { get }
    var videoSize: CGSize { get }
    func select(_ id: Int)
    func play()
    func pause()
    func seek(_ position: Int, completion: @escaping (Bool) -> Void)
    func stop()
}

extension CMTime {
    var ms: Int {
        let s = seconds
        return s.isFinite && s > 0 && s < 1e12 ? Int((s * 1000).rounded()) : 0
    }
    static func at(_ ms: Int) -> CMTime { CMTime(value: CMTimeValue(ms), timescale: 1000) }
}

@MainActor final class NativeEngine: PlaybackEngine {
    let player: AVPlayer
    let videoSize: CGSize
    private let item: AVPlayerItem
    private var boundary: Any?
    private var tokens: [NSObjectProtocol] = []
    private var group: AVMediaSelectionGroup?
    private var legible: AVMediaSelectionGroup?
    private(set) var ended = false
    private var lateFailure: Error?
    var wake: (() -> Void)?

    init(asset: AVURLAsset, audio: AVMediaSelectionGroup?, text: AVMediaSelectionGroup?, videoSize: CGSize = .zero) {
        self.videoSize = videoSize
        item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        group = audio
        legible = text
        for name in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.timeJumpedNotification,
                     AVPlayerItem.failedToPlayToEndTimeNotification] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if name == AVPlayerItem.didPlayToEndTimeNotification { self.ended = true }
                    if name == AVPlayerItem.timeJumpedNotification { self.ended = false }
                    if name == AVPlayerItem.failedToPlayToEndTimeNotification {
                        self.lateFailure = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error ?? Failure.corrupt
                    }
                    self.wake?()
                }
            })
        }
    }

    static func classify(_ error: Error?) -> Failure {
        guard let error else { return .corrupt }
        if let reason = error as? Failure { return reason }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain || ns.domain == NSURLErrorDomain { return .permission }
        if ns.domain == AVFoundationErrorDomain {
            switch AVError.Code(rawValue: ns.code) {
            case .formatUnsupported, .fileFormatNotRecognized, .decoderNotFound, .operationNotSupportedForAsset, .decodeFailed: return .format
            case .contentIsProtected, .contentIsNotAuthorized: return .drm
            default: break
            }
        }
        return .corrupt
    }

    func observe(_ times: [Int], captions: Bool) {
        if let boundary { player.removeTimeObserver(boundary); self.boundary = nil }
        if captions, let legible { item.select(nil, in: legible) }
        let points = times.filter { $0 >= 0 }.map { NSValue(time: .at($0)) }
        if !points.isEmpty {
            boundary = player.addBoundaryTimeObserver(forTimes: points, queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.wake?() }
            }
        }
    }

    var milliseconds: Int { player.currentTime().ms }
    var length: Int { item.duration.ms }
    var playing: Bool { player.rate > 0 }
    var ready: Bool { item.status == .readyToPlay }
    var failure: Failure? {
        if let lateFailure { return Self.classify(lateFailure) }
        return item.status == .failed ? Self.classify(item.error) : nil
    }
    var speed: Float {
        get { player.rate > 0 ? player.rate : player.defaultRate }
        set {
            player.defaultRate = newValue
            if playing { player.rate = newValue }
        }
    }
    var tracks: [SoundTrack] {
        group?.options.enumerated().map { SoundTrack(id: $0.offset, name: $0.element.displayName) } ?? []
    }
    var selected: Int {
        guard let group, let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return -1 }
        return group.options.firstIndex(of: option) ?? -1
    }
    func select(_ id: Int) {
        guard let group, group.options.indices.contains(id) else { return }
        item.select(group.options[id], in: group)
    }
    func play() { ended = false; player.play() }
    func pause() { player.pause() }
    func seek(_ position: Int, completion: @escaping (Bool) -> Void) {
        ended = false
        player.seek(to: .at(position), toleranceBefore: .zero, toleranceAfter: .zero) { done in
            DispatchQueue.main.async { completion(done) }
        }
    }
    func stop() {
        wake = nil
        observe([], captions: false)
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens.removeAll()
        item.cancelPendingSeeks()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

@MainActor final class CompatibleEngine: PlaybackEngine {
    let surface = UIView()
    private let player = VLCMediaPlayer(options: ["--no-sub-autodetect-file", "--no-spu", "--no-osd",
                                                  "--no-video-title-show", "--no-metadata-network-access", "--quiet"])
    private var desired: Float = 1
    private var pending: (confirmation: SeekConfirmation, done: (Bool) -> Void)?
    private var clock = SampledMediaPosition()
    private var waitingForSurface = false
    private(set) var ready = false
    private var filling = false
    private var lastSize = CGSize.zero
    private var lastVideo = CGSize.zero
    var fittedSize: CGSize? { filling ? nil : lastVideo }
    var videoSize: CGSize { lastVideo.width > 0 && lastVideo.height > 0 ? lastVideo : player.videoSize }
    var onGeometryChange: (() -> Void)?

    init(url: URL) {
        surface.backgroundColor = .black
        surface.clipsToBounds = true
        player.drawable = surface
        let media = VLCMedia(url: url)
        media.addOption(":no-sub-autodetect-file")
        media.addOption(":no-spu")
        player.media = media
    }

    func update(fill: Bool) {
        if waitingForSurface {
            guard surface.window != nil, !surface.bounds.isEmpty else { return }
            waitingForSurface = false
            player.play()
            player.rate = desired
        }
        if player.currentVideoSubTitleIndex >= 0 { player.currentVideoSubTitleIndex = -1 }
        let running = player.isPlaying
        let sample = max(0, player.time.value?.intValue ?? 0)
        let host = CMClockGetTime(CMClockGetHostTimeClock()).ms
        clock.update(media: sample, host: host,
                     running: running && pending == nil, rate: Double(player.rate))
        let bounds = surface.bounds.size, video = player.videoSize
        if !ready, running, player.hasVideoOut, video.width > 0, video.height > 0 {
            // libVLC can enter Playing before the drawable has received a picture.
            let stats = player.media?.statistics
            ready = PlaybackRules.hasFirstPicture(displayed: Int(stats?.displayedPictures ?? 0),
                                                  decoded: Int(stats?.decodedVideo ?? 0), mediaTime: sample)
        }
        if fill != filling || lastSize != bounds || lastVideo != video {
            lastSize = bounds
            lastVideo = video
            filling = fill
            onGeometryChange?()
            if fill && video.width > 0 && video.height > 0 && bounds.width > 0 && bounds.height > 0 {
                let ratio = max(bounds.width / video.width, bounds.height / video.height)
                player.scaleFactor = Float(ratio * surface.contentScaleFactor)
            } else { player.scaleFactor = 0 }
        }
        let resolved = pending?.confirmation.resolved(media: sample, host: host, running: running) == true
        if let done = pending?.done, resolved || ended {
            pending = nil
            done(true)
        }
    }

    var milliseconds: Int {
        let total = length
        return total > 0 ? min(clock.position, total) : clock.position
    }
    var length: Int { max(0, player.media?.length.value?.intValue ?? 0) }
    var playing: Bool { player.isPlaying }
    var failure: Failure? { player.state == .error ? .format : nil }
    var ended: Bool { player.state == .ended }
    var speed: Float {
        get { desired }
        set {
            if desired != newValue { clock.hold() }
            desired = newValue
            player.rate = newValue
        }
    }
    var tracks: [SoundTrack] {
        zip(player.audioTrackIndexes, player.audioTrackNames).compactMap { pair in
            guard let n = pair.0 as? NSNumber, n.intValue >= 0 else { return nil }
            return SoundTrack(id: n.intValue, name: String(describing: pair.1))
        }
    }
    var selected: Int { Int(player.currentAudioTrackIndex) }
    func select(_ id: Int) { player.currentAudioTrackIndex = Int32(id) }
    func play() {
        if ended {
            clock = SampledMediaPosition()
            ready = false
            pending = nil
            player.stop()
        }
        if surface.window == nil || surface.bounds.isEmpty {
            waitingForSurface = true
            return
        }
        waitingForSurface = false
        player.play()
        player.rate = desired
    }
    func pause() {
        waitingForSurface = false
        clock.hold()
        if player.isPlaying { player.pause() }
    }
    func seek(_ position: Int, completion: @escaping (Bool) -> Void) {
        clock.hold()
        if player.state == .paused && !player.isSeekable {
            pending = nil
            completion(false)
            return
        }
        let sample = max(0, player.time.value?.intValue ?? 0)
        pending = (SeekConfirmation(target: position, previous: sample), completion)
        player.time = VLCTime(number: NSNumber(value: position))
    }
    func stop() {
        waitingForSurface = false
        ready = false
        clock = SampledMediaPosition()
        pending = nil
        onGeometryChange = nil
        player.stop()
        player.drawable = nil
        player.media = nil
    }
}

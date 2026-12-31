import Foundation

enum Failure: LocalizedError, Equatable {
    case permission, cloud, corrupt, drm, format, noAudio, storage, invalidType, audioSession
    var errorDescription: String? {
        switch self {
        case .audioSession: return "无法启用音频。请结束通话或检查输出设备后重试。"
        case .permission: return "文件授权已失效或文件已移动。请重新选择文件。"
        case .cloud: return "请先在「文件」中由文件提供方下载，再重新选择文件。"
        case .corrupt: return "文件损坏或不完整，请重新下载或选择其他文件。"
        case .drm: return "视频受 DRM 保护，请在已授权的应用中播放。"
        case .format: return "不支持此容器或编码。请尝试 H.264 / AAC 视频。"
        case .noAudio: return "没有可播放的音轨。可继续观看画面或更换视频。"
        case .storage: return "保存失败，请检查剩余空间后重试。"
        case .invalidType: return "文件类型或内容不符，请重新选择文件。"
        }
    }
}

/// VLC 3 exposes the last media event, which can repeat across several
/// display updates. Project only from the last confirmed media position.
/// Never sum UI timer intervals or advance indefinitely through a stall.
struct SampledMediaPosition {
    private var last: Int?
    private var anchor = 0
    private var speed = 0.0
    private(set) var position = 0

    mutating func hold() { speed = 0 }

    mutating func update(media: Int, host: Int, running: Bool, rate: Double) {
        let canAdvance = running && rate.isFinite && rate > 0 && rate <= 4
        if media != last {
            last = media
            anchor = host
            position = max(0, media)
            speed = canAdvance && media > 0 ? rate : 0
        } else if !canAdvance || speed != rate || host < anchor {
            hold()
        } else if speed > 0 {
            // Use at most one short sample interval between player callbacks.
            let elapsed = min(300, host - anchor)
            position = media + Int((Double(elapsed) * speed).rounded())
        }
    }
}

/// libVLC 3 sends time events only in PLAYING_S. A paused transport can
/// already display the requested frame while VLCKit still holds the old time.
struct SeekConfirmation {
    let target: Int
    let previous: Int
    private var started: Int?

    init(target: Int, previous: Int) {
        self.target = target
        self.previous = previous
    }

    mutating func resolved(media: Int, host: Int, running: Bool) -> Bool {
        guard running else {
            started = nil
            return false
        }
        if media != previous && abs(media - target) <= 500 { return true }
        guard let started, host >= started else {
            self.started = host
            return false
        }
        // Fall back to the decoder's real position if it rejected the seek.
        return host - started >= 3000
    }
}

/// Custom short-window tap classifier for the compatible video surface.
/// Waits up to `secondTapDownWindowMs` (150 ms) after Tap 1 up for Tap 2 down
/// so recognized double-taps freeze Tap 1 before controls ever change, while
/// single-taps respond promptly without stacking UIKit's multi-tap delay.
struct CompatibleTapMachine: Equatable {
    static let secondTapDownWindowMs = 150
    static let maxTapDurationMs = 300
    static let maxTapDrift = 18.0
    static let maxDoubleTapDistance = 45.0

    enum State: Equatable {
        case idle
        case trackingFirst(startX: Double, startY: Double, downMs: Int, drifted: Bool)
        case waitingSecondDown(x: Double, y: Double, upMs: Int, targetVisible: Bool)
        case trackingSecond(startX: Double, startY: Double, downMs: Int, drifted: Bool)
    }

    enum DownAction: Equatable {
        case none
        case cancelPendingSingleTap
        case commitExpiredSingleTap(targetVisible: Bool)
    }

    enum UpAction: Equatable {
        case none
        case singleTap(targetVisible: Bool)
        case armSingleTapTimer(delayMs: Int)
        case doubleTap(ratio: Double)
        case sameSideSkip(forward: Bool)
    }

    private(set) var state: State = .idle

    var isWaitingForSecondTap: Bool {
        if case .waitingSecondDown = state { return true }
        return false
    }

    var isTrackingFirst: Bool {
        if case .trackingFirst = state { return true }
        return false
    }

    func remainingWindowMs(at nowMs: Int) -> Int? {
        guard case let .waitingSecondDown(_, _, upMs, _) = state else { return nil }
        return max(0, Self.secondTapDownWindowMs - max(0, nowMs - upMs))
    }

    mutating func cancel() {
        state = .idle
    }

    mutating func touchDown(x: Double, y: Double, at nowMs: Int) -> DownAction {
        guard x.isFinite, y.isFinite else {
            let hadPending = isWaitingForSecondTap
            state = .idle
            return hadPending ? .cancelPendingSingleTap : .none
        }
        if case let .waitingSecondDown(firstX, firstY, upMs, targetVisible) = state {
            let elapsed = nowMs - upMs
            if elapsed > Self.secondTapDownWindowMs {
                state = .trackingFirst(startX: x, startY: y, downMs: nowMs, drifted: false)
                return .commitExpiredSingleTap(targetVisible: targetVisible)
            }
            let distance = hypot(x - firstX, y - firstY)
            if elapsed >= 0 && distance <= Self.maxDoubleTapDistance {
                state = .trackingSecond(startX: x, startY: y, downMs: nowMs, drifted: false)
                return .cancelPendingSingleTap
            }
            state = .trackingFirst(startX: x, startY: y, downMs: nowMs, drifted: false)
            return .cancelPendingSingleTap
        }
        state = .trackingFirst(startX: x, startY: y, downMs: nowMs, drifted: false)
        return .none
    }

    mutating func touchMoved(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        switch state {
        case let .trackingFirst(startX, startY, downMs, drifted):
            if !drifted && hypot(x - startX, y - startY) > Self.maxTapDrift {
                state = .trackingFirst(startX: startX, startY: startY, downMs: downMs, drifted: true)
            }
        case let .trackingSecond(startX, startY, downMs, drifted):
            if !drifted && hypot(x - startX, y - startY) > Self.maxTapDrift {
                state = .trackingSecond(startX: startX, startY: startY, downMs: downMs, drifted: true)
            }
        case .idle, .waitingSecondDown:
            break
        }
    }

    mutating func touchUp(x: Double, y: Double, width: Double, at nowMs: Int,
                          enhanced: Bool, controlsVisible: Bool,
                          isJumpActive: Bool, jumpDirection: Int) -> UpAction {
        guard x.isFinite, y.isFinite else {
            state = .idle
            return .none
        }
        switch state {
        case let .trackingFirst(startX, startY, downMs, drifted):
            let duration = nowMs - downMs
            let moved = drifted || hypot(x - startX, y - startY) > Self.maxTapDrift
            guard !moved, duration >= 0, duration <= Self.maxTapDurationMs else {
                state = .idle
                return .none
            }
            if enhanced, isJumpActive, width > 0 {
                let ratio = x / width
                if ratio < 0.35 && jumpDirection < 0 {
                    state = .idle
                    return .sameSideSkip(forward: false)
                }
                if ratio > 0.65 && jumpDirection > 0 {
                    state = .idle
                    return .sameSideSkip(forward: true)
                }
            }
            let targetVisible = !controlsVisible
            guard enhanced else {
                state = .idle
                return .singleTap(targetVisible: targetVisible)
            }
            state = .waitingSecondDown(x: x, y: y, upMs: nowMs, targetVisible: targetVisible)
            return .armSingleTapTimer(delayMs: Self.secondTapDownWindowMs)

        case let .trackingSecond(startX, startY, downMs, drifted):
            state = .idle
            let duration = nowMs - downMs
            let moved = drifted || hypot(x - startX, y - startY) > Self.maxTapDrift
            guard !moved, duration >= 0, duration <= Self.maxTapDurationMs,
                  enhanced, width > 0 else {
                return .none
            }
            return .doubleTap(ratio: x / width)

        case .idle, .waitingSecondDown:
            state = .idle
            return .none
        }
    }

    mutating func timerFired(at nowMs: Int) -> Bool? {
        guard case let .waitingSecondDown(_, _, upMs, targetVisible) = state else { return nil }
        guard nowMs >= upMs else {
            state = .idle
            return nil
        }
        guard nowMs - upMs >= Self.secondTapDownWindowMs else { return nil }
        state = .idle
        return targetVisible
    }
}

enum SleepTimer: Int, CaseIterable, Identifiable, Hashable {
    case off = 0
    case minutes15 = 15
    case minutes30 = 30
    case minutes45 = 45
    case minutes60 = 60
    case endOfVideo = -1

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .off: return "关闭"
        case .minutes15: return "15 分钟"
        case .minutes30: return "30 分钟"
        case .minutes45: return "45 分钟"
        case .minutes60: return "60 分钟"
        case .endOfVideo: return "播完当前视频"
        }
    }
}

struct PlaybackRules {
    static let skipIntervals = [5, 10, 15, 30]
    static let longPressSpeeds: [Double] = [2.0, 2.5, 3.0]
    static let minCueRepeatDurationMs = 300

    static func clampSkipInterval(_ seconds: Int) -> Int {
        skipIntervals.contains(seconds) ? seconds : 10
    }

    static func clampLongPressSpeed(_ speed: Double) -> Double {
        longPressSpeeds.first(where: { abs($0 - speed) < 0.01 }) ?? 2.0
    }

    static func horizontalSeekDelta(translationX: Double, width: Double, duration: Int) -> Int {
        guard translationX.isFinite, width.isFinite, width > 0, duration > 0 else { return 0 }
        let span = min(duration, min(120_000, max(15_000, Int((Double(duration) * 0.25).rounded()))))
        return Int((translationX / width * Double(span)).rounded())
    }

    static func boostedSpeed(current: Double, target: Double) -> Double? {
        guard current.isFinite, target.isFinite, target > current + 0.01 else { return nil }
        return target
    }

    static func shouldSyncCompatibleRate(running: Bool, desired: Double, applied: Double, actual: Double) -> Bool {
        guard running, desired.isFinite, desired > 0 else { return false }
        return abs(applied - desired) > 0.001 || abs(actual - desired) > 0.01
    }

    static func cueRepeatRange(cues: [Cue], offset: Int, duration: Int) -> ClosedRange<Int>? {
        guard !cues.isEmpty else { return nil }
        let rawStart = cues.map { $0.start + offset }.min() ?? 0
        let rawEnd = cues.map { $0.end + offset }.max() ?? 0
        let start = max(0, rawStart)
        let end = duration > 0 ? min(duration, rawEnd) : rawEnd
        guard duration == 0 || start < duration else { return nil }
        guard end - start >= minCueRepeatDurationMs else { return nil }
        return start...end
    }

    static func shouldTriggerCueRepeat(range: ClosedRange<Int>, position: Int,
                                       playing: Bool, seeking: Bool, ended: Bool) -> Bool {
        guard !seeking, playing || ended else { return false }
        return ended || position >= range.upperBound
    }

    static func canArmCueRepeat(range: ClosedRange<Int>, actualPosition: Int, seekSucceeded: Bool) -> Bool {
        seekSucceeded && actualPosition >= range.lowerBound - 300 && actualPosition < range.upperBound
    }

    static func isOutsideCueRepeatWindow(range: ClosedRange<Int>, position: Int, rate: Double = 1.0) -> Bool {
        let effectiveRate = rate.isFinite ? max(1.0, rate) : 1.0
        let upperAllowance = max(600, Int((600.0 * effectiveRate).rounded()))
        return position < range.lowerBound - 300 || position > range.upperBound + upperAllowance
    }

    static func hasFirstPicture(displayed: Int, decoded: Int, mediaTime: Int) -> Bool {
        displayed > 0 || (decoded == 0 && mediaTime > 0)
    }
    static func canShowCaptions(hasEngine: Bool, pendingStart: Bool, loading: Bool) -> Bool {
        hasEngine && !pendingStart && !loading
    }
    static func isLandscape(width: Double, height: Double) -> Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0 && width > height
    }

    static func seek(_ requested: Int, duration: Int) -> Int {
        max(0, duration > 0 ? min(duration, requested) : requested)
    }
    static func resume(_ progress: Int, finished: Bool) -> Int { finished ? 0 : max(0, progress) }
    static func firstCaptionTime(cues: [Cue], offset: Int) -> Int {
        guard let cue = cues.first(where: { $0.end + offset > 0 }) ?? cues.first else { return 0 }
        return max(0, cue.start + offset)
    }
    static func canSwitch(_ failure: Failure, used: Bool) -> Bool { failure == .format && !used }
    static func key(_ url: URL) -> String { url.standardizedFileURL.path }
    static let subtitleTypes = ["srt", "ass", "ssa", "vtt"]
    static func match(_ files: [URL], video: URL) -> URL? {
        let base = video.deletingPathExtension().lastPathComponent.lowercased()
        let ranked = files.compactMap { url -> (Int, URL)? in
            guard subtitleTypes.contains(url.pathExtension.lowercased()) else { return nil }
            let name = url.deletingPathExtension().lastPathComponent.lowercased()
            if name == base { return (0, url) }
            guard name.hasPrefix(base + ".") else { return nil }
            let language = String(name.dropFirst(base.count + 1))
            guard language.range(of: #"^[a-z]{2,3}([_-][a-z]{2,4})?$|^(简体|繁体|中文|双语)$"#, options: .regularExpression) != nil else { return nil }
            return (1, url)
        }
        return ranked.sorted { $0.0 == $1.0 ? $0.1.path < $1.1.path : $0.0 < $1.0 }.first?.1
    }
}

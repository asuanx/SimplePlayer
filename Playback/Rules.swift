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
        let canAdvance = running && rate.isFinite && rate > 0 && rate <= 2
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

import Foundation
import MediaPlayer

/// Privacy-safe bridge to system media controls (AirPods, headsets, Control Center).
/// Never publishes real filenames, URLs, subtitles, or thumbnails to the lock screen.
@MainActor final class RemoteControl {
    private var active = false
    private var activationID = UUID()
    private var tokens: [(command: MPRemoteCommand, token: Any, wasEnabled: Bool)] = []
    private var priorIntervals: (forward: [NSNumber], backward: [NSNumber])?
    private var skipSeconds = 10
    private var lastPlaying: Bool?
    private var lastRate: Double?
    private var lastDurationMs: Int?
    private var lastPositionMs: Int?
    private var lastUpdate = Date.distantPast

    func activate(skipInterval: Int,
                  onPlay: @escaping @MainActor () -> Void,
                  onPause: @escaping @MainActor () -> Void,
                  onToggle: @escaping @MainActor () -> Void,
                  onSkip: @escaping @MainActor (Int) -> Void) {
        deactivate()
        active = true
        let id = UUID()
        activationID = id
        skipSeconds = PlaybackRules.clampSkipInterval(skipInterval)
        let center = MPRemoteCommandCenter.shared()

        func register(_ command: MPRemoteCommand, handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            let wasEnabled = command.isEnabled
            command.isEnabled = true
            let token = command.addTarget(handler: handler)
            tokens.append((command, token, wasEnabled))
        }

        register(center.playCommand) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.active, self.activationID == id else { return }
                onPlay()
            }
            return .success
        }

        register(center.pauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.active, self.activationID == id else { return }
                onPause()
            }
            return .success
        }

        register(center.togglePlayPauseCommand) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.active, self.activationID == id else { return }
                onToggle()
            }
            return .success
        }

        let interval = NSNumber(value: skipSeconds)
        priorIntervals = (center.skipForwardCommand.preferredIntervals, center.skipBackwardCommand.preferredIntervals)
        center.skipForwardCommand.preferredIntervals = [interval]
        register(center.skipForwardCommand) { [weak self] event in
            let eventSeconds = (event as? MPSkipIntervalCommandEvent).map { Int($0.interval.rounded()) }
            Task { @MainActor [weak self] in
                guard let self, self.active, self.activationID == id else { return }
                let seconds = max(1, eventSeconds ?? self.skipSeconds)
                onSkip(seconds * 1000)
            }
            return .success
        }

        center.skipBackwardCommand.preferredIntervals = [interval]
        register(center.skipBackwardCommand) { [weak self] event in
            let eventSeconds = (event as? MPSkipIntervalCommandEvent).map { Int($0.interval.rounded()) }
            Task { @MainActor [weak self] in
                guard let self, self.active, self.activationID == id else { return }
                let seconds = max(1, eventSeconds ?? self.skipSeconds)
                onSkip(-seconds * 1000)
            }
            return .success
        }
    }

    func updateSkipInterval(_ seconds: Int) {
        let clamped = PlaybackRules.clampSkipInterval(seconds)
        guard clamped != skipSeconds else { return }
        skipSeconds = clamped
        guard active else { return }
        let interval = NSNumber(value: clamped)
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [interval]
        center.skipBackwardCommand.preferredIntervals = [interval]
    }

    func updatePlayback(playing: Bool, rate: Double, positionMs: Int, durationMs: Int) {
        guard active else { return }
        let now = Date()
        let effectiveRate = playing ? rate : 0.0
        let stateChanged = lastPlaying != playing
            || lastDurationMs != durationMs
            || (lastRate.map { abs($0 - effectiveRate) > 0.01 } ?? true)
        var positionJumped = false
        if let lastPositionMs {
            let elapsed = now.timeIntervalSince(lastUpdate)
            let expected = lastPositionMs + (lastPlaying == true ? Int((elapsed * (lastRate ?? 1) * 1000).rounded()) : 0)
            positionJumped = abs(positionMs - expected) > 1500
        } else {
            positionJumped = true
        }
        guard stateChanged || positionJumped || now.timeIntervalSince(lastUpdate) >= 5 else { return }

        lastPlaying = playing
        lastRate = effectiveRate
        lastDurationMs = durationMs
        lastPositionMs = positionMs
        lastUpdate = now

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: String(localized: "播放器"),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(max(0, positionMs)) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate
        ]
        if durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000.0
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func deactivate() {
        guard active else { return }
        active = false
        activationID = UUID()
        for entry in tokens {
            entry.command.removeTarget(entry.token)
            entry.command.isEnabled = entry.wasEnabled
        }
        tokens.removeAll()
        if let priorIntervals {
            let center = MPRemoteCommandCenter.shared()
            center.skipForwardCommand.preferredIntervals = priorIntervals.forward
            center.skipBackwardCommand.preferredIntervals = priorIntervals.backward
            self.priorIntervals = nil
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        lastPlaying = nil
        lastRate = nil
        lastDurationMs = nil
        lastPositionMs = nil
        lastUpdate = .distantPast
    }

    deinit {
        guard active else { return }
        for entry in tokens {
            entry.command.removeTarget(entry.token)
            entry.command.isEnabled = entry.wasEnabled
        }
        if let priorIntervals {
            let center = MPRemoteCommandCenter.shared()
            center.skipForwardCommand.preferredIntervals = priorIntervals.forward
            center.skipBackwardCommand.preferredIntervals = priorIntervals.backward
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

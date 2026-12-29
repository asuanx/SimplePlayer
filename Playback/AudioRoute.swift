import AVFAudio

/// Enqueue from the main actor so closing a video cannot turn off a newer one.
/// The blocking audio-server calls execute on a serial worker, including release.
@MainActor final class AudioRoute {
    private let worker = DispatchQueue(label: "SimplePlayer.AudioRoute", qos: .userInitiated)

    func activate() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            worker.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .moviePlayback)
                    try session.setActive(true)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: Failure.audioSession)
                }
            }
        }
    }

    func deactivate() {
        worker.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

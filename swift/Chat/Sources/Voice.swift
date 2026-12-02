import Foundation
import AVFoundation

/// 1.1: voice messages. Up to 60 seconds of AAC (mono, 16 kHz, 24 kbps,
/// about 180 KB a minute), sent inside the message itself as base64 (the
/// rules allow 300,000 characters). Tap to record, tap to send: no holding.
@MainActor
final class VoiceRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    static let maxSeconds = 60.0

    @Published private(set) var recording = false
    @Published private(set) var seconds = 0
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent("dd-voice.m4a") }

    /// Starts recording; why not, in plain words, when it can't.
    func start() async -> String? {
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard allowed else { return "Turn on the microphone for DD Chat in Settings to send voice messages." }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
            try session.setActive(true)
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000,
                                           AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 24_000]
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.delegate = self
            guard r.record(forDuration: Self.maxSeconds) else { return "Couldn't start recording." }
            recorder = r
            recording = true
            seconds = 0
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.seconds = Int(self?.recorder?.currentTime ?? 0) }
            }
            return nil
        } catch {
            return "Couldn't start recording."
        }
    }

    /// Stops and gives the clip as base64 with its length (nil: too short).
    func finish() -> (data: String, secs: Int)? {
        guard let r = recorder else { return nil }
        let secs = Int(r.currentTime.rounded(.up))
        r.stop()
        cleanUp()
        guard secs >= 1, let d = try? Data(contentsOf: url), !d.isEmpty else { return nil }
        let b64 = d.base64EncodedString()
        guard b64.count <= 300_000 else { return nil }
        return (b64, min(60, secs))
    }

    func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        cleanUp()
    }

    private func cleanUp() {
        timer?.invalidate(); timer = nil
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully: Bool) {
        // Reached 60 seconds: the view sends what was recorded.
        Task { @MainActor in if self.recording { self.reachedLimit = true } }
    }

    @Published var reachedLimit = false
}

/// Plays one voice message at a time.
@MainActor
final class VoicePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = VoicePlayer()
    @Published private(set) var playing: String?
    private var player: AVAudioPlayer?

    func toggle(id: String, base64: String) {
        if playing == id { stop(); return }
        stop()
        guard let d = Data(base64Encoded: base64) else { Speech.say("This voice message can't be played."); return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(data: d)
            p.delegate = self
            p.play()
            player = p
            playing = id
        } catch {
            Speech.say("This voice message can't be played.")
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) {
        Task { @MainActor in self.playing = nil; self.player = nil }
    }
}

import SwiftUI
import AVFoundation
import DungeonCore

/// 12.7 RAID STORIES: a raid on your Lair, told as a story (`Lair.story`),
/// read a scene at a time over the music you pick. Lewis reads it when his
/// Voice Pack is downloaded; otherwise the phone's own voice does. The music
/// drops while a scene is read and comes back between scenes.
@MainActor
final class RaidStoryPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = RaidStoryPlayer()

    @Published private(set) var scenes: [Lair.Scene] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var finished = false

    private let synth = AVSpeechSynthesizer()
    /// Bumped on every stop, so a scene that ends after it doesn't move the story on.
    private var token = 0
    private var lewisWatch: Timer?

    static let trackKey = "swift_raid_story_track"
    static var track: String {
        get { UserDefaults.standard.string(forKey: trackKey) ?? Lair.sneakTrack }
        set { UserDefaults.standard.set(newValue, forKey: trackKey) }
    }

    /// Lewis reads stories when his Voice Pack is in (stories are in English, like Lewis).
    static var lewis: Bool { VoicePack.shared.state == .ready }

    override init() {
        super.init()
        synth.delegate = self
    }

    func load(_ report: Lair.Report) {
        stop()
        scenes = Lair.story(report)
        index = 0
        finished = false
        Sound.track(Self.track)
    }

    func play() {
        guard scenes.indices.contains(index) else { return }
        finished = false
        playing = true
        speakCurrent()
    }

    func pause() {
        stopVoice()
        playing = false
        Sound.duck(false)
    }

    func toggle() { playing ? pause() : play() }

    func next() { jump(index + 1) }
    func previous() { jump(index - 1) }

    func jump(_ i: Int) {
        guard scenes.indices.contains(i) else { return }
        stopVoice()
        index = i
        if playing { speakCurrent() }
    }

    /// Stops the story and gives the music back.
    func stop() {
        stopVoice()
        playing = false
        Sound.duck(false)
    }

    private func stopVoice() {
        token += 1
        lewisWatch?.invalidate()
        lewisWatch = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if Self.lewis { LiveVoice.shared.stop() }
    }

    private func speakCurrent() {
        guard scenes.indices.contains(index) else { return }
        token += 1
        let t = token
        let scene = scenes[index]
        let words = scene.title + ". " + scene.text
        Sound.duck(true)
        if Self.lewis {
            LiveVoice.shared.speak(words, latest: true)
            // Lewis has no "done" call: watch until he's quiet.
            lewisStarted = false
            lewisWatch?.invalidate()
            lewisWatch = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.checkLewis(t) }
            }
        } else {
            let u = AVSpeechUtterance(string: words)
            u.voice = AVSpeechSynthesisVoice(language: "en-GB")
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
            u.volume = Float(AppSettings.narratorVolume)
            u.postUtteranceDelay = 0.2
            synth.speak(u)
        }
    }

    private var lewisStarted = false

    private func checkLewis(_ t: Int) {
        guard t == token else { return }
        if LiveVoice.shared.busy { lewisStarted = true; return }
        guard lewisStarted else { return }
        lewisWatch?.invalidate()
        lewisWatch = nil
        sceneDone(t)
    }

    /// A scene was read: a breath of music, then the next one.
    private func sceneDone(_ t: Int) {
        guard t == token, playing else { return }
        Sound.duck(false)
        guard index + 1 < scenes.count else {
            playing = false
            finished = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, t == self.token, self.playing else { return }
            self.index += 1
            self.speakCurrent()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.sceneDone(self.token) }
    }
}

/// The player: the story's scenes, Play and Pause, back and forward a scene,
/// and the music under it.
struct RaidStoryView: View {
    let report: Lair.Report
    let onClose: () -> Void
    @ObservedObject private var player = RaidStoryPlayer.shared
    @State private var track = RaidStoryPlayer.track
    @State private var choosingMusic = false

    var body: some View {
        WebScreen {
            VStack(alignment: .leading, spacing: 12) {
                Button("← Back to My Lair") { close() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                Text("📻 Raid Story").font(Theme.decorative(22)).foregroundStyle(Color(hex: 0xc9a227))
                    .accessibilityAddTraits(.isHeader)
                Text((report.won ? "💸 " : "🛡 ") + "\(report.raider), \(Self.ago(report.at))")
                    .font(Theme.crimson(15, italic: true)).foregroundStyle(Theme.textSecondary)

                HStack(spacing: 6) {
                    Button("⏮ Back") { player.previous(); announceScene() }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).disabled(player.index == 0)
                        .accessibilityLabel("Previous scene")
                    Button(player.playing ? "⏸ Pause" : (player.finished ? "↻ Play again" : "▶ Play")) {
                        if player.finished { player.jump(0) }
                        player.toggle()
                    }
                    .buttonStyle(WebButtonStyle(kind: .gold))
                    Button("Next ⏭") { player.next(); announceScene() }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).disabled(player.index + 1 >= player.scenes.count)
                        .accessibilityLabel("Next scene")
                }
                Text(RaidStoryPlayer.lewis ? "Read by Lewis." : "Read by your device's voice. Download the Lewis Voice Pack in Settings to hear Lewis.")
                    .font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textSecondary)

                Text("SCENES").font(Theme.cinzel(11)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 6)
                ForEach(player.scenes) { s in
                    let now = s.id == player.index
                    Button {
                        player.jump(s.id)
                        if !player.playing { player.play() }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text((now ? "▶ " : "") + s.title).font(Theme.cinzel(12, weight: .bold))
                                .foregroundStyle(now ? Theme.gold : Theme.goldDim)
                            Text(s.text).font(Theme.crimson(15)).foregroundStyle(Theme.textPrimary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(now ? Color(hex: 0x1a1408) : Theme.bgDeep)
                        .overlay(Rectangle().stroke(now ? Theme.gold : Theme.borderDim))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(s.title). \(s.text)")
                    .accessibilityHint("Double tap to play from this scene.")
                    .accessibilityAddTraits(now ? .isSelected : [])
                }

                Text("MUSIC").font(Theme.cinzel(11)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 6)
                Button("🎵 \(Self.trackName(track))") { choosingMusic.toggle() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Music: \(Self.trackName(track))")
                    .accessibilityHint(choosingMusic ? "Double tap to hide the list." : "Double tap to choose the music for raid stories.")
                if choosingMusic {
                    ForEach(Lair.storyTracks, id: \.id) { t in
                        Button(t.name) {
                            track = t.id
                            RaidStoryPlayer.track = t.id
                            Sound.track(t.id)
                            if player.playing { Sound.duck(true) }
                            choosingMusic = false
                            Feedback.announce("\(t.name) chosen.")
                        }
                        .buttonStyle(WebButtonStyle(kind: t.id == track ? .gold : .ghost))
                        .accessibilityAddTraits(t.id == track ? .isSelected : [])
                    }
                }
            }
        }
        .onAppear {
            player.load(report)
            Feedback.announce("Raid story. \(player.scenes.count) scenes.", after: 0.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if !player.playing && player.index == 0 { player.play() } }
        }
        .onDisappear { player.stop() }
    }

    private func close() {
        player.stop()
        Sound.track(Lair.sneakTrack)
        onClose()
    }

    private func announceScene() {
        guard !player.playing, player.scenes.indices.contains(player.index) else { return }
        Feedback.announce(player.scenes[player.index].title)
    }

    static func trackName(_ id: String) -> String { Lair.storyTracks.first { $0.id == id }?.name ?? "Heist: Sneaking" }

    static func ago(_ t: Double) -> String {
        let m = Int((Date().timeIntervalSince1970 - t) / 60)
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) minute\(m == 1 ? "" : "s") ago" }
        if m < 1440 { return "\(m / 60) hour\(m / 60 == 1 ? "" : "s") ago" }
        return "\(m / 1440) day\(m / 1440 == 1 ? "" : "s") ago"
    }
}

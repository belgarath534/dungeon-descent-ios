import AVFoundation
import UIKit
import DungeonCore

/// 3D Mode's sound: real 3D audio (HRTF, best with headphones) instead of the
/// web version's left-right panning. You always face north, like the
/// compass buttons: north is in front of you, south behind, east to your
/// right, west to your left. Everything here is mono sources placed around
/// the listener in an AVAudioEnvironmentNode, with a little room reverb.
@MainActor
final class SpatialAudio {
    static let shared = SpatialAudio()

    private let engine = AVAudioEngine()
    private let env = AVAudioEnvironmentNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    /// Which sound each voice is playing now (see play()).
    private var voiceGen = [Int](repeating: 0, count: 32)
    private var loop: AVAudioPlayerNode?
    /// The voices playing the hunter's steps and growl, with their sound (voiceGen).
    private var hunterVoices: [(Int, Int)] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    /// The engine sleeps when nothing is playing. It used to start with the
    /// first gunshot or trap ping and run for the rest of the session: 32
    /// voices of HRTF and reverb rendering silence, which warmed the phone
    /// and slowed VoiceOver down.
    private var busyUntil = Date.distantPast
    private var idleStop: DispatchWorkItem?

    /// Door cues: pitched up ahead, down behind, so front and back are easy
    /// to tell apart even where HRTF alone is subtle (ROOM3D_DOOR_AUDIO).
    static func pitch(_ d: Compass) -> Double { d == .north ? 1.18 : d == .south ? 0.82 : 1 }

    private init() {
        engine.attach(env)
        engine.connect(env, to: engine.mainMixerNode, format: nil)
        env.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        env.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        env.distanceAttenuationParameters.referenceDistance = 1
        env.distanceAttenuationParameters.maximumDistance = 40
        env.distanceAttenuationParameters.rolloffFactor = 1
        env.reverbParameters.enable = true
        env.reverbParameters.loadFactoryReverbPreset(.mediumChamber)
        env.reverbParameters.level = -8
        for _ in 0..<32 { voices.append(makeVoice()) }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restart() }
        }
        // 12.5: iOS is short on memory. The decoded sounds are made again
        // when next played; the ones playing keep their own copy.
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.buffers.removeAll() }
        }
        // 12.5: after Siri, a call or an alarm, the Darkness Swallower's growl
        // comes back (the engine stops for the interruption).
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            guard ended else { return }
            Task { @MainActor in self?.resumeAfterInterruption() }
        }
    }

    private func resumeAfterInterruption() {
        guard let loop else { return }
        if !engine.isRunning { try? engine.start() }
        if engine.isRunning { loop.play() }
    }

    private func makeVoice() -> AVAudioPlayerNode {
        let p = AVAudioPlayerNode()
        engine.attach(p)
        engine.connect(p, to: env, format: format)
        p.renderingAlgorithm = .HRTFHQ
        p.reverbBlend = 0.3
        return p
    }

    private func restart() {
        guard loop != nil || Date() < busyUntil else { return }
        if !engine.isRunning { try? engine.start() }
    }

    /// Keeps the engine running until `seconds` from now, then lets it sleep.
    private func keepAwake(_ seconds: Double) {
        let until = Date().addingTimeInterval(seconds)
        if until > busyUntil { busyUntil = until }
        idleStop?.cancel()
        let w = DispatchWorkItem { [weak self] in Task { @MainActor in self?.sleepIfIdle() } }
        idleStop = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, busyUntil.timeIntervalSinceNow) + 2, execute: w)
    }

    private func sleepIfIdle() {
        guard loop == nil, engine.isRunning else { return }
        if Date() < busyUntil { keepAwake(0); return }
        for v in voices { v.stop() }
        engine.stop()
    }

    /// `force`: plays even with sound effects off (the Echo Chamber can't be
    /// played without its notes), at least at 60% volume.
    private func ready(force: Bool = false) -> Bool {
        guard AppSettings.effectsOn || force else { return false }
        env.outputVolume = Float(force ? max(0.6, AppSettings.effectsVolume) : AppSettings.effectsVolume)
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { return false }
        }
        return true
    }

    /// The room's reverb follows the dungeon: big echoing crypts, tight
    /// flooded archives.
    func setRoom(dungeon: String) {
        let preset: AVAudioUnitReverbPreset
        switch dungeon {
        case "Crypt of Malachar", "The Hollow": preset = .cathedral
        case "Frosthold Abyss", "The Infernal Descent": preset = .largeHall
        case "The Sunken Archives", "The Abyssal Deep": preset = .plate
        case "The Shadow World": preset = .largeHall2
        case "The Sky Ruins": preset = .largeHall2
        case "The Whispering Forest": preset = .mediumRoom
        default: preset = .mediumChamber
        }
        env.reverbParameters.loadFactoryReverbPreset(preset)
    }

    // MARK: Positions

    /// Where a direction is, `meters` away. -Z is in front of the listener.
    static func point(_ d: Compass, _ meters: Float) -> AVAudio3DPoint {
        AVAudio3DPoint(x: Float(d.dx) * meters, y: 0, z: Float(d.dy) * meters)
    }

    // MARK: Buffers

    /// A sound file as mono at 44.1 kHz, resampled for pitch.
    private func buffer(_ file: String, pitch: Double = 1) -> AVAudioPCMBuffer? {
        let key = "\(file)@\(pitch)"
        if let b = buffers[key] { return b }
        guard let url = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "audio"),
              let f = try? AVAudioFile(forReading: url),
              let src = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
              (try? f.read(into: src)) != nil, let ch = src.floatChannelData else { return nil }
        let n = Int(src.frameLength)
        let channels = Int(src.format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for c in 0..<channels {
            for i in 0..<n { mono[i] += ch[c][i] / Float(channels) }
        }
        let step = src.format.sampleRate / format.sampleRate * pitch
        let out = resample(mono, step: step)
        let b = pcm(out)
        buffers[key] = b
        return b
    }

    private func resample(_ s: [Float], step: Double) -> [Float] {
        guard step != 1, !s.isEmpty else { return s }
        let count = Int(Double(s.count) / step)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let pos = Double(i) * step
            let a = Int(pos)
            let t = Float(pos - Double(a))
            let x0 = s[min(a, s.count - 1)], x1 = s[min(a + 1, s.count - 1)]
            out[i] = x0 + (x1 - x0) * t
        }
        return out
    }

    private func pcm(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, samples.count))),
              let ch = b.floatChannelData else { return nil }
        b.frameLength = AVAudioFrameCount(samples.count)
        for i in 0..<samples.count { ch[0][i] = samples[i] }
        return b
    }

    enum Wave { case sine, square, sawtooth }

    /// _echoOsc: a short synth tone with a quick attack and an exponential fade.
    private func tone(_ wave: Wave, _ freq: Double, seconds: Double, peak: Float) -> AVAudioPCMBuffer? {
        let key = "tone-\(wave)-\(freq)-\(seconds)-\(peak)"
        if let b = buffers[key] { return b }
        let rate = format.sampleRate
        let n = Int(rate * (seconds + 0.05))
        var s = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / rate
            let phase = (t * freq).truncatingRemainder(dividingBy: 1)
            let v: Double
            switch wave {
            case .sine: v = sin(2 * .pi * phase)
            case .square: v = phase < 0.5 ? 1 : -1
            case .sawtooth: v = 2 * phase - 1
            }
            let amp = t < 0.015 ? t / 0.015 : max(0, pow(0.0001, (t - 0.015) / max(0.01, seconds - 0.015)))
            s[i] = Float(v * amp) * peak
        }
        let b = pcm(s)
        buffers[key] = b
        return b
    }

    // MARK: Playing

    private func play(_ b: AVAudioPCMBuffer?, at p: AVAudio3DPoint, volume: Float = 1, delay: Double = 0, force: Bool = false) {
        guard let b, ready(force: force) else { return }
        let i = nextVoice
        let v = voices[i]
        nextVoice = (nextVoice + 1) % voices.count
        voiceGen[i] += 1
        let gen = voiceGen[i]
        v.stop()
        v.position = p
        v.volume = volume
        // Stop the voice when its sound is done: a finished player node stays
        // "playing" and runs silence through the HRTF filter, and with 32 of
        // them that kept the phone busy (and warm) all through 3D Mode.
        // (Only this sound's own end: v.stop() below also ends the voice's
        // last sound, and that must not cut off the new one.)
        v.scheduleBuffer(b, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.voiceGen[i] == gen else { return }
                self.voices[i].stop()
            }
        }
        keepAwake(delay + Double(b.frameLength) / b.format.sampleRate)
        if delay > 0 {
            v.play(at: AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: delay)))
        } else {
            v.play()
        }
    }

    /// 12.2: a gun's own shot, just in front of you, with its echo or
    /// second sound (Guns.sound). The room's reverb follows the dungeon.
    func gunshot(_ s: Guns.ShotSound) {
        let front = Self.point(.north, 0.6)
        sound(s.file, at: front, volume: 1, pitch: s.pitch)
        if let a = s.after { sound(a, at: front, volume: s.afterVolume, pitch: s.afterPitch, delay: s.afterDelay) }
    }

    /// A sound file placed in the room.
    func sound(_ file: String, at p: AVAudio3DPoint, volume: Float = 1, pitch: Double = 1, delay: Double = 0) {
        play(buffer(file, pitch: pitch), at: p, volume: volume, delay: delay)
    }

    /// A game sound effect by id ("sfx-heavy-miss"), placed in the room.
    func effect(_ id: String, at p: AVAudio3DPoint, volume: Float = 1, delay: Double = 0) {
        let file = Bundle.main.url(forResource: "\(id).mp3", withExtension: nil, subdirectory: "audio") != nil ? "\(id).mp3" : "\(id).wav"
        sound(file, at: p, volume: volume, delay: delay)
    }

    // MARK: 3D Mode cues

    /// play3DExitCues: one blip from each open door, in turn. It waits for
    /// VoiceOver to finish the room announcement, which would bury it.
    func exitCues(_ cell: RoomGraph.Cell, after wait: Double = 1.8) {
        var i = 0.0
        for d in Compass.allCases where cell.has(d) {
            sound("sfx-hover.mp3", at: Self.point(d, 2), volume: 0.9, pitch: Self.pitch(d), delay: wait + i * 0.16)
            i += 1
        }
    }

    /// Bumping a wall: the thud comes from that wall.
    func wallBump(_ d: Compass) {
        effect("sfx-heavy-miss", at: Self.point(d, 1))
    }

    /// Walking through a door: footsteps going that way.
    func footsteps(_ d: Compass) {
        for i in 0..<3 {
            effect("sfx-footstep", at: Self.point(d, 0.6 + Float(i) * 0.7), volume: 0.8, delay: Double(i) * 0.28)
        }
    }

    /// An enemy's cry from the doorway you walked through: it's ahead of you
    /// in the room you just entered.
    func enemy(_ id: String, from d: Compass?) {
        effect(id, at: Self.point(d ?? .north, 3))
    }

    /// echoLocate: a ping, then each direction answers: a long fading tone
    /// down open corridors (longer the further they run), a sharp click off
    /// walls, and a hint of what waits in the next new room.
    func echo(_ e: RoomGraph.Echo) {
        let c = Self.point(.north, 0.01)
        play(tone(.sine, 300, seconds: 0.16, peak: 0.55), at: c)
        play(tone(.sine, 900, seconds: 0.12, peak: 0.35), at: c, delay: 0.05)
        for (i, d) in Compass.allCases.enumerated() {
            let delay = 0.22 + Double(i) * 0.11
            let pitch = Self.pitch(d)
            if let o = e.open.first(where: { $0.dir == d }) {
                let dur = 0.32 + Double(o.depth) * 0.14
                // The tone sits further out down a longer corridor.
                let p = Self.point(d, 2 + Float(o.depth) * 1.5)
                play(tone(.sine, 420 * pitch, seconds: dur, peak: 0.3), at: p, delay: delay)
                if o.depth >= 2 { play(tone(.sine, 420 * pitch, seconds: dur * 0.7, peak: 0.16), at: Self.point(d, 6), delay: delay + dur * 0.55) }
                if let a = o.ahead { ahead(a, at: Self.point(d, 4), delay: delay + 0.36) }
            } else {
                play(tone(.square, 950 * pitch, seconds: 0.07, peak: 0.22), at: Self.point(d, 1), delay: delay)
            }
        }
    }

    /// 12.0 Audio Map: every cue from where it is, one after another. Far
    /// rooms are pulled in a little so the whole floor stays audible.
    func audioMap(_ m: AudioMap.Map) {
        for c in m.cues {
            let d = (c.x * c.x + c.z * c.z).squareRoot()
            let r = d > 0 ? (1 + 0.45 * d) / d : 0
            let p = AVAudio3DPoint(x: Float(c.x * r), y: 0, z: Float(c.z * r))
            let vol = Float(min(1, 0.55 + 0.12 * d * r))
            // In front a little higher, behind a little lower, like the door cues.
            let lift = c.z < -0.5 ? 1.12 : c.z > 0.5 ? 0.88 : 1
            let t = c.delay
            switch c.kind {
            case .you:
                play(tone(.sine, 660, seconds: 0.16, peak: 0.45), at: p, volume: vol, delay: t)
                play(tone(.sine, 990, seconds: 0.12, peak: 0.25), at: p, volume: vol, delay: t + 0.06)
            case .explored:
                play(tone(.sine, 294 * lift, seconds: 0.18, peak: 0.4), at: p, volume: vol, delay: t)
            case .unexplored:
                play(tone(.square, 740 * lift, seconds: 0.07, peak: 0.2), at: p, volume: vol, delay: t)
            case .stairs:
                for (i, f) in [784.0, 587, 392].enumerated() {
                    play(tone(.sine, f, seconds: 0.12, peak: 0.35), at: p, volume: vol, delay: t + Double(i) * 0.09)
                }
            case .boss:
                play(tone(.sawtooth, 62, seconds: 0.6, peak: 0.45), at: p, volume: vol, delay: t)
                play(tone(.sawtooth, 93, seconds: 0.5, peak: 0.25), at: p, volume: vol, delay: t + 0.05)
            case .enemy:
                play(tone(.sawtooth, 165, seconds: 0.28, peak: 0.3), at: p, volume: vol, delay: t)
            case .hunter:
                play(tone(.sine, 70, seconds: 0.35, peak: 0.6), at: p, volume: vol, delay: t)
            }
        }
    }

    /// _echoAheadCue
    private func ahead(_ a: RoomGraph.Ahead, at p: AVAudio3DPoint, delay: Double) {
        switch a {
        case .danger:
            play(tone(.sawtooth, 85, seconds: 0.55, peak: 0.34), at: p, delay: delay)
            play(tone(.sawtooth, 110, seconds: 0.45, peak: 0.26), at: p, delay: delay + 0.08)
        case .good:
            play(tone(.sine, 1300, seconds: 0.18, peak: 0.24), at: p, delay: delay)
            play(tone(.sine, 1700, seconds: 0.2, peak: 0.24), at: p, delay: delay + 0.09)
        case .mystery:
            play(tone(.sine, 700, seconds: 0.3, peak: 0.22), at: p, delay: delay)
            play(tone(.sine, 735, seconds: 0.3, peak: 0.22), at: p, delay: delay)
        }
    }

    /// playDescentCue: a falling sweep as you go deeper.
    func descent() {
        let rate = format.sampleRate
        let n = Int(rate * 0.8)
        var s = [Float](repeating: 0, count: n)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / rate
            let f = 520 * pow(110.0 / 520.0, min(1, t / 0.7))
            phase += f / rate
            let amp = t < 0.05 ? t / 0.05 : pow(0.0001, (t - 0.05) / 0.7)
            s[i] = Float(sin(2 * .pi * phase) * amp * 0.3)
        }
        play(pcm(s), at: Self.point(.south, 0.01))
    }

    /// playRadarPing: trap sense, a high sine blip (twice when strong) to one side.
    func radarPing(_ intensity: Double) {
        let side: Compass = Bool.random() ? .west : .east
        let b = tone(.sine, 600 + intensity * 500, seconds: 0.35, peak: 0.35)
        play(b, at: Self.point(side, 1.2))
        if intensity > 0.5 { play(b, at: Self.point(side, 1.2), delay: 0.16) }
    }

    /// The abyss's beat (playRhythmBeats): a low 160 Hz pulse, straight ahead.
    func abyssBeat() {
        play(tone(.sine, 160, seconds: 0.2, peak: 0.5), at: Self.point(.north, 1))
    }

    // MARK: The Echo Chamber (12.5)

    /// The chamber's four notes, C, E, G and high C, from the far left to
    /// the far right, a little in front of you.
    static let echoPitches: [Double] = [262, 330, 392, 523]
    static let echoSides: [Float] = [-2.2, -0.8, 0.8, 2.2]

    func echoNote(_ n: Int) {
        guard Self.echoPitches.indices.contains(n) else { return }
        let p = AVAudio3DPoint(x: Self.echoSides[n], y: 0, z: -1)
        let f = Self.echoPitches[n]
        play(tone(.sine, f, seconds: 0.5, peak: 0.5), at: p, force: true)
        // A soft octave on top, so it rings like stone rather than beeps.
        play(tone(.sine, f * 2, seconds: 0.35, peak: 0.1), at: p, force: true)
    }

    /// A wrong note: the growl from the dark, closer with each one.
    func echoGrowl(missesLeft: Int) {
        let meters: Float = missesLeft >= 2 ? 7 : missesLeft == 1 ? 3 : 1
        play(buffer("monster-growl.mp3"), at: Self.point(.north, meters), force: true)
    }

    // MARK: The Darkness Swallower

    /// Each square of the Stalker room is 1.5 meters: far off it's a faint
    /// growl across the room, right next to you it's in your ear.
    static func stalkerPoint(_ s: StalkerFloor) -> AVAudio3DPoint {
        AVAudio3DPoint(x: Float(s.ex - s.px) * 1.5, y: 0, z: Float(s.ey - s.py) * 1.5)
    }

    func stalkerStart(_ s: StalkerFloor) {
        stopStalker()
        guard let b = buffer("monster-growl.mp3"), ready() else { return }
        let p = makeVoice()
        p.position = Self.stalkerPoint(s)
        p.reverbBlend = 0.45
        p.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
        p.play()
        loop = p
    }

    /// It moved: the growl follows it, and its footstep lands where it is.
    func stalkerStep(_ s: StalkerFloor) {
        let p = Self.stalkerPoint(s)
        loop?.position = p
        sound("monster-footstep.mp3", at: p)
    }

    func stopStalker() {
        guard let l = loop else { return }
        l.stop()
        engine.detach(l)
        loop = nil
        keepAwake(0)
    }

    func caught() {
        stopStalker()
        sound("jump-scare-v3.mp3", at: Self.point(.north, 0.3))
    }

    // MARK: The Hunter

    /// It's following your trail: a room is about 2 meters of sound, so far
    /// off it's faint behind you and at one room it's at your back.
    static func hunterPoint(_ dist: Int, from d: Compass) -> AVAudio3DPoint {
        point(d, Float(max(1, dist)) * 2)
    }

    /// hunterProximitySound: a low pulse, higher and louder as it closes in,
    /// doubled at two rooms or less.
    func hunterPulse(_ dist: Int, from d: Compass) {
        let freq: Double = dist >= 6 ? 60 : dist >= 4 ? 80 : dist >= 2 ? 110 : 140
        let vol: Float = dist >= 6 ? 0.3 : dist >= 4 ? 0.5 : dist >= 2 ? 0.75 : 1
        let p = Self.hunterPoint(dist, from: d)
        play(tone(.sine, freq, seconds: 0.3, peak: 0.6), at: p, volume: vol)
        if dist <= 2 { play(tone(.sine, freq * 1.1, seconds: 0.3, peak: 0.6), at: p, volume: vol, delay: 0.4) }
    }

    /// One beat of the heartbeat (yours, racing), pulled toward where it's coming from.
    func heartbeat(_ dist: Int, from d: Compass) {
        sound("hunter-heartbeat.mp3", at: Self.point(d, 0.4), volume: dist <= 2 ? 1 : 0.75)
    }

    /// It caught you (or turned to fight): the scream right behind you.
    func hunterScare(close: Bool) {
        sound("hunter-jumpscare.mp3", at: Self.point(.south, close ? 0.3 : 1.5))
    }

    /// He walks: slow, faint steps far away, fast ones right behind you, and
    /// a growl from two rooms.
    func hunterSteps(_ dist: Int, from d: Compass) {
        stopHunterSteps()
        let count = dist >= 8 ? 2 : dist >= 5 ? 3 : dist >= 3 ? 4 : 6
        let gap: Double = dist >= 8 ? 1.3 : dist >= 5 ? 1.0 : dist >= 3 ? 0.65 : 0.42
        // Closer than hunterPoint, where a step ten rooms off can't be heard.
        let p = Self.point(d, 1 + Float(max(1, dist)) * 0.35)
        for i in 0..<count {
            // The file holds separate steps; these two start at 0.6 and 1.9 seconds.
            hunterVoice(clip("monster-footstep.mp3", from: i % 2 == 0 ? 0.6 : 1.9, seconds: 0.95), at: p, volume: 1, delay: 0.3 + Double(i) * gap)
        }
        if dist <= 2 {
            hunterVoice(clip("monster-growl.mp3", from: 3.1, seconds: 4), at: p, volume: dist <= 1 ? 1 : 0.7, delay: 0.6)
        }
    }

    /// Steps still to come are dropped (a fight, a pause, or his next move).
    func stopHunterSteps() {
        for (i, gen) in hunterVoices where voiceGen[i] == gen { voices[i].stop() }
        hunterVoices.removeAll()
    }

    private func hunterVoice(_ b: AVAudioPCMBuffer?, at p: AVAudio3DPoint, volume: Float, delay: Double) {
        let i = nextVoice
        let before = voiceGen[i]
        play(b, at: p, volume: volume, delay: delay)
        // play() does nothing with sound effects off or a missing file.
        if voiceGen[i] != before { hunterVoices.append((i, voiceGen[i])) }
    }

    /// Part of a sound file, fading out over its last fifth.
    private func clip(_ file: String, from start: Double, seconds: Double) -> AVAudioPCMBuffer? {
        let key = "clip-\(file)-\(start)-\(seconds)"
        if let b = buffers[key] { return b }
        guard let whole = buffer(file), let ch = whole.floatChannelData else { return nil }
        let first = Int(start * format.sampleRate)
        let count = min(Int(seconds * format.sampleRate), Int(whole.frameLength) - first)
        guard count > 0 else { return nil }
        let fade = max(1, count / 5)
        var s = [Float](repeating: 0, count: count)
        for i in 0..<count { s[i] = ch[0][first + i] * min(1, Float(count - i) / Float(fade)) }
        let b = pcm(s)
        buffers[key] = b
        return b
    }
}

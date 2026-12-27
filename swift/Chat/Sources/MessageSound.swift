import Foundation
import AudioToolbox

/// The little sound for a new message while you're in the app (push
/// notifications have their own game sounds). Original sounds, made for DD
/// Chat; Pop by default, chosen in Settings → Sounds. System sounds follow
/// the ring/silent switch.
enum MessageSound {
    static let choices: [(id: String, name: String)] = [
        ("pop", "Pop"), ("chime", "Chime"), ("sparkle", "Sparkle"), ("knock", "Knock"),
        ("marimba", "Marimba"), ("bell", "Bell"),
        // 1.2: a few from the game.
        ("dd-glass", "Shattering Flask"), ("dd-spore", "Spore Pop"), ("dd-crit", "Critical Hit"),
        ("dd-gun-charge", "Gun Charge"), ("dd-sky-roar", "Sky Ruins Roar"), ("off", "Off"),
    ]

    static var current: String {
        get { UserDefaults.standard.string(forKey: "chat.messageSound") ?? "pop" }
        set { UserDefaults.standard.set(newValue, forKey: "chat.messageSound") }
    }

    nonisolated(unsafe) private static var ids: [String: SystemSoundID] = [:]
    nonisolated(unsafe) private static var lastPlayed = Date.distantPast

    /// Plays the chosen sound (or `id` to preview one). At most one every
    /// 1.5 seconds, so a burst of messages is one sound, not a drum roll.
    static func play(_ id: String? = nil) {
        let name = id ?? current
        guard name != "off" else { return }
        if id == nil {
            guard Date().timeIntervalSince(lastPlayed) > 1.5 else { return }
            lastPlayed = Date()
        }
        if ids[name] == nil, let url = Bundle.main.url(forResource: name.hasPrefix("dd-") ? name : "msg-\(name)", withExtension: "caf") {
            var sid: SystemSoundID = 0
            if AudioServicesCreateSystemSoundID(url as CFURL, &sid) == noErr { ids[name] = sid }
        }
        if let sid = ids[name] { AudioServicesPlaySystemSound(sid) }
    }
}

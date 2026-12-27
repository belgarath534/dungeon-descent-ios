import SwiftUI
import UserNotifications
import AVFoundation
import AudioToolbox
import FirebaseAuth
import FirebaseFirestore

/// Notification choices and the game sounds they play. Saved in
/// chat_members/{uid}/private/push, which only you (and the push server) read.
@MainActor
final class Push: ObservableObject {
    static let shared = Push()

    struct Sound: Identifiable, Hashable {
        let id: String       // file name without ".caf" ("" is the iPhone's own sound)
        let name: String
    }

    static let sounds: [Sound] = [
        Sound(id: "", name: "iPhone default"),
        Sound(id: "dd-ach-gold", name: "Gold Achievement"),
        Sound(id: "dd-ach-silver", name: "Silver Achievement"),
        Sound(id: "dd-ach-special", name: "Special Achievement"),
        Sound(id: "dd-levelup", name: "Level Up"),
        Sound(id: "dd-loot", name: "Loot"),
        Sound(id: "dd-quest", name: "Quest Complete"),
        Sound(id: "dd-tier", name: "Tier Up"),
        Sound(id: "dd-purchase", name: "Purchase"),
        Sound(id: "dd-potion", name: "Potion"),
        Sound(id: "dd-firework", name: "Firework"),
        Sound(id: "dd-victory", name: "Victory"),
        Sound(id: "dd-unlock", name: "Unlock"),
        // 1.2: more from the game.
        Sound(id: "dd-crit", name: "Critical Hit"),
        Sound(id: "dd-glass", name: "Shattering Flask"),
        Sound(id: "dd-spore", name: "Spore Pop"),
        Sound(id: "dd-gun-charge", name: "Gun Charge"),
        Sound(id: "dd-revolver", name: "Revolver"),
        Sound(id: "dd-frost", name: "Frost"),
        Sound(id: "dd-fire", name: "Fire"),
        Sound(id: "dd-wings", name: "Wings"),
        Sound(id: "dd-leaves", name: "Rustling Leaves"),
        Sound(id: "dd-steam", name: "Steam Vent"),
        Sound(id: "dd-bubbles", name: "Bubbling Poison"),
        Sound(id: "dd-trap", name: "Trap"),
        Sound(id: "dd-sky-roar", name: "Sky Ruins Roar"),
        Sound(id: "dd-beast-roar", name: "Beast Roar"),
        Sound(id: "dd-shadow", name: "Shadow Boss"),
        Sound(id: "dd-bones", name: "Collapsing Bones"),
        Sound(id: "dd-shatter", name: "Ice Shatter"),
        Sound(id: "dd-splash", name: "Sea Beast Splash"),
    ]

    /// Which channels notify you (by channel id), and private messages and groups.
    @Published var channels: Set<String> = ["announcements"]
    @Published var dms = true
    @Published var groups = true
    /// "default": the sound for everything. With perChannelSounds on, a
    /// channel id, "dm" or "group" can have its own ("default" or missing:
    /// the default sound).
    @Published var soundFor: [String: String] = ["default": "dd-ach-gold"]
    @Published var perChannelSounds = false
    /// The game posts your big moments to #hall-of-legends.
    @Published var legends = true
    /// A push when someone reacts to your message.
    @Published var reactions = true
    /// 1.2: a push for a friend request (or one accepted) and for a gift, from the game.
    @Published var friends = true
    @Published var gifts = true
    @Published private(set) var loaded = false
    @Published private(set) var chosen = false
    private var token: String?
    private var player: AVAudioPlayer?

    private func ref() -> DocumentReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Account.db.collection("chat_members").document(uid).collection("private").document("push")
    }

    func load() async {
        guard let ref = ref() else { return }
        if let d = try? await ref.getDocument(), d.exists {
            channels = Set(d["channels"] as? [String] ?? ["announcements"])
            dms = d["dms"] as? Bool ?? true
            groups = d["groups"] as? Bool ?? true
            soundFor.merge(d["sounds"] as? [String: String] ?? [:]) { _, new in new }
            perChannelSounds = d["custom"] as? Bool ?? false
            legends = d["legends"] as? Bool ?? true
            reactions = d["reactions"] as? Bool ?? true
            friends = d["friends"] as? Bool ?? true
            gifts = d["gifts"] as? Bool ?? true
            chosen = d["chosen"] as? Bool ?? false
        }
        loaded = true
    }

    func save() async {
        guard let ref = ref() else { return }
        var data: [String: Any] = ["channels": Array(channels), "dms": dms, "groups": groups, "sounds": soundFor, "custom": perChannelSounds, "legends": legends, "reactions": reactions, "friends": friends, "gifts": gifts,
                                   "chosen": true, "updatedAt": FieldValue.serverTimestamp()]
        if let token { data["token"] = token; data["env"] = Self.apnsEnvironment }
        try? await ref.setData(data, merge: true)
        chosen = true
    }

    /// Asks iOS for permission and registers for push.
    func requestPermission() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    func gotToken(_ data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        Task { await save() }
    }

    static var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    func preview(_ sound: String) {
        guard !sound.isEmpty, let url = Bundle.main.url(forResource: sound, withExtension: "caf") else {
            AudioServicesPlaySystemSound(1007)
            return
        }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    /// The sound that plays for a channel id, "dm" or "group".
    func sound(for key: String) -> String {
        let own = soundFor[key]
        if perChannelSounds, let own, own != "default" { return own }
        return soundFor["default"] ?? ""
    }

    func soundName(_ id: String?) -> String {
        Self.sounds.first { $0.id == (id ?? "") }?.name ?? "iPhone default"
    }

    /// Tells the push server about a new message, so it can notify the
    /// people who asked for it (with their sounds). The server checks your
    /// sign-in token and the message itself; until it's set up (the
    /// ChatPushURL in Info.plist is empty), this does nothing.
    static func notify(room: Room, text: String, from: String) async {
        await call("", ["kind": room.kind.rawValue, "room": room.id])
    }

    /// POSTs to the push server ("" for a new message, "react" after a reaction).
    static func call(_ path: String, _ body: [String: String]) async {
        guard let base = Bundle.main.object(forInfoDictionaryKey: "ChatPushURL") as? String, !base.isEmpty,
              let url = URL(string: path.isEmpty ? base : base + "/" + path),
              let token = try? await Auth.auth().currentUser?.getIDToken() else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: req)
    }
}

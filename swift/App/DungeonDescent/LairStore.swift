import SwiftUI
import FirebaseDatabase
import DungeonCore

/// 12.6 Heist Mode online: every published Lair lives in the shared
/// database the co-op rooms and community dungeons use ("pvp_rooms/<lair id>",
/// kind "lair"), with the raids on it under "raids". The owner's device keeps
/// the real vault (`Lair.Save`); the copy online is what raiders see, and
/// the owner's device corrects it each time it syncs.
@MainActor
final class LairStore: ObservableObject {
    static let shared = LairStore()
    static let kind = "lair"

    @Published private(set) var all: [Lair.Listing] = []
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    /// Raids on your Lair found by the last sync, newest first.
    @Published private(set) var news: [Lair.Report] = []

    private var root: DatabaseReference { Database.database().reference(withPath: "pvp_rooms") }
    private func ref(_ id: String) -> DatabaseReference { root.child(id) }
    private static var now: Double { Date().timeIntervalSince1970 }

    // MARK: Reading

    func load() {
        loading = true
        root.queryOrdered(byChild: "kind").queryEqual(toValue: Self.kind).observeSingleEvent(of: .value, with: { [weak self] snap in
            var list: [Lair.Listing] = []
            for case let child as DataSnapshot in snap.children {
                if let v = child.value as? [String: Any], let l = Self.decode(child.key, v) { list.append(l) }
            }
            Task { @MainActor in
                guard let self else { return }
                self.all = list
                self.loading = false
                self.failed = false
            }
        }, withCancel: { [weak self] _ in
            Task { @MainActor in self?.loading = false; self?.failed = true }
        })
    }

    nonisolated static func decode(_ id: String, _ v: [String: Any]) -> Lair.Listing? {
        guard v["kind"] as? String == kind, let json = v["plan"] as? String, let data = json.data(using: .utf8),
              let plan = try? JSONDecoder().decode(Lair.Plan.self, from: data) else { return nil }
        func n(_ k: String) -> Double { (v[k] as? NSNumber)?.doubleValue ?? 0 }
        return Lair.Listing(id: id, owner: v["owner"] as? String ?? "Someone", level: jsRound(n("level")), plan: plan,
                            stored: jsRound(n("stored")), since: n("since"), shieldUntil: n("shieldUntil"))
    }

    /// Lairs this player can raid: not from blocked players.
    func targets(_ store: GameStore, level: Int) -> [Lair.Listing] {
        let chat = GlobalChat(store: store)
        let mine = Lair.load(store).id
        return Lair.targets(all.filter { !chat.isBlocked($0.owner) }, mine: mine, level: level, now: Self.now)
    }

    // MARK: Your Lair

    /// Puts your Lair online (or updates it), keeping the raids already reported.
    func publish(_ s: Lair.Save, owner: String, level: Int, done: @escaping @MainActor (String?) -> Void) {
        guard let plan = s.plan, let data = try? JSONEncoder().encode(plan), let json = String(data: data, encoding: .utf8) else {
            done("Build your Lair first.")
            return
        }
        let values: [String: Any] = ["kind": Self.kind, "owner": owner, "level": level, "plan": json,
                                     "stored": s.stored, "since": s.since, "shieldUntil": s.shieldUntil,
                                     "updatedAt": (Self.now * 1000).rounded()]
        ref(s.id).updateChildValues(values) { [weak self] error, _ in
            Task { @MainActor in
                if error == nil { self?.load() }
                done(error == nil ? nil : "Couldn't put your Lair online. Check your connection and try again.")
            }
        }
    }

    /// Reads the raids on your Lair, settles them into your vault, and puts
    /// the corrected vault and shield back online.
    func sync(_ store: GameStore, done: (@MainActor ([Lair.Report]) -> Void)? = nil) {
        let s = Lair.load(store)
        guard s.plan != nil else { done?([]); return }
        ref(s.id).child("raids").observeSingleEvent(of: .value, with: { [weak self] snap in
            var reports: [Lair.Report] = []
            for case let child as DataSnapshot in snap.children {
                guard let v = child.value as? [String: Any] else { continue }
                reports.append(Lair.Report(id: child.key, raider: v["raider"] as? String ?? "Someone",
                                           won: v["won"] as? Bool ?? false, gold: (v["gold"] as? NSNumber)?.intValue ?? 0,
                                           at: (v["at"] as? NSNumber)?.doubleValue ?? 0, note: v["note"] as? String ?? "",
                                           log: Self.decodeLog(v["log"])))
            }
            Task { @MainActor in
                guard let self else { return }
                var save = Lair.load(store)
                let fresh = Lair.receive(reports, &save, now: Self.now)
                Lair.save(save, store)
                if !fresh.isEmpty {
                    self.news = fresh
                    self.ref(save.id).updateChildValues(["stored": save.stored, "since": save.since, "shieldUntil": save.shieldUntil])
                }
                // Settled raids are kept on this device; online they can go.
                for r in reports { self.ref(save.id).child("raids").child(r.id).removeValue() }
                done?(fresh)
            }
        })
    }

    /// The vault was emptied into your wallet: online too.
    func vaultChanged(_ s: Lair.Save) {
        guard s.plan != nil else { return }
        ref(s.id).updateChildValues(["stored": s.stored, "since": s.since])
    }

    /// Takes your Lair offline.
    func remove(_ s: Lair.Save) {
        ref(s.id).removeValue()
        load()
    }

    func clearNews() { news = [] }

    // MARK: Raiding

    /// Tells the owner how the raid went, and keeps the copy online honest
    /// until their device settles it: a theft empties part of the vault and
    /// raises the shield; a fall leaves the fee in the vault.
    func report(_ raid: Lair.Raid, raider: String, won: Bool, killedBy: String?) {
        let id = "r" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(14))
        let r = Lair.report(raid, raider: raider, won: won, killedBy: killedBy, id: id, now: Self.now)
        let lair = ref(raid.lairId)
        var values: [String: Any] = ["raider": r.raider, "won": r.won, "gold": r.gold, "at": r.at, "note": r.note]
        // 12.7: the raid, room by room, for the owner's Raid Story (a JSON string, like the plan).
        if let log = r.log, let d = try? JSONEncoder().encode(log), let json = String(data: d, encoding: .utf8) { values["log"] = json }
        lair.child("raids").child(id).setValue(values)
        var update: [String: Any] = ["stored": max(0, raid.vault + (won ? -r.gold : Lair.entryFee)), "since": r.at]
        if won { update["shieldUntil"] = r.at + Lair.shieldHours * 3600 }
        lair.updateChildValues(update)
    }

    /// A raid's log as it's stored online (a JSON string); nil when there's none or it doesn't read.
    nonisolated static func decodeLog(_ value: Any?) -> [Lair.Beat]? {
        guard let json = value as? String, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([Lair.Beat].self, from: data)
    }
}

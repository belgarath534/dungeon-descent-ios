import SwiftUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseDatabase
import DungeonCore

/// 12.8: friends from Dungeon Descent accounts, found by username, next to
/// the Game Center ones. A request, then a friendship the other player
/// creates by accepting; who's online ("presence/{uid}", stamped every two
/// minutes and marked off when the app goes to the background); co-op
/// invites through the same Realtime Database inbox the Game Center friends
/// use ("pvp_rooms/acf_<uid>"); and gifts (FriendGifts), five a day, that
/// wait in "friendGifts" until the friend opens them on the Friends screen.
/// The server rules check every step (firebase/firestore.rules, 12.8 FRIENDS).
@MainActor
final class AccountFriends: ObservableObject {
    static let shared = AccountFriends()

    struct Friend: Identifiable, Equatable {
        let id: String
        let name: String
        var lastSeen: Double = 0
        var off = true
        var activity = ""
        var online: Bool { !off && Date().timeIntervalSince1970 * 1000 - lastSeen < 300_000 }
    }

    struct Request: Identifiable, Equatable {
        let id: String
        let from: String
        let to: String
        let fromName: String
        let toName: String
    }

    struct WaitingGift: Identifiable {
        let id: String
        let gift: FriendGifts.Gift
    }

    @Published private(set) var uid: String?
    @Published private(set) var friends: [Friend] = []
    @Published private(set) var incoming: [Request] = []
    @Published private(set) var outgoing: [Request] = []
    @Published private(set) var waiting: [WaitingGift] = []
    /// Everyone signed in and online right now (Who's Online), not you.
    @Published private(set) var online: [Friend] = []
    @Published private(set) var onlineLoaded = false
    @Published private(set) var busy = false
    /// The line under Add Friend and Send Gift.
    @Published var message = ""

    weak var game: GameModel?
    private var listeners: [ListenerRegistration] = []
    private var presenceListeners: [String: ListenerRegistration] = [:]
    private var timer: Timer?
    private var activity = "in the menus"
    private var announcedGifts = Set<String>()
    private var announcedRequests = Set<String>()
    private var inviteRef: DatabaseReference?

    private var db: Firestore { Firestore.firestore(database: "dungeon-descent") }
    private var myName: String { CloudAccount.shared.displayName }

    // MARK: Signing in and out

    /// Called whenever the account changes.
    func signedIn(_ id: String?, game: GameModel?) {
        if let game { self.game = game }
        guard id != uid else { return }
        stop()
        uid = id
        guard let me = id else { return }
        beat()
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { _ in Task { @MainActor in AccountFriends.shared.beat() } }
        listeners.append(db.collection("friendships").whereField("members", arrayContains: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
            Task { @MainActor in self?.gotFriendships(docs, me: me) }
        })
        listeners.append(db.collection("friendRequests").whereField("to", isEqualTo: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
            Task { @MainActor in self?.gotRequests(docs, incoming: true) }
        })
        listeners.append(db.collection("friendRequests").whereField("from", isEqualTo: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
            Task { @MainActor in self?.gotRequests(docs, incoming: false) }
        })
        listeners.append(db.collection("friendGifts").whereField("to", isEqualTo: me).whereField("claimed", isEqualTo: false)
            .addSnapshotListener { [weak self] snap, _ in
                let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
                Task { @MainActor in self?.gotGifts(docs) }
            })
        // Co-op invites from account friends land here, like Game Center ones.
        let ref = Database.database().reference(withPath: "pvp_rooms").child("acf_" + Friends.safe(me))
        inviteRef = ref
        ref.child("inv").observe(.value) { snap in
            let v = snap.value as? [String: Any]
            Task { @MainActor in Friends.shared.receivedInvite(v, accountFriend: true) }
        }
    }

    private func stop() {
        if let me = uid {
            db.collection("presence").document(me).setData(["n": String(myName.prefix(40)), "a": "", "t": FieldValue.serverTimestamp(), "off": true])
        }
        listeners.forEach { $0.remove() }
        listeners = []
        presenceListeners.values.forEach { $0.remove() }
        presenceListeners = [:]
        inviteRef?.removeAllObservers()
        inviteRef = nil
        timer?.invalidate()
        timer = nil
        friends = []
        online = []
        onlineLoaded = false
        incoming = []
        outgoing = []
        waiting = []
    }

    // MARK: Who's online

    func beat(off: Bool = false) {
        guard let me = uid else { return }
        db.collection("presence").document(me).setData([
            "n": String(myName.prefix(40)), "a": off ? "" : String(activity.prefix(60)),
            "t": FieldValue.serverTimestamp(), "off": off,
        ])
    }

    /// What you're doing, from Friends.doing (shared with Game Center friends).
    func doing(_ what: String) {
        guard what != activity else { return }
        activity = what
        beat()
    }

    func wentToBackground() { beat(off: true) }
    func cameBack() { beat() }

    private func watchPresence(_ id: String) {
        guard presenceListeners[id] == nil else { return }
        presenceListeners[id] = db.collection("presence").document(id).addSnapshotListener { [weak self] snap, _ in
            let d = snap?.data() ?? [:]
            let t = ((d["t"] as? Timestamp)?.dateValue().timeIntervalSince1970 ?? 0) * 1000
            let off = d["off"] as? Bool ?? true
            let a = String((d["a"] as? String ?? "").prefix(60))
            Task { @MainActor in
                guard let self, let i = self.friends.firstIndex(where: { $0.id == id }) else { return }
                self.friends[i].lastSeen = t
                self.friends[i].off = off
                self.friends[i].activity = a
            }
        }
    }

    // MARK: Listening

    private func gotFriendships(_ docs: [(String, [String: Any])], me: String) {
        var out: [Friend] = []
        for (_, d) in docs {
            guard let members = d["members"] as? [String], let other = members.first(where: { $0 != me }) else { continue }
            let names = d["names"] as? [String: String] ?? [:]
            let name = String((names[other] ?? "Friend").prefix(40))
            out.append(friends.first { $0.id == other } ?? Friend(id: other, name: name))
        }
        let gone = Set(friends.map(\.id)).subtracting(out.map(\.id))
        for id in gone { presenceListeners.removeValue(forKey: id)?.remove() }
        let fresh = out.filter { f in !friends.contains { $0.id == f.id } }
        friends = out.sorted { $0.name.lowercased() < $1.name.lowercased() }
        out.forEach { watchPresence($0.id) }
        // Someone accepted your request: say so once.
        for f in fresh where outgoingAccepted.contains(f.id) {
            outgoingAccepted.remove(f.id)
            Feedback.announce("\(f.name) accepted your friend request.")
        }
    }

    private var outgoingAccepted = Set<String>()

    private func gotRequests(_ docs: [(String, [String: Any])], incoming isIncoming: Bool) {
        let list: [Request] = docs.compactMap { id, d in
            guard let from = d["from"] as? String, let to = d["to"] as? String else { return nil }
            return Request(id: id, from: from, to: to,
                           fromName: String((d["fromName"] as? String ?? "Someone").prefix(40)),
                           toName: String((d["toName"] as? String ?? "Someone").prefix(40)))
        }
        if isIncoming {
            let blocked = blockedIds
            incoming = list.filter { !blocked.contains($0.from) }
            for r in incoming where !announcedRequests.contains(r.id) {
                announcedRequests.insert(r.id)
                Sound.sfx("sfx-confirm")
                Feedback.announce("\(r.fromName) sent you a friend request. Open Friends to answer.")
            }
        } else {
            // A request that disappears was accepted or declined.
            let gone = Set(outgoing.map(\.to)).subtracting(list.map(\.to))
            outgoingAccepted.formUnion(gone)
            outgoing = list
        }
    }

    private func gotGifts(_ docs: [(String, [String: Any])]) {
        waiting = docs.compactMap { id, d in
            guard let s = d["gift"] as? String, let g = try? JSONDecoder().decode(FriendGifts.Gift.self, from: Data(s.utf8)) else { return nil }
            return WaitingGift(id: id, gift: g)
        }
        let fresh = waiting.filter { !announcedGifts.contains($0.id) }
        guard !fresh.isEmpty else { return }
        fresh.forEach { announcedGifts.insert($0.id) }
        Sound.sfx("sfx-ach-silver")
        Feedback.announce(fresh.count == 1 ? "\(fresh[0].gift.from) sent you a gift. Open Friends to open it."
                                           : "You have \(waiting.count) gifts from friends. Open Friends to open them.")
    }

    // MARK: Who's online (12.8)

    func isFriend(_ id: String) -> Bool { friends.contains { $0.id == id } }
    func asked(_ id: String) -> Bool { outgoing.contains { $0.to == id } }

    /// Everyone who stamped their presence in the last five minutes.
    func loadOnline() async {
        guard let me = uid else { return }
        let since = Timestamp(date: Date().addingTimeInterval(-300))
        guard let snap = try? await db.collection("presence").whereField("t", isGreaterThanOrEqualTo: since)
            .limit(to: 100).getDocuments() else { onlineLoaded = true; return }
        let blocked = blockedIds
        online = snap.documents.compactMap { d -> Friend? in
            let x = d.data()
            guard d.documentID != me, !blocked.contains(d.documentID), (x["off"] as? Bool) == false else { return nil }
            var f = Friend(id: d.documentID, name: String((x["n"] as? String ?? "Player").prefix(40)))
            f.lastSeen = ((x["t"] as? Timestamp)?.dateValue().timeIntervalSince1970 ?? 0) * 1000
            f.off = false
            f.activity = String((x["a"] as? String ?? "").prefix(60))
            return f
        }.sorted { $0.name.lowercased() < $1.name.lowercased() }
        onlineLoaded = true
    }

    struct Profile {
        var about = ""
        var favoriteClass = ""
        var inChat = false
    }

    /// Their DD Chat profile (about me, favorite class), if they have one.
    func profile(_ id: String) async -> Profile {
        guard let d = try? await db.collection("chat_members").document(id).getDocument(), d.exists else { return Profile() }
        let x = d.data() ?? [:]
        return Profile(about: String((x["bio"] as? String ?? "").prefix(160)),
                       favoriteClass: x["favClass"] as? String ?? "", inChat: true)
    }

    /// A friend request to a player from Who's Online (or accepts theirs).
    func add(_ p: Friend) async {
        guard let me = uid else { return say("Sign in to your Dungeon Descent account first.") }
        if isFriend(p.id) { return say("\(p.name) is already your friend.") }
        if let theirs = incoming.first(where: { $0.from == p.id }) { await accept(theirs); return }
        do {
            try await db.collection("friendRequests").document("\(me)_\(p.id)").setData([
                "from": me, "to": p.id, "fromName": String(myName.prefix(40)), "toName": String(p.name.prefix(40)),
                "t": FieldValue.serverTimestamp(),
            ])
            Sound.sfx("sfx-confirm")
            say("Friend request sent to \(p.name).", good: true)
            notifyChat("friend", ["to": p.id])
        } catch {
            say("Couldn't send the request. Check your connection.")
        }
    }

    // MARK: Requests

    /// Sends a friend request to a username (or accepts theirs if they already asked).
    func add(username raw: String) async {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let me = uid else { return say("Sign in to your Dungeon Descent account first.") }
        guard !name.isEmpty else { return say("Type their username.") }
        guard (game?.store.getItem("dd_username") ?? "").isEmpty == false else {
            return say("Pick a username first, in Account, so your friends can find you.")
        }
        busy = true
        defer { busy = false }
        do {
            let snap = try await db.collection("usernames").document(name.lowercased()).getDocument()
            guard let them = snap.data()?["uid"] as? String else { return say("No player is called \(name). Check the spelling.") }
            let theirName = (snap.data()?["username"] as? String) ?? name
            if them == me { return say("That's you!") }
            if friends.contains(where: { $0.id == them }) { return say("\(theirName) is already your friend.") }
            if let theirs = incoming.first(where: { $0.from == them }) { await accept(theirs); return }
            try await db.collection("friendRequests").document("\(me)_\(them)").setData([
                "from": me, "to": them, "fromName": String(myName.prefix(40)), "toName": String(theirName.prefix(40)),
                "t": FieldValue.serverTimestamp(),
            ])
            Sound.sfx("sfx-confirm")
            say("Friend request sent to \(theirName).", good: true)
            notifyChat("friend", ["to": them])
        } catch {
            say("Couldn't send the request. They may have blocked requests, or check your connection.")
        }
    }

    func accept(_ r: Request) async {
        guard let me = uid else { return }
        let members = [me, r.from].sorted()
        let batch = db.batch()
        batch.setData(["members": members, "names": [me: String(myName.prefix(40)), r.from: r.fromName],
                       "since": FieldValue.serverTimestamp()],
                      forDocument: db.collection("friendships").document(members.joined(separator: "_")))
        batch.deleteDocument(db.collection("friendRequests").document(r.id))
        // If you had asked them too, that one goes as well.
        if outgoing.contains(where: { $0.to == r.from }) {
            batch.deleteDocument(db.collection("friendRequests").document("\(me)_\(r.from)"))
        }
        do {
            try await batch.commit()
            Sound.sfx("sfx-unlock")
            say("You and \(r.fromName) are friends now.", good: true)
            notifyChat("friend", ["to": r.from])
        } catch {
            say("Couldn't accept. Check your connection.")
        }
    }

    func decline(_ r: Request) async {
        try? await db.collection("friendRequests").document(r.id).delete()
        say(r.from == uid ? "Request to \(r.toName) cancelled." : "Request from \(r.fromName) declined.", good: true)
    }

    func remove(_ f: Friend) async {
        guard let me = uid else { return }
        do {
            try await db.collection("friendships").document([me, f.id].sorted().joined(separator: "_")).delete()
            say("\(f.name) was removed from your friends.", good: true)
        } catch {
            say("Couldn't remove them. Check your connection.")
        }
    }

    // MARK: Blocking

    private var blockedIds: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "swift_account_friends_blocked") ?? []) }

    /// Unfriends them, drops their request, and stops new ones from them.
    func block(id: String, name: String) async {
        guard let me = uid else { return }
        UserDefaults.standard.set(Array(blockedIds.union([id])), forKey: "swift_account_friends_blocked")
        incoming.removeAll { $0.from == id }
        try? await db.collection("friendBlocks").document(me).collection("blocked").document(id).setData(["t": FieldValue.serverTimestamp()])
        try? await db.collection("friendships").document([me, id].sorted().joined(separator: "_")).delete()
        try? await db.collection("friendRequests").document("\(id)_\(me)").delete()
        Feedback.announce("\(name) is blocked. They can't send you friend requests or gifts.")
    }

    // MARK: Invites

    func invite(_ f: Friend, code: String) {
        guard uid != nil else { return }
        Database.database().reference(withPath: "pvp_rooms").child("acf_" + Friends.safe(f.id)).child("inv")
            .setValue(["from": String(myName.prefix(40)), "fromId": uid ?? "", "code": code, "t": (Date().timeIntervalSince1970 * 1000).rounded()]) { error, _ in
                Task { @MainActor in
                    Feedback.announce(error == nil ? "Invite sent to \(f.name)." : "Couldn't send the invite. Check your connection.")
                }
            }
        Sound.sfx("sfx-confirm")
    }

    /// Answering an invite clears your inbox.
    func clearInvite() { inviteRef?.child("inv").removeValue() }

    // MARK: Gifts

    func leftToday() -> Int { game.map { FriendGifts.leftToday($0.store) } ?? 0 }

    /// Takes the gift out of your save, then sends it. If the server says no
    /// (a slot already used from another device), the next slot is tried; if
    /// none works, the gift comes back.
    func send(_ raw: FriendGifts.Gift, to f: Friend) async -> Bool {
        guard let me = uid, let game else { return false }
        var g = raw
        g.from = String(myName.prefix(40))
        if let p = FriendGifts.problem(g, store: game.store, wallet: game.wallet) { say(p); return false }
        guard let json = try? JSONEncoder().encode(g), let text = String(data: json, encoding: .utf8), text.count <= 6000 else {
            say("That gift is too big to send.")
            return false
        }
        busy = true
        defer { busy = false }
        FriendGifts.take(g, store: game.store, wallet: game.wallet)
        game.objectWillChange.send()
        let day = FriendGifts.day()
        var slot = FriendGifts.sentToday(game.store)
        while slot <= FriendGifts.perDay {
            do {
                try await db.collection("friendGifts").document("\(me)_\(day)_\(slot)").setData([
                    "from": me, "to": f.id, "fromName": String(myName.prefix(40)), "gift": text,
                    "day": day, "n": slot, "t": FieldValue.serverTimestamp(), "claimed": false,
                ])
                if slot != FriendGifts.sentToday(game.store) { game.store.setItem("swift_friend_gifts_sent", "\(day):\(slot)") }
                notifyChat("gift", ["id": "\(me)_\(day)_\(slot)"])
                Sound.sfx("sfx-loot")
                say("Sent \(g.spoken) to \(f.name). \(leftToday()) gift\(leftToday() == 1 ? "" : "s") left today.", good: true)
                await CloudAccount.shared.sync(silent: true)
                return true
            } catch {
                slot += 1
            }
        }
        FriendGifts.refund(g, store: game.store, wallet: game.wallet)
        game.objectWillChange.send()
        say("Couldn't send the gift, so it's back with you. You may have used today's gifts on another device, or check your connection.")
        return false
    }

    /// Opens the waiting gifts: into your save first (each once), then marked
    /// claimed on the server. Returns the lines to read out.
    func openGifts() async -> [String] {
        guard let game, !waiting.isEmpty, !CloudAccount.shared.choosingSave else { return [] }
        let list = waiting
        let lines = FriendGifts.receive(list.map { ($0.id, $0.gift) }, store: game.store, wallet: game.wallet)
        game.objectWillChange.send()
        for w in list { try? await db.collection("friendGifts").document(w.id).updateData(["claimed": true]) }
        if !lines.isEmpty {
            Sound.sfx("sfx-unlock")
            await CloudAccount.shared.sync(silent: true)
        }
        return lines
    }

    /// DD Chat 1.2: tells the chat server about a friend request or gift, so
    /// the other player gets a notification from DD Chat. The server reads
    /// the request or gift itself; this only says where to look.
    private func notifyChat(_ path: String, _ body: [String: Any]) {
        Task {
            guard let u = Auth.auth().currentUser, let token = try? await u.getIDToken(),
                  let url = URL(string: "https://us-central1-dungeon-descent-fbaf2.cloudfunctions.net/chatPush/" + path) else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    private func say(_ text: String, good: Bool = false) {
        message = text
        Feedback.announce(text)
        if !good { Sound.sfx("sfx-error") }
    }
}

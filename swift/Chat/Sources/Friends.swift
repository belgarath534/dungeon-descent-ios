import SwiftUI
import FirebaseAuth
import FirebaseFirestore

/// DD Chat 1.2: your Dungeon Descent friends, the same ones as in the game
/// (friendships, friendRequests and presence in the game's database, with the
/// same rules): who's online and what they're doing, requests to answer, add
/// by username, remove. Gifts are sent and opened in the game, where your
/// items are.
@MainActor
final class ChatFriends: ObservableObject {
    struct Friend: Identifiable, Equatable {
        let id: String
        let name: String
        var lastSeen: Date?
        var off = true
        var activity = ""
        var online: Bool { !off && (lastSeen.map { Date().timeIntervalSince($0) < 300 } ?? false) }
    }

    struct Request: Identifiable, Equatable {
        let id: String
        let from: String
        let to: String
        let fromName: String
        let toName: String
    }

    @Published private(set) var friends: [Friend] = []
    @Published private(set) var incoming: [Request] = []
    @Published private(set) var outgoing: [Request] = []
    @Published var message = ""
    @Published private(set) var busy = false

    private var listeners: [ListenerRegistration] = []
    private var presence: [String: ListenerRegistration] = [:]
    private var db: Firestore { Account.db }
    private var uid: String? { Auth.auth().currentUser?.uid }

    func start(myName: String) {
        guard listeners.isEmpty, let me = uid else { return }
        listeners.append(db.collection("friendships").whereField("members", arrayContains: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { $0.data() } ?? []
            Task { @MainActor in self?.gotFriends(docs, me: me) }
        })
        listeners.append(db.collection("friendRequests").whereField("to", isEqualTo: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
            Task { @MainActor in self?.incoming = Self.requests(docs) }
        })
        listeners.append(db.collection("friendRequests").whereField("from", isEqualTo: me).addSnapshotListener { [weak self] snap, _ in
            let docs = snap?.documents.map { ($0.documentID, $0.data()) } ?? []
            Task { @MainActor in self?.outgoing = Self.requests(docs) }
        })
    }

    func stop() {
        listeners.forEach { $0.remove() }
        listeners = []
        presence.values.forEach { $0.remove() }
        presence = [:]
    }

    private static func requests(_ docs: [(String, [String: Any])]) -> [Request] {
        docs.compactMap { id, d in
            guard let from = d["from"] as? String, let to = d["to"] as? String else { return nil }
            return Request(id: id, from: from, to: to, fromName: String((d["fromName"] as? String ?? "Someone").prefix(40)),
                           toName: String((d["toName"] as? String ?? "Someone").prefix(40)))
        }
    }

    private func gotFriends(_ docs: [[String: Any]], me: String) {
        var out: [Friend] = []
        for d in docs {
            guard let members = d["members"] as? [String], let other = members.first(where: { $0 != me }) else { continue }
            let name = String(((d["names"] as? [String: String])?[other] ?? "Friend").prefix(40))
            out.append(friends.first { $0.id == other } ?? Friend(id: other, name: name))
        }
        for id in Set(presence.keys).subtracting(out.map(\.id)) { presence.removeValue(forKey: id)?.remove() }
        friends = out.sorted { $0.name.lowercased() < $1.name.lowercased() }
        for f in out where presence[f.id] == nil {
            presence[f.id] = db.collection("presence").document(f.id).addSnapshotListener { [weak self] snap, _ in
                let d = snap?.data() ?? [:]
                let seen = (d["t"] as? Timestamp)?.dateValue()
                let off = d["off"] as? Bool ?? true
                let a = String((d["a"] as? String ?? "").prefix(60))
                Task { @MainActor in
                    guard let self, let i = self.friends.firstIndex(where: { $0.id == f.id }) else { return }
                    self.friends[i].lastSeen = seen
                    self.friends[i].off = off
                    self.friends[i].activity = a
                }
            }
        }
    }

    func status(_ f: Friend) -> String {
        if f.online { return f.activity.isEmpty ? "online in the game" : "online, \(f.activity)" }
        guard let seen = f.lastSeen else { return "hasn't played the newest version yet" }
        return "seen " + seen.formatted(.relative(presentation: .named))
    }

    /// A friend request by username (or accepts theirs if they asked first).
    func add(username raw: String, myName: String) async {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let me = uid else { return }
        guard !name.isEmpty else { message = "Type their username."; return }
        busy = true
        defer { busy = false }
        do {
            let snap = try await db.collection("usernames").document(name.lowercased()).getDocument()
            guard let them = snap.data()?["uid"] as? String else { message = "No player is called \(name)."; return }
            let theirName = (snap.data()?["username"] as? String) ?? name
            if them == me { message = "That's you!"; return }
            if friends.contains(where: { $0.id == them }) { message = "\(theirName) is already your friend."; return }
            if let theirs = incoming.first(where: { $0.from == them }) { await accept(theirs, myName: myName); return }
            try await db.collection("friendRequests").document("\(me)_\(them)").setData([
                "from": me, "to": them, "fromName": String(myName.prefix(40)), "toName": String(theirName.prefix(40)),
                "t": FieldValue.serverTimestamp(),
            ])
            message = "Friend request sent to \(theirName)."
            await notifyServer("friend", ["to": them])
        } catch {
            message = "Couldn't send the request. Check your connection."
        }
    }

    func accept(_ r: Request, myName: String) async {
        guard let me = uid else { return }
        let members = [me, r.from].sorted()
        let batch = db.batch()
        batch.setData(["members": members, "names": [me: String(myName.prefix(40)), r.from: r.fromName], "since": FieldValue.serverTimestamp()],
                      forDocument: db.collection("friendships").document(members.joined(separator: "_")))
        batch.deleteDocument(db.collection("friendRequests").document(r.id))
        do {
            try await batch.commit()
            message = "You and \(r.fromName) are friends now."
            await notifyServer("friend", ["to": r.from])
        } catch {
            message = "Couldn't accept. Check your connection."
        }
    }

    func decline(_ r: Request) async {
        try? await db.collection("friendRequests").document(r.id).delete()
        message = r.from == uid ? "Request to \(r.toName) cancelled." : "Request from \(r.fromName) declined."
    }

    func remove(_ f: Friend) async {
        guard let me = uid else { return }
        try? await db.collection("friendships").document([me, f.id].sorted().joined(separator: "_")).delete()
        message = "\(f.name) was removed from your friends."
    }

    /// The other player gets a notification (the server checks the request).
    private func notifyServer(_ path: String, _ body: [String: Any]) async {
        guard let base = Bundle.main.object(forInfoDictionaryKey: "ChatPushURL") as? String,
              let url = URL(string: base + "/" + path),
              let token = try? await Auth.auth().currentUser?.getIDToken() else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: req)
    }
}

struct FriendsView: View {
    @EnvironmentObject var chat: ChatService
    @StateObject private var model = ChatFriends()
    @State private var addName = ""
    @State private var removing: ChatFriends.Friend?

    private var myName: String { chat.member?.username ?? "" }

    var body: some View {
        List {
            if !model.message.isEmpty {
                Text(model.message).foregroundStyle(.secondary)
            }
            if !model.incoming.isEmpty {
                Section("Friend requests") {
                    ForEach(model.incoming) { r in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(r.fromName) wants to be friends.")
                            HStack {
                                Button("Accept") { Task { await model.accept(r, myName: myName) } }.buttonStyle(.borderedProminent)
                                Button("Decline") { Task { await model.decline(r) } }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            Section {
                if model.friends.isEmpty {
                    Text("No friends yet. Add one by their username below, or from Who's Online in the game.").foregroundStyle(.secondary)
                }
                ForEach(model.friends.sorted { a, b in a.online != b.online ? a.online : a.name.lowercased() < b.name.lowercased() }) { f in
                    HStack {
                        Image(systemName: "circle.fill").foregroundStyle(f.online ? .green : .gray).accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text(f.name).font(.headline)
                            Text(model.status(f)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(f.name), \(model.status(f))")
                    .accessibilityActions {
                        Button("Remove friend") { removing = f }
                    }
                    .swipeActions { Button("Remove", role: .destructive) { removing = f } }
                }
            } header: {
                let on = model.friends.filter(\.online).count
                Text(on == 0 ? "Your friends" : "Your friends, \(on) online")
            } footer: {
                Text("Send and open gifts in the game: Friends, then a friend's page.")
            }
            Section("Add a friend") {
                TextField("Their username", text: $addName)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(model.busy ? "Sending…" : "Send friend request") {
                    let n = addName
                    Task {
                        await model.add(username: n, myName: myName)
                        if model.message.hasPrefix("Friend request sent") || model.message.contains("friends now") { addName = "" }
                        Speech.say(model.message)
                    }
                }
                .disabled(model.busy || addName.trimmingCharacters(in: .whitespaces).isEmpty)
                ForEach(model.outgoing) { r in
                    HStack {
                        Text("Waiting for \(r.toName)").foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") { Task { await model.decline(r) } }
                            .accessibilityLabel("Cancel your request to \(r.toName)")
                    }
                }
            }
        }
        .navigationTitle("Friends")
        .onAppear { model.start(myName: myName) }
        .onDisappear { model.stop() }
        .onChange(of: model.message) { m in if !m.isEmpty { Speech.say(m) } }
        .alert("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let f = removing { Task { await model.remove(f) } }; removing = nil }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("You can add each other again later.") }
    }
}

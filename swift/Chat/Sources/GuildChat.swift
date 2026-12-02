import SwiftUI
import FirebaseFirestore

/// 1.1: your guild from the game, in DD Chat. The same conversation as the
/// game's Guild Chat (guilds/{id}/chat: up to 200 characters, members only,
/// the format GuildStore.swift in the game reads and writes).
struct GuildInfo: Equatable, Identifiable {
    let id: String
    let name: String
    let leader: String
}

struct GuildMessage: Identifiable, Equatable {
    let id: String
    let uid: String
    let username: String
    let text: String
    let date: Date
}

extension ChatService {
    /// The guild you're in, if any.
    func loadGuild() async -> GuildInfo? {
        guard let uid else { return nil }
        guard let d = try? await db.collection("guilds").whereField(FieldPath(["members", uid]), isGreaterThan: "")
            .limit(to: 1).getDocuments().documents.first else { return nil }
        return GuildInfo(id: d.documentID, name: d["name"] as? String ?? "Your guild", leader: d["leader"] as? String ?? "")
    }

    func listenGuild(_ g: GuildInfo, onChange: @escaping @MainActor ([GuildMessage]) -> Void) -> ListenerRegistration {
        db.collection("guilds").document(g.id).collection("chat").order(by: "timestamp").limit(toLast: 80)
            .addSnapshotListener { snap, _ in
                let list = (snap?.documents ?? []).map { d in
                    GuildMessage(id: d.documentID, uid: d["uid"] as? String ?? "", username: d["username"] as? String ?? "Player",
                                 text: d["message"] as? String ?? "",
                                 date: Date(timeIntervalSince1970: ((d["timestamp"] as? NSNumber)?.doubleValue ?? 0) / 1000))
                }
                Task { @MainActor in onChange(list) }
            }
    }

    /// Sends to your guild's chat; why not, in plain words, when it can't.
    func sendGuild(_ raw: String, to g: GuildInfo) async -> String? {
        guard let uid, let me = member else { return "You're not signed in." }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "Type a message first." }
        if text.count > 200 { return "Guild messages can have up to 200 characters." }
        if Self.hasBadWord(text) { return "That message has a word that isn't allowed here. Change it and try again." }
        if banned { return "You've been banned from chat, so you can't send messages." }
        do {
            try await db.collection("guilds").document(g.id).collection("chat").addDocument(data: [
                "uid": uid, "username": me.username, "message": text,
                "timestamp": (Date().timeIntervalSince1970 * 1000).rounded(),
            ])
            return nil
        } catch {
            return "Couldn't send it. Check your connection, or whether you're still in the guild."
        }
    }

    func deleteGuildMessage(_ m: GuildMessage, in g: GuildInfo) async -> Bool {
        (try? await db.collection("guilds").document(g.id).collection("chat").document(m.id).delete()) != nil
    }
}

struct GuildChatView: View {
    @EnvironmentObject var chat: ChatService
    let guild: GuildInfo
    @State private var messages: [GuildMessage] = []
    @State private var draft = ""
    @State private var status = ""
    @State private var listener: ListenerRegistration?
    @FocusState private var typing: Bool

    private var me: String { chat.member?.uid ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            List {
                if messages.isEmpty { Text("No messages yet. Say hello to your guild!") }
                ForEach(messages.filter { chat.blocked[$0.uid] == nil }) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(m.username).font(.subheadline.bold())
                            Text(m.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(m.text)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(m.username): \(m.text)")
                    .accessibilityValue(m.date.formatted(.relative(presentation: .named)))
                    .accessibilityActions {
                        if m.uid == me || guild.leader == me {
                            Button("Delete message") { Task { _ = await chat.deleteGuildMessage(m, in: guild) } }
                        }
                    }
                    .contextMenu {
                        if m.uid == me || guild.leader == me {
                            Button("Delete message", role: .destructive) { Task { _ = await chat.deleteGuildMessage(m, in: guild) } }
                        }
                    }
                }
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
            HStack {
                TextField("Message \(guild.name)", text: $draft, axis: .vertical)
                    .focused($typing).lineLimit(1...4).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Message your guild")
                Button("Send") {
                    let text = draft
                    Task {
                        if let p = await chat.sendGuild(text, to: guild) { status = p; Speech.say(p) }
                        else { draft = ""; status = ""; typing = false }
                    }
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .navigationTitle("🛡 " + guild.name)
        .onAppear {
            chat.openPath = "guilds/\(guild.id)"
            var first = true
            listener = chat.listenGuild(guild) { list in
                let new = list.filter { m in !messages.contains(where: { $0.id == m.id }) }
                messages = list
                if !first {
                    let others = new.filter { $0.uid != me && chat.blocked[$0.uid] == nil }
                    if !others.isEmpty { MessageSound.play() }
                    if chat.readAloud { for m in others { Speech.say("\(m.username): \(m.text)") } }
                }
                first = false
            }
        }
        .onDisappear {
            listener?.remove(); listener = nil
            if chat.openPath == "guilds/\(guild.id)" { chat.openPath = nil }
        }
    }
}

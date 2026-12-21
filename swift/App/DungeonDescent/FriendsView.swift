import SwiftUI
import DungeonCore

/// 12.1: Friends and Rankings, with their own tab bar. Each friend is one
/// button that opens their page; co-op invites are sent from a co-op room.
/// 12.8: friends from Dungeon Descent accounts too (added by username, on
/// every platform), friend requests, and gifts between account friends.
struct FriendsView: View {
    @EnvironmentObject var router: Router
    @EnvironmentObject var game: GameModel
    @ObservedObject private var friends = Friends.shared
    @ObservedObject private var accounts = AccountFriends.shared
    @ObservedObject private var cloud = CloudAccount.shared
    @State private var tab = "friends"
    @State private var open: Pal?
    @State private var giving: AccountFriends.Friend?
    @State private var scores: [(GameCenter.Board, Int?)] = []
    @State private var confirmReport = false
    @State private var confirmRemove = false
    @State private var board: GameCenter.Board = .endlessFloor
    @State private var friendsOnly = true
    @State private var ranking: (me: Friends.Row?, rows: [Friends.Row])?
    @State private var rankingLoading = false
    @State private var addName = ""
    @State private var opened: [String] = []
    // The gift being made.
    @State private var giftKind = "gold"
    @State private var giftAmount = ""
    @State private var giftItem: Item?
    @State private var giftGun: String?
    @State private var giftPart: String?
    @State private var giftNote = ""
    @State private var confirmGift = false
    @State private var profile: AccountFriends.Profile?
    /// Report and Remove from the VoiceOver actions on a list row.
    @State private var actionReport: Pal?
    @State private var actionRemove: AccountFriends.Friend?
    private let teal = Color(hex: 0x66ddcc)

    /// A friend from either list.
    enum Pal: Identifiable, Equatable {
        case gameCenter(Friends.Friend)
        case account(AccountFriends.Friend)
        /// 12.8: someone from Who's Online who isn't your friend (yet).
        case player(AccountFriends.Friend)
        var id: String {
            switch self {
            case .gameCenter(let f): return "gc-" + f.id
            case .account(let f): return "ac-" + f.id
            case .player(let f): return "pl-" + f.id
            }
        }
        var name: String {
            switch self {
            case .gameCenter(let f): return f.name
            case .account(let f), .player(let f): return f.name
            }
        }
        var online: Bool {
            switch self {
            case .gameCenter(let f): return f.online
            case .account(let f), .player(let f): return f.online
            }
        }
        /// The account behind it (nil for Game Center friends).
        var account: AccountFriends.Friend? {
            switch self {
            case .gameCenter: return nil
            case .account(let f), .player(let f): return f
            }
        }
    }

    var body: some View {
        ScreenTabs(items: [.init(id: "friends", title: "Friends", icon: "person.2.fill"),
                           .init(id: "rankings", title: "Rankings", icon: "trophy.fill")],
                   selection: $tab, onBack: { router.goTo(.menu) }, onSelect: { id in
                       open = nil
                       giving = nil
                       if id == "rankings" { loadRanking() }
                       Feedback.announce(id == "rankings" ? "Rankings." : "Friends.")
                   }) {
            WebScreen {
                VStack(alignment: .leading, spacing: 12) {
                    Button("← Menu") { router.goTo(.menu) }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Back to main menu")
                    if tab == "rankings" { rankings }
                    else if let f = giving { giftPage(f) }
                    else if let f = open { page(f) }
                    else { list }
                }
            }
        }
        // Who's online and what they're doing, every 30 seconds while this is open.
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            friends.refreshOnline()
            Task { await accounts.loadOnline() }
        }
        .alert("Report \(actionReport?.name ?? "")?" as String, isPresented: Binding(get: { actionReport != nil }, set: { if !$0 { actionReport = nil } })) {
            Button("Report and Block", role: .destructive) { if let p = actionReport { report(p) }; actionReport = nil }
            Button("Cancel", role: .cancel) { actionReport = nil }
        } message: { Text("The developer reviews reports within 24 hours. They're also blocked for you.") }
        .alert("Remove \(actionRemove?.name ?? "")?" as String, isPresented: Binding(get: { actionRemove != nil }, set: { if !$0 { actionRemove = nil } })) {
            Button("Remove", role: .destructive) { if let f = actionRemove { Task { await accounts.remove(f) } }; actionRemove = nil }
            Button("Cancel", role: .cancel) { actionRemove = nil }
        } message: { Text("You can add each other again later.") }
        .onAppear {
            friends.load()
            Task { await accounts.loadOnline() }
            let waiting = accounts.waiting.count
            Feedback.announce("Friends." + (accounts.incoming.isEmpty ? "" : " \(accounts.incoming.count) friend request\(accounts.incoming.count == 1 ? "" : "s").")
                              + (waiting == 0 ? "" : " \(waiting) gift\(waiting == 1 ? "" : "s") waiting."))
        }
    }

    private func header(_ s: String) -> some View {
        Text(s).font(Theme.cinzel(11)).tracking(2).foregroundStyle(Theme.goldDim).accessibilityAddTraits(.isHeader).padding(.top, 6)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Theme.crimson(14, italic: true)).foregroundStyle(Theme.textSecondary)
    }

    private func field(_ label: String, _ text: Binding<String>, number: Bool = false) -> some View {
        TextField(label, text: text)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .keyboardType(number ? .numberPad : .default)
            .font(Theme.cinzel(12)).foregroundStyle(.white)
            .padding(10).background(Color(hex: 0x0a0a0a)).overlay(Rectangle().stroke(Color(hex: 0x333333)))
            .accessibilityLabel(label)
    }

    private func status(_ p: Pal) -> String {
        switch p {
        case .gameCenter(let f): return friends.seenText(f)
        case .account(let f), .player(let f): return seen(f)
        }
    }

    // MARK: VoiceOver actions (swipe up or down on a player)

    private func rowActions<V: View>(_ v: V, _ p: Pal) -> some View {
        v.accessibilityAction(named: "Profile") { openPage(p) }
            .accessibilityActions {
                if let f = p.account, accounts.uid != nil {
                    if accounts.isFriend(f.id) {
                        Button("Remove Friend") { actionRemove = f }
                    } else if !accounts.asked(f.id) {
                        Button("Add Friend") { Task { await accounts.add(f) } }
                    }
                    Button("Send Gift") { open = p; startGift(f) }
                }
                Button("Report") { actionReport = p }
            }
    }

    private func seen(_ f: AccountFriends.Friend) -> String {
        if f.online { return f.activity.isEmpty ? "online now" : "online, \(f.activity)" }
        guard f.lastSeen > 0 else { return "hasn't opened 12.8 yet" }
        let mins = Int((Date().timeIntervalSince1970 * 1000 - f.lastSeen) / 60_000)
        if mins < 1 { return "just left" }
        if mins < 60 { return "seen \(mins) minute\(mins == 1 ? "" : "s") ago" }
        if mins < 1440 { return "seen \(mins / 60) hour\(mins / 60 == 1 ? "" : "s") ago" }
        return "seen \(mins / 1440) day\(mins / 1440 == 1 ? "" : "s") ago"
    }

    /// Account friends, then Game Center friends who aren't already in there
    /// by username; online first.
    private var pals: [Pal] {
        let names = Set(accounts.friends.map { $0.name.lowercased() })
        let gc = friends.access == .ok ? friends.friends.filter { $0.username.isEmpty || !names.contains($0.username.lowercased()) } : []
        let all = accounts.friends.map(Pal.account) + gc.map(Pal.gameCenter)
        return all.sorted { a, b in a.online != b.online ? a.online : a.name.lowercased() < b.name.lowercased() }
    }

    // MARK: The list

    @ViewBuilder private var list: some View {
        Text("👥 Friends").font(Theme.decorative(22)).foregroundStyle(teal).accessibilityAddTraits(.isHeader)
        if !accounts.message.isEmpty { note(accounts.message) }
        if !opened.isEmpty {
            header("YOUR GIFTS")
            ForEach(opened.indices, id: \.self) { i in
                Text(opened[i]).font(Theme.crimson(15)).foregroundStyle(Theme.gold)
            }
        }
        if !accounts.waiting.isEmpty {
            header("GIFTS WAITING")
            note(accounts.waiting.map { "\($0.gift.from): \($0.gift.spoken)" }.joined(separator: ". ") + ".")
            Button("🎁 Open \(accounts.waiting.count == 1 ? "Your Gift" : "All \(accounts.waiting.count) Gifts")" as String) {
                Task {
                    let lines = await accounts.openGifts()
                    opened = lines
                    Feedback.announce(lines.joined(separator: " "))
                }
            }
            .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
        }
        if !accounts.incoming.isEmpty {
            header("FRIEND REQUESTS")
            ForEach(accounts.incoming) { r in
                Text("\(r.fromName) wants to be friends." as String).font(Theme.crimson(15)).foregroundStyle(Theme.textSecondary)
                HStack {
                    Button("✓ Accept") { Task { await accounts.accept(r) } }
                        .buttonStyle(WebButtonStyle(kind: .gold)).accessibilityLabel("Accept \(r.fromName)" as String)
                    Button("Decline") { Task { await accounts.decline(r) } }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Decline \(r.fromName)" as String)
                    Button("Block") { Task { await accounts.block(id: r.from, name: r.fromName) } }
                        .buttonStyle(WebButtonStyle(kind: .red)).accessibilityLabel("Block \(r.fromName)" as String)
                }
            }
        }
        header("YOUR FRIENDS")
        let all = pals
        if all.isEmpty {
            if friends.loading { note("Loading your friends…") }
            else { note("No friends yet. Add one by their username below, or add friends in the Game Center app.") }
        } else {
            let on = all.filter(\.online).count
            note(on == 0 ? "No friends online right now." : on == 1 ? "1 friend online." : "\(on) friends online.")
            ForEach(all) { p in
                let tag: String = { if case .gameCenter = p { return " (Game Center)" } else { return "" } }()
                rowActions(Button("\(p.online ? "🟢" : "⚪️") \(p.name)\(tag), \(status(p))" as String) { openPage(p) }
                    .buttonStyle(WebButtonStyle(kind: p.online ? .gold : .ghost)).frame(maxWidth: .infinity)
                    .accessibilityLabel("\(p.name)\(tag), \(status(p))" as String), p)
            }
            Button("🔄 Refresh") { friends.load(); Feedback.announce("Refreshed.") }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
        }
        if accounts.uid != nil {
            header("WHO'S ONLINE")
            if !accounts.onlineLoaded {
                note("Looking…")
            } else if accounts.online.isEmpty {
                note("No one else is online right now (players show up here once they're on 12.8 and signed in).")
            } else {
                note("\(accounts.online.count) player\(accounts.online.count == 1 ? "" : "s") online. Open one for their profile, or with VoiceOver swipe up or down for Add Friend, Send Gift and Report." as String)
                ForEach(accounts.online) { f in
                    let p: Pal = accounts.isFriend(f.id) ? .account(f) : .player(f)
                    let tag = accounts.isFriend(f.id) ? " (friend)" : ""
                    rowActions(Button("🟢 \(f.name)\(tag), \(f.activity.isEmpty ? "online" : f.activity)" as String) { openPage(p) }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
                        .accessibilityLabel("\(f.name)\(tag), \(f.activity.isEmpty ? "online" : f.activity)" as String), p)
                }
            }
            Button("🔄 Refresh Who's Online") { Task { await accounts.loadOnline(); Feedback.announce("\(accounts.online.count) online.") } }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
        }
        header("ADD A FRIEND")
        if accounts.uid == nil {
            note("Sign in to a Dungeon Descent account (in More, Account) to add friends by username, on iPhone, Android or the website, and to send them gifts.")
        } else {
            note("Your username is \(cloud.displayName). Friends can add you with it." as String)
            field("Their username", $addName)
            Button(accounts.busy ? "Sending…" : "➕ Send Friend Request") {
                let name = addName
                Task { await accounts.add(username: name); if accounts.message.hasPrefix("Friend request sent") || accounts.message.contains("are friends now") { addName = "" } }
            }
            .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity).disabled(accounts.busy)
            ForEach(accounts.outgoing) { r in
                HStack {
                    Text("Waiting for \(r.toName) to answer." as String).font(Theme.crimson(14, italic: true)).foregroundStyle(Theme.textDim)
                    Spacer()
                    Button("Cancel") { Task { await accounts.decline(r) } }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Cancel your request to \(r.toName)" as String)
                }
            }
        }
        switch friends.access {
        case .signedOut: note("Sign in to Game Center in the Settings app to see your Game Center friends here too.")
        case .denied: note("To see your Game Center friends here too, turn it on in the Settings app: Game Center, Friends List, then Dungeon Descent.")
        default: EmptyView()
        }
        note("To play together, host a room in Co-op Dungeon and press Invite next to a friend who's online.")
        if friends.blockedCount > 0 {
            Button("Unblock Everyone (\(friends.blockedCount))" as String) { friends.unblockAll() }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
        }
    }

    private func openPage(_ p: Pal) {
        open = p
        scores = []
        Feedback.announce("\(p.name), \(status(p)).")
        profile = nil
        if case .gameCenter(let f) = p { Task { scores = await friends.scores(of: f) } }
        if let f = p.account { Task { profile = await accounts.profile(f.id) } }
    }

    /// The live copy of an open friend (their status changes while it's open).
    private func live(_ p: Pal) -> Pal {
        switch p {
        case .gameCenter(let f): return friends.friends.first { $0.id == f.id }.map(Pal.gameCenter) ?? p
        case .account(let f): return accounts.friends.first { $0.id == f.id }.map(Pal.account) ?? p
        case .player(let f):
            // Became a friend while the page was open.
            if let mine = accounts.friends.first(where: { $0.id == f.id }) { return .account(mine) }
            return accounts.online.first { $0.id == f.id }.map(Pal.player) ?? p
        }
    }

    // MARK: A friend's page

    @ViewBuilder private func page(_ stale: Pal) -> some View {
        let p = live(stale)
        Button("← All Friends") { open = nil }
            .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Back to all friends")
        Text(p.name).font(Theme.decorative(22)).foregroundStyle(teal).accessibilityAddTraits(.isHeader)
        note("Status: \(status(p))." as String)
        if p.account != nil {
            header("PROFILE")
            if let pr = profile {
                if !pr.favoriteClass.isEmpty { note("Favorite class: \(pr.favoriteClass)." as String) }
                if !pr.about.isEmpty { note("About: \(pr.about)" as String) }
                if pr.about.isEmpty && pr.favoriteClass.isEmpty {
                    note(pr.inChat ? "They haven't written an About Me in DD Chat yet." : "No profile yet. Profiles come from DD Chat.")
                }
            } else {
                note("Loading…")
            }
        }
        switch p {
        case .gameCenter(let f):
            header("BEST SCORES")
            if scores.isEmpty {
                note("Loading…")
            } else {
                ForEach(scores.indices, id: \.self) { i in
                    Text("\(scores[i].0.title): \(scores[i].1.map(String.init) ?? "no score yet")" as String)
                        .font(Theme.crimson(15)).foregroundStyle(Theme.textSecondary)
                }
            }
            if accounts.uid != nil {
                header("GIFTS")
                if f.username.isEmpty {
                    note("To send gifts, add them as an account friend with their Dungeon Descent username.")
                } else {
                    Button("➕ Add \(f.username) as an Account Friend" as String) { Task { await accounts.add(username: f.username) } }
                        .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
                        .accessibilityHint("Account friends can send each other gifts.")
                }
            }
        case .player(let f):
            header("FRIENDS")
            if accounts.asked(f.id) {
                note("Friend request sent. Waiting for \(f.name) to answer." as String)
            } else {
                Button("➕ Add Friend") { Task { await accounts.add(f) } }
                    .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
                    .accessibilityLabel("Send \(f.name) a friend request" as String)
            }
            header("GIFTS")
            let left = accounts.leftToday()
            note(left == 0 ? "You've sent \(FriendGifts.perDay) gifts today. You can send more tomorrow."
                           : "You can send \(left) more gift\(left == 1 ? "" : "s") today." as String)
            Button("🎁 Send a Gift") { startGift(f) }
                .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity).disabled(left == 0)
                .accessibilityLabel("Send \(f.name) a gift" as String)
        case .account(let f):
            header("GIFTS")
            let left = accounts.leftToday()
            note(left == 0 ? "You've sent \(FriendGifts.perDay) gifts today. You can send more tomorrow."
                           : "You can send \(left) more gift\(left == 1 ? "" : "s") today." as String)
            Button("🎁 Send a Gift") { startGift(f) }
                .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity).disabled(left == 0)
                .accessibilityLabel("Send \(f.name) a gift" as String)
        }
        header("PLAY TOGETHER")
        Button("🤝 Open Co-op Dungeon") { router.goTo(.coop) }
            .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
            .accessibilityHint("Host a room there, then invite them.")
        header("SAFETY")
        if case .account(let f) = p {
            Button("Remove Friend") { confirmRemove = true }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
                .accessibilityLabel("Remove \(f.name) from your friends" as String)
                .alert("Remove \(f.name)?" as String, isPresented: $confirmRemove) {
                    Button("Remove", role: .destructive) { Task { await accounts.remove(f) }; open = nil }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("You can add each other again later.") }
        }
        Button("🚫 Block") { block(p); open = nil }
            .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
            .accessibilityLabel("Block \(p.name)" as String)
            .accessibilityHint("Removes them from your friends and stops their requests, invites and gifts.")
        Button("⚠️ Report") { confirmReport = true }
            .buttonStyle(WebButtonStyle(kind: .red)).frame(maxWidth: .infinity)
            .accessibilityLabel("Report \(p.name)" as String)
            .alert("Report \(p.name)?" as String, isPresented: $confirmReport) {
                Button("Report and Block", role: .destructive) { report(p); open = nil }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The developer reviews reports within 24 hours. They're also blocked for you.")
            }
    }

    private func block(_ p: Pal) {
        switch p {
        case .gameCenter(let f): friends.block(f)
        case .account(let f), .player(let f): Task { await accounts.block(id: f.id, name: f.name) }
        }
    }

    private func report(_ p: Pal) {
        switch p {
        case .gameCenter(let f): friends.report(f)
        case .account(let f), .player(let f):
            Task {
                await accounts.block(id: f.id, name: f.name)
                await GlobalChat.sendReport(kind: "player", id: f.id, author: f.name, content: "Player (Friends screen)",
                                            reason: "", reporter: cloud.displayName)
            }
        }
    }

    // MARK: Sending a gift

    private func startGift(_ f: AccountFriends.Friend) {
        giving = f
        giftKind = "gold"
        giftAmount = ""
        giftItem = nil
        giftGun = nil
        giftPart = nil
        giftNote = ""
        Feedback.announce("Send \(f.name) a gift. Pick what to send.")
    }

    private var draft: FriendGifts.Gift {
        let n = Int(giftAmount.filter(\.isNumber)) ?? 0
        switch giftKind {
        case "gold": return .init(from: "", gold: n, note: giftNote)
        case "coins": return .init(from: "", coins: n, note: giftNote)
        case "item": return .init(from: "", item: giftItem, note: giftNote)
        case "gun": return .init(from: "", gun: giftGun, note: giftNote)
        default: return .init(from: "", part: giftPart, parts: max(1, n), note: giftNote)
        }
    }

    private func kindButton(_ id: String, _ title: String) -> some View {
        Button(title) {
            giftKind = id
            giftAmount = ""
            Feedback.announce(String(title.dropFirst(2)) + " selected.")
        }
        .buttonStyle(WebButtonStyle(kind: giftKind == id ? .gold : .ghost)).frame(maxWidth: .infinity)
        .accessibilityAddTraits(giftKind == id ? .isSelected : [])
    }

    @ViewBuilder private func giftPage(_ f: AccountFriends.Friend) -> some View {
        Button("← \(f.name)" as String) { giving = nil }
            .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Back to \(f.name)" as String)
        Text("🎁 A Gift for \(f.name)" as String).font(Theme.decorative(20)).foregroundStyle(teal).accessibilityAddTraits(.isHeader)
        note("Anyone can receive a gift. Everything but spirits can be given. Gear that's much stronger than \(f.name) works near their level at first, and grows back as they level up." as String)
        header("WHAT TO SEND")
        kindButton("gold", "💰 Gold")
        kindButton("coins", "🪙 Mystery Coins")
        kindButton("item", "🎒 An Item")
        kindButton("gun", "🔫 A Gun")
        kindButton("part", "🔩 Gun Parts")
        switch giftKind {
        case "gold":
            note("You have \(game.wallet.gold) gold. Up to \(FriendGifts.maxGold) in one gift." as String)
            field("How much gold", $giftAmount, number: true)
        case "coins":
            note("You have \(CoinShop.coins(game.store)) Mystery Coins. Up to \(FriendGifts.maxCoins) in one gift." as String)
            field("How many Mystery Coins", $giftAmount, number: true)
        case "item":
            let items = FriendGifts.giftableItems(game.store)
            if items.isEmpty { note("Your saved items are empty. Items you keep after a run show up here (what you have equipped stays with you).") }
            ForEach(items.indices, id: \.self) { i in
                let it = items[i]
                let stat = it.statSpoken.map { ", \($0)" } ?? ""
                let lvl = (it.isWeapon || it.isArmor) ? ", level \(FriendGifts.fullLevel(it))" : ""
                Button("\(it.icon) \(it.name)\(lvl)\(stat)" as String) { giftItem = it; Feedback.announce("\(it.name) selected.") }
                    .buttonStyle(WebButtonStyle(kind: giftItem == it ? .gold : .ghost)).frame(maxWidth: .infinity)
                    .accessibilityAddTraits(giftItem == it ? .isSelected : [])
            }
        case "gun":
            let guns = FriendGifts.giftableGuns(game.store)
            if guns.isEmpty { note("No guns to give. The gun you have equipped stays with you.") }
            ForEach(guns, id: \.id) { g in
                Button("\(g.icon) \(g.name)" as String) { giftGun = g.id; Feedback.announce("\(g.name) selected.") }
                    .buttonStyle(WebButtonStyle(kind: giftGun == g.id ? .gold : .ghost)).frame(maxWidth: .infinity)
                    .accessibilityAddTraits(giftGun == g.id ? .isSelected : [])
            }
        default:
            let counts = Guns.partCounts(game.store)
            let have = Guns.parts.filter { counts[$0.id, default: 0] > 0 }
            if have.isEmpty { note("You don't have any gun parts.") }
            ForEach(have, id: \.id) { part in
                Button("\(part.icon) \(part.name), you have \(counts[part.id, default: 0])" as String) {
                    giftPart = part.id; Feedback.announce("\(part.name) selected.")
                }
                .buttonStyle(WebButtonStyle(kind: giftPart == part.id ? .gold : .ghost)).frame(maxWidth: .infinity)
                .accessibilityAddTraits(giftPart == part.id ? .isSelected : [])
            }
            if giftPart != nil { field("How many (1 to \(FriendGifts.maxParts))", $giftAmount, number: true) }
        }
        header("A NOTE (OPTIONAL)")
        field("A short note for \(f.name)", $giftNote)
        if !accounts.message.isEmpty { note(accounts.message) }
        Button(accounts.busy ? "Sending…" : "🎁 Send") {
            var g = draft
            g.note = String(giftNote.prefix(140))
            if let problem = FriendGifts.problem(g, store: game.store, wallet: game.wallet) {
                accounts.message = problem
                Feedback.announce(problem)
            } else {
                confirmGift = true
            }
        }
        .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity).disabled(accounts.busy)
        .alert("Send \(draft.spoken) to \(f.name)?" as String, isPresented: $confirmGift) {
            Button("Send") {
                var g = draft
                g.note = String(giftNote.prefix(140))
                Task { if await accounts.send(g, to: f) { giving = nil } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It leaves your save now. You can send \(max(0, accounts.leftToday() - 1)) more today after this." as String)
        }
    }

    // MARK: Rankings

    @ViewBuilder private var rankings: some View {
        Text("🏆 Rankings").font(Theme.decorative(22)).foregroundStyle(teal).accessibilityAddTraits(.isHeader)
        header("LEADERBOARD")
        ForEach(GameCenter.Board.allCases, id: \.self) { b in
            Button(b.title) { board = b; loadRanking() }
                .buttonStyle(WebButtonStyle(kind: b == board ? .gold : .ghost)).frame(maxWidth: .infinity)
                .accessibilityAddTraits(b == board ? .isSelected : [])
        }
        HStack {
            Button("👥 Friends") { friendsOnly = true; loadRanking() }
                .buttonStyle(WebButtonStyle(kind: friendsOnly ? .gold : .ghost))
                .accessibilityAddTraits(friendsOnly ? .isSelected : [])
            Button("🌍 World Top 10") { friendsOnly = false; loadRanking() }
                .buttonStyle(WebButtonStyle(kind: friendsOnly ? .ghost : .gold))
                .accessibilityAddTraits(friendsOnly ? [] : .isSelected)
        }
        header(board.title.uppercased())
        if friends.access == .signedOut {
            note("Sign in to Game Center in the Settings app to see the rankings.")
        } else if rankingLoading {
            note("Loading…")
        } else if let r = ranking {
            if r.rows.isEmpty { note("No scores yet. Be the first.") }
            ForEach(r.rows) { row in
                Text("\(row.rank). \(row.name)\(row.me ? " (you)" : ""): \(row.score)" as String)
                    .font(Theme.crimson(15)).foregroundStyle(row.me ? Theme.gold : Theme.textSecondary)
            }
            if let me = r.me, !r.rows.contains(where: \.me) {
                Text("You: number \(me.rank), \(me.score)" as String).font(Theme.crimson(15)).foregroundStyle(Theme.gold)
            } else if r.me == nil {
                note("You don't have a score here yet.")
            }
        } else {
            note("Couldn't load the rankings. Check your connection.")
        }
        Button("Open in Game Center") { GameCenter.show(board) }
            .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
            .accessibilityHint("Apple's leaderboard page, with challenges.")
    }

    private func loadRanking() {
        rankingLoading = true
        let b = board, fo = friendsOnly
        Task {
            let r = await friends.ranking(b, friendsOnly: fo)
            guard b == board, fo == friendsOnly else { return }
            ranking = r
            rankingLoading = false
            if let r {
                let top = r.rows.prefix(3).map { "\($0.rank), \($0.name), \($0.score)" }.joined(separator: ". ")
                Feedback.announce("\(b.title), \(fo ? "friends" : "world top 10"). " + (r.rows.isEmpty ? "No scores yet." : top + ".")
                                  + (r.me.map { " You're number \($0.rank)." } ?? ""))
            }
        }
    }
}

/// An invite from a friend, over any screen.
struct FriendInviteAlert: ViewModifier {
    @ObservedObject private var friends = Friends.shared
    @EnvironmentObject var router: Router

    func body(content: Content) -> some View {
        content.alert("Co-op invite", isPresented: Binding(get: { friends.invite != nil }, set: { if !$0 { friends.invite = nil } })) {
            Button("Join") {
                friends.pendingJoin = friends.invite?.code
                friends.answered()
                router.goTo(.coop)
            }
            Button("Not Now", role: .cancel) { friends.answered() }
        } message: {
            Text(friends.invite.map { "\($0.from) invites you to their co-op room, \($0.code.map(String.init).joined(separator: " "))." } ?? "")
        }
    }
}

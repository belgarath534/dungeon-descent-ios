import SwiftUI
import DungeonCore

/// 12.6 Heist Mode: My Lair (the vault, raids on it), Build (monsters by
/// dungeon, traps, events, a puzzle, and their order) and Raid (find a
/// Lair and break into it), on the screen's own tab bar.
struct LairView: View {
    @EnvironmentObject var game: GameModel
    @EnvironmentObject var router: Router
    @ObservedObject private var store = LairStore.shared
    @ObservedObject private var enemies = CommunityEnemyStore.shared
    @State private var tab = "lair"
    @State private var save = Lair.Save(id: "")
    @State private var plan = Lair.Plan(name: "")
    @State private var owner = ""
    @State private var section = "monsters"
    @State private var source = GameData.dungeons[0]
    @State private var message = ""
    @State private var charIndex = -1
    @State private var askingTerms = false
    @State private var confirmRemove = false
    @State private var now = Date().timeIntervalSince1970
    /// 12.7: the raid whose story is playing.
    @State private var story: Lair.Report?

    private let lairColor = Color(hex: 0xc9a227)
    private static let mySource = "__mine"

    var body: some View {
        ScreenTabs(items: [.init(id: "lair", title: "My Lair", icon: "building.columns.fill"),
                           .init(id: "build", title: "Build", icon: "hammer.fill"),
                           .init(id: "raid", title: "Raid", icon: "flame.fill")],
                   selection: $tab, onBack: { router.goTo(.menu) }, onSelect: { id in
                       message = ""
                       now = Date().timeIntervalSince1970
                       switch id {
                       case "build": Feedback.announce("Build your Lair. \(plan.summary)")
                       case "raid": store.load(); Feedback.announce("Raid. Pick a hero, then a Lair to break into.")
                       default: Feedback.announce("My Lair. " + vaultLine)
                       }
                   }) {
            WebScreen {
                VStack(alignment: .leading, spacing: 12) {
                    Button("← Menu") { router.goTo(.menu) }
                        .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Back to main menu")
                    switch tab {
                    case "build": build
                    case "raid": raid
                    default: myLair
                    }
                }
            }
        }
        .onAppear {
            save = Lair.load(game.store)
            Lair.save(save, game.store)
            plan = save.plan ?? Lair.Plan(name: "")
            if owner.isEmpty { owner = GlobalChat(store: game.store).username ?? "" }
            source = game.unlockedDungeons().first ?? GameData.dungeons[0]
            charIndex = firstFreeHero ?? -1
            store.load()
            Task { await enemies.loadMine(username: owner) }
            store.sync(game.store) { fresh in
                save = Lair.load(game.store)
                now = Date().timeIntervalSince1970
                if !fresh.isEmpty {
                    Feedback.announce("While you were away: " + fresh.map(\.line).joined(separator: " ")
                                      + " Open a raid under Raids on your Lair to hear its story.", after: 1.5)
                }
            }
            Sound.track(Lair.sneakTrack)
            Feedback.announce("Heists. Build your Lair to guard your gold, and raid other players' Lairs. " + vaultLine)
        }
        .fullScreenCover(item: $story) { r in
            RaidStoryView(report: r) { story = nil }
        }
        .alert("Before you post", isPresented: $askingTerms) {
            Button("I agree") { GlobalChat(store: game.store).agree(); publish() }
            Button("Cancel", role: .cancel) { Feedback.announce("You need to agree to the Terms of Service to put your Lair online.") }
        } message: {
            Text("Your Lair's name and your name are seen by all players. By continuing you agree to the Dungeon Descent Terms of Service at dungen-descent.org/terms. There is no tolerance for objectionable content. Do you agree?")
        }
    }

    // MARK: Pieces

    private func header(_ s: String) -> some View {
        Text(s).font(Theme.cinzel(11)).tracking(2).foregroundStyle(Theme.goldDim).accessibilityAddTraits(.isHeader).padding(.top, 6)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Theme.crimson(14, italic: true)).foregroundStyle(Theme.textSecondary)
    }

    private func para(_ s: String) -> some View {
        Text(s).font(Theme.crimson(16)).foregroundStyle(Theme.textPrimary)
    }

    private func button(_ label: String, kind: WebButtonStyle.Kind = .ghost, hint: String = "", action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(WebButtonStyle(kind: kind)).frame(maxWidth: .infinity)
            .accessibilityHint(hint)
    }

    /// A row of buttons that work like tabs: one is selected.
    private struct TabItem: Identifiable { let id: String; let title: String }

    private func tabRow(_ label: String, _ pairs: [(String, String)], selected: String,
                        pick: @escaping (String) -> Void) -> some View {
        let items = pairs.map { TabItem(id: $0.0, title: $0.1) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    Button(item.title) {
                        pick(item.id)
                    }
                    .buttonStyle(WebButtonStyle(kind: item.id == selected ? .gold : .ghost))
                    .accessibilityAddTraits(item.id == selected ? [.isSelected] : [])
                    .accessibilityHint("Tab \(i + 1) of \(items.count)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var vaultLine: String {
        guard save.plan != nil else { return "You don't have a Lair yet. Build one in the Build tab." }
        let v = Lair.vault(save, now: now)
        let shield = Lair.shielded(save, now: now) ? " Your shield is up for \(Self.hours(save.shieldUntil - now))." : ""
        return "Your vault holds \(v) gold, filling at \(Lair.rate(save.plan!)) an hour, up to \(Lair.cap(save.plan!)).\(shield)"
    }

    private static func hours(_ seconds: Double) -> String {
        let m = max(1, Int(seconds / 60))
        return m >= 60 ? "\(m / 60) hour\(m / 60 == 1 ? "" : "s") \(m % 60) minutes" : "\(m) minutes"
    }

    private var ownerLevel: Int { game.characters.map { $0.persistLevel ?? 1 }.max() ?? 1 }

    // MARK: My Lair

    @ViewBuilder private var myLair: some View {
        Text("🏰 My Lair").font(Theme.decorative(22)).foregroundStyle(lairColor).accessibilityAddTraits(.isHeader)
        if let p = save.plan {
            para("\(p.name). \(p.summary)")
            header("THE VAULT")
            para(vaultLine)
            button("💰 Collect \(Lair.vault(save, now: now)) gold", kind: .gold,
                   hint: "Moves the gold into your wallet, where raiders can't reach it.") {
                now = Date().timeIntervalSince1970
                let g = Lair.collect(&save, now: now, wallet: game.wallet)
                Lair.save(save, game.store)
                store.vaultChanged(save)
                Sound.sfx(g > 0 ? "sfx-loot" : "sfx-select")
                Feedback.announce(g > 0 ? "Collected \(g) gold. Your vault starts filling again." : "The vault is empty.")
            }
            note("Raiders can steal \(Int(Lair.stealShare * 100)) percent of what's in the vault. Collect often to keep it safe; a fuller vault tempts raiders, but also pays more.")
            header("RAIDS ON YOUR LAIR")
            if save.reports.isEmpty {
                note("No one has raided your Lair yet.")
            } else {
                note("Tap a raid to hear its story, room by room.")
                ForEach(save.reports) { r in
                    Button {
                        story = r
                    } label: {
                        Text("📻 " + (r.won ? "💸 " : "🛡 ") + r.line + " " + Self.ago(r.at))
                            .font(Theme.crimson(15)).foregroundStyle(r.won ? Theme.bloodBright : Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((r.won ? "Robbed. " : "Defended. ") + r.line + " " + Self.ago(r.at))
                    .accessibilityHint("Double tap to hear the raid's story.")
                }
            }
            header("RECORD")
            para("Raiders stopped: \(save.defended). Times robbed: \(save.robbed). Your raids: \(save.raidsWon) won, \(save.raidsLost) lost, \(save.goldStolen) gold stolen.")
            button("🔨 Change your Lair") { tab = "build"; Feedback.announce("Build. \(plan.summary)") }
            button("🗑 Take your Lair offline", kind: .red) { confirmRemove = true }
                .alert("Take your Lair offline?", isPresented: $confirmRemove) {
                    Button("Take it offline", role: .destructive) {
                        let g = Lair.collect(&save, now: Date().timeIntervalSince1970, wallet: game.wallet)
                        store.remove(save)
                        save.plan = nil
                        Lair.save(save, game.store)
                        plan = Lair.Plan(name: "")
                        Feedback.announce("Your Lair is offline. \(g) gold from the vault went to your wallet.")
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Its gold goes to your wallet. You can build a new one any time.")
                }
        } else {
            note("Build a Lair in the Build tab: pick monsters from the dungeons you've reached, traps, events and a puzzle, and put them in order. Once it's online, its vault fills with gold, and other players try to break in.")
            button("🔨 Build your Lair", kind: .gold) { tab = "build"; Feedback.announce("Build your Lair.") }
        }
    }

    private static func ago(_ t: Double) -> String {
        let m = Int((Date().timeIntervalSince1970 - t) / 60)
        if m < 1 { return "Just now." }
        if m < 60 { return "\(m) minute\(m == 1 ? "" : "s") ago." }
        if m < 1440 { return "\(m / 60) hour\(m / 60 == 1 ? "" : "s") ago." }
        return "\(m / 1440) day\(m / 1440 == 1 ? "" : "s") ago."
    }

    // MARK: Build

    @ViewBuilder private var build: some View {
        Text("🔨 Build Your Lair").font(Theme.decorative(22)).foregroundStyle(lairColor).accessibilityAddTraits(.isHeader)
        note("Up to \(Lair.maxMonsters) monsters (one can be a boss), \(Lair.maxTraps) traps, \(Lair.maxEvents) events and \(Lair.maxPuzzles) puzzle. Raiders meet them in the order you set, then reach your vault. Monsters fight at the raider's level.")
        para("Your Lair: \(plan.summary)")
        header("NAME")
        TextField("Lair name", text: $plan.name)
            .font(Theme.cinzel(14)).padding(8).background(Color(hex: 0x111111)).overlay(Rectangle().stroke(Theme.borderDim))
            .accessibilityLabel("Lair name, up to \(Lair.nameLimit) letters")
        TextField("Your name as the owner", text: $owner)
            .font(Theme.crimson(15)).padding(8).background(Color(hex: 0x111111)).overlay(Rectangle().stroke(Theme.borderDim))
            .accessibilityLabel("Your name as the owner, seen by raiders")
        header("ADD TO YOUR LAIR")
        tabRow("Sections", [("monsters", "👹 Monsters \(plan.count(.monster))/\(Lair.maxMonsters)"),
                            ("traps", "⚠️ Traps \(plan.count(.trap))/\(Lair.maxTraps)"),
                            ("events", "✨ Events \(plan.count(.event))/\(Lair.maxEvents)"),
                            ("puzzle", "🗝️ Puzzle \(plan.count(.puzzle))/\(Lair.maxPuzzles)"),
                            ("order", "↕️ Order \(plan.steps.count)"),
                            ("look", "🎨 Look")],
               selected: section) { id in
            section = id
            Feedback.announce(sectionIntro(id))
        }
        switch section {
        case "traps": trapList
        case "events": eventList
        case "puzzle": puzzleList
        case "order": orderList
        case "look": lookList
        default: monsterList
        }
        header("SAVE")
        if !message.isEmpty { Text(message).font(Theme.crimson(15)).foregroundStyle(Theme.bloodBright) }
        button("✅ Save and put your Lair online", kind: .gold) {
            if let p = Lair.problem(plan) { message = p; Feedback.warning(); Feedback.announce(p); return }
            if owner.trimmingCharacters(in: .whitespaces).isEmpty { message = "Add your name as the owner."; Feedback.announce(message); return }
            if CommunityEnemies.hasBadWord(owner) || owner.trimmingCharacters(in: .whitespaces).count < 2 {
                message = "Please choose another owner name."; Feedback.announce(message); return
            }
            if GlobalChat(store: game.store).agreed { publish() } else { askingTerms = true }
        }
    }

    private func sectionIntro(_ id: String) -> String {
        switch id {
        case "traps": return "Traps. \(plan.count(.trap)) of \(Lair.maxTraps). You can add the same trap more than once."
        case "events": return "Events from the game's dungeons. \(plan.count(.event)) of \(Lair.maxEvents)."
        case "puzzle": return "Puzzle. Pick one. A raider who gets it wrong only takes half the gold."
        case "order": return "Order. \(plan.steps.count) rooms, entrance first. Move each one up or down."
        case "look": return "Look. Which dungeon your Lair's rooms look and sound like."
        default: return "Monsters. \(plan.count(.monster)) of \(Lair.maxMonsters). Pick a dungeon tab, then add monsters."
        }
    }

    private func add(_ step: Lair.Step) {
        if let no = Lair.add(step, to: &plan) {
            Feedback.warning()
            Feedback.announce(no)
            return
        }
        Sound.sfx("sfx-select")
        Feedback.announce("Added \(step.label). Room \(plan.steps.count).")
    }

    // Monsters, by dungeon

    private var sources: [(String, String)] {
        game.unlockedDungeons().map { ($0, $0) } + [(Self.mySource, "⭐ My Enemies")]
    }

    @ViewBuilder private var monsterList: some View {
        tabRow("Dungeons", sources, selected: source) { id in
            source = id
            Feedback.announce(id == Self.mySource ? "My Enemies: your community enemies and minions." : "\(id) monsters.")
        }
        note("Only dungeons you've reached are here. Clear more dungeons to unlock their monsters.")
        if source == Self.mySource {
            let mine = enemies.mine.map { Lair.monster($0) } + Home.minions(game.store).map { Lair.monster($0) }
            if mine.isEmpty {
                note("You have no community enemies or minions yet. Make an enemy in the Enemy Creator, or capture minions in the dungeon.")
            }
            ForEach(Array(mine.enumerated()), id: \.offset) { _, m in monsterButton(m) }
        } else {
            let groups = Lair.monsters(in: source)
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                if !group.list.isEmpty {
                    header(Lair.tierLabel(group.tier).uppercased())
                    ForEach(Array(group.list.enumerated()), id: \.offset) { _, m in monsterButton(m) }
                }
            }
        }
    }

    private func monsterButton(_ m: Lair.Monster) -> some View {
        button("\(m.icon) \(m.name)" as String,
               hint: "\(m.tierLabel). \(m.hp) HP, attack \(m.atkLo) to \(m.atkHi). \(m.desc ?? "") Double tap to add it.") {
            add(.monster(m))
        }
        .accessibilityLabel("Add \(m.name), \(m.tierLabel)")
    }

    @ViewBuilder private var trapList: some View {
        ForEach(Lair.traps, id: \.id) { t in
            button("\(t.icon) \(t.name)" as String, hint: t.desc + " Double tap to add it.") { add(.trap(t.id)) }
                .accessibilityLabel("Add trap: \(t.name)")
        }
    }

    @ViewBuilder private var eventList: some View {
        ForEach(Lair.events, id: \.id) { e in
            let added = plan.steps.contains { $0.kind == .event && $0.ref == e.id }
            button("\(e.name)\(added ? " ✓" : "")" as String, hint: "From \(e.from). Double tap to add it.") { add(.event(e.id)) }
                .accessibilityLabel("Add event: \(e.name), from \(e.from)\(added ? ", already in your Lair" : "")")
        }
    }

    @ViewBuilder private var puzzleList: some View {
        ForEach(Lair.puzzles, id: \.id) { p in
            let chosen = plan.steps.contains { $0.kind == .puzzle && $0.ref == p.id }
            button("\(p.icon) \(p.name)" as String, kind: chosen ? .gold : .ghost, hint: p.desc) {
                if chosen { return }
                plan.steps.removeAll { $0.kind == .puzzle }
                add(.puzzle(p.id))
            }
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }

    @ViewBuilder private var lookList: some View {
        ForEach(game.unlockedDungeons(), id: \.self) { d in
            button(d, kind: plan.theme == d ? .gold : .ghost) {
                plan.theme = d
                Feedback.announce("\(d) selected.")
            }
            .accessibilityAddTraits(plan.theme == d ? .isSelected : [])
        }
    }

    @ViewBuilder private var orderList: some View {
        if plan.steps.isEmpty {
            note("Nothing yet. Add monsters, traps, events and a puzzle first.")
        } else {
            note("Raiders start at room 1. Your vault is after the last room.")
            ForEach(Array(plan.steps.enumerated()), id: \.element.id) { i, s in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Room \(i + 1). \(s.label)").font(Theme.crimson(16)).foregroundStyle(Theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        Button("⬆ Up") { move(i, up: true) }
                            .buttonStyle(WebButtonStyle(kind: .ghost)).disabled(i == 0)
                            .accessibilityLabel("Move up, room \(i + 1)")
                        Button("⬇ Down") { move(i, up: false) }
                            .buttonStyle(WebButtonStyle(kind: .ghost)).disabled(i == plan.steps.count - 1)
                            .accessibilityLabel("Move down, room \(i + 1)")
                        Button("✕ Remove") {
                            let label = plan.steps[i].label
                            plan.steps.remove(at: i)
                            Feedback.announce("Removed \(label).")
                        }
                        .buttonStyle(WebButtonStyle(kind: .red))
                        .accessibilityLabel("Remove room \(i + 1)")
                    }
                }
                .padding(8).background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
                .accessibilityElement(children: .contain)
                .accessibilityAction(named: "Move up") { move(i, up: true) }
                .accessibilityAction(named: "Move down") { move(i, up: false) }
            }
            header("💰 THE VAULT")
            note("After room \(plan.steps.count).")
        }
    }

    private func move(_ i: Int, up: Bool) {
        guard Lair.move(&plan, at: i, up: up) else { Feedback.announce(up ? "Already first." : "Already last."); return }
        let j = up ? i - 1 : i + 1
        Sound.sfx("sfx-select")
        Feedback.announce("\(plan.steps[j].label), now room \(j + 1).")
    }

    private func publish() {
        now = Date().timeIntervalSince1970
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        Lair.setPlan(plan, &save, now: now)
        Lair.save(save, game.store)
        message = "Saving…"
        store.publish(save, owner: owner.trimmingCharacters(in: .whitespaces), level: ownerLevel) { error in
            message = error ?? ""
            if let error {
                Feedback.warning()
                Feedback.announce(error)
            } else {
                Sound.sfx("sfx-unlock")
                Feedback.success()
                Feedback.announce("\(plan.name) is online. Its vault fills at \(Lair.rate(plan)) gold an hour. Raiders can find it now.")
                tab = "lair"
            }
        }
    }

    // MARK: Raid

    /// The first hero without a run in progress.
    private var firstFreeHero: Int? { game.characters.indices.first { game.savedRun(for: $0) == nil } }

    @ViewBuilder private var raid: some View {
        Text("🗡 Raid a Lair").font(Theme.decorative(22)).foregroundStyle(lairColor).accessibilityAddTraits(.isHeader)
        note("Entry costs \(Lair.entryFee) gold. Reach the vault and you take \(Int(Lair.stealShare * 100)) percent of its gold, and your fee back. Fall, and your fee stays in their vault. A heist never costs your hero a life, a level or their gold.")
        header("WHO GOES IN")
        if game.characters.isEmpty {
            note("Create a character first.")
        } else {
            ForEach(Array(game.characters.enumerated()), id: \.offset) { i, ch in
                let busy = game.savedRun(for: i) != nil
                Button("\(Prestige.label(ch)) — \(ch.cls) (Lv \(ch.persistLevel ?? 1))\(busy ? ", on a run" : "")" as String) {
                    if busy {
                        Feedback.announce("\(ch.name) is in the middle of a run. Finish it or leave it first.")
                        return
                    }
                    charIndex = i
                    Feedback.announce("\(ch.name) selected.")
                }
                .buttonStyle(WebButtonStyle(kind: i == charIndex ? .gold : .ghost))
                .accessibilityAddTraits(i == charIndex ? .isSelected : [])
                .opacity(busy ? 0.5 : 1)
            }
        }
        header("LAIRS TO RAID")
        let level = game.characters.indices.contains(charIndex) ? (game.characters[charIndex].persistLevel ?? 1) : ownerLevel
        let list = store.targets(game.store, level: level)
        if store.loading && list.isEmpty {
            note("Looking for Lairs…")
        } else if store.failed && list.isEmpty {
            note("Couldn't load the Lairs. Check your connection.")
        } else if list.isEmpty {
            note("No Lairs to raid right now. Lairs with a shield up are hidden. Check back soon, and build your own in the meantime.")
        } else {
            note("Closest to your level and richest first.")
            ForEach(list.prefix(25)) { l in
                button("\(l.plan.name), \(l.owner)'s Lair, about \(l.vault(now: now)) gold" as String,
                       hint: "Level \(l.level). \(l.plan.summary) Double tap to raid it.") {
                    startRaid(l)
                }
            }
        }
        button("🔄 Refresh") { store.load(); now = Date().timeIntervalSince1970; Feedback.announce("Refreshed.") }
    }

    private func startRaid(_ l: Lair.Listing) {
        guard game.characters.indices.contains(charIndex), game.savedRun(for: charIndex) == nil else {
            Feedback.announce("Pick a hero who isn't on a run first.")
            return
        }
        guard game.wallet.spendGold(Lair.entryFee) else {
            Feedback.warning()
            Feedback.announce("You need \(Lair.entryFee) gold to enter.")
            return
        }
        let ch = game.characters[charIndex]
        RunModel.pendingChallenge = .lair(Lair.raid(on: l, now: Date().timeIntervalSince1970))
        Sound.sfx("sfx-select")
        router.goTo(.dungeon(ch.created, resume: false))
        Feedback.announce("\(ch.name) slips into \(l.plan.name), \(l.owner)'s Lair. \(l.plan.steps.count) rooms stand between you and the vault.", after: 1.5)
    }
}

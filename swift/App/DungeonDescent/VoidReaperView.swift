import SwiftUI
import FirebaseDatabase
import DungeonCore

/// The shared Void Reaper ("void_reaper" in the Realtime Database), live.
/// 12.4: every change is a transaction worked out from what's in the
/// database at that moment (wake, expire, restart and every strike), so a
/// client holding an old copy can't wake a boss that was just killed, curse
/// after a kill, or post the same news a hundred times. Only the client whose
/// write went in posts to the chat.
@MainActor
final class VoidReaperLive: ObservableObject {
    static let shared = VoidReaperLive()

    @Published private(set) var state: VoidReaper.State?
    private var handle: DatabaseHandle?
    private var store: GameStore?
    private var dice = SystemDice()
    private var seeding = false
    private var advancing = false
    /// DD Chat's #hall-of-legends (set from the menu to GameModel.postLegend);
    /// the chat's server checks the record and posts each one once.
    var onLegend: ((String, [String: Any]) -> Void)?

    private func legend(_ p: VoidReaper.Post, cycle: Double) {
        onLegend?("voidreaper", ["kind": p.rawValue, "cycle": cycle])
    }

    private var ref: DatabaseReference { Database.database().reference(withPath: "void_reaper") }
    nonisolated static var now: Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    /// Who wrote a reset, for the note: "iOS 12.4", "Mac 12.4", "visionOS 12.4".
    nonisolated static var platform: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        #if os(visionOS)
        return "visionOS \(v)"
        #elseif os(macOS) || targetEnvironment(macCatalyst)
        return "Mac \(v)"
        #else
        return ProcessInfo.processInfo.isiOSAppOnMac ? "Mac \(v)" : "iOS \(v)"
        #endif
    }

    /// initVoidReaper: listen once, from the main menu.
    func start(store: GameStore) {
        self.store = store
        guard handle == nil else { return }
        handle = ref.observe(.value) { [weak self] snap in
            let dict = snap.value as? [String: Any]
            Task { @MainActor in self?.received(dict) }
        }
    }

    private func received(_ dict: [String: Any]?) {
        guard let dict else {
            state = nil
            seedIfEmpty()
            return
        }
        let s = VoidReaper.State(dict)
        state = s
        if VoidReaper.transition(s, now: Self.now) != .none { advance() }
        collectReward(s)
    }

    /// vrSeedState, only after checking the database really is empty.
    private func seedIfEmpty() {
        guard !seeding else { return }
        seeding = true
        ref.getData { [weak self] _, snap in
            Task { @MainActor in
                guard let self else { return }
                if snap?.value as? [String: Any] == nil {
                    var fields = VoidReaper.clean(VoidReaper.restartFields(
                        now: Self.now, note: .init(why: "seeded", by: Self.platform, at: Self.now), dice: &self.dice))
                    fields["punishmentUntil"] = 0
                    self.ref.setValue(fields)
                }
                self.seeding = false
            }
        }
    }

    /// vrCheckServerTransitions, as a transaction: the next step is worked
    /// out from the database's own copy, and only the winner posts.
    private func advance() {
        guard !advancing else { return }
        advancing = true
        let by = Self.platform
        final class Box: @unchecked Sendable { var did = VoidReaper.Transition.none; var hp = 0; var cycle = 0.0 }
        let box = Box()
        ref.runTransactionBlock({ data in
            guard let d = data.value as? [String: Any] else { return .success(withValue: data) }
            var dice = SystemDice()
            guard let (rec, did) = VoidReaper.advanced(d, now: VoidReaperLive.now, by: by, dice: &dice) else {
                box.did = .none
                return .abort()
            }
            box.did = did
            let after = VoidReaper.State(rec)
            box.hp = after.totalHp
            box.cycle = did == .expire ? after.windowExpiredAt : after.countdownStart
            data.value = rec
            return .success(withValue: data)
        }, andCompletionBlock: { [weak self] error, committed, _ in
            Task { @MainActor in
                guard let self else { return }
                self.advancing = false
                guard error == nil, committed else { return }
                switch box.did {
                case .wake:
                    self.systemChat(VoidReaper.message(.awake, hp: box.hp))
                    self.legend(.awake, cycle: box.cycle)
                case .expire:
                    self.systemChat(VoidReaper.message(.cursed))
                    self.legend(.cursed, cycle: box.cycle)
                default: break
                }
            }
        }, withLocalEvents: false)
    }

    func systemChat(_ msg: String) {
        Database.database().reference(withPath: "global_chat").childByAutoId().setValue([
            "username": "⚔ VOID EVENT", "message": msg, "timestamp": Self.now, "system": true,
        ])
    }

    // MARK: Developer Tools

    private func devWrite(_ change: @escaping @Sendable ([String: Any]) -> [String: Any]) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            ref.runTransactionBlock({ data in
                data.value = VoidReaper.clean(change((data.value as? [String: Any]) ?? [:]))
                return .success(withValue: data)
            }, andCompletionBlock: { error, committed, _ in
                cont.resume(returning: error == nil && committed)
            }, withLocalEvents: false)
        }
    }

    /// devAwakeVoidReaper: awake for everyone, at full HP (the configured HP).
    func devAwaken() async -> String {
        let now = Self.now
        let ok = await devWrite { d in
            var d = d
            let hp = VoidReaper.State(d).nextHp
            for (k, v) in ["awake": true, "awakenedAt": now, "currentHp": hp, "totalHp": hp, "defeated": false,
                           "killCount": 0, "posted": ["awake": true]] as [String: Any] { d[k] = v }
            d["lastKiller"] = nil
            return d
        }
        return ok ? "Dev: Void Reaper force-awakened. All players can now see it." : "Dev: the Void Reaper write failed."
    }

    /// devResetVoidReaper: a new countdown for everyone, with a note saying why.
    func devReset() async -> String {
        let now = Self.now, by = Self.platform
        let ok = await devWrite { d in
            var d = d
            var dice = SystemDice()
            let note = VoidReaper.ResetNote(why: "Dev Tools reset", by: by, at: now)
            for (k, v) in VoidReaper.restartFields(now: now, hp: VoidReaper.State(d).nextHp, note: note, dice: &dice) { d[k] = v }
            return d
        }
        return ok ? "Dev: Void Reaper reset. New countdown started for all players." : "Dev: the Void Reaper write failed."
    }

    /// Dev Tools: the HP for every cycle from now on. If it's awake, its
    /// health keeps the same share of the new total.
    func devSetHp(_ hp: Int) async -> String {
        let hp = VoidReaper.clampHp(hp)
        let ok = await devWrite { d in
            var d = d
            let s = VoidReaper.State(d)
            d["configuredHp"] = hp
            if s.isAwake(now: VoidReaperLive.now) {
                d["currentHp"] = max(1, Int((Double(s.currentHp) / Double(s.totalHp) * Double(hp)).rounded()))
            } else {
                d["currentHp"] = hp
            }
            d["totalHp"] = hp
            return d
        }
        return ok ? "Dev: Void Reaper HP set to \(hp.formatted()) for this and every new cycle." : "Dev: the Void Reaper write failed."
    }

    /// The Void Curse is on: enemies everywhere are 50% stronger.
    var cursed: Bool { state?.cursed(now: Self.now) ?? false }

    // MARK: Striking

    enum Strike { case hit(newHp: Int, posts: [VoidReaper.Post]), killingBlow, gone, failed }

    /// A strike on the shared HP, as a transaction. `damage` below zero heals it.
    func strike(damage: Int, username: String) async -> Strike {
        let cycle = state?.countdownStart ?? 0
        final class Box: @unchecked Sendable { var killed = false; var posts: [VoidReaper.Post] = [] }
        let box = Box()
        return await withCheckedContinuation { (cont: CheckedContinuation<Strike, Never>) in
            ref.runTransactionBlock({ data in
                guard let d = data.value as? [String: Any] else { return .success(withValue: data) }
                switch VoidReaper.struck(d, damage: damage, username: username, now: VoidReaperLive.now) {
                case .abort: return .abort()
                case .write(let rec, let posts, let killed):
                    box.posts = posts
                    box.killed = killed
                    data.value = rec
                    return .success(withValue: data)
                }
            }, andCompletionBlock: { error, committed, snap in
                Task { @MainActor in
                    guard error == nil else { cont.resume(returning: .failed); return }
                    guard committed else { cont.resume(returning: .gone); return }
                    // You struck in this cycle: you're owed the reward if it falls.
                    self.store?.setItem("dd_vr_struck_cycle", String(Int(cycle)))
                    let s = VoidReaper.State((snap?.value as? [String: Any]) ?? [:])
                    for p in box.posts {
                        self.systemChat(VoidReaper.message(p, hp: s.currentHp, killer: username))
                        self.legend(p, cycle: cycle)
                    }
                    cont.resume(returning: box.killed ? .killingBlow : .hit(newHp: s.currentHp, posts: box.posts))
                }
            }, withLocalEvents: false)
        }
    }

    // MARK: Rewards

    /// Everyone who struck in the cycle that fell: 2000 gold and 50 Mystery
    /// Coins, once. (The web version paid only the killing blow, and put the
    /// gold on the character where nothing reads it.)
    var onReward: ((Int, Int) -> Void)?

    private func collectReward(_ s: VoidReaper.State) {
        guard let store, s.lastDefeatedCycle > 0,
              let struck = store.getItem("dd_vr_struck_cycle"), Double(struck) == s.lastDefeatedCycle,
              store.getItem("dd_vr_rewarded_cycle") != struck else { return }
        store.setItem("dd_vr_rewarded_cycle", struck)
        onReward?(VoidReaper.goldReward, VoidReaper.coinReward)
    }

    // MARK: The menu banner (updateVRMenuBanner)

    var banner: String? {
        guard let s = state else { return "🌑 The Void — Initializing..." }
        let now = Self.now
        if s.cursed(now: now) {
            let mins = Int(((s.punishmentUntil - now) / 60000).rounded(.up))
            return "💀 VOID CURSE ACTIVE — All enemies +50% stronger for " + (mins > 60 ? "\(Int((Double(mins) / 60).rounded(.up)))h" : "\(mins)m") + " more."
        }
        if s.defeated { return "🌑 The Void — Dormant. The cycle resets." }
        if s.isAwake(now: now) {
            return "🌑 THE VOID REAPER AWAKENS — \(s.hoursLeft(now: now))h remaining. Global HP: \(s.currentHp.formatted()) / \(s.totalHp.formatted()). Fight together!"
        }
        let date = s.targetWakeDate > 0 ? Date(timeIntervalSince1970: s.targetWakeDate / 1000).formatted(.dateTime.month(.abbreviated).day()) : "soon"
        let d = s.daysLeft(now: now)
        return "🌑 The Void Stirs — \(s.pct(now: now))% awakened. \(d) day\(d == 1 ? "" : "s") until it wakes (\(date))."
    }

    var awake: Bool { state?.isAwake(now: Self.now) ?? false }
}

/// #screen-void-reaper and its fight, victory and death. 12.4: you fight as
/// your character, with real HP, attack, weapon, crits, enchantments,
/// damage type and gun.
struct VoidReaperView: View {
    @EnvironmentObject var game: GameModel
    @EnvironmentObject var router: Router
    @ObservedObject var live = VoidReaperLive.shared
    @State private var charIndex = 0
    @State private var fight: VoidReaper.Fight?
    @State private var log: [String] = []
    @State private var stage = 0  // 0 choose, 1 fight, 2 victory, 3 death
    @State private var busy = false
    @State private var dice = SystemDice()
    @State private var gunState = GunState()
    @State private var dealt = 0
    private let blue = Color(hex: 0xa0c0ff)

    private var gun: Gun? { Guns.equipped(game.store) }

    var body: some View {
        WebScreen {
            Button("← Menu") { Sound.track("menu"); router.goTo(.menu) }
                .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Back to main menu")
            Text("🌑 The Void Reaper").font(Theme.decorative(22)).foregroundStyle(blue).accessibilityAddTraits(.isHeader)
            switch stage {
            case 1: if let f = fight { fightView(f) }
            case 2: victory
            case 3: death
            default: choose
            }
        }
        .onAppear {
            Sound.track("void-reaper")
            if let s = live.state, live.awake {
                Feedback.announce("Global Void Reaper. HP: \(s.currentHp.formatted()) of \(s.totalHp.formatted()). \(s.hoursLeft(now: VoidReaperLive.now)) hours remaining. \(s.killCount) strikes so far. You fight as your character, with your real weapon and gear. Choose a character and fight.")
            }
        }
    }

    private func bar(_ value: Double, _ color: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(hex: 0x111111))
                Rectangle().fill(color).frame(width: g.size.width * max(0, min(1, value)))
            }
        }
        .frame(height: 12).accessibilityHidden(true)
    }

    private func bossInfo(_ s: VoidReaper.State) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WORLD BOSS — ALL PLAYERS").font(Theme.cinzel(9.6)).tracking(2).foregroundStyle(Color(hex: 0x909090))
            bar(Double(s.currentHp) / Double(s.totalHp), Color(hex: 0x6666ff))
            Text("\(s.currentHp.formatted()) / \(s.totalHp.formatted()) HP" as String).font(Theme.cinzel(12)).foregroundStyle(blue)
            Text("\(s.hoursLeft(now: VoidReaperLive.now))h remaining · \(s.killCount.formatted()) strikes" as String)
                .font(Theme.crimson(12)).foregroundStyle(Color(hex: 0x888888))
            Text("Weak to ✨ Holy. It drinks in 🌑 Corruption." as String)
                .font(Theme.crimson(12, italic: true)).foregroundStyle(Color(hex: 0xc0a0ff))
            if let k = s.lastKiller { Text("Last strike by: \(k)" as String).font(Theme.crimson(12, italic: true)).foregroundStyle(Color(hex: 0xcc8844)) }
            Text("Kill reward: \(VoidReaper.goldReward.formatted()) gold + \(VoidReaper.coinReward) Mystery Coins for everyone who struck" as String)
                .font(Theme.crimson(12)).foregroundStyle(Color(hex: 0x44cc88))
        }
        .padding(12).overlay(Rectangle().stroke(Color(hex: 0x2a1a4a)))
        .accessibilityElement(children: .combine)
    }

    // MARK: Choose

    @ViewBuilder
    private var choose: some View {
        if let s = live.state, live.awake {
            bossInfo(s)
            Text("Choose your champion").font(Theme.cinzel(12)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
            ForEach(Array(game.characters.enumerated()), id: \.offset) { i, ch in
                Button("\(ch.name) — \(ch.cls) (Lv \(game.savedRun(for: i)?.level ?? ch.persistLevel ?? 1))" as String) {
                    charIndex = i
                    Feedback.announce("\(ch.name) selected.")
                }
                .buttonStyle(WebButtonStyle(kind: i == charIndex ? .gold : .ghost))
                .accessibilityAddTraits(i == charIndex ? .isSelected : [])
            }
            Button("🌑 Face The Void Reaper") { begin() }
                .buttonStyle(WebButtonStyle(kind: .red)).disabled(game.characters.isEmpty)
        } else {
            Text(live.banner ?? "The Void Reaper has not yet awakened.").font(Theme.crimson(15)).foregroundStyle(Theme.textSecondary)
        }
    }

    /// Your character as they are: the saved run, or a fresh one wearing
    /// your saved gear.
    private func champion(_ i: Int) -> Run {
        if let r = game.savedRun(for: i) { return r }
        var r = Run(character: game.characters[i])
        game.globalInventory.load(into: &r)
        r.applyMilestoneBuffs(game.milestoneEffects)
        return r
    }

    private func begin() {
        guard game.characters.indices.contains(charIndex), let s = live.state, live.awake, s.currentHp > 0 else {
            Feedback.announce("The Void Reaper has not awakened yet.")
            return
        }
        let f = VoidReaper.Fight(run: champion(charIndex))
        fight = f
        log = []
        dealt = 0
        gunState = GunState()
        stage = 1
        let type = f.attackType == .physical ? "" : " Your attacks carry \(f.attackType.rawValue)."
        Feedback.announce("You face the Void Reaper as \(f.name), level \(f.level). Global HP: \(s.currentHp.formatted()). Your HP: \(f.hp).\(type) Bring it down together.")
        Feedback.announce(Familiar.recognizesVoidReaper(game.store), after: 0.8)
    }

    // MARK: Fight

    private func fightView(_ f: VoidReaper.Fight) -> some View {
        let s = live.state ?? VoidReaper.State()
        return VStack(alignment: .leading, spacing: 10) {
            Text(s.phase == 1 ? "Phase 1 — The Void Watches" : s.phase == 2 ? "Phase 2 — The Void Hungers" : "Final Phase — The Void Consumes")
                .font(Theme.cinzel(11)).foregroundStyle(Color(hex: 0xff8844))
            bossInfo(s)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(f.name) · Lv \(f.level)" as String).font(Theme.cinzel(11)).foregroundStyle(Theme.gold)
                bar(Double(f.hp) / Double(max(1, f.maxHp)), Color(hex: 0x44cc44))
                Text("\(f.hp) / \(f.maxHp) HP · 🧪 \(f.potions) · dealt \(dealt.formatted())" as String).font(Theme.cinzel(10.4)).foregroundStyle(Theme.textSecondary)
                if let d = f.run.darkness, d > 0 {
                    Text("🌑 Darkness \(d)" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xc0a0ff))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your HP \(f.hp) of \(f.maxHp). \(f.potions) potions. You've dealt \(dealt) damage this fight.\((f.run.darkness ?? 0) > 0 ? " Darkness \(f.run.darkness ?? 0)." : "")" as String)
            EagerGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                Button("⚔ Attack") { swing(.attack) }.buttonStyle(WebButtonStyle(kind: .red)).disabled(busy)
                    .accessibilityLabel("Attack with your weapon")
                Button("💥 Heavy") { swing(.heavy) }.buttonStyle(WebButtonStyle(kind: .red)).disabled(busy)
                    .accessibilityLabel("Heavy strike. 70% more damage, but it can miss")
                Button("🛡 Defend") { swing(.defend) }.buttonStyle(WebButtonStyle(kind: .ghost)).disabled(busy)
                    .accessibilityLabel("Defend and strike back for half damage, take far less")
                Button("🧪 Potion (\(f.potions))" as String) { drink() }.buttonStyle(WebButtonStyle(kind: .ghost)).disabled(busy)
                    .accessibilityLabel("Use a health potion. \(f.potions) remaining. It also clears your Darkness." as String)
                if let g = gun {
                    Button(gunLabel(g)) { fire(g) }.buttonStyle(WebButtonStyle(kind: .gold)).disabled(busy)
                        .accessibilityLabel(gunLabel(g))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(log.prefix(12).enumerated()), id: \.offset) { _, l in
                    Text(l).font(Theme.cinzel(10)).foregroundStyle(Color(hex: 0x999999))
                }
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Combat log")
        }
    }

    private func gunLabel(_ g: Gun) -> String {
        let wait = gunState.reloading()
        if wait > 0 { return "\(g.icon) Reloading \(wait)s" }
        return gunState.charged && gunState.shotsLeft > 0 ? "\(g.icon) Fire (\(gunState.shotsLeft))" : "\(g.icon) Charge \(g.name)"
    }

    private func fire(_ g: Gun) {
        switch gunState.pull(g) {
        case .charged:
            Sound.sfx("sfx-gun-charge")
            Feedback.announce("\(g.name) charged. \(g.shots) shots.")
        case .reloading(let n):
            Feedback.announce("Reloading. \(n) seconds.")
        case .fire:
            SpatialAudio.shared.gunshot(Guns.sound(g.id))
            swing(.gun)
        }
    }

    private func swing(_ type: VoidReaper.Swing) {
        guard var f = fight, !busy, let shared = live.state else { return }
        busy = true
        let phase = shared.phase
        let name = GlobalChat(store: game.store).username ?? game.characters[charIndex].name
        if type != .gun { Sound.sfx(type == .heavy ? "sfx-heavy-hit" : "sfx-attack") }
        let blow = VoidReaper.strike(&f, type, shared: shared, gun: gun, dice: &dice)
        Task {
            var lines = blow.log
            if !blow.missed && blow.damage != 0 {
                switch await live.strike(damage: blow.damage, username: name) {
                case .gone:
                    busy = false
                    Feedback.announce("The Void Reaper has already fallen.")
                    stage = 0
                    return
                case .failed:
                    busy = false
                    Feedback.announce("Your strike didn't reach the Void. Check your connection and try again.")
                    return
                case .killingBlow:
                    busy = false
                    dealt += max(0, blow.damage)
                    DamageTypes.remember(f.run, store: game.store)
                    stage = 2
                    Sound.sfx("sfx-victory")
                    Feedback.announce("Victory! You dealt the killing blow. The Void Reaper has been defeated! You and everyone who struck earn \(VoidReaper.goldReward.formatted()) gold and \(VoidReaper.coinReward) Mystery Coins. The dungeons are safe. For now.")
                    return
                case .hit(let hp, let posts):
                    dealt += max(0, blow.damage)
                    if blow.crit { Feedback.hit(heavy: true) } else if blow.damage > 0 { Feedback.hit() }
                    if posts.contains(.phase2) { lines.append("⚡ Phase 2 — The Void Hungers!") }
                    if posts.contains(.phase3) { lines.append("🔥 FINAL PHASE — The Void Consumes!") }
                    _ = hp
                }
            }
            busy = false
            DamageTypes.remember(f.run, store: game.store)
            _ = VoidReaper.counter(&f, phase: phase, dice: &dice, log: &lines)
            fight = f
            log.insert(contentsOf: lines.reversed(), at: 0)
            if f.dead {
                stage = 3
                Sound.sfx("sfx-hurt")
                Feedback.announce("You have fallen. Your damage to the global boss carries on. Return and attack again — every hit counts.")
            } else {
                Feedback.announce(lines.joined(separator: " ") + " Global HP: \((live.state?.currentHp ?? 0).formatted()).")
            }
        }
    }

    private func drink() {
        guard var f = fight else { return }
        guard let out = VoidReaper.heal(&f, phase: live.state?.phase ?? 1, dice: &dice) else {
            Feedback.announce("No potions remaining. Fight on.")
            return
        }
        fight = f
        Sound.sfx("sfx-potion")
        log.insert(contentsOf: out.log.reversed(), at: 0)
        if f.dead {
            stage = 3
            Feedback.announce("You have fallen. Return and attack again — every hit counts.")
        } else {
            Feedback.announce(out.log.joined(separator: " "))
        }
    }

    private var victory: some View {
        VStack(spacing: 12) {
            Text("🌑 THE VOID REAPER IS DEFEATED").font(Theme.decorative(18)).foregroundStyle(Color(hex: 0x44ff88)).accessibilityAddTraits(.isHeader)
            Text("+\(VoidReaper.goldReward.formatted()) gold and +\(VoidReaper.coinReward) Mystery Coins for you and everyone who struck." as String)
                .font(Theme.crimson(14)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Button("← Main Menu") { Sound.track("menu"); router.goTo(.menu) }.buttonStyle(WebButtonStyle(kind: .gold))
        }
    }

    private var death: some View {
        VStack(spacing: 12) {
            Text("💀 Fallen to the Void").font(Theme.decorative(18)).foregroundStyle(Color(hex: 0xaa4444)).accessibilityAddTraits(.isHeader)
            Text("Your damage to the global boss carries on. You dealt \(dealt.formatted()). Return and attack again — every hit counts." as String)
                .font(Theme.crimson(14)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Button("↩ Fight Again") { begin() }.buttonStyle(WebButtonStyle(kind: .red))
            Button("← Main Menu") { Sound.track("menu"); router.goTo(.menu) }.buttonStyle(WebButtonStyle(kind: .ghost))
        }
    }
}

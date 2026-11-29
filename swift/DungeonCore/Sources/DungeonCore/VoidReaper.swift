import Foundation

/// THE VOID REAPER: a world boss every player fights together. It sleeps for
/// 1–3 weeks, then wakes for 48 hours with 2,000,000 shared HP (or what the
/// developer set in "configuredHp"). 12.4: you fight it as yourself, with
/// your character's real HP, attack, weapon, crits, enchantments, damage type
/// and gun. It's weak to Holy and drinks in Corruption, and it hits back by
/// your level, less through your defense. If it isn't stopped, every dungeon
/// is cursed for 24 hours: enemies 50% stronger. The shared state lives in
/// the Realtime Database at "void_reaper"; this is its rules.
public enum VoidReaper {
    public static let name = "The Void Reaper"
    /// Shared HP for a new cycle when the database doesn't set one.
    public static let defaultHp = 2_000_000
    public static var globalHp: Int { defaultHp }
    public static let minHp = 1_000
    public static let maxHp = 100_000_000
    public static let windowHours = 48.0
    public static let punishHours = 24.0
    public static let goldReward = 2000
    public static let coinReward = 50
    public static let potions = 3

    /// Why the cycle last restarted, who did it and when: so a strange reset
    /// can be traced to a platform and version.
    public struct ResetNote: Equatable, Sendable {
        public var why: String
        public var by: String
        public var at: Double

        public init(why: String, by: String, at: Double) {
            self.why = why
            self.by = by
            self.at = at
        }

        init?(_ v: Any?) {
            guard let d = v as? [String: Any] else { return nil }
            why = d["why"] as? String ?? ""
            by = d["by"] as? String ?? ""
            at = (d["at"] as? NSNumber)?.doubleValue ?? 0
        }

        public var dict: [String: Any] { ["why": why, "by": by, "at": at] }
    }

    /// The shared record (times in milliseconds, like the web version).
    public struct State: Equatable, Sendable {
        public var countdownStart = 0.0
        public var targetWakeDate = 0.0
        public var currentHp = defaultHp
        public var totalHp = defaultHp
        public var awake = false
        public var defeated = false
        public var punishmentUntil = 0.0
        public var killCount = 0
        public var lastKiller: String? = nil
        public var awakenedAt = 0.0
        public var windowExpiredAt = 0.0
        /// The countdownStart of the last cycle that ended in a kill, so
        /// everyone who struck in it can collect.
        public var lastDefeatedCycle = 0.0
        /// The developer's HP for new cycles (Dev Tools), else defaultHp.
        public var configuredHp: Int? = nil
        public var lastReset: ResetNote? = nil
        /// Which chat posts this cycle already has ("awake", "phase2" …), so
        /// each is posted once, by the client whose write committed.
        public var posted: Set<String> = []

        public init() {}

        public init(_ d: [String: Any]) {
            func num(_ k: String) -> Double { (d[k] as? NSNumber)?.doubleValue ?? 0 }
            countdownStart = num("countdownStart")
            targetWakeDate = num("targetWakeDate")
            totalHp = d["totalHp"] == nil ? defaultHp : max(1, Int(num("totalHp")))
            currentHp = d["currentHp"] == nil ? totalHp : max(0, Int(num("currentHp")))
            awake = d["awake"] as? Bool ?? false
            defeated = d["defeated"] as? Bool ?? false
            punishmentUntil = num("punishmentUntil")
            killCount = Int(num("killCount"))
            lastKiller = d["lastKiller"] as? String
            awakenedAt = num("awakenedAt")
            windowExpiredAt = num("windowExpiredAt")
            lastDefeatedCycle = num("lastDefeatedCycle")
            if let c = d["configuredHp"] as? NSNumber { configuredHp = VoidReaper.clampHp(c.intValue) }
            lastReset = ResetNote(d["lastReset"])
            if let p = d["posted"] as? [String: Any] { posted = Set(p.keys) }
        }

        /// HP the next cycle starts with.
        public var nextHp: Int { configuredHp ?? defaultHp }

        // getVRState
        public func pct(now: Double) -> Int {
            if awake { return 100 }
            guard countdownStart > 0, targetWakeDate > countdownStart else { return 0 }
            return min(99, Int(((now - countdownStart) / (targetWakeDate - countdownStart) * 100).rounded(.down)))
        }

        public func windowExpired(now: Double) -> Bool {
            awake && awakenedAt > 0 && now - awakenedAt > windowHours * 3_600_000 && !defeated
        }

        public func isAwake(now: Double) -> Bool { awake && !defeated && !windowExpired(now: now) }

        public func hoursLeft(now: Double) -> Int {
            guard awakenedAt > 0 else { return 0 }
            return max(0, Int(((windowHours * 3_600_000 - (now - awakenedAt)) / 3_600_000).rounded(.up)))
        }

        public func daysLeft(now: Double) -> Int {
            targetWakeDate > 0 ? max(0, Int(((targetWakeDate - now) / 86_400_000).rounded(.up))) : 0
        }

        public func cursed(now: Double) -> Bool { punishmentUntil > now }

        /// Phase from the shared HP: 1 above 66%, 2 above 33%, then 3.
        public var phase: Int { VoidReaper.phase(currentHp, of: totalHp) }
    }

    public static func phase(_ hp: Int, of total: Int) -> Int {
        let p = Double(hp) / Double(max(1, total)) * 100
        return p > 66 ? 1 : p > 33 ? 2 : 3
    }

    public static func clampHp(_ hp: Int) -> Int { min(maxHp, max(minHp, hp)) }

    /// vrCheckServerTransitions: what any client should write next.
    public enum Transition: Equatable, Sendable { case none, restart, wake, expire }

    public static func transition(_ s: State, now: Double) -> Transition {
        if s.defeated { return .restart }
        if !s.awake && s.targetWakeDate > 0 && now >= s.targetWakeDate { return .wake }
        if s.windowExpired(now: now) { return .expire }
        return .none
    }

    /// vrRestartCycle / vrSeedState: sleep 7 to 20 days, at the configured HP.
    public static func restartFields(now: Double, hp: Int = defaultHp, note: ResetNote? = nil,
                                     dice: inout some Dice) -> [String: Any] {
        let days = 7 + dice.roll(0...13)
        let hp = clampHp(hp)
        var f: [String: Any] = ["countdownStart": now, "targetWakeDate": now + Double(days) * 86_400_000,
                                "currentHp": hp, "totalHp": hp, "awake": false, "defeated": false,
                                "awakenedAt": 0, "windowExpiredAt": 0, "killCount": 0, "lastKiller": NSNull(),
                                "posted": NSNull()]
        if let note { f["lastReset"] = note.dict }
        return f
    }

    /// The record after the next transition, worked out from what's in the
    /// database right now (inside a transaction), so a client holding an old
    /// copy can't wake a boss that was just killed, or curse after a kill.
    /// Nil: nothing to do. `by` is the platform and version, for the note.
    public static func advanced(_ d: [String: Any], now: Double, by: String,
                                dice: inout some Dice) -> (record: [String: Any], did: Transition)? {
        let s = State(d)
        let t = transition(s, now: now)
        var out = d
        switch t {
        case .none: return nil
        case .restart:
            for (k, v) in restartFields(now: now, hp: s.nextHp, note: ResetNote(why: "defeated", by: by, at: now), dice: &dice) { out[k] = v }
        case .wake:
            out["awake"] = true
            out["awakenedAt"] = now
            out["defeated"] = false
            out["currentHp"] = s.totalHp
            out["killCount"] = 0
            out["lastKiller"] = NSNull()
            out["posted"] = ["awake": true]
        case .expire:
            for (k, v) in restartFields(now: now, hp: s.nextHp, note: ResetNote(why: "window expired", by: by, at: now), dice: &dice) { out[k] = v }
            out["windowExpiredAt"] = now
            out["punishmentUntil"] = now + punishHours * 3_600_000
        }
        return (clean(out), t)
    }

    /// Firebase drops keys set to null; a transaction value must not hold NSNull.
    public static func clean(_ d: [String: Any]) -> [String: Any] { d.filter { !($0.value is NSNull) } }

    // MARK: Chat posts (DD Chat and the in-game chat)

    public enum Post: String, Sendable { case awake, phase2, phase3, defeated, cursed }

    public static func message(_ p: Post, hp: Int = 0, killer: String = "") -> String {
        switch p {
        case .awake: return "🌑 THE VOID REAPER HAS AWAKENED. You have \(Int(windowHours)) hours and \(hp.formatted()) HP to break. Fight together."
        case .phase2: return "⚡ Phase 2 — The Void Hungers. HP: \(hp.formatted()). Keep pushing!"
        case .phase3: return "🔥 FINAL PHASE — The Void Consumes. \(hp.formatted()) HP remaining. Finish it!"
        case .defeated: return "🌑 \(killer) dealt the killing blow! The Void Reaper has been defeated. Everyone who struck earns \(goldReward.formatted()) gold + \(coinReward) Mystery Coins. The cycle resets."
        case .cursed: return "💀 The Void Reaper was not stopped. All dungeons are cursed for \(Int(punishHours)) hours."
        }
    }

    // MARK: A strike on the shared HP (inside a transaction)

    public enum StrikeOutcome: Equatable {
        case abort
        /// The new record, and the posts this strike earned (phase lines, the kill).
        case write([String: Any], posts: [Post], killed: Bool)

        public static func == (a: Self, b: Self) -> Bool {
            switch (a, b) {
            case (.abort, .abort): return true
            case let (.write(_, p1, k1), .write(_, p2, k2)): return p1 == p2 && k1 == k2
            default: return false
            }
        }
    }

    /// `damage` below zero heals it (Corruption, which it drinks in).
    public static func struck(_ d: [String: Any], damage: Int, username: String, now: Double) -> StrikeOutcome {
        let s = State(d)
        guard s.isAwake(now: now), s.currentHp > 0 else { return .abort }
        var out = d
        let hp = min(s.totalHp, max(0, s.currentHp - damage))
        out["currentHp"] = hp
        out["killCount"] = s.killCount + 1
        out["lastKiller"] = username
        var posts: [Post] = []
        var posted = (d["posted"] as? [String: Any]) ?? [:]
        let before = phase(s.currentHp, of: s.totalHp), after = phase(hp, of: s.totalHp)
        if hp > 0 {
            if before < 2 && after >= 2 && posted["phase2"] == nil { posts.append(.phase2); posted["phase2"] = true }
            if before < 3 && after >= 3 && posted["phase3"] == nil { posts.append(.phase3); posted["phase3"] = true }
        }
        let killed = hp == 0
        if killed {
            out["defeated"] = true
            out["awake"] = false
            out["lastDefeatedCycle"] = s.countdownStart
            if posted["defeated"] == nil { posts.append(.defeated); posted["defeated"] = true }
        }
        out["posted"] = posted
        return .write(clean(out), posts: posts, killed: killed)
    }

    // MARK: Your own fight

    public enum Swing: String, Sendable { case attack, heavy, defend, gun }

    /// You, as your character: the saved run (or a fresh one with your saved
    /// gear), at full HP, against a local copy of the boss so enchantments,
    /// affinities and corruption work as in any fight.
    public struct Fight: Sendable {
        public var run: Run
        public var boss: Enemy
        public var potions = VoidReaper.potions
        public var struck = false

        public init(run: Run) {
            var r = run
            r.hp = r.maxHp
            r.inCombat = true
            r.defending = false
            r.frozen = false
            r.darkness = nil
            boss = Enemy(name: VoidReaper.name, icon: "🌑", hp: defaultHp, maxHp: defaultHp, atk: 18...32, gold: 0...0)
            boss.isBoss = true
            r.enemy = boss
            self.run = r
        }

        public var name: String { run.name }
        public var hp: Int { run.hp }
        public var maxHp: Int { run.maxHp }
        public var level: Int { run.level }
        public var dead: Bool { run.hp <= 0 }
        /// What your attacks carry: Physical, or your weapon's enchantment.
        public var attackType: DamageType { Enchantments.attackType(run) }
    }

    public struct Blow: Sendable {
        /// Taken from the shared HP; below zero heals it.
        public var damage = 0
        public var crit = false
        public var missed = false
        public var type = DamageType.physical
        public var log: [String] = []
    }

    /// Your strike: your real attack roll, crits, heavy and defend, your
    /// weapon's enchantments and damage type, against the Reaper's
    /// affinities (Holy ×1.75, Corruption heals it by half).
    public static func strike(_ f: inout Fight, _ swing: Swing, shared: State, gun: Gun? = nil,
                              dice: inout some Dice) -> Blow {
        var b = Blow()
        f.struck = true
        f.boss.hp = max(1, shared.currentHp)
        f.boss.maxHp = max(1, shared.totalHp)
        f.run.enemy = f.boss
        f.run.defending = swing == .defend
        var dmg: Int
        if swing == .gun, let g = gun {
            dmg = Prestige.hit(f.run, Guns.damage(g, atkBonus: f.run.atkBonus, dice: &dice))
            b.type = .physical
            b.log.append("\(g.icon) \(g.name) fires!")
        } else {
            let base = Combat.attackRoll(f.run, dice: &dice)
            switch swing {
            case .heavy:
                if f.run.weaponEffect != "weighted" && dice.chance(0.30) {
                    b.missed = true
                    b.log.append("Your heavy strike misses! The Reaper drifts aside.")
                    return b
                }
                dmg = jsRound(Double(base) * 1.7)
            case .defend:
                dmg = jsRound(Double(base) * 0.5)
            default:
                b.crit = dice.chance(0.10 + f.run.critBonus + (f.run.weaponEffect == "keen" ? 0.05 : 0))
                dmg = b.crit ? jsRound(Double(base) * Subclasses.critMultiplier(f.run)) : base
            }
            dmg = Combat.scaleDamage(f.run, dmg)
            dmg = Enchantments.beforeHit(&f.run, dmg, dice: &dice, log: &b.log)
            b.type = f.attackType
        }
        var boss = f.run.enemy ?? f.boss
        let before = boss.hp
        // Room to heal: the shared total caps it when the strike is written.
        let total = boss.maxHp
        boss.maxHp = Int.max / 4
        let dealt = DamageTypes.apply(dmg, b.type, enemy: &boss, run: &f.run, dice: &dice, log: &b.log)
        // Corruption heals it: the heal comes off the shared HP too.
        b.damage = dealt > 0 ? dealt : -(boss.hp - before)
        boss.hp = max(1, before - max(0, dealt))
        boss.maxHp = total
        f.run.enemy = boss
        if dealt > 0 { Enchantments.afterHit(&f.run, dealt, dice: &dice, log: &b.log) }
        f.boss = f.run.enemy ?? boss
        let word = b.type == .physical ? "" : " \(b.type.rawValue)"
        if dealt > 0 {
            switch swing {
            case .heavy: b.log.insert("💥 Heavy strike — \(dealt.formatted())\(word) damage!", at: 0)
            case .defend: b.log.insert("🛡 Defended and struck back — \(dealt.formatted())\(word) damage!", at: 0)
            case .gun: b.log.append("\(dealt.formatted()) damage!")
            case .attack: b.log.insert(b.crit ? "CRITICAL HIT! \(dealt.formatted())\(word) damage!" : "⚔ Attack — \(dealt.formatted())\(word) damage!", at: 0)
            }
        }
        return b
    }

    /// The Reaper's answer. It hits by your level (18–32 at level 1, about
    /// about five times that at level 50), harder in later phases, less through
    /// your defense (up to 60% blocked), and 35% of it when you defend.
    /// A stagger or slow from your weapon makes it lose the turn.
    public static func counter(_ f: inout Fight, phase: Int, dice: inout some Dice, log: inout [String]) -> Int {
        if f.boss.stunTurns > 0 {
            f.boss.stunTurns -= 1
            f.run.enemy = f.boss
            log.append("🌑 The Void Reaper reels and cannot strike.")
            return 0
        }
        var raw = Double(dice.roll(18...32)) * (1 + 0.08 * Double(max(0, f.run.level - 1)))
        if phase == 2 { raw *= 1.25 }
        if phase == 3 { raw *= 1.5 }
        var hit = jsRound(raw)
        let def = f.run.totalDef + ClassTraits.defense(f.run) + (f.run.defending ? 4 : 0)
        hit = max(1, hit - min(def, Int(Double(hit) * 0.60)))
        if f.run.defending { hit = max(1, jsRound(Double(hit) * 0.35)) }
        hit = Enchantments.incoming(&f.run, hit, log: &log)
        f.run.hp = max(0, f.run.hp - hit)
        Enchantments.afterHurt(&f.run, hit, log: &log)
        f.boss = f.run.enemy ?? f.boss
        log.append(f.run.defending ? "🛡 Defended — the Reaper hits you for \(hit). Your HP: \(f.run.hp)."
                                   : "The Void Reaper strikes — \(hit) damage! Your HP: \(f.run.hp).")
        return hit
    }

    /// vrHeal: 35% of your max HP, clears your Darkness, and the Reaper
    /// strikes while you drink.
    public static func heal(_ f: inout Fight, phase: Int, dice: inout some Dice) -> (healed: Int, log: [String])? {
        guard f.potions > 0 else { return nil }
        let h = jsRound(Double(f.run.maxHp) * 0.35)
        f.run.hp = min(f.run.maxHp, f.run.hp + h)
        f.potions -= 1
        _ = CorruptionDamage.clear(&f.run)
        f.run.defending = false
        var log = ["🧪 Potion used — +\(h) HP. Potions left: \(f.potions)."]
        _ = counter(&f, phase: phase, dice: &dice, log: &log)
        return (h, log)
    }
}

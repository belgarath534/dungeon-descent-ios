import Foundation

/// 12.4.1: Endless Descent, better.
///
/// - Your weapon's enchantments and damage type work here (Emberbrand burns,
///   Holy hurts undead, Bloodthirst heals), your armor's too, and Rubies drop.
/// - A stance: Aggressive, Balanced or Careful.
/// - Your champion opens every third fight with one of its class skills.
/// - A milestone chest every 50 floors: diamonds, Rubies and Descent Points.
/// - The away report says what happened: kills, bosses, levels, the best find.
///
/// Every new field on AFKRun is optional, so runs saved before 12.4.1 load.
extension AFKRun {
    public enum Stance: String, CaseIterable, Sendable {
        case aggressive, balanced, careful

        public var name: String { rawValue.capitalized }
        /// What it does, in a sentence (the picker and VoiceOver).
        public var summary: String {
            switch self {
            case .aggressive: return "Hit 25% harder and earn 20% more points, but take 20% more damage and drink potions late."
            case .balanced: return "No change."
            case .careful: return "Take 20% less damage and drink potions early, but hit 15% softer and earn 15% fewer points."
            }
        }
        var dealt: Double { self == .aggressive ? 1.25 : self == .careful ? 0.85 : 1 }
        var taken: Double { self == .aggressive ? 1.20 : self == .careful ? 0.80 : 1 }
        /// Drink a potion after a fight below this share of max HP.
        var potionAt: Double { self == .aggressive ? 0.20 : self == .careful ? 0.45 : 0.30 }
        /// Descent Points: risk earns more.
        var pointsMult: Double { self == .aggressive ? 1.20 : self == .careful ? 0.85 : 1 }
    }

    public var currentStance: Stance { Stance(rawValue: stance ?? "") ?? .balanced }

    func stancePoints(_ n: Int) -> Int { max(1, jsRound(Double(n) * currentStance.pointsMult * (pointsMult ?? 1))) }
    /// A line in the run's log from the app (12.4.2's Daily Deals).
    public mutating func addLine(_ text: String) { add(text, 0xffdd44) }
    func scaledPoints(_ n: Int) -> Int { max(1, jsRound(Double(n) * (pointsMult ?? 1))) }
    func scaledXP(_ n: Int) -> Int { max(1, jsRound(Double(n) * (xpMult ?? 1))) }

    public mutating func setStance(_ s: Stance) -> String {
        stance = s.rawValue
        add("🎯 Stance: \(s.name). \(s.summary)", 0xaaaaff)
        return "Stance set to \(s.name). \(s.summary)"
    }

    func enchanted(_ id: String) -> Bool { (weaponEnchants ?? []).contains(id) || (armorEnchants ?? []).contains(id) }

    /// Your attacks' damage type: the weapon's elemental enchantment, else Physical.
    public var attackType: DamageType {
        (weaponEnchants ?? []).lazy.compactMap { Enchantments.kind($0)?.type }.first ?? .physical
    }

    static let dungeon = "Endless Descent"

    static func foe(_ name: String, icon: String, hp: Int, atk: ClosedRange<Int>) -> Enemy {
        Enemy(name: name, icon: icon, hp: hp, maxHp: hp, atk: atk, gold: 0...0)
    }

    /// One of your hits: stance, damage type against this foe, and the weapon's
    /// enchantments. Returns the damage (below zero: the foe drank it in and
    /// heals) and whether the foe loses its next attack.
    mutating func hit(_ base: Int, foe: Enemy, eHp: Int, eMax: Int, dice: inout some Dice) -> (dmg: Int, stun: Bool) {
        var d = Double(base) * currentStance.dealt
        var stun = false
        let type = attackType
        let m = DamageTypes.multiplier(type, against: foe, dungeon: Self.dungeon)
        if m < 0 { return (-jsRound(d * -m), false) }
        d *= m
        if enchanted("executioner") && Double(eHp) <= Double(eMax) * 0.20 { d *= 2.5 }
        if enchanted("sundering") { d *= 1 + 0.06 * Double(min(5, sunder ?? 0)); sunder = min(5, (sunder ?? 0) + 1) }
        if enchanted("staggering-blow") && dice.chance(0.20) { d *= 1.25; stun = true }
        if enchanted("rimebite") && dice.chance(0.20) { stun = true }
        if enchanted("stormcall") && dice.chance(0.15) { d *= 1.5 }
        if enchanted("twinstrike") && dice.chance(0.15) { d *= 2 }
        if enchanted("emberbrand") && dice.chance(0.25) { d += Double(eMax) * 0.04 }
        // Venomkiss: its poison adds about what its stacks would over a fight.
        if enchanted("venomkiss") { d += 6 }
        let out = max(1, jsRound(d))
        if enchanted("bloodthirst") && hp < maxHp { hp = min(maxHp, hp + max(1, jsRound(Double(out) * 0.12))) }
        return (out, stun)
    }

    /// A hit on you: stance, then Briarguard's thorns (returned) and Second Wind.
    mutating func hurt(_ raw: Int) -> (taken: Int, thorns: Int) {
        let taken = max(raw > 0 ? 1 : 0, jsRound(Double(raw) * currentStance.taken))
        let thorns = enchanted("briarguard") && taken > 0 ? max(1, jsRound(Double(taken) * 0.20)) : 0
        return (taken, thorns)
    }

    /// Second Wind: once a fight, back to 30% more HP when you drop under 25%.
    mutating func secondWind(_ usedThisFight: inout Bool) {
        guard enchanted("second-wind"), !usedThisFight, hp > 0, Double(hp) < Double(maxHp) * 0.25 else { return }
        usedThisFight = true
        hp = min(maxHp, hp + jsRound(Double(maxHp) * 0.30))
        add("🌬️ Second Wind! You heal to \(hp) HP.", 0x88ffaa)
    }

    /// Every third fight opens with a class skill: its damage (by the game's
    /// skill table, typed by its name) and any healing. Nil on other fights.
    mutating func skillOpener(foe: Enemy, eMax: Int, dice: inout some Dice) -> (dmg: Int, line: String)? {
        fights = (fights ?? 0) + 1
        guard (fights ?? 0) % 3 == 0 else { return nil }
        let pool = skills.isEmpty ? Skills.all(for: cls).prefix(3).map(\.effect) : skills
        guard !pool.isEmpty else { return nil }
        let effect = pool[((fights ?? 0) / 3 - 1) % pool.count]
        guard let sk = Skills.skill(effect, cls: cls) else { return nil }
        let spec = SkillTable.spec(cls: Skills.owner(effect, cls: cls), effect: effect)
        var heal = spec.heal + jsRound(Double(maxHp) * spec.healMaxShare)
        var d = Double(atk) * max(spec.dmg, spec.dmg == 0 && spec.pctEnemyMax == 0 && spec.flat == 0 && heal == 0 ? 1.5 : 0) * Double(max(1, spec.hits))
        d += Double(eMax) * spec.pctEnemyMax + Double(spec.flat)
        var dmg = 0
        if d > 0 {
            let type = DamageTypes.of(skillName: sk.name, desc: sk.desc)
            let m = DamageTypes.multiplier(type, against: foe, dungeon: Self.dungeon)
            dmg = m < 0 ? 0 : max(1, jsRound(d * currentStance.dealt * m))
        }
        if spec.healShare > 0 { heal += jsRound(Double(dmg) * spec.healShare) }
        if heal > 0 { hp = min(maxHp, hp + heal) }
        let what = [dmg > 0 ? "\(dmg) damage" : nil, heal > 0 ? "+\(heal) HP" : nil].compactMap { $0 }.joined(separator: ", ")
        let line = "\(sk.icon) \(sk.name)! \(what.isEmpty ? "Your champion is ready." : what)"
        add(line, 0xffcc66)
        return (dmg, line)
    }

    /// Rubies: 3% an enemy, and every boss gives one, more the deeper it is.
    mutating func rubyDrop(boss: Bool, dice: inout some Dice, _ s: inout Step) {
        let n = boss ? 1 + depth / 100 : (dice.chance(0.03) ? 1 : 0)
        guard n > 0 else { return }
        rubiesFound = (rubiesFound ?? 0) + n
        s.rubies += n
        add("♦️ \(n == 1 ? "A Ruby" : "\(n) Rubies")!", 0xff5577)
        s.spoken.append("Found \(n == 1 ? "a Ruby" : "\(n) Rubies").")
        noteFind(n == 1 ? "a Ruby" : "\(n) Rubies", rank: boss ? 3 : 2)
    }

    /// The milestone chest, on reaching each 50th floor.
    mutating func milestoneChest(_ s: inout Step) {
        guard floor > 1, floor % 50 == 0, (chestFloor ?? 0) < floor else { return }
        chestFloor = floor
        let diamonds = 2 + depth / 50
        let rubies = 1 + depth / 100
        let pts = 100 + depth
        points += pts
        diamondsFound = (diamondsFound ?? 0) + diamonds
        rubiesFound = (rubiesFound ?? 0) + rubies
        chests = (chests ?? 0) + 1
        s.diamonds += diamonds
        s.rubies += rubies
        add("🎁 MILESTONE CHEST — floor \(floor)! +\(diamonds) diamonds, +\(rubies) Rub\(rubies == 1 ? "y" : "ies"), +\(pts) points.", 0xffdd44)
        s.spoken.append("Milestone chest on floor \(floor)! \(diamonds) diamonds, \(rubies) \(rubies == 1 ? "Ruby" : "Rubies") and \(pts) descent points.")
        s.alert = s.alert ?? "Milestone chest on floor \(floor)"
        noteFind("the floor \(floor) chest", rank: 5)
    }

    /// The best thing found this run, for the away report.
    mutating func noteFind(_ name: String, rank: Int) {
        guard rank >= (bestFindRank ?? 0) else { return }
        bestFind = name
        bestFindRank = rank
    }

    /// Ranks for the loot table, for "best find".
    static let lootRank: [String: Int] = ["elixir": 6, "void-blade": 5, "void-armor": 5, "void-shard": 4, "big-potion": 3,
                                          "sharp-edge": 3, "battle-scroll": 3, "descent-gem": 2, "heavy-stone": 2]

    /// Counts for the away report: a snapshot before, then `report(since:)`.
    public struct Tally: Sendable {
        let floor, level, points, kills, bosses, rubies, diamonds, chests: Int
        let best: String?
    }

    public var tally: Tally {
        Tally(floor: floor, level: level, points: points, kills: enemiesDefeated, bosses: bossesDefeated,
              rubies: rubiesFound ?? 0, diamonds: diamondsFound ?? 0, chests: chests ?? 0, best: bestFind)
    }

    /// "While you were away" in plain words.
    public func report(since t: Tally, fights: Int) -> String {
        var parts = ["While you were away: \(fights) fights, floor \(t.floor) to \(floor)."]
        let kills = enemiesDefeated - t.kills, bosses = bossesDefeated - t.bosses
        parts.append("\(kills) \(kills == 1 ? "enemy" : "enemies") defeated" + (bosses > 0 ? " and \(bosses) \(bosses == 1 ? "boss" : "bosses")." : "."))
        if level > t.level { parts.append("Level \(t.level) to \(level).") }
        parts.append("Plus \(points - t.points) descent points.")
        let r = (rubiesFound ?? 0) - t.rubies, dm = (diamondsFound ?? 0) - t.diamonds, c = (chests ?? 0) - t.chests
        if c > 0 { parts.append("\(c) milestone \(c == 1 ? "chest" : "chests") opened.") }
        if r > 0 || dm > 0 {
            parts.append([dm > 0 ? "\(dm) diamonds" : nil, r > 0 ? "\(r) \(r == 1 ? "Ruby" : "Rubies")" : nil].compactMap { $0 }.joined(separator: " and ") + " found.")
        }
        if let b = bestFind, b != t.best { parts.append("Best find: \(b).") }
        parts.append("HP \(hp) of \(maxHp).")
        return parts.joined(separator: " ")
    }

    // MARK: The Spire Beyond (12.4.1)

    /// How deep the run is, for its difficulty and rewards: the floor in
    /// Endless Descent; in the Spire Beyond, floors past the summit plus 40
    /// (it starts as hard as Endless floor 40, then harder still).
    public var depth: Int { beyond == true ? floor - Spire.top + 40 : floor }

    /// The Spire Beyond's enemies hit and last half again as much.
    static let beyondMult = 1.5

    /// The Spire's highest enemies, past the summit.
    static let beyondFoes: [Foe] = (Spire.tiers[3] + Spire.tiers[4]).map {
        Foe(name: "Beyond " + $0.name, icon: $0.icon, hp: $0.hp / 3, atk: max(1, $0.atk.lowerBound / 3)...max(1, $0.atk.upperBound / 3), special: nil)
    }

    /// Every 25th floor Beyond: an echo of one of the Spire's bosses, stronger each time.
    static func beyondBoss(_ depth: Int) -> Boss {
        let b = Spire.bosses[(depth / 25) % Spire.bosses.count]
        return Boss(name: "Echo of " + b.name.replacingOccurrences(of: "The ", with: "the "), icon: b.icon,
                    hpMult: 2.5 + Double(depth) / 200, atkMult: 1.7 + Double(depth) / 400, pts: 150,
                    color: 0xffcc66, msg: "Something from the Spire below followed you up.")
    }

    /// The best floor reached in the Spire Beyond ("dd_spire_beyond").
    public static func beyondBest(_ store: GameStore) -> Int {
        Int(store.getItem("dd_spire_beyond") ?? "") ?? Spire.top
    }

    public static func saveBeyondBest(_ floor: Int, _ store: GameStore) {
        store.setItem("dd_spire_beyond", String(max(beyondBest(store), floor)))
    }
}

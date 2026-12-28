import Foundation

/// What each race does in a run (the race cards at character creation and
/// the Help screen's Races list).
///
/// The web version applied about half of this. The stat lines (+STR, +AGI …)
/// on Human, Elf, Dwarf, Orc, Tiefling, Shade, Gnome and Merfolk never did
/// anything; nor did Golem at all, Halfling's dodge, Vampire's smaller HP,
/// Goblin's starting gold or Angel's heal on level up. Swift does what the
/// cards say. Each "+STAT" is one level point spent on that stat, "-STAT"
/// takes one away, and Human's "small bonus to every stat" is half a point
/// of each.
///
/// Race abilities follow the Class Traits setting, like the web version's;
/// the stat lines always apply.
public enum Races {
    /// Turns the race on for a new run. Returns lines for the run log.
    public static func start(_ run: inout Run, classTraits: Bool, wallet: Wallet) -> [String] {
        var notes: [String] = []
        switch run.race {
        case "Human":
            run.atkBonus += 1
            run.maxHp += 5; run.hp += 5
            run.defBonus += 1
            run.maxSp += 3; run.sp += 3
            run.critBonus += 0.015; run.fleeBonus += 0.025
            run.luckBonus += 0.05
        case "Elf": agility(&run); intelligence(&run)
        case "Dwarf": strength(&run); run.defBonus += 2
        case "Orc":
            strength(&run); strength(&run)
            // Never below zero defense: the penalty can't make hits land harder.
            run.defBonus -= min(2, max(0, run.totalDef))
        case "Tiefling": luck(&run); intelligence(&run)
        case "Shade": agility(&run); luck(&run)
        case "Gnome": luck(&run)
        case "Merfolk": agility(&run)
        case "Golem": run.defBonus += 5
        // 12.3: light, quick bird-folk; giant-folk of the mountains.
        case "Aarakocra":
            run.maxHp = max(1, jsRound(Double(run.maxHp) * 0.90)); run.hp = run.maxHp
        case "Goliath":
            run.maxHp = jsRound(Double(run.maxHp) * 1.15); run.hp = run.maxHp
        case "Jinn": intelligence(&run)
        // 12.9 races: the stat lines.
        case "Catfolk": agility(&run); agility(&run)
        case "Lizardfolk": run.defBonus += 3
        case "Centaur": run.fleeBonus += 0.10
        case "Fairy":
            intelligence(&run)
            run.maxHp = max(1, jsRound(Double(run.maxHp) * 0.85)); run.hp = run.maxHp
        case "Minotaur":
            strength(&run)
            run.maxHp = jsRound(Double(run.maxHp) * 1.10); run.hp = run.maxHp
        case "Goblin":
            run.gold += 30
            wallet.addGold(30)
            notes.append("👺 Goblin's purse: +30 gold.")
        default: break
        }
        guard classTraits else { return notes }
        run.raceTraits = true
        switch run.race {
        case "Vampire":
            run.maxHp = max(1, jsRound(Double(run.maxHp) * 0.80))
            run.hp = min(run.hp, run.maxHp)
        case "Angel":
            run.lives += 1
            run.maxLives += 1
        case "Demon": run.atkBonus += 2
        case "Gnome": run.maxSp += 10; run.sp += 10
        case "Fairy": run.maxSp += 5; run.sp += 5
        case "Merfolk" where run.dungeon == "The Sunken Archives":
            run.maxHp = jsRound(Double(run.maxHp) * 1.10)
            run.hp = run.maxHp
            run.atkBonus += 3
            notes.append("🌊 Merfolk in their element — +10% HP and +3 attack in the Sunken Archives!")
        default: break
        }
        return notes
    }

    static func strength(_ run: inout Run) { run.atkBonus += 2 }
    static func intelligence(_ run: inout Run) { run.maxSp += 5; run.sp += 5 }
    static func agility(_ run: inout Run) { run.fleeBonus += 0.05; run.critBonus += 0.03 }
    static func luck(_ run: inout Run) { run.luckBonus += 0.10 }

    /// The race's ability is on for this run.
    public static func trait(_ run: Run, _ race: String) -> Bool { run.raceTraits && run.race == race }

    /// Your hit after Dragonborn's burn (10%: +30% of the hit, so it grows
    /// with the floor as your hits do) and Demon's +15%.
    static func attack(_ run: Run, _ dmg: Int, dice: inout some Dice, log: inout [String]) -> Int {
        guard dmg > 0 else { return dmg }
        var d = dmg
        if trait(run, "Dragonborn") && dice.chance(0.10) {
            let burn = jsRound(Double(d) * 0.30)
            d += burn
            log.append("🔥 Dragon Blood ignites — +\(burn) burn damage!")
        }
        if trait(run, "Demon") { d = jsRound(Double(d) * 1.15) }
        // 12.9: a Centaur's charge, the first hit of a fight.
        if trait(run, "Centaur"), run.enemy?.hitsTaken == 0 {
            d = jsRound(Double(d) * 1.5)
            log.append("🐎 You charge! The first hit lands 50% harder.")
        }
        // 12.9: a Werewolf hunts best at night, and turns when cornered.
        if trait(run, "Werewolf") {
            if isNight() { d = jsRound(Double(d) * 1.2) }
            if run.maxHp > 0, run.hp * 10 <= run.maxHp * 3 {
                d = jsRound(Double(d) * 1.25)
                log.append("🐺 The beast takes over. Your claws tear 25% deeper.")
            }
        }
        return d
    }

    // MARK: 12.9 races

    /// The hour now, on the player's clock (a test can set it).
    nonisolated(unsafe) public static var hourNow: () -> Int = { Calendar.current.component(.hour, from: Date()) }
    /// Night for a Werewolf: 8 PM to 6 AM on your own clock.
    public static func isNight() -> Bool { let h = hourNow(); return h >= 20 || h < 6 }

    /// A Catfolk lands on their feet: once a floor, a deadly hit leaves them at 1 HP.
    @discardableResult
    static func nineLives(_ run: inout Run, log: inout [String]) -> Bool {
        guard run.hp <= 0, trait(run, "Catfolk"), run.catFloor != run.floor else { return false }
        run.catFloor = run.floor
        run.hp = 1
        log.append("🐈 Nine Lives! You twist in the air and land on your feet with 1 HP. (Once a floor.)")
        return true
    }

    /// A Minotaur never gets lost: at each floor they sense its rooms.
    public static func onFloor(_ run: Run) -> [String] {
        guard trait(run, "Minotaur") else { return [] }
        return [Professions.map(run).replacingOccurrences(of: "📜 Cartographer", with: "🐂 Labyrinth sense")]
    }

    /// Demons take 15% more.
    static func incoming(_ run: Run, _ taken: Int) -> Int {
        trait(run, "Demon") ? jsRound(Double(taken) * 1.15) : taken
    }

    /// Halflings slip 15% of attacks; a Jinn turns to smoke for 10% (15% in
    /// the windy Sky Ruins).
    static func dodges(_ run: Run, _ enemy: Enemy, dice: inout some Dice, log: inout [String]) -> Bool {
        if trait(run, "Jinn") {
            guard dice.chance(run.dungeon == "The Sky Ruins" ? 0.15 : 0.10) else { return false }
            log.append("💨 You turn to smoke, and \(enemy.name)'s attack passes through you!")
            return true
        }
        // 12.9: an Illusionist's Mirror Image takes the hit.
        if run.classTraits && run.cls == "Illusionist" && dice.chance(0.15) {
            log.append("🪞 \(enemy.name) strikes your mirror image. It shatters, and you're unharmed.")
            return true
        }
        // 12.9: a Fairy flits out of the way.
        if trait(run, "Fairy") {
            guard dice.chance(0.12) else { return false }
            log.append("🧚 You flit aside, and \(enemy.name)'s attack misses!")
            return true
        }
        guard trait(run, "Halfling"), dice.chance(0.15) else { return false }
        log.append("🧑‍🌾 Too quick to catch — you duck under \(enemy.name)'s attack!")
        return true
    }

    // MARK: 12.5: the Jinn, made of smokeless fire

    static let waterWords = ["eel", "siren", "kraken", "shark", "tide", "wave", "drown", "sea", "water", "coral",
                             "angler", "leviathan", "merrow", "jelly", "squid", "octo", "crab", "deep one", "naga", "hydra", "abyssal"]

    static func isWater(_ e: Enemy) -> Bool {
        let n = e.name.lowercased()
        return waterWords.contains { n.contains($0) }
    }

    /// The Jinn's own damage: fire and wind (storm) +20%, and +20% against frost enemies.
    static func jinnDealt(_ run: Run, _ dmg: Int, _ type: DamageType, against e: Enemy) -> Int {
        guard trait(run, "Jinn"), dmg > 0 else { return dmg }
        var m = 1.0
        if type == .fire || type == .storm { m *= 1.2 }
        if EnemyMoves.kind(e.name) == .frost { m *= 1.2 }
        return m == 1 ? dmg : jsRound(Double(dmg) * m)
    }

    /// Hits on a Jinn: 30% less from fire enemies, 15% more from water
    /// creatures and spirits.
    static func jinnTaken(_ run: Run, _ taken: Int, from e: Enemy) -> Int {
        guard trait(run, "Jinn") else { return taken }
        if EnemyMoves.kind(e.name) == .fire { return max(1, jsRound(Double(taken) * 0.70)) }
        if isWater(e) || EnemyMoves.kind(e.name) == .dead { return jsRound(Double(taken) * 1.15) }
        return taken
    }

    /// Golems can't be poisoned or frozen.
    public static func immune(_ run: Run) -> Bool { trait(run, "Golem") }

    /// Merfolk potions heal 20% more.
    static func potionHeal(_ run: Run, _ heal: Int) -> Int {
        let h = trait(run, "Merfolk") ? jsRound(Double(heal) * 1.20) : heal
        // 12.3: on Impossible potions heal half.
        return run.difficulty == .impossible ? jsRound(Double(h) / 2) : h
    }

    /// Gnome skills cost 2 SP less.
    static func skillCostCut(_ run: Run) -> Int { trait(run, "Gnome") ? 2 : 0 }

    /// Vampires drain 5 HP from every kill. Returns a note for the kill message.
    static func onKill(_ run: inout Run) -> String {
        // 12.9: a Lizardfolk's body knits itself back together.
        if trait(run, "Lizardfolk"), run.hp > 0, run.hp < run.maxHp {
            let h = min(3, run.maxHp - run.hp)
            run.hp += h
            return " 🦎 Your scales knit: +\(h) HP."
        }
        guard trait(run, "Vampire"), run.hp > 0, run.hp < run.maxHp else { return "" }
        let healed = min(5, run.maxHp - run.hp)
        run.hp += healed
        return " 🧛 You drain \(healed) HP."
    }

    /// Angels heal 15 HP for every level gained.
    static func onLevelUp(_ run: inout Run, levels: Int) {
        guard trait(run, "Angel"), levels > 0 else { return }
        run.hp = min(run.maxHp, run.hp + 15 * levels)
    }

    /// Dwarves pay 10% less in the shop.
    public static func shopPrice(_ price: Int, _ run: Run) -> Int {
        run.race == "Dwarf" ? max(1, jsRound(Double(price) * 0.90)) : price
    }
}

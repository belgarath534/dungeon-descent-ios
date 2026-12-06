import Foundation

/// 12.5: stronger bosses and enemies.
///
/// Bosses fight with a rotation: three moves picked for each boss, then a big
/// hit it warns you about one turn ahead. On the warning turn it gathers power
/// instead of attacking; defend on the next turn and you brace against most of it.
/// The boss uses a move every other turn, and every turn once it is below half health.
///
/// Normal enemies with no move of their own get one that fits them (fire,
/// frost, poison, the dead, beasts, or a fighter's guard break), used a
/// quarter of the time.
public enum EnemyMoves {
    // MARK: Bosses

    public enum BossMove: Int, CaseIterable, Sendable {
        case crushingBlow, rendingClaws, darkRally, mindSpike, flurry, warCry,
             stoneShield, summon, silence, plunder

        public var name: String {
            switch self {
            case .crushingBlow: return "Crushing Blow"
            case .rendingClaws: return "Toxic Claws"
            case .darkRally: return "Dark Rally"
            case .mindSpike: return "Mind Spike"
            case .flurry: return "Flurry"
            case .warCry: return "War Cry"
            case .stoneShield: return "Stone Shield"
            case .summon: return "Summon"
            case .silence: return "Silence"
            case .plunder: return "Plunder"
            }
        }
    }

    public static let bigHitNames = ["Cataclysm", "Doom Strike", "Annihilation", "Final Verdict"]
    /// The big hit: this many times a normal hit, or 1 times when you defend.
    public static let bigHitMultiplier = 2.2
    public static let normalMoveChance = 0.25

    /// A stable number from a name (String.hashValue changes every launch).
    static func seed(_ name: String) -> Int {
        name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    }

    /// Nightmare, Insane and Impossible bosses have a fourth move.
    public static func moveCount(_ d: GameData.Difficulty) -> Int {
        [.nightmare, .insane, .impossible].contains(d) ? 4 : 3
    }

    /// The boss's moves, always the same for the same boss.
    public static func bossMoves(_ name: String, count: Int = 3) -> [BossMove] {
        var pool = BossMove.allCases
        var s = seed(name)
        var out: [BossMove] = []
        for _ in 0..<count {
            let i = s % pool.count
            out.append(pool.remove(at: i))
            s = (s / 7) &+ 13
        }
        return out
    }

    public static func bigHitName(_ name: String) -> String {
        bigHitNames[seed(name) % bigHitNames.count]
    }

    /// Runs the boss's turn in its rotation. Returns true when it used a move
    /// this turn (so its old chance-based special doesn't roll as well).
    static func boss(_ run: inout Run, _ m: inout EnemyAbilities.Move, dice: inout some Dice, log: inout [String]) -> Bool {
        guard var e = run.enemy, e.isBoss else { return false }
        defer { run.enemy = e }
        let big = bigHitName(e.name)
        if e.windup == true {
            e.windup = nil
            if run.defending {
                log.append("🛡️ \(e.name) unleashes \(big)! You braced in time and weather most of it.")
            } else {
                m.multiplier *= bigHitMultiplier
                m.ignoreDefense = true
                log.append("💥 \(e.name) unleashes \(big)! It smashes through your guard.")
            }
            return true
        }
        // Its minion attacks alongside it.
        if let t = e.minionTurns, t > 0 {
            e.minionTurns = t - 1
            m.extra += max(2, e.currentAtk.upperBound / 3)
            log.append("Its minion attacks too.")
        }
        // Below 30% health, once: enraged for the rest of the fight.
        if e.enraged == nil && e.hp * 10 < e.maxHp * 3 {
            e.enraged = true
            let lo = jsRound(Double(e.atk.lowerBound) * 1.25), hi = jsRound(Double(e.atk.upperBound) * 1.25)
            e.atk = lo...max(lo, hi)
            log.append("😡 \(e.name) is enraged! Its attacks hit 25% harder for the rest of the fight.")
        }
        let desperate = e.hp * 2 < e.maxHp
        guard desperate || e.turnsTaken % 2 == 0 else { return false }
        let step = e.moveTurn ?? 0
        e.moveTurn = step + 1
        let moves = bossMoves(e.name, count: moveCount(run.difficulty))
        let cycle = moves.count + 1
        if step % cycle == moves.count {
            e.windup = true
            m.skipAttack = true
            log.append("⚠️ \(e.name) gathers its power for \(big). Defend next turn to brace against it!")
            return true
        }
        let move = moves[step % cycle]
        switch move {
        case .crushingBlow:
            m.ignoreDefense = true
            m.multiplier *= 1.2
            log.append("⚡ \(e.name) uses Crushing Blow! It ignores your defense.")
        case .rendingClaws:
            let bleed = max(4, jsRound(Double(run.maxHp) * 0.04))
            if run.debuffImmune || Races.immune(run) {
                log.append("⚡ \(e.name) uses Toxic Claws, but the poison can't touch you.")
            } else {
                run.poisonDamage = max(run.poisonDamage, bleed)
                run.poisonTurns = max(run.poisonTurns, 3)
                log.append("⚡ \(e.name) uses Toxic Claws! You are poisoned for \(bleed) a turn for 3 turns.")
            }
        case .darkRally:
            let heal = max(1, jsRound(Double(e.maxHp) * 0.06))
            e.hp = min(e.maxHp, e.hp + heal)
            log.append("⚡ \(e.name) uses Dark Rally and recovers \(heal) HP.")
        case .mindSpike:
            let drain = min(run.sp, 12)
            run.sp -= drain
            log.append("⚡ \(e.name) uses Mind Spike! You lose \(drain) SP.")
        case .flurry:
            m.extra += dice.roll(e.currentAtk)
            log.append("⚡ \(e.name) uses Flurry and strikes twice!")
        case .warCry:
            if (e.warCries ?? 0) < 2 {
                e.warCries = (e.warCries ?? 0) + 1
                let lo = jsRound(Double(e.atk.lowerBound) * 1.1), hi = jsRound(Double(e.atk.upperBound) * 1.1)
                e.atk = lo...max(lo, hi)
                log.append("⚡ \(e.name) lets out a War Cry! Its attacks grow stronger for the rest of the fight.")
            } else {
                m.multiplier *= 1.3
                log.append("⚡ \(e.name) roars and strikes harder!")
            }
        case .stoneShield:
            e.guardUp = true
            log.append("⚡ \(e.name) uses Stone Shield! It will block your next hit.")
        case .summon:
            e.minionTurns = 3
            log.append("⚡ \(e.name) uses Summon and calls a minion! It will attack alongside it for 3 turns.")
        case .silence:
            HollowAbyssal.set(&e, "silenced", 2)
            log.append("⚡ \(e.name) uses Silence! You can't use skills on your next turn.")
        case .plunder:
            let n = min(run.gold, max(10, run.gold / 20))
            run.gold -= n
            e.plundered = (e.plundered ?? 0) + n
            log.append(n > 0 ? "⚡ \(e.name) uses Plunder and steals \(n) gold! Defeat it to get it back."
                             : "⚡ \(e.name) tries to Plunder you, but your purse is empty.")
        }
        return true
    }

    // MARK: Normal enemies

    public enum Kind: String, CaseIterable, Sendable {
        case fire, frost, poison, dead, beast, fighter

        public var moveName: String {
            switch self {
            case .fire: return "Searing Strike"
            case .frost: return "Frostbite"
            case .poison: return "Venom Bite"
            case .dead: return "Soul Siphon"
            case .beast: return "Savage Blow"
            case .fighter: return "Guard Break"
            }
        }
    }

    static let words: [(Kind, [String])] = [
        (.fire, ["fire", "flame", "ember", "infernal", "lava", "magma", "ash", "burn", "imp", "hell", "inferno", "cinder", "scorch", "blaze", "pyre", "smoke", "salamander", "phoenix", "brimstone", "molten", "demon", "sun"]),
        (.frost, ["frost", "ice", "snow", "blizzard", "cold", "frozen", "glacier", "rime", "yeti", "winter", "hail", "chill", "tundra"]),
        (.poison, ["spider", "rat", "snake", "serpent", "toxic", "venom", "spore", "slime", "plague", "rot", "bog", "swamp", "scorpion", "fung", "mold", "moss", "leech", "eel", "jelly", "ooze", "blight", "thorn", "vine", "root", "beetle", "wasp", "centipede", "worm", "toad"]),
        (.dead, ["skeleton", "ghost", "wraith", "shade", "ghoul", "zombie", "lich", "specter", "spectre", "bone", "banshee", "phantom", "revenant", "soul", "spirit", "mummy", "crypt", "grave", "corpse", "undead", "shadow", "void", "echo", "hollow", "doll", "wisp", "haunt", "drowned"]),
        (.beast, ["wolf", "bear", "hound", "beast", "boar", "cat", "bat", "harpy", "griffin", "gryphon", "drake", "wyrm", "dragon", "troll", "ogre", "golem", "giant", "brute", "colossus", "crab", "shark", "kraken", "stalker", "lurker", "hydra", "horror", "behemoth", "gargoyle", "raven", "crow", "owl", "hawk", "eagle"]),
    ]

    public static func kind(_ name: String) -> Kind {
        let n = name.lowercased()
        for (k, ws) in words where ws.contains(where: { n.contains($0) }) { return k }
        return .fighter
    }

    /// Fields in the enemy tables that are only words, not moves the game plays.
    static let descriptive: Set<String> = [
        "isElite", "ability", "eliteAbility", "phaseMsg1", "phaseMsg4", "phase1Desc", "phase2Desc", "phase3Desc",
        "phase1Hp", "phase2Hp", "phase3Hp", "isMultiPhase", "fourPhase", "bossPower", "hiddenName",
    ]

    /// True for an enemy that has no move of its own.
    public static func needsMove(_ e: Enemy) -> Bool {
        guard !e.isBoss, GameContent.shared.enemySpecials[e.name] == nil else { return false }
        return e.mechanics.keys.allSatisfy { descriptive.contains($0) }
    }

    /// A normal enemy's move, a quarter of the time.
    static func normal(_ run: inout Run, _ m: inout EnemyAbilities.Move, dice: inout some Dice, log: inout [String]) -> Bool {
        guard let e = run.enemy, needsMove(e), dice.chance(normalMoveChance) else { return false }
        let k = kind(e.name)
        let dot = max(3, e.currentAtk.upperBound / 4)
        let immune = run.debuffImmune || Races.immune(run)
        switch k {
        case .fire:
            if immune {
                log.append("⚡ \(e.name) uses Searing Strike!")
            } else {
                run.poisonDamage = max(run.poisonDamage, dot)
                run.poisonTurns = max(run.poisonTurns, 2)
                log.append("⚡ \(e.name) uses Searing Strike! You burn for \(dot) a turn for 2 turns.")
            }
        case .frost:
            let drain = min(run.sp, 6)
            run.sp -= drain
            log.append("⚡ \(e.name) uses Frostbite! The cold steals \(drain) SP.")
        case .poison:
            if immune {
                log.append("⚡ \(e.name) uses Venom Bite!")
            } else {
                run.poisonDamage = max(run.poisonDamage, dot)
                run.poisonTurns = max(run.poisonTurns, 3)
                log.append("⚡ \(e.name) uses Venom Bite! You are poisoned for \(dot) a turn for 3 turns.")
            }
        case .dead:
            var en = e
            let heal = max(2, jsRound(Double(en.maxHp) * 0.08))
            en.hp = min(en.maxHp, en.hp + heal)
            run.enemy = en
            log.append("⚡ \(e.name) uses Soul Siphon and heals \(heal) HP.")
        case .beast:
            m.multiplier *= 1.5
            log.append("⚡ \(e.name) uses Savage Blow!")
        case .fighter:
            m.ignoreDefense = true
            log.append("⚡ \(e.name) uses Guard Break! It ignores your defense.")
        }
        return true
    }
}

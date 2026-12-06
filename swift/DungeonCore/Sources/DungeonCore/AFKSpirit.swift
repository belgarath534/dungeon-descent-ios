import Foundation

/// 12.5 (The Big Guy: "does the spirit I have equipped help in Endless
/// Descent?" It didn't): the character's spirit comes along on Endless
/// Descent and Spire Beyond runs, doing in the quick fights there what it
/// does in a dungeon. Shops, gold and traps don't exist down there, so the
/// spirits that work with those bring a few extra Descent Points instead.
extension AFKRun {
    /// One fight's spirit state.
    struct SpiritFight {
        var shield = 0
        var burn = 0
        var burnTurns = 0
        var guardUp = false
        var defBonus = 0
    }

    /// The spirit, once it's awake at this level (rare ones at level 5).
    public var spiritNow: Spirit? {
        guard let sp = Spirits.spirit(spirit), level >= sp.minLevel else { return nil }
        return sp
    }

    /// The opening line for the run's log.
    static func spiritLine(_ sp: Spirit) -> String {
        "\(sp.icon) \(sp.name) descends with you. \(sp.ability)"
    }

    /// At the start of a fight: shells, armor, burns and weakening.
    mutating func spiritStart(eHp: inout Int, eMax: Int, eAtk: inout ClosedRange<Int>) -> SpiritFight {
        var f = SpiritFight()
        guard let sp = spiritNow else { return f }
        func weaken(_ m: Double) {
            let lo = jsRound(Double(eAtk.lowerBound) * m), hi = jsRound(Double(eAtk.upperBound) * m)
            eAtk = lo...max(lo, hi)
        }
        switch sp.id {
        case "frost-sprite": weaken(0.90)
        case "stone-turtle": f.shield = 15
        case "inferno-hawk": f.burn = 8; f.burnTurns = 2
        case "crystal-serpent": f.burn = 8; f.burnTurns = 4
        case "ash-titan-spirit": f.burn = 8; f.burnTurns = 3
        case "glacial-wolf": f.defBonus = 4
        case "frost-sovereign-spirit": f.defBonus = 5
        case "shadow-stalker": weaken(0.80)
        case "grave-hound": weaken(0.85)
        case "medusa-spirit": f.guardUp = true
        case "birthday-spirit": eHp = max(1, eHp - max(1, jsRound(Double(eMax) * 0.10)))
        default: break
        }
        return f
    }

    /// After your hit, while the enemy stands: the spirit strikes, burns,
    /// stuns or drains. Returns the extra damage and whether it stunned.
    mutating func spiritAfterHit(_ pDmg: Int, eHp: inout Int, f: inout SpiritFight, dice: inout some Dice) -> (dmg: Int, stun: Bool) {
        guard let sp = spiritNow else { return (0, false) }
        var dmg = 0, stun = false
        if sp.strike > 0 { dmg += max(1, jsRound(Double(pDmg) * sp.strike)) }
        if f.burnTurns > 0 { dmg += f.burn; f.burnTurns -= 1 }
        if sp.id == "thunder-moth" && dice.chance(0.20) { stun = true }
        if sp.id == "glacial-wolf" && dice.chance(0.10) { stun = true }
        if sp.id == "void-wraith" && sp.strike > 0 { hp = min(maxHp, hp + 8) }
        eHp -= dmg
        totalDmgDealt += dmg
        return (dmg, stun)
    }

    /// When the enemy hits you: shells, Serpent Guard, armor and the Void
    /// Moth's wings.
    mutating func spiritGuard(_ eDmg: Int, f: inout SpiritFight, dice: inout some Dice) -> Int {
        guard eDmg > 0, let sp = spiritNow else { return eDmg }
        var d = eDmg
        if f.guardUp { f.guardUp = false; return 0 }
        if sp.id == "void-moth" && dice.chance(0.15) { return 0 }
        d = max(0, d - f.defBonus)
        if f.shield > 0 {
            let soak = min(f.shield, d)
            f.shield -= soak
            d -= soak
        }
        return d
    }

    /// A kill: healing spirits heal, gold and shop spirits bring points.
    /// Returns the extra Descent Points.
    mutating func spiritKill(dice: inout some Dice) -> Int {
        guard let sp = spiritNow else { return 0 }
        switch sp.id {
        case "ash-phoenix": hp = min(maxHp, hp + 12)
        case "death-knight-spirit": hp = min(maxHp, hp + 5)
        case "easter-bunny": if dice.chance(0.20) { hp = min(maxHp, hp + 10) }
        case "shadow-crow", "market-sprite": return 1
        case "the-lantern": return 2
        default: break
        }
        return 0
    }
}

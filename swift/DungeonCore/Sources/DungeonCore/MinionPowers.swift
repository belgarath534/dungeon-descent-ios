import Foundation

/// 12.9 (a player's review: "make it so that monsters can use their abilities
/// in combat when you capture them"): a captured minion keeps its special move
/// (the enemy's ENEMY_SPECIALS entry, found by its name, so minions captured
/// before 12.9 have theirs too) and uses it for you, turned around.
public enum MinionPowers {
    /// The chance each round that it uses its move instead of a plain attack.
    public static let chance = 0.30

    /// The move it has, if any.
    public static func special(_ m: Minion) -> EnemySpecial? {
        GameContent.shared.enemySpecials[m.name] ?? GameContent.shared.enemySpecials[DamageTypes.baseName(m.name)]
    }

    /// What the move does for you, for the minion's list ("Weakens the enemy").
    public static func describe(_ m: Minion) -> String? {
        guard let s = special(m) else { return nil }
        let what: String
        switch s.effect {
        case "ignore-def": what = "pierces armor for 1.5 times the damage"
        case "double-dmg": what = "hits for double damage"
        case "reduce-maxhp": what = "tears 10 percent off the enemy's max health"
        case "weaken": what = "weakens the enemy's attacks for the rest of the fight"
        case "sp-drain": what = "drains the enemy's energy and gives you 6 SP"
        case "freeze-player": what = "freezes the enemy so it loses its next attack"
        case "vanish": what = "strikes from the shadows for 1.75 times the damage"
        case "spawn": what = "calls a little helper for 5 extra damage"
        default: what = "uses its special move"
        }
        return "\(s.name): \(what)."
    }

    /// Uses the move: the damage it deals, with the move's other effects applied.
    static func use(_ s: EnemySpecial, _ m: Minion, _ base: Int, _ run: inout Run, _ e: inout Enemy, log: inout [String]) -> Int {
        var dmg = base
        var extra = ""
        switch s.effect {
        case "ignore-def": dmg = jsRound(Double(base) * 1.5)
        case "double-dmg": dmg = base * 2
        case "vanish": dmg = jsRound(Double(base) * 1.75)
        case "spawn": dmg = base + 5
        case "reduce-maxhp":
            let cut = max(1, e.maxHp / 10)
            e.maxHp = max(1, e.maxHp - cut)
            e.hp = min(e.hp, e.maxHp)
            extra = " \(e.name) loses \(cut) max HP."
        case "weaken":
            let lo = max(1, jsRound(Double(e.atk.lowerBound) * 0.85))
            e.atk = lo...max(lo, jsRound(Double(e.atk.upperBound) * 0.85))
            extra = " \(e.name)'s attacks weaken."
        case "sp-drain":
            let g = min(6, max(0, run.maxSp - run.sp))
            run.sp += g
            extra = g > 0 ? " You gain \(g) SP." : ""
        case "freeze-player":
            e.stunTurns = max(e.stunTurns, 1)
            extra = " \(e.name) is frozen and loses its next attack."
        default: break
        }
        log.append("👾 \(m.name) uses \(s.name)! \(dmg) damage.\(extra)")
        return dmg
    }
}

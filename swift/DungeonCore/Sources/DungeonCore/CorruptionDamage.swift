import Foundation

/// 12.4: Corruption as a weapon (docs/12.4-CORRUPTION.md sections 3 and 4).
/// Not Corruption Mode (Corruption.swift), the Shadow World's corruption or
/// the Whispering Forest's: this is the damage type.
///
/// Enemies: every Corruption hit fills a meter, 0 to 100. At 25 the enemy is
/// Unsettled (some attacks miss), at 50 Maddened (it hits itself or screams),
/// at 100 Consumed (it dies at once). Bosses can't be Consumed: at 100 they
/// lose 15% of their health, go Maddened for 3 turns, and the meter restarts.
///
/// You: each Corruption hit you deal adds Darkness (0 to 100, the whole run).
/// Darkness makes you hit harder and, past half, lose control now and then.
/// At 100 it breaks out and hurts you. Any potion clears it.
public enum CorruptionDamage {
    public static let unsettled = 25
    public static let maddened = 50
    public static let consumed = 100
    public static let bossMaddenedTurns = 3
    public static let bossBurst = 0.15

    /// How much a hit adds to the enemy's meter: a skill by its SP cost
    /// (15 to 35), an enchanted attack 10. Twice as much on the very weak.
    public static func gain(sp: Int?, veryWeak: Bool) -> Int {
        let base = sp.map { 15 + min(20, Int((Double($0) * 0.67).rounded())) } ?? 10
        return veryWeak ? base * 2 : base
    }

    public static func stage(_ meter: Int) -> String? {
        meter >= consumed ? "Consumed" : meter >= maddened ? "Maddened" : meter >= unsettled ? "Unsettled" : nil
    }

    /// After a Corruption hit of `dealt` lands on `e` (before its HP drops).
    static func onHit(_ run: inout Run, enemy e: inout Enemy, dealt: Int, sp: Int?, veryWeak: Bool, log: inout [String]) {
        guard dealt > 0, e.hp > 0 else { return }
        let before = e.corruptionMeter ?? 0
        let now = before + gain(sp: sp, veryWeak: veryWeak)
        e.corruptionMeter = now
        addDarkness(&run, 5, log: &log)
        if now >= consumed {
            if e.isBoss {
                let burst = max(1, jsRound(Double(e.maxHp) * bossBurst))
                e.hp = max(1, e.hp - burst)
                e.maddenedTurns = bossMaddenedTurns
                e.corruptionMeter = 0
                log.append("🌀 The corruption floods \(e.name)! It tears at itself for \(burst) corrupted damage and goes mad.")
            } else {
                let left = max(0, e.hp - dealt)
                e.hp = 0
                log.append("💀 The corruption consumes \(e.name). \(left) corrupted damage.")
                run.consumedKills = (run.consumedKills ?? 0) + 1
            }
        } else if before < maddened && now >= maddened {
            log.append("🌀 \(e.name) is Maddened. Corruption \(now).")
        } else if before < unsettled && now >= unsettled {
            log.append("🌑 \(e.name) is Unsettled. Corruption \(now).")
        }
    }

    /// The enemy's turn under corruption. True when it doesn't attack you.
    static func enemyActs(_ run: inout Run, dice: inout some Dice, log: inout [String]) -> Bool {
        guard var e = run.enemy, !e.isDead else { return false }
        let meter = e.corruptionMeter ?? 0
        let mad = meter >= maddened || (e.maddenedTurns ?? 0) > 0
        if let t = e.maddenedTurns, t > 0 { e.maddenedTurns = t - 1 }
        if mad {
            if dice.chance(0.25) {
                let selfHit = dice.roll(e.currentAtk)
                e.hp = max(0, e.hp - selfHit)
                run.enemy = e
                log.append("🌀 \(e.name) claws at itself in madness for \(selfHit)!")
                return true
            }
            if dice.chance(0.15) {
                run.enemy = e
                log.append("🌀 \(e.name) screams at something only it can see.")
                return true
            }
        } else if meter >= unsettled && dice.chance(0.20) {
            run.enemy = e
            log.append("🌑 \(e.name) flinches at a shadow and misses.")
            return true
        }
        run.enemy = e
        return false
    }

    // MARK: Darkness (you)

    public static func darkness(_ run: Run) -> Int { run.darkness ?? 0 }

    /// +10% damage at 25, +20% at 50, +30% at 75.
    public static func damageBonus(_ run: Run) -> Double {
        let d = darkness(run)
        return d >= 75 ? 1.3 : d >= 50 ? 1.2 : d >= 25 ? 1.1 : 1
    }

    /// Chance an attack of yours turns on you: 10% at 50, 20% at 75.
    public static func loseControlChance(_ run: Run) -> Double {
        let d = darkness(run)
        return d >= 75 ? 0.20 : d >= 50 ? 0.10 : 0
    }

    static func addDarkness(_ run: inout Run, _ n: Int, log: inout [String]) {
        let rate = Enchantments.darknessRate(run)
        let add = max(1, Int((Double(n) * rate).rounded()))
        let before = darkness(run)
        var now = min(100, before + add)
        if now >= 100 {
            let hurt = max(1, jsRound(Double(run.maxHp) * 0.25))
            run.hp = max(1, run.hp - hurt)
            now = 50
            run.darknessPeaks = (run.darknessPeaks ?? 0) + 1
            log.append("🌑 The darkness breaks out of you! You take \(hurt) damage. Darkness falls back to 50.")
        } else {
            for (mark, line) in [(25, "You feel the darkness in you. You hit harder."),
                                 (50, "The darkness is strong now. You hit much harder, but it pulls at your hands."),
                                 (75, "The darkness is almost all of you. Drink a potion to clear it.")] where before < mark && now >= mark {
                log.append("🌑 Darkness \(mark). \(line)")
            }
        }
        run.darkness = now
        run.peakDarkness = max(run.peakDarkness ?? 0, now)
    }

    /// Before your hit: the darkness may turn it on you (5% of your max HP).
    /// Never below 1 HP.
    static func loseControl(_ run: inout Run, dice: inout some Dice, log: inout [String]) {
        let p = loseControlChance(run)
        guard p > 0, dice.chance(p) else { return }
        let hurt = max(1, jsRound(Double(run.maxHp) * 0.05))
        run.hp = max(1, run.hp - hurt)
        log.append("🌑 You lose control for a moment. The darkness bites you for \(hurt).")
    }

    /// Any potion: "The potion burns the darkness out of you."
    static func clear(_ run: inout Run) -> String? {
        guard darkness(run) > 0 else { return nil }
        run.darkness = 0
        return "The potion burns the darkness out of you. Your mind is clear."
    }
}

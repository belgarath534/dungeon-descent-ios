import Foundation

/// 12.4.1: what makes Impossible impossible, beyond its numbers (GameData's
/// enemyDamageMultiplier 2.2, SkyRuins.impossibleHp 2.2, Combat's 60% hit
/// cap, BossPower's 10% boss hits):
/// - one life and no revives at all (Progression.handleDeath, Combat),
/// - no healing potions in a fight (drink between fights; antidotes still work),
/// - no merchant on the stairs of floors 4 to 6 (the app's floor change).
public enum Impossible {
    public static let potionMessage = "Impossible: no potions in a fight. Drink between fights."
    public static let noMerchantFloors = 4...6

    static func isHealing(_ i: Item) -> Bool {
        (i.type == "potion" && ((i.heal ?? 0) > 0 || (i.healPct ?? 0) > 0)) || i.type == "elixir" || i.type == "heal"
    }

    public static func blocksPotion(_ run: Run, _ item: Item) -> Bool {
        run.difficulty == .impossible && run.inCombat && isHealing(item)
    }

    /// No merchant on the stairs of this floor.
    public static func noMerchant(_ run: Run, floor: Int) -> Bool {
        run.difficulty == .impossible && noMerchantFloors.contains(floor)
    }
}

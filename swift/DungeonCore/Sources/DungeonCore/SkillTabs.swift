import Foundation

/// 12.5: tabs for the Skill Book and the fight's skill buttons (The Big Guy:
/// with 25 skills a class, the list was long to scroll through).
public enum SkillTabs {
    public enum Tab: String, CaseIterable, Sendable {
        case attack, healing, defense, buffs

        public var name: String {
            switch self {
            case .attack: return "Attack"
            case .healing: return "Healing"
            case .defense: return "Defense"
            case .buffs: return "Buffs"
            }
        }
        public var icon: String {
            switch self {
            case .attack: return "⚔️"
            case .healing: return "💚"
            case .defense: return "🛡️"
            case .buffs: return "✨"
            }
        }
    }

    /// Skills whose rule is written by hand, by what they mostly do.
    static let specialTabs: [String: Tab] = [
        "battlecry": .buffs, "lethal-tempo": .buffs, "archangel": .buffs, "lich-form": .buffs,
        "blood-frenzy": .buffs, "berserker-god": .buffs, "epic-tale": .buffs, "transmute": .buffs,
        "philosopher-stone": .buffs, "avatar-nature": .buffs, "colossus": .buffs, "rewind": .healing,
        "rewrite": .buffs, "spell-echo": .buffs, "spell-steal": .buffs, "life-tap": .healing, "vein-tap": .healing,
    ]

    /// Which tab a skill belongs on: anything that deals damage is an attack;
    /// then healing (HP or SP back), then defense (shields, dodges, weakening
    /// the enemy), and the rest are buffs.
    public static func tab(_ effect: String, cls: String) -> Tab {
        let s = SkillTable.spec(cls: Skills.owner(effect, cls: cls), effect: effect)
        if let sp = s.special { return specialTabs[sp] ?? .attack }
        if s.dmg > 0 || s.pctEnemyMax > 0 || s.pctEnemyHp > 0 || s.pctEnemyMissing > 0 || s.flat > 0
            || s.dot > 0 || s.killBelow > 0 || s.decay > 0 { return .attack }
        if s.heal > 0 || s.healMaxShare > 0 || s.regen > 0 || s.sp > 0 || s.fillsSP { return .healing }
        if s.shield > 0 || s.dodges > 0 || s.reduce > 0 || s.cap > 0 || s.softenHits > 0 || s.weaken < 1
            || s.weakenFlat > 0 || s.thorns > 0 || s.retaliate > 0 || s.stun > 0 || s.confuse > 0
            || s.enemyMiss > 0 || s.unstoppable > 0 || s.grantsResurrection || s.escapes
            || s.grantsDebuffImmunity || s.shrinkEnemy > 0 { return .defense }
        return .buffs
    }

    /// The tabs these skills fill, in order.
    public static func present(_ effects: [String], cls: String) -> [Tab] {
        let have = Set(effects.map { tab($0, cls: cls) })
        return Tab.allCases.filter { have.contains($0) }
    }
}

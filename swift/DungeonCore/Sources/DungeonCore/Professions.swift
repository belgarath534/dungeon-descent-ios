import Foundation

/// Profession bonuses that start with the run (initDungeon) or come into
/// play later. The web version gave the Tinkerer's two potions and
/// Street Rat's Smoke Bomb at the start, but never applied the Tinkerer's
/// cheaper skills' second half or the Warden's debuff immunity; Swift does.
public enum Professions {
    /// The start of a run, after the saved items are loaded into the bag.
    public static func start(_ run: inout Run, prof: String) -> [String] {
        switch prof {
        case "Street Rat":
            run.fleeBonus += 0.20
            if !run.unlockedSkills.contains("smoke-bomb") { run.unlockedSkills.append("smoke-bomb") }
            return ["🐀 Street Rat — Smoke Bomb learned, and +20% flee chance."]
        case "Tinkerer":
            for _ in 0..<2 { run.inventory.append(Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40)) }
            return ["🔧 Tinkerer — 2 Health Potions packed, and skills cost 2 less SP."]
        default:
            return []
        }
    }

    /// Tinkerer: every skill costs 2 less SP.
    static func skillCostCut(_ run: Run) -> Int { run.prof == "Tinkerer" ? 2 : 0 }

    /// Warden: the first debuff each floor slides off. True when it does.
    static func wardenBlocks(_ run: inout Run, log: inout [String]) -> Bool {
        guard run.prof == "Warden", run.wardenFloor != run.floor else { return false }
        run.wardenFloor = run.floor
        log.append("🛡 Warden — you shrug off the effect. (Once a floor.)")
        return true
    }

    // MARK: 12.9 professions

    /// The Sailor's waters.
    public static let sailorWaters: Set<String> = ["The Sunken Archives", "The Abyssal Deep"]
    /// Rooms the Hunter Mode's hunter starts farther away for a Hunter.
    public static let hunterHeadStart = 3

    /// Songweaver: a song after every win, 5 HP back.
    static func afterWin(_ run: inout Run) -> String {
        guard run.prof == "Songweaver", run.hp > 0, run.hp < run.maxHp else { return "" }
        let h = min(5, run.maxHp - run.hp)
        run.hp += h
        return " 🎵 Your victory song heals \(h) HP."
    }

    /// An enemy a Hunter knows: beasts (wolves, spiders, bears…).
    public static func isBeast(_ e: Enemy) -> Bool {
        let name = DamageTypes.baseName(e.name)
        if DamageTypes.creatureTypes[name] == "beast" { return true }
        return DamageTypes.matches(DamageTypes.words(name), ["wolf", "spider", "rat", "bat", "boar", "bear", "beast", "hound", "serpent", "snake", "swarm", "crawler", "scorpion", "beetle", "worm"])
    }

    /// Hunter: +20% against beasts. Enchanter: +10% with an enchanted weapon.
    static func dealt(_ run: Run, _ d: Int, against e: Enemy) -> Int {
        switch run.prof {
        case "Hunter" where isBeast(e): return jsRound(Double(d) * 1.2)
        case "Enchanter" where !(run.equippedWeapon.map(Enchantments.list) ?? []).isEmpty: return jsRound(Double(d) * 1.1)
        default: return d
        }
    }

    /// A new floor: the Moonbrewer's potion, the Enchanter's tome, the Cartographer's map.
    public static func onFloor(_ run: inout Run) -> [String] {
        // 12.9: a Minotaur's labyrinth sense (not twice for a Minotaur Cartographer).
        let sense = run.prof == "Cartographer" ? [] : Races.onFloor(run)
        return sense + profession(&run)
    }

    static func profession(_ run: inout Run) -> [String] {
        switch run.prof {
        case "Moonbrewer":
            run.inventory.append(Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40))
            return ["🌙 Moonbrewer — under a sliver of moonlight, you brew a Health Potion for this floor."]
        case "Enchanter" where run.floor % 3 == 0:
            run.inventory.append(Enchantments.tome)
            return ["🔮 Enchanter — an Enchanted Tome takes shape in your hands. Take it to the Sanctum."]
        case "Cartographer":
            return [map(run)]
        default:
            return []
        }
    }

    /// "This floor has 6 rooms: a merchant, a treasure room and 4 others."
    public static func map(_ run: Run) -> String {
        let n = max(1, run.floorRoomsNeeded)
        let special = run.roomPlan.filter { $0 != "normal" }
        var counts: [(String, Int)] = []
        for t in special { if let i = counts.firstIndex(where: { $0.0 == t }) { counts[i].1 += 1 } else { counts.append((t, 1)) } }
        func name(_ t: String, _ c: Int) -> String {
            let base: String
            switch t {
            case "merchant": base = "merchant"
            case "treasure": base = "treasure room"
            case "rest": base = "rest room"
            case "shrine": base = "shrine"
            case "library": base = "library"
            default: base = t.replacingOccurrences(of: "-", with: " ") + " room"
            }
            return c == 1 ? "a \(base)" : "\(c) \(base)s"
        }
        let parts = counts.map { name($0.0, $0.1) }
        let rest = max(0, n - special.count)
        var line = "📜 Cartographer — this floor has \(n) room\(n == 1 ? "" : "s")"
        if parts.isEmpty { return line + "." }
        line += ": " + parts.joined(separator: ", ")
        if rest > 0 { line += ", and \(rest) other\(rest == 1 ? "" : "s")" }
        return line + "."
    }
}

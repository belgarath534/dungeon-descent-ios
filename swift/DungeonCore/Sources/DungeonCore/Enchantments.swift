import Foundation

/// 12.4: enchantments on weapons and armor, put on at the Enchanter's
/// Sanctum (docs/12.4-CORRUPTION.md section 5). An item keeps its
/// enchantments in extra["enchants"] (their ids), so they travel with it
/// everywhere items already go: the bag, the global inventory, saves.
public enum Enchantments {
    public enum Slot: String, Sendable { case weapon, armor }
    public enum Currency: String, Sendable { case gold, diamonds, rubies }

    public struct Kind: Equatable, Sendable {
        public let id: String
        public let name: String
        public let icon: String
        public let slot: Slot
        public let desc: String
        public let cost: Int
        public let currency: Currency
        /// Elemental weapon enchantments change your attacks' damage type.
        public let type: DamageType?
        /// Warding: the type it protects you from.
        public let wards: DamageType?

        public var price: String {
            switch currency {
            case .gold: return "\(cost) gold"
            case .diamonds: return "\(cost) diamonds"
            case .rubies: return "\(cost) Rubies"
            }
        }
    }

    static func k(_ id: String, _ name: String, _ icon: String, _ slot: Slot, _ desc: String, _ cost: Int, _ cur: Currency,
                  type: DamageType? = nil, wards: DamageType? = nil) -> Kind {
        Kind(id: id, name: name, icon: icon, slot: slot, desc: desc, cost: cost, currency: cur, type: type, wards: wards)
    }

    public static let all: [Kind] = [
        k("staggering-blow", "Staggering Blow", "💫", .weapon, "20% chance the enemy reels: it loses its next attack and takes 25% extra impact damage.", 1500, .gold),
        k("emberbrand", "Emberbrand", "🔥", .weapon, "Your attacks become Fire. 25% chance to set the enemy burning for 3 turns.", 2000, .gold, type: .fire),
        k("rimebite", "Rimebite", "❄️", .weapon, "Your attacks become Ice. 20% chance to slow the enemy so it skips a turn.", 2000, .gold, type: .ice),
        k("stormcall", "Stormcall", "⚡", .weapon, "Your attacks become Storm. 15% chance a bolt jumps for 50% more damage.", 2000, .gold, type: .storm),
        k("venomkiss", "Venomkiss", "☠️", .weapon, "Your attacks become Poison. Each hit adds poison that hurts the enemy every turn, stacking up to 5.", 2000, .gold, type: .poison),
        k("hallowed", "Hallowed", "✨", .weapon, "Your attacks become Holy. Deadly against the undead, spirits and demons.", 12, .diamonds, type: .holy),
        k("bloodthirst", "Bloodthirst", "🩸", .weapon, "Heals you for 12% of the damage you deal.", 15, .diamonds),
        k("sundering", "Sundering", "🪓", .weapon, "Each hit makes the enemy take 6% more damage, up to 30%.", 18, .diamonds),
        k("twinstrike", "Twinstrike", "⚔️", .weapon, "15% chance to strike twice.", 20, .diamonds),
        k("executioner", "Executioner", "🪦", .weapon, "Two and a half times the damage to enemies below 20% of their health.", 8, .rubies),
        k("corrupting", "Corrupting", "🌑", .weapon, "Your attacks become Corruption: each hit fills the enemy's corruption meter, and builds your Darkness.", 12, .rubies, type: .corruption),
        k("briarguard", "Briarguard", "🌿", .armor, "Enemies who hit you take 20% of the damage back.", 1800, .gold),
        k("warding-fire", "Warding (Fire)", "🛡️", .armor, "Fire creatures' attacks hurt you 50% less.", 2200, .gold, wards: .fire),
        k("warding-ice", "Warding (Ice)", "🛡️", .armor, "Ice creatures' attacks hurt you 50% less.", 2200, .gold, wards: .ice),
        k("warding-storm", "Warding (Storm)", "🛡️", .armor, "Storm creatures' attacks hurt you 50% less.", 2200, .gold, wards: .storm),
        k("warding-poison", "Warding (Poison)", "🛡️", .armor, "Poisonous creatures' attacks hurt you 50% less.", 2200, .gold, wards: .poison),
        k("warding-corruption", "Warding (Corruption)", "🛡️", .armor, "Void creatures' attacks hurt you 50% less.", 2200, .gold, wards: .corruption),
        k("second-wind", "Second Wind", "🌬️", .armor, "Once a fight, when you drop below 25% health, you heal 30%.", 15, .diamonds),
        k("clearmind", "Clearmind", "🧘", .armor, "Your Darkness builds half as fast.", 6, .rubies),
    ]

    public static func kind(_ id: String) -> Kind? { all.first { $0.id == id } }

    /// Removing an enchantment (nothing back), so trying things is cheap.
    public static let removeCost = 300

    // MARK: Items

    public static func list(_ item: Item) -> [String] {
        guard case .array(let a)? = item.extra["enchants"] else { return [] }
        return a.compactMap { if case .string(let s) = $0 { return s }; return nil }
    }

    static func set(_ item: inout Item, _ ids: [String]) {
        item.extra["enchants"] = ids.isEmpty ? nil : .array(ids.map { .string($0) })
    }

    /// Slots by rarity: Common and Uncommon 1, Rare and Epic 2, Legendary and Mythic 3.
    public static func slots(_ item: Item) -> Int {
        let r = Blacksmith.rarityIndex(item)
        return r >= 4 ? 3 : r >= 2 ? 2 : 1
    }

    static func slot(of item: Item) -> Slot? { item.isWeapon ? .weapon : item.isArmor ? .armor : nil }

    /// What can still go on this item.
    public static func available(for item: Item) -> [Kind] {
        guard let s = slot(of: item) else { return [] }
        let have = list(item)
        var out = all.filter { $0.slot == s && !have.contains($0.id) }
        // One damage type per weapon.
        if have.contains(where: { kind($0)?.type != nil }) { out.removeAll { $0.type != nil } }
        return out
    }

    public enum Outcome: Equatable, Sendable {
        case done(String)
        case refused(String)
        public var message: String { switch self { case .done(let m), .refused(let m): return m } }
        public var ok: Bool { if case .done = self { return true }; return false }
    }

    static func balance(_ c: Currency, _ wallet: Wallet) -> Int {
        switch c { case .gold: return wallet.gold; case .diamonds: return wallet.diamonds; case .rubies: return wallet.rubies }
    }

    static func spend(_ c: Currency, _ n: Int, _ wallet: Wallet) -> Bool {
        switch c {
        case .gold: return wallet.spendGold(n)
        case .diamonds: return wallet.spendDiamonds(n)
        case .rubies: return wallet.spendRubies(n)
        }
    }

    /// Puts an enchantment on an item, paying for it (or with an Enchanted Tome).
    public static func enchant(_ item: inout Item, _ id: String, wallet: Wallet, free: Bool = false) -> Outcome {
        guard let k = kind(id), slot(of: item) == k.slot else { return .refused("That enchantment doesn't go on \(item.name).") }
        let have = list(item)
        if have.contains(id) { return .refused("\(item.name) already has \(k.name).") }
        if have.count >= slots(item) {
            return .refused("\(item.name) has no free enchantment slot. Remove one first, or find a rarer item.")
        }
        if k.type != nil, have.contains(where: { kind($0)?.type != nil }) {
            return .refused("\(item.name) already has a damage type. Remove it first.")
        }
        if !free {
            guard balance(k.currency, wallet) >= k.cost else {
                return .refused("\(k.name) costs \(k.price). You have \(balance(k.currency, wallet)).")
            }
            _ = spend(k.currency, k.cost, wallet)
        }
        set(&item, have + [id])
        return .done("\(k.icon) \(item.name) is enchanted with \(k.name). \(k.desc)")
    }

    public static func remove(_ item: inout Item, _ id: String, wallet: Wallet) -> Outcome {
        guard list(item).contains(id), let k = kind(id) else { return .refused("\(item.name) doesn't have that enchantment.") }
        guard wallet.spendGold(removeCost) else { return .refused("Removing an enchantment costs \(removeCost) gold.") }
        set(&item, list(item).filter { $0 != id })
        return .done("\(k.name) fades from \(item.name).")
    }

    /// How an item's enchantments read ("Enchanted: Emberbrand, Twinstrike").
    public static func describe(_ item: Item) -> String? {
        let names = list(item).compactMap { kind($0).map { "\($0.icon) \($0.name)" } }
        return names.isEmpty ? nil : "Enchanted: " + names.joined(separator: ", ")
    }

    // MARK: In a fight

    static func has(_ run: Run, _ id: String) -> Bool {
        (run.equippedWeapon.map { list($0).contains(id) } ?? false) || (run.equippedArmor.map { list($0).contains(id) } ?? false)
    }

    /// The type your basic and heavy attacks deal.
    public static func attackType(_ run: Run) -> DamageType {
        guard let w = run.equippedWeapon else { return .physical }
        return list(w).compactMap { kind($0)?.type }.first ?? .physical
    }

    /// How fast Darkness builds (Clearmind halves it).
    public static func darknessRate(_ run: Run) -> Double { has(run, "clearmind") ? 0.5 : 1 }

    /// Your attack, before it lands: Executioner, Sundering, Staggering Blow,
    /// Stormcall and Twinstrike.
    static func beforeHit(_ run: inout Run, _ dmg: Int, dice: inout some Dice, log: inout [String]) -> Int {
        guard dmg > 0, var e = run.enemy, run.equippedWeapon != nil else { return dmg }
        var d = Double(dmg)
        if has(run, "executioner"), e.hp > 0, Double(e.hp) <= Double(e.maxHp) * 0.20 {
            d *= 2.5
            log.append("🪦 Executioner! The blow falls with the weight of a sentence.")
        }
        if has(run, "sundering") {
            let stacks = min(5, (run.fight.sunderStacks ?? 0))
            if stacks > 0 { d *= 1 + 0.06 * Double(stacks) }
            run.fight.sunderStacks = min(5, stacks + 1)
        }
        if has(run, "staggering-blow"), dice.chance(0.20) {
            d *= 1.25
            e.stunTurns = max(e.stunTurns, 1)
            run.enemy = e
            log.append("💫 Staggering Blow! \(e.name) reels and loses its next attack.")
        }
        if has(run, "stormcall"), dice.chance(0.15) {
            d *= 1.5
            log.append("⚡ Stormcall: a bolt jumps from your weapon!")
        }
        if has(run, "twinstrike"), dice.chance(0.15) {
            d *= 2
            log.append("⚔️ Twinstrike! You strike twice.")
        }
        return jsRound(d)
    }

    /// After your attack lands: Bloodthirst, Emberbrand, Rimebite, Venomkiss.
    static func afterHit(_ run: inout Run, _ dealt: Int, dice: inout some Dice, log: inout [String]) {
        guard dealt > 0, run.equippedWeapon != nil else { return }
        if has(run, "bloodthirst"), run.hp < run.maxHp {
            let heal = max(1, jsRound(Double(dealt) * 0.12))
            run.hp = min(run.maxHp, run.hp + heal)
            log.append("🩸 Bloodthirst: you heal \(heal) HP.")
        }
        guard var e = run.enemy, !e.isDead else { return }
        if has(run, "emberbrand"), dice.chance(0.25) {
            e.dotDamage = max(e.dotDamage, max(1, jsRound(Double(e.maxHp) * 0.04)))
            e.dotTurns = max(e.dotTurns, 3)
            log.append("🔥 \(e.name) catches fire!")
        }
        if has(run, "rimebite"), dice.chance(0.20) {
            e.stunTurns = max(e.stunTurns, 1)
            log.append("❄️ Rimebite: \(e.name) slows in the frost and skips its next turn.")
        }
        if has(run, "venomkiss") {
            e.dotDamage = min(10, e.dotDamage + 2)
            e.dotTurns = max(e.dotTurns, 3)
        }
        run.enemy = e
    }

    /// The type an enemy's attacks carry: what it's immune to or drinks in
    /// (a fire creature burns, a void thing corrupts). Nil: plain blows.
    public static func attackElement(_ e: Enemy, dungeon: String) -> DamageType? {
        let a = DamageTypes.affinities(e, dungeon: dungeon)
        return DamageType.allCases.first { t in t != .physical && (a[t] ?? 1) <= 0 }
    }

    /// A hit on you: Warding against its type.
    static func incoming(_ run: inout Run, _ taken: Int, log: inout [String]) -> Int {
        guard taken > 0, let e = run.enemy, let armor = run.equippedArmor,
              let el = attackElement(e, dungeon: run.dungeon),
              list(armor).contains(where: { kind($0)?.wards == el }) else { return taken }
        let less = max(1, jsRound(Double(taken) * 0.5))
        log.append("🛡️ Your warding turns aside the \(el.rawValue).")
        return less
    }

    /// After you're hit: Briarguard and Second Wind.
    static func afterHurt(_ run: inout Run, _ taken: Int, log: inout [String]) {
        guard taken > 0, run.equippedArmor != nil else { return }
        if has(run, "briarguard"), var e = run.enemy, !e.isDead {
            let back = max(1, jsRound(Double(taken) * 0.20))
            e.hp = max(0, e.hp - back)
            run.enemy = e
            log.append("🌿 Briarguard: thorns tear \(e.name) for \(back).")
        }
        if has(run, "second-wind"), run.hp > 0, run.fight.secondWindUsed != true,
           Double(run.hp) < Double(run.maxHp) * 0.25 {
            run.fight.secondWindUsed = true
            let heal = jsRound(Double(run.maxHp) * 0.30)
            run.hp = min(run.maxHp, run.hp + heal)
            log.append("🌬️ Second Wind! You find your breath and heal \(heal) HP.")
        }
    }

    // MARK: Rubies and Enchanted Tomes

    /// Rubies from a boss, by difficulty.
    public static func bossRubies(_ d: GameData.Difficulty) -> Int {
        switch d {
        case .wanderer, .ironblood, .endless: return 1
        case .condemned, .forsaken: return 2
        case .nightmare, .insane: return 3
        case .impossible: return 5
        }
    }

    public static let tome = Item(name: "Enchanted Tome", icon: "📕", type: "enchanted-tome",
                                  desc: "A free enchantment of a random kind. Take it to the Enchanter's Sanctum.")

    /// A kill's Rubies (bosses always, elites 15%, others 3%) and, now and
    /// then, an Enchanted Tome (elites 5%, bosses 20%) into your bag.
    static func onKill(_ run: inout Run, _ e: Enemy, dice: inout some Dice, log: inout [String]) -> Int {
        var rubies = 0
        if e.isBoss { rubies = bossRubies(run.difficulty) }
        else if e.isElite { rubies = dice.chance(0.15) ? 1 : 0 }
        else { rubies = dice.chance(run.has("cu-ruby-hunter") ? 0.05 : 0.03) ? 1 : 0 }
        if rubies > 0 {
            run.rubiesFound = (run.rubiesFound ?? 0) + rubies
            log.append("♦️ \(rubies == 1 ? "A Ruby" : "\(rubies) Rubies") glint where \(e.name) fell.")
        }
        let tomes = run.has("cu-tome-finder") ? 2.0 : 1.0
        if (e.isBoss && dice.chance(0.20 * tomes)) || (e.isElite && dice.chance(0.05 * tomes)) {
            run.inventory.append(tome)
            log.append("📕 An Enchanted Tome! Take it to the Enchanter's Sanctum for a free enchantment.")
        }
        return rubies
    }

    /// An Enchanted Tome: a random enchantment that fits the item, for free.
    public static func useTome(on item: inout Item, wallet: Wallet, dice: inout some Dice) -> Outcome {
        let choices = available(for: item)
        guard !choices.isEmpty, list(item).count < slots(item) else {
            return .refused("\(item.name) has no room for another enchantment.")
        }
        let pick = choices[dice.roll(0...(choices.count - 1))]
        return enchant(&item, pick.id, wallet: wallet, free: true)
    }
}

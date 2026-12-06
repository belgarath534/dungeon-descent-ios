import Foundation

/// The Mystery Coin Shop (COIN_UPGRADES): permanent upgrades bought with
/// Mystery Coins, saved in "dd_coin_upgrades" as {id: true}.
public enum CoinShop {
    public struct Upgrade: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let icon: String
        public let desc: String
        public let cost: Int
    }

    public static let upgrades: [Upgrade] = [
        Upgrade(id: "cu-starting-gold", name: "Veteran Cache", icon: "💰", desc: "All new characters start with 15 extra gold.", cost: 10),
        Upgrade(id: "cu-hp-boost", name: "Hardened Soul", icon: "❤️", desc: "All characters gain +10 max HP permanently.", cost: 15),
        Upgrade(id: "cu-xp-boost", name: "Ancient Knowledge", icon: "📖", desc: "XP gain increased by 15% on all runs.", cost: 20),
        Upgrade(id: "cu-starting-blade", name: "Soulbound Blade", icon: "⚔️", desc: "All characters start with a +2 attack blade equipped.", cost: 20),
        Upgrade(id: "cu-second-wind", name: "Second Wind", icon: "💨", desc: "Once per run, survive a killing blow with 1 HP.", cost: 40),
        Upgrade(id: "cu-loot-boost", name: "Fortune Eye", icon: "👁️", desc: "Loot discovery chance increased by 8%.", cost: 15),
        Upgrade(id: "cu-sp-boost", name: "Arcane Reservoir", icon: "🔮", desc: "Start every run with 5 extra SP.", cost: 15),
        Upgrade(id: "cu-raid-boost", name: "Raid Veteran", icon: "⚔️", desc: "Start raids with 1 extra potion.", cost: 15),
        Upgrade(id: "cu-void-touched", name: "Void Touched", icon: "🗡️", desc: "Start every run with a random rare weapon in inventory.", cost: 50),
        Upgrade(id: "cu-alchemist-gift", name: "Alchemist's Gift", icon: "🧪", desc: "Start every run with 2 extra potions.", cost: 25),
        Upgrade(id: "cu-soul-surge", name: "Soul Surge", icon: "⚡", desc: "All skills cost 1 less SP permanently.", cost: 35),
        Upgrade(id: "cu-blood-pact", name: "Blood Pact", icon: "🩸", desc: "Steal 2 HP from every enemy you kill.", cost: 30),
        Upgrade(id: "cu-berserker-mark", name: "Berserker's Mark", icon: "💢", desc: "Deal +3 damage when below 50% HP.", cost: 25),
        Upgrade(id: "cu-treasure-sense", name: "Treasure Sense", icon: "💎", desc: "Start every run with a random gem in your inventory.", cost: 20),
        Upgrade(id: "cu-iron-skin", name: "Iron Skin", icon: "🛡️", desc: "All characters gain +2 DEF permanently.", cost: 20),
        Upgrade(id: "cu-lucky-descent", name: "Lucky Descent", icon: "🌟", desc: "First loot found every run is always rare quality.", cost: 35),
        Upgrade(id: "cu-ember-ward", name: "Ember Ward", icon: "🔥", desc: "Reduce all incoming enemy damage by 2 permanently.", cost: 30),
        Upgrade(id: "cu-void-pact", name: "Void Pact", icon: "🌑", desc: "+5% chance to find Mystery Coins while exploring dungeons.", cost: 30),
        Upgrade(id: "cu-third-eye", name: "Third Eye", icon: "👁", desc: "See enemy HP and special ability before every combat begins.", cost: 40),
        Upgrade(id: "cu-gamblers-spirit", name: "Gambler's Spirit", icon: "🎲", desc: "Once per run — bet the gold you earned this floor on a coin flip: double it or lose half.", cost: 20),
        Upgrade(id: "cu-deaths-bargain", name: "Death's Bargain", icon: "⚰️", desc: "On death, unleash one final powerful counterattack.", cost: 45),
        Upgrade(id: "cu-hunters-mark", name: "Hunter's Mark", icon: "🏹", desc: "Your first attack in every combat is always a critical hit.", cost: 40),
        Upgrade(id: "cu-night-blessing", name: "Night Blessing", icon: "🌙", desc: "During Night Mode gain +5 ATK and +10% gold on all runs.", cost: 25),
        Upgrade(id: "cu-bloodhound", name: "Bloodhound's Nose", icon: "🐺", desc: "+5% chance for enemies to drop equipment on kill.", cost: 25),
        Upgrade(id: "cu-trapper", name: "Trapper's Kit", icon: "🪤", desc: "Start every run with a Soul Trap in your inventory.", cost: 30),
        Upgrade(id: "cu-warm-blood", name: "Warm Blood", icon: "💗", desc: "Heal 1 HP every time you reach a new floor.", cost: 20),
        // 12.2: more to buy (the shop could be bought out in a day).
        Upgrade(id: "cu-whetstone", name: "Whetstone", icon: "🪨", desc: "+1 attack on every run.", cost: 15),
        Upgrade(id: "cu-thick-hide", name: "Thick Hide", icon: "🐻", desc: "+15 max HP on every run.", cost: 25),
        Upgrade(id: "cu-guardian", name: "Guardian's Oath", icon: "🛡", desc: "+1 defense on every run.", cost: 20),
        Upgrade(id: "cu-steady-mind", name: "Steady Mind", icon: "🧠", desc: "+10 max SP on every run.", cost: 25),
        Upgrade(id: "cu-spirit-satchel", name: "Spirit Satchel", icon: "🔵", desc: "Start every run with 2 Spirit Tonics.", cost: 20),
        Upgrade(id: "cu-healers-cache", name: "Healer's Cache", icon: "💊", desc: "Start every run with a Greater Potion.", cost: 30),
        Upgrade(id: "cu-keen-eye", name: "Keen Eye", icon: "🎯", desc: "+3% critical hit chance on every run.", cost: 35),
        Upgrade(id: "cu-fortune-purse", name: "Fortune's Purse", icon: "👛", desc: "Start every run with 50 extra gold.", cost: 30),
        // 12.4.2: more for dungeon runs.
        Upgrade(id: "cu-deep-pockets", name: "Deep Pockets", icon: "🪙", desc: "+10% gold from enemies on every run.", cost: 40),
        Upgrade(id: "cu-war-banner", name: "War Banner", icon: "🚩", desc: "+2 attack on every run.", cost: 30),
        Upgrade(id: "cu-stoneheart", name: "Stoneheart", icon: "🪨", desc: "+25 max HP on every run.", cost: 35),
        Upgrade(id: "cu-mana-well", name: "Mana Well", icon: "💧", desc: "+15 max SP on every run.", cost: 30),
        Upgrade(id: "cu-field-medic", name: "Field Medic", icon: "🩹", desc: "Potions heal 15% more on every run.", cost: 35),
        Upgrade(id: "cu-swift-feet", name: "Swift Feet", icon: "👟", desc: "+10% chance to flee on every run.", cost: 20),
        Upgrade(id: "cu-ruby-hunter", name: "Ruby Hunter", icon: "♦️", desc: "Ordinary enemies drop a Ruby 5% of the time (instead of 3%).", cost: 45),
        Upgrade(id: "cu-tome-finder", name: "Tome Finder", icon: "📕", desc: "Elites and bosses drop Enchanted Tomes twice as often.", cost: 45),
        // 12.4.2: for Endless Descent.
        Upgrade(id: "cu-endless-vigor", name: "Endless Vigor", icon: "❤️‍🔥", desc: "+150 max HP in Endless Descent runs.", cost: 25),
        Upgrade(id: "cu-endless-edge", name: "Endless Edge", icon: "🗡️", desc: "+10 attack in Endless Descent runs.", cost: 25),
        Upgrade(id: "cu-endless-scholar", name: "Descent Scholar", icon: "💠", desc: "+15% Descent Points in Endless Descent runs.", cost: 35),
    ]

    /// 12.4.2: the shop's sections.
    public static func isEndless(_ u: Upgrade) -> Bool { u.id.hasPrefix("cu-endless-") }

    /// The Mystery Coin Shop's Endless upgrades on an Endless Descent run.
    public static func applyEndless(_ store: GameStore, to run: inout AFKRun) {
        let o = owned(store)
        if o.contains("cu-endless-vigor") { run.maxHp += 150; run.hp = run.maxHp }
        if o.contains("cu-endless-edge") { run.atk += 10 }
        if o.contains("cu-endless-scholar") { run.pointsMult = (run.pointsMult ?? 1) * 1.15 }
    }

    /// The upgrades bought so far.
    public static func owned(_ store: GameStore) -> Set<String> {
        guard let s = store.getItem("dd_coin_upgrades"), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String: JSONValue].self, from: d) else { return [] }
        return Set(v.compactMap { k, val in
            switch val {
            case .bool(let b): return b ? k : nil
            case .number(let n): return n != 0 ? k : nil
            case .string(let s): return s.isEmpty ? nil : k
            case .null: return nil
            default: return k
            }
        })
    }

    /// renderCoinShop: the balance is the larger of "dd_mystery_coins" and the
    /// raid save's count, written back so both agree.
    public static func coins(_ store: GameStore) -> Int {
        let raid = RaidSave(store: store).coins
        let dd = jsParseInt(store.getItem("dd_mystery_coins")) ?? 0
        if raid > dd {
            store.setItem("dd_mystery_coins", String(raid))
            return raid
        }
        return dd
    }

    /// buyCoinUpgrade. False when it's already owned or there aren't enough coins.
    @discardableResult
    public static func buy(_ upgrade: Upgrade, store: GameStore) -> Bool {
        let have = coins(store)
        guard have >= upgrade.cost, !owned(store).contains(upgrade.id) else { return false }
        let left = have - upgrade.cost
        store.setItem("dd_mystery_coins", String(left))
        RaidSave(store: store).syncCoins(left)
        var all: [String: JSONValue] = [:]
        if let s = store.getItem("dd_coin_upgrades"), let d = s.data(using: .utf8),
           let v = try? JSONDecoder().decode([String: JSONValue].self, from: d) { all = v }
        all[upgrade.id] = .bool(true)
        if let d = try? JSONEncoder().encode(all), let s = String(data: d, encoding: .utf8) {
            store.setItem("dd_coin_upgrades", s)
        }
        return true
    }

    /// Void Touched's weapons.
    static let rareWeapons: [Item] = [
        Item(name: "Void Shard", icon: "🌑", type: "weapon", desc: "A fragment of the void. Cold to the touch.", atkBase: [8, 16]),
        Item(name: "Soul Cleaver", icon: "⚔️", type: "weapon", desc: "Cleaves both flesh and spirit.", atkBase: [9, 17]),
        Item(name: "Eclipse Blade", icon: "🌘", type: "weapon", desc: "Darkens the air around it.", atkBase: [7, 18]),
    ]

    /// Treasure Sense's gems.
    static let gems: [Item] = [
        Item(name: "Void Crystal", icon: "💎", type: "gem", desc: "Worth 30 gold.", gold: 30),
        Item(name: "Shadow Shard", icon: "🔮", type: "gem", desc: "Worth 25 gold.", gold: 25),
        Item(name: "Ember Stone", icon: "🔥", type: "gem", desc: "Worth 20 gold.", gold: 20),
    ]

    /// applyCoinUpgrades and the starting gold from initDungeon. Returns log lines.
    @discardableResult
    public static func apply(_ owned: Set<String>, to run: inout Run, dice: inout some Dice, wallet: Wallet) -> [String] {
        var log: [String] = []
        run.coinUpgrades = owned
        if owned.contains("cu-hp-boost") { run.maxHp += 10; run.hp = min(run.maxHp, run.hp + 10) }
        if owned.contains("cu-starting-blade") { run.atkBonus += 2 }
        if owned.contains("cu-sp-boost") { run.sp = min(run.maxSp, run.sp + 5) }
        if owned.contains("cu-iron-skin") { run.defBonus += 2 }
        run.secondWind = owned.contains("cu-second-wind")
        run.deathsBargain = owned.contains("cu-deaths-bargain")
        if owned.contains("cu-trapper") {
            run.inventory.append(Item(name: "Soul Trap", icon: "🪤", type: "soul-trap",
                                      desc: "Captures the current enemy as a permanent minion. Use during combat."))
        }
        if owned.contains("cu-gamblers-spirit") && !run.gamblerUsed
            && !run.inventory.contains(where: { $0.type == "gamblers-spirit" }) {
            run.inventory.append(Item(name: "Gambler's Spirit", icon: "🎲", type: "gamblers-spirit",
                                      desc: "Once per run, outside a fight: bet the gold you earned this floor (up to \(Gambler.maxStake)) on a coin flip. Win, it doubles. Lose, half of it is gone."))
        }
        if owned.contains("cu-void-touched") {
            var w = rareWeapons[dice.roll(0...(rareWeapons.count - 1))]
            w.extra["rarity"] = .string("rare")
            run.inventory.append(w)
        }
        if owned.contains("cu-alchemist-gift") {
            for _ in 0..<2 {
                run.inventory.append(Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40))
            }
        }
        // The web version put the gem in the bag; here gems are always gold.
        if owned.contains("cu-treasure-sense") {
            let gem = gems[dice.roll(0...(gems.count - 1))]
            let g = gem.gold ?? 0
            run.gold += g
            wallet.addGold(g)
            log.append("💎 Treasure Sense — \(gem.icon) \(gem.name), worth \(g) gold.")
        }
        if owned.contains("cu-starting-gold") {
            run.gold += 15
            wallet.addGold(15)
        }
        // 12.2's upgrades.
        if owned.contains("cu-whetstone") { run.atkBonus += 1 }
        if owned.contains("cu-thick-hide") { run.maxHp += 15; run.hp = min(run.maxHp, run.hp + 15) }
        if owned.contains("cu-guardian") { run.defBonus += 1 }
        if owned.contains("cu-steady-mind") { run.maxSp += 10; run.sp = min(run.maxSp, run.sp + 10) }
        if owned.contains("cu-spirit-satchel") {
            for _ in 0..<2 {
                var t = Item(name: "Spirit Tonic", icon: "🔵", type: "sp-potion", desc: "Restores 15 SP.")
                t.sp = 15
                run.inventory.append(t)
            }
        }
        if owned.contains("cu-healers-cache") {
            run.inventory.append(Item(name: "Greater Potion", icon: "💊", type: "potion", desc: "Restores 80 HP.", heal: 80))
        }
        if owned.contains("cu-keen-eye") { run.critBonus += 0.03 }
        if owned.contains("cu-fortune-purse") { run.gold += 50; wallet.addGold(50) }
        // 12.4.2's upgrades.
        if owned.contains("cu-deep-pockets") { run.luckBonus += 0.10 }
        if owned.contains("cu-war-banner") { run.atkBonus += 2 }
        if owned.contains("cu-stoneheart") { run.maxHp += 25; run.hp = min(run.maxHp, run.hp + 25) }
        if owned.contains("cu-mana-well") { run.maxSp += 15; run.sp = min(run.maxSp, run.sp + 15) }
        if owned.contains("cu-field-medic") { run.potionMult *= 1.15 }
        if owned.contains("cu-swift-feet") { run.fleeBonus += 0.10 }
        return log
    }

    // MARK: Mastery (12.2)

    /// Ranks that never run out: each gives a little more, and each costs
    /// a little more than the last (50, 83, 122, 167 …), so there's
    /// always something to save Mystery Coins for.
    public struct Mastery: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let icon: String
        /// What one rank gives.
        public let perRank: String
    }

    public static let masteries: [Mastery] = [
        Mastery(id: "vigor", name: "Mastery of Vigor", icon: "❤️", perRank: "+5 max HP"),
        Mastery(id: "might", name: "Mastery of Might", icon: "⚔️", perRank: "+1 attack"),
        Mastery(id: "ward", name: "Mastery of the Ward", icon: "🛡", perRank: "+1 defense"),
        Mastery(id: "focus", name: "Mastery of Focus", icon: "🔮", perRank: "+3 max SP"),
    ]

    public static func ranks(_ store: GameStore) -> [String: Int] {
        guard let s = store.getItem("dd_coin_mastery"), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String: Int].self, from: d) else { return [:] }
        return v
    }

    public static func rank(_ id: String, _ store: GameStore) -> Int { ranks(store)[id] ?? 0 }

    /// The price of the next rank. 12.5: a gentler climb (players found the
    /// old one, half again each rank, out of reach past rank 15: rank 30 cost
    /// almost ten million). Now 50, 83, 122, 167 … 650 at rank 10, 3,650 at
    /// rank 30.
    public static func rankCost(_ current: Int) -> Int {
        let n = max(0, current)
        return 50 + 30 * n + 3 * n * n
    }

    @discardableResult
    public static func buyRank(_ m: Mastery, store: GameStore) -> Bool {
        let have = coins(store), r = rank(m.id, store), cost = rankCost(r)
        guard have >= cost else { return false }
        let left = have - cost
        store.setItem("dd_mystery_coins", String(left))
        RaidSave(store: store).syncCoins(left)
        var all = ranks(store)
        all[m.id] = r + 1
        if let d = try? JSONEncoder().encode(all), let s = String(data: d, encoding: .utf8) { store.setItem("dd_coin_mastery", s) }
        return true
    }

    /// The ranks' bonuses at the start of a run.
    public static func applyMastery(_ store: GameStore, to run: inout Run) {
        let r = ranks(store)
        let vigor = r["vigor"] ?? 0, might = r["might"] ?? 0, ward = r["ward"] ?? 0, focus = r["focus"] ?? 0
        if vigor > 0 { run.maxHp += 5 * vigor; run.hp = min(run.maxHp, run.hp + 5 * vigor) }
        if might > 0 { run.atkBonus += might }
        if ward > 0 { run.defBonus += ward }
        if focus > 0 { run.maxSp += 3 * focus; run.sp = min(run.maxSp, run.sp + 3 * focus) }
    }

    /// isNightTime: 8 PM to 8 AM.
    public static func isNight(hour: Int) -> Bool { hour >= 20 || hour < 8 }
    public static func isNightNow() -> Bool { Festival.isNight() || isNight(hour: Calendar.current.component(.hour, from: Date())) }
}

extension RaidSave {
    /// The raid save's own Mystery Coin count.
    public var coins: Int {
        guard let s = store.getItem("dd_raid"), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String: JSONValue].self, from: d),
              case .number(let n)? = v["mysteryCoins"] else { return 0 }
        return Int(n)
    }
}

/// Titles (TITLE_TAGS, TITLE_COSTS, openTitlePicker, selectTitle, buyTitle):
/// "Leo the Undying" on the leaderboard. Ten are free, the rest cost Mystery
/// Coins; three more come from the seasonal shops. Saved in "dd_title" and
/// "dd_owned_titles" like the web version.
public enum Titles {
    public static let costs: [(tag: String, cost: Int)] = [
        ("TheVoid", 0), ("Slayer", 0), ("Undying", 0), ("Cursed", 0), ("Shadow", 0),
        ("Ironclad", 0), ("Ashen", 0), ("Hollow", 0), ("Forsaken", 0), ("Eternal", 0),
        ("Crimson", 5), ("Frost", 5), ("Storm", 5), ("Silent", 5), ("Lost", 5),
        ("Ancient", 10), ("Broken", 10), ("Risen", 10), ("Scarred", 10), ("Phantom", 10),
        ("Ember", 15), ("Dusk", 15), ("Dawn", 15), ("Warden", 15), ("Exile", 15),
        ("Relic", 20), ("Marked", 20), ("Wanderer", 20), ("Remnant", 20), ("Sovereign", 25),
    ]
    /// The seasonal shops' titles, owned once bought (the web version gave them
    /// to whichever character was selected, which from the menu was none).
    public static let seasonal: [String: String] = ["liberty-title": "Patriot", "stpat-title": "Lucky One", "val-title": "Beloved", "muertos-title": "Remembered"]

    public static func current(_ store: GameStore) -> String {
        let t = store.getItem("dd_title") ?? ""
        return t.isEmpty ? "Wanderer" : t
    }

    public static func owned(_ store: GameStore) -> [String] {
        guard let s = store.getItem("dd_owned_titles"), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String].self, from: d) else { return ["Wanderer"] }
        return v
    }

    public static func isOwned(_ tag: String, _ store: GameStore) -> Bool {
        owned(store).contains(tag) || costs.first { $0.tag == tag }?.cost == 0 || extras(store).contains(tag)
    }

    static func addOwned(_ tag: String, _ store: GameStore) {
        var o = owned(store)
        guard !o.contains(tag) else { return }
        o.append(tag)
        if let d = try? JSONEncoder().encode(o), let s = String(data: d, encoding: .utf8) { store.setItem("dd_owned_titles", s) }
    }

    /// Titles earned by an achievement: the Gauntlet's reward (also for anyone
    /// who cleared it before this was given).
    public static let earnedBy: [String: String] = ["gauntlet_champion": "Gauntlet Champion"]

    /// Titles owned outside the coin list: seasonal ones, the Descent Shop's
    /// two ("dd_unlocked_titles") and the earned ones. The picker used to
    /// list only seasonal ones, so the others never showed.
    public static func extras(_ store: GameStore) -> [String] {
        var out: [String] = []
        func add(_ t: String) { if !costs.contains(where: { $0.tag == t }), !out.contains(t) { out.append(t) } }
        owned(store).filter { $0 != "Wanderer" }.forEach(add)
        if let s = store.getItem("dd_unlocked_titles"), let d = s.data(using: .utf8),
           let v = try? JSONDecoder().decode([String].self, from: d) { v.forEach(add) }
        if let s = store.getItem("dd_achievements"), let d = s.data(using: .utf8),
           let v = try? JSONDecoder().decode([String].self, from: d) {
            for (id, t) in earnedBy.sorted(by: { $0.key < $1.key }) where v.contains(id) { add(t) }
        }
        return out
    }

    /// Every title you can see in the picker: the thirty, then the others you own.
    public static func listed(_ store: GameStore) -> [(tag: String, cost: Int)] {
        costs + extras(store).map { ($0, 0) }
    }

    @discardableResult
    public static func select(_ tag: String, store: GameStore) -> Bool {
        guard isOwned(tag, store) else { return false }
        store.setItem("dd_title", tag)
        return true
    }

    /// buyTitle: spends the coins, then wears it. False when you can't afford it.
    @discardableResult
    public static func buy(_ tag: String, store: GameStore) -> Bool {
        guard let cost = costs.first(where: { $0.tag == tag })?.cost else { return false }
        if !isOwned(tag, store) {
            let have = CoinShop.coins(store)
            guard have >= cost else { return false }
            store.setItem("dd_mystery_coins", String(have - cost))
            RaidSave(store: store).syncCoins(have - cost)
            addOwned(tag, store)
        }
        return select(tag, store: store)
    }

    public static func grantSeasonal(_ shopItem: String, store: GameStore) -> String? {
        guard let tag = seasonal[shopItem] else { return nil }
        addOwned(tag, store)
        return tag
    }
}

/// 12.2: the Gambler's Spirit bets only the gold earned on this floor (up to
/// 5,000) on a real coin flip. Before, it doubled your whole wallet at your
/// choice every run, which let players reach quadrillions of gold.
public enum Gambler {
    public static let maxStake = 5_000

    /// What's on the table: this floor's earnings, capped.
    public static func stake(_ run: Run) -> Int { min(maxStake, max(0, run.gold - run.floorStats.goldStart)) }

    /// The flip: won, the stake doubles (you gain it again); lost, half of it is gone.
    /// Returns the change to your gold.
    public static func change(stake: Int, won: Bool) -> Int { won ? stake : -(stake / 2) }
}


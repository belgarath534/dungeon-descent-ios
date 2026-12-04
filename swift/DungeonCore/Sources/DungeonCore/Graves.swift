import Foundation

/// 12.5: PLAYER GRAVES. Real deaths from the worldwide Obituary turn up as
/// graves in other players' runs. You can leave the fallen hero a gift (gold,
/// a Mystery Coin or an item from your bag), pay your respects, or walk on.
/// The gift waits online, and the hero's player gets it the next time they
/// open the game: no account needed, because their device remembers the ids
/// of its own deaths.
///
/// The app fills the pool from the Obituary (`savePool`), remembers this
/// device's deaths (`rememberMine`), sends the gift an Outcome carries
/// (`Encounters.Outcome.graveGift`) and hands received gifts to `receive`.
public enum Graves {
    /// The gold one gift leaves.
    public static let goldGift = 50
    /// Graves a run carries at most (one is found per run).
    public static let perRun = 3
    /// How many of this device's deaths are remembered to check for gifts.
    public static let mineLimit = 30

    static let poolKey = "swift_grave_pool"
    static let mineKey = "swift_my_graves"
    static let visitedKey = "swift_graves_visited"
    static let claimedKey = "swift_grave_gifts_claimed"

    static let prefix = "grave-"
    static let itemsPrefix = "grave-items-"

    /// One fallen hero from the Obituary. `id` is the death's Obituary id.
    public struct Grave: Codable, Sendable, Equatable {
        public let id, name, cls, dungeon, killedBy: String
        public let floor: Int
        public init(id: String, name: String, cls: String, dungeon: String, killedBy: String, floor: Int) {
            self.id = id
            self.name = name
            self.cls = cls
            self.dungeon = dungeon
            self.killedBy = killedBy
            self.floor = floor
        }
    }

    /// A gift left at a grave. Exactly one of gold, coins or item is set.
    public struct Gift: Codable, Sendable, Equatable {
        public let graveId: String
        /// The giver's character name.
        public let from: String
        public var gold = 0
        public var coins = 0
        public var item: Item? = nil
        public init(graveId: String, from: String, gold: Int = 0, coins: Int = 0, item: Item? = nil) {
            self.graveId = graveId
            self.from = from
            self.gold = gold
            self.coins = coins
            self.item = item
        }
    }

    // MARK: Saved lists

    static func load<T: Decodable>(_ store: GameStore, _ key: String, as: T.Type) -> T? {
        guard let s = store.getItem(key), let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    static func save<T: Encodable>(_ store: GameStore, _ key: String, _ value: T) {
        if let d = try? JSONEncoder().encode(value), let s = String(data: d, encoding: .utf8) { store.setItem(key, s) }
    }

    /// Recent Obituary deaths, saved by the app when it loads them.
    public static func savePool(_ graves: [Grave], store: GameStore) { save(store, poolKey, graves) }
    public static func pool(_ store: GameStore) -> [Grave] { load(store, poolKey, as: [Grave].self) ?? [] }

    /// This device's own deaths (their Obituary ids), newest last.
    public static func mine(_ store: GameStore) -> [String] { load(store, mineKey, as: [String].self) ?? [] }
    public static func rememberMine(_ id: String, store: GameStore) {
        var m = mine(store).filter { $0 != id }
        m.append(id)
        save(store, mineKey, Array(m.suffix(mineLimit)))
    }

    public static func visited(_ store: GameStore) -> [String] { load(store, visitedKey, as: [String].self) ?? [] }
    static func markVisited(_ id: String, store: GameStore) {
        var v = visited(store)
        guard !v.contains(id) else { return }
        v.append(id)
        save(store, visitedKey, Array(v.suffix(300)))
    }

    // MARK: A run's graves

    /// Graves for a new run: not this device's own, not visited before, the
    /// run's own dungeon first, at most `perRun`.
    public static func forRun(dungeon: String, store: GameStore) -> [Grave] {
        let skip = Set(mine(store) + visited(store))
        let open = pool(store).filter { !skip.contains($0.id) && !$0.name.isEmpty }
        let here = open.filter { $0.dungeon == dungeon }
        let elsewhere = open.filter { $0.dungeon != dungeon }
        return Array((here + elsewhere).prefix(perRun))
    }

    static func grave(_ id: String, in run: Run) -> Grave? { run.graves?.first { $0.id == id } }

    /// Weighted entries for Encounters.rollEvent: the run's next grave, if any.
    static func rollable(_ run: Run) -> [Encounters.Event] {
        guard let g = run.graves?.first else { return [] }
        return Array(repeating: event(for: g), count: 3)
    }

    static func event(for g: Grave) -> Encounters.Event {
        let where_ = g.dungeon.isEmpty ? "" : " of \(g.dungeon)"
        return Encounters.Event(
            id: prefix + g.id, title: "🪦 A Fallen Hero's Grave",
            text: "A fresh grave, marked with a cracked shield and a name scratched in by hand. Here lies \(g.name), a \(g.cls), who fell on floor \(g.floor)\(where_) to \(g.killedBy). Another player, in another dungeon just like this one. The dirt is still loose.",
            choices: ["Leave \(goldGift) gold", "Leave a Mystery Coin", "Leave an item from your bag", "Pay your respects", "Walk on"],
            weight: 0, dungeons: nil)
    }

    /// The items in the bag that can be given: not legendaries (the saved
    /// stash would bring those back) and not one-of-a-kind keepers.
    public static func giftable(_ run: Run) -> [Item] {
        run.inventory.filter(canGive)
    }

    static func canGive(_ i: Item) -> Bool {
        !GlobalInventory.isLegendary(i) && !BossRelics.isRelic(i)
            && !["music-player", "enchanter", "soul-trap", "skill-orb", "quest"].contains(i.type)
    }

    /// The second step: pick the item.
    static func itemsEvent(for g: Grave, run: Run) -> Encounters.Event {
        let items = giftable(run).prefix(8)
        let names = items.map { i in i.statSpoken.map { "\(i.name), \($0)" } ?? i.name }
        return Encounters.Event(
            id: itemsPrefix + g.id, title: "🪦 A Gift for \(g.name)",
            text: "What will you leave for \(g.name)? It will be waiting for them the next time they return.",
            choices: names + ["Never mind"], weight: 0, dungeons: nil)
    }

    /// The grave events by id, which need the run (it carries the graves).
    public static func event(_ id: String, run: Run) -> Encounters.Event? {
        if id.hasPrefix(itemsPrefix) {
            return grave(String(id.dropFirst(itemsPrefix.count)), in: run).map { itemsEvent(for: $0, run: run) }
        }
        if id.hasPrefix(prefix) {
            return grave(String(id.dropFirst(prefix.count)), in: run).map(event(for:))
        }
        return nil
    }

    // MARK: Choosing

    /// Any gift: the Mourner's Blessing, a quarter of your HP and +2 attack for the run.
    static func bless(_ run: inout Run) -> String {
        let heal = max(1, run.maxHp / 4)
        run.hp = min(run.maxHp, run.hp + heal)
        run.atkBonus += 2
        return " A warm hand rests on your shoulder, then is gone. The Mourner's Blessing: you heal \(heal) HP and gain plus 2 attack for the rest of this run."
    }

    /// Done with a grave: it leaves the run and is never found again.
    static func close(_ g: Grave, _ run: inout Run, store: GameStore?) {
        run.graves?.removeAll { $0.id == g.id }
        if let store { markVisited(g.id, store: store) }
    }

    static func choose(_ id: String, _ choice: Int, _ run: inout Run, wallet: Wallet, store: GameStore?) -> Encounters.Outcome? {
        typealias Outcome = Encounters.Outcome
        if id.hasPrefix(itemsPrefix) {
            guard let g = grave(String(id.dropFirst(itemsPrefix.count)), in: run) else { return Outcome(message: "") }
            let items = Array(giftable(run).prefix(8))
            guard items.indices.contains(choice) else {
                // Never mind: back to the grave.
                run.pendingEvent = prefix + g.id
                return Outcome(message: "You put it back in your bag.")
            }
            let gift = items[choice]
            guard let at = run.inventory.firstIndex(of: gift) else { return Outcome(message: "") }
            run.inventory.remove(at: at)
            close(g, &run, store: store)
            var o = Outcome(message: "You lay the \(gift.name) on \(g.name)'s grave. It will be waiting for them." + bless(&run))
            o.graveGift = Gift(graveId: g.id, from: run.name, item: gift)
            return o
        }
        guard id.hasPrefix(prefix), let g = grave(String(id.dropFirst(prefix.count)), in: run) else { return nil }
        switch choice {
        case 0:
            guard run.gold >= goldGift, wallet.spendGold(goldGift) else {
                var o = Outcome(message: "You don't have \(goldGift) gold to leave. The grave waits.")
                o.retry = true
                return o
            }
            run.gold -= goldGift
            close(g, &run, store: store)
            var o = Outcome(message: "You press \(goldGift) gold into the loose dirt for \(g.name)." + bless(&run))
            o.graveGift = Gift(graveId: g.id, from: run.name, gold: goldGift)
            return o
        case 1:
            guard let store, CoinShop.coins(store) >= 1 else {
                var o = Outcome(message: "You don't have a Mystery Coin to leave. The grave waits.")
                o.retry = true
                return o
            }
            let left = CoinShop.coins(store) - 1
            store.setItem("dd_mystery_coins", String(left))
            RaidSave(store: store).syncCoins(left)
            close(g, &run, store: store)
            var o = Outcome(message: "You set a Mystery Coin on top of \(g.name)'s grave. It glints once in the dark." + bless(&run))
            o.graveGift = Gift(graveId: g.id, from: run.name, coins: 1)
            return o
        case 2:
            guard !giftable(run).isEmpty else {
                var o = Outcome(message: "You have nothing in your bag you can leave. The grave waits.")
                o.retry = true
                return o
            }
            run.pendingEvent = itemsPrefix + g.id
            return Outcome(message: "You open your bag.")
        case 3:
            close(g, &run, store: store)
            run.sp = min(run.maxSp, run.sp + 10)
            return Outcome(message: "You kneel and say \(g.name)'s name out loud, so the dungeon hears it once more. You feel steadier. Plus 10 SP.")
        default:
            close(g, &run, store: store)
            return Outcome(message: "You walk on. \(g.name) stays where they fell.")
        }
    }

    // MARK: Receiving gifts

    /// Makes a received gift safe: gifts come from other players' devices, so
    /// nothing in one is trusted. Gold and coins are capped at one gift's
    /// worth, and an item can't be stronger than anything the game makes.
    /// Nil when there's nothing usable.
    public static func sanitized(_ gift: Gift) -> Gift? {
        var g = gift
        g.gold = min(max(0, gift.gold), goldGift)
        g.coins = min(max(0, gift.coins), 1)
        g.item = gift.item.flatMap(sanitized)
        let name = String(gift.from.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        g = Gift(graveId: g.graveId, from: name.isEmpty ? "A stranger" : name, gold: g.gold, coins: g.coins, item: g.item)
        return g.gold > 0 || g.coins > 0 || g.item != nil ? g : nil
    }

    static func sanitized(_ item: Item) -> Item? {
        guard item.isWeapon || item.isArmor || ItemTables.supported(item), canGive(item) else { return nil }
        var i = item
        func cap(_ v: Int?, _ hi: Int) -> Int? { v.map { min(max(0, $0), hi) } }
        i.name = String(item.name.prefix(60))
        i.desc = String(item.desc.prefix(240))
        i.icon = String(item.icon.prefix(4))
        i.level = cap(item.level, 50).map { max(1, $0) }
        i.atkBase = item.atkBase.map { $0.prefix(2).map { min(max(0, $0), 40) } }
        i.defBase = cap(item.defBase, 20)
        i.atkBonus = cap(item.atkBonus, 25)
        i.defBonus = cap(item.defBonus, 15)
        i.atk = cap(item.atk, 50)
        i.def = cap(item.def, 20)
        i.heal = cap(item.heal, 100)
        i.healPct = item.healPct.map { min(max(0, $0), 1) }
        i.sp = cap(item.sp, 50)
        i.gold = cap(item.gold, 100)
        i.cost = cap(item.cost, 5000)
        i.extra = item.extra.filter { $0.key != "atkRange" && $0.key != "legendary" }
        return i
    }

    /// Hands out gifts that reached this device's graves: each one once, and
    /// only for graves this device remembers as its own. Returns one line per
    /// gift, to read out.
    public static func receive(_ gifts: [(id: String, gift: Gift)], store: GameStore, wallet: Wallet) -> [String] {
        let mine = Set(mine(store))
        var claimed = load(store, claimedKey, as: [String].self) ?? []
        var lines: [String] = []
        let stash = GlobalInventory(store: store)
        for (id, raw) in gifts where mine.contains(raw.graveId) && !claimed.contains(id) {
            claimed.append(id)
            guard let g = sanitized(raw) else { continue }
            var what: String
            if g.gold > 0 {
                wallet.addGold(g.gold)
                what = "\(g.gold) gold"
            } else if g.coins > 0 {
                let total = CoinShop.coins(store) + g.coins
                store.setItem("dd_mystery_coins", String(total))
                RaidSave(store: store).syncCoins(total)
                what = g.coins == 1 ? "a Mystery Coin" : "\(g.coins) Mystery Coins"
            } else if let item = g.item {
                stash.add(item)
                what = "\(item.name). It's in your saved items"
            } else { continue }
            lines.append("🪦 \(g.from) found your grave and left you \(what).")
        }
        save(store, claimedKey, Array(claimed.suffix(500)))
        return lines
    }
}

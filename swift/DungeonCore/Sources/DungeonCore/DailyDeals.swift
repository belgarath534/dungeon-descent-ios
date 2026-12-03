import Foundation

/// 12.4.2: Daily Deals. Players bought out the Mystery Coin Shop and the
/// Endless shop, so every day each shop also offers a few deals: boosts for
/// your next run, or something now. They change at midnight on the phone's
/// clock, and the day's picks are the same for every player (the same rule
/// as the web version, js/49-daily-deals.js). Each deal can be bought once a day.
public enum DailyDeals {
    public enum Shop: String, Sendable { case coins, endless }

    public struct Deal: Sendable, Identifiable, Equatable {
        public let id: String
        public let name: String
        public let icon: String
        public let desc: String
        public let cost: Int
        /// Given at once (Rubies, Soul Fragments, a Tome); the rest wait for the next run.
        public let now: Bool
    }

    static func d(_ id: String, _ name: String, _ icon: String, _ desc: String, _ cost: Int, now: Bool = false) -> Deal {
        Deal(id: id, name: name, icon: icon, desc: desc, cost: cost, now: now)
    }

    /// The Mystery Coin Shop's deals (Mystery Coins), for dungeon runs.
    public static let coinPool: [Deal] = [
        d("d-cu-potions", "Potion Crate", "🧪", "Your next dungeon run starts with 3 extra Health Potions.", 3),
        d("d-cu-gold", "Traveler's Purse", "💰", "Your next dungeon run starts with 200 extra gold.", 4),
        d("d-cu-might", "Battle Tonic", "⚔️", "Plus 5 attack for your whole next dungeon run.", 5),
        d("d-cu-vigor", "Heartroot Tea", "❤️", "Plus 40 max HP for your whole next dungeon run.", 5),
        d("d-cu-focus", "Clear Water", "🔮", "Plus 20 max SP for your whole next dungeon run.", 4),
        d("d-cu-rubies", "Ruby Pouch", "♦️", "3 Rubies, right now.", 8, now: true),
        d("d-cu-fragments", "Soul Jar", "👻", "5 Soul Fragments, right now.", 4, now: true),
        d("d-cu-tome", "Enchanted Tome", "📕", "An Enchanted Tome, right now: a free enchantment at the Sanctum.", 10, now: true),
    ]

    /// The Endless shop's deals (Descent Points), for the next Endless Descent run.
    public static let endlessPool: [Deal] = [
        d("d-afk-feast", "Hearty Feast", "🍖", "Plus 300 max HP in your next Endless Descent run.", 120),
        d("d-afk-whetstone", "Fresh Whetstone", "🪨", "Plus 25 attack in your next Endless Descent run.", 120),
        d("d-afk-potions", "Potion Crate", "🧪", "4 extra potions in your next Endless Descent run.", 90),
        d("d-afk-points", "Lucky Streak", "🍀", "50% more Descent Points in your next Endless Descent run.", 150),
        d("d-afk-ward", "Spare Ward", "✨", "Survive one killing blow with 1 HP in your next Endless Descent run.", 160),
        d("d-afk-xp", "Scholar's Draught", "📖", "Double XP in your next Endless Descent run.", 150),
    ]

    public static func pool(_ shop: Shop) -> [Deal] { shop == .coins ? coinPool : endlessPool }
    public static let perDay = 3

    // MARK: Today's picks

    /// "2026-12-03" on the phone's clock.
    public static func dayKey(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    /// djb2, so the web version picks the same deals from the same day.
    static func hash(_ s: String) -> UInt32 {
        var h: UInt32 = 5381
        for b in s.utf8 { h = (h &* 33) &+ UInt32(b) }
        return h
    }

    /// The day's deals: the pool shuffled by a generator seeded from the day.
    public static func today(_ shop: Shop, day: String = dayKey()) -> [Deal] {
        var items = pool(shop)
        var x = hash(day + "|" + shop.rawValue)
        func next() -> UInt32 { x = x &* 1_103_515_245 &+ 12_345; return (x >> 16) & 0x7fff }
        for i in stride(from: items.count - 1, to: 0, by: -1) {
            items.swapAt(i, Int(next()) % (i + 1))
        }
        return Array(items.prefix(perDay))
    }

    // MARK: Buying

    static let boughtKey = "dd_daily_deals"
    static let pendingKey = "dd_daily_boosts"

    static func read(_ store: GameStore, _ key: String) -> [String: JSONValue] {
        guard let s = store.getItem(key), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String: JSONValue].self, from: d) else { return [:] }
        return v
    }

    static func write(_ store: GameStore, _ key: String, _ v: [String: JSONValue]) {
        if let d = try? JSONEncoder().encode(v), let s = String(data: d, encoding: .utf8) { store.setItem(key, s) }
    }

    static func strings(_ v: JSONValue?) -> [String] {
        guard case .array(let a)? = v else { return [] }
        return a.compactMap { if case .string(let s) = $0 { return s }; return nil }
    }

    /// What's been bought today (yesterday's purchases don't count).
    public static func bought(_ store: GameStore, day: String = dayKey()) -> Set<String> {
        let v = read(store, boughtKey)
        guard case .string(let d)? = v["day"], d == day else { return [] }
        return Set(strings(v["ids"]))
    }

    /// Boosts waiting for the next run.
    public static func pending(_ shop: Shop, _ store: GameStore) -> [String] { strings(read(store, pendingKey)[shop.rawValue]) }

    /// Buys a deal: Mystery Coins at the Mystery Coin Shop, Descent Points at
    /// the Endless shop. Returns what to say and whether it went through.
    public static func buy(_ deal: Deal, _ shop: Shop, store: GameStore, wallet: Wallet, day: String = dayKey()) -> (message: String, ok: Bool) {
        guard today(shop, day: day).contains(deal) else { return ("That deal isn't on offer today.", false) }
        let have = bought(store, day: day)
        guard !have.contains(deal.id) else { return ("You already bought \(deal.name) today. New deals at midnight.", false) }
        switch shop {
        case .coins:
            let coins = CoinShop.coins(store)
            guard coins >= deal.cost else { return ("\(deal.name) costs \(deal.cost) Mystery Coins. You have \(coins).", false) }
            store.setItem("dd_mystery_coins", String(coins - deal.cost))
            RaidSave(store: store).syncCoins(coins - deal.cost)
        case .endless:
            var save = AFKSave.load(store)
            guard save.totalPoints >= deal.cost else { return ("\(deal.name) costs \(deal.cost) Descent Points. You have \(save.totalPoints).", false) }
            save.totalPoints -= deal.cost
            save.save(store)
        }
        write(store, boughtKey, ["day": .string(day), "ids": .array((Array(have) + [deal.id]).map { .string($0) })])
        if deal.now {
            switch deal.id {
            case "d-cu-rubies": wallet.addRubies(3)
            case "d-cu-fragments": store.setItem("dd_soul_fragments", String(CustomSpirits.fragments(store) + 5))
            case "d-cu-tome": GlobalInventory(store: store).add(Enchantments.tome)
            default: break
            }
            return ("\(deal.icon) \(deal.name) bought. \(deal.desc)", true)
        }
        var p = read(store, pendingKey)
        p[shop.rawValue] = .array((pending(shop, store) + [deal.id]).map { .string($0) })
        write(store, pendingKey, p)
        return ("\(deal.icon) \(deal.name) bought. It's waiting for your next \(shop == .coins ? "dungeon" : "Endless Descent") run.", true)
    }

    static func consume(_ shop: Shop, _ store: GameStore) -> [String] {
        let ids = pending(shop, store)
        guard !ids.isEmpty else { return [] }
        var p = read(store, pendingKey)
        p[shop.rawValue] = nil
        write(store, pendingKey, p)
        return ids
    }

    /// A new dungeon run: the boosts bought for it, used up.
    public static func applyDungeon(_ store: GameStore, to run: inout Run, wallet: Wallet) -> [String] {
        var log: [String] = []
        for id in consume(.coins, store) {
            guard let deal = coinPool.first(where: { $0.id == id }) else { continue }
            switch id {
            case "d-cu-potions":
                for _ in 0..<3 { run.inventory.append(Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40)) }
            case "d-cu-gold": run.gold += 200; wallet.addGold(200)
            case "d-cu-might": run.atkBonus += 5
            case "d-cu-vigor": run.maxHp += 40; run.hp = min(run.maxHp, run.hp + 40)
            case "d-cu-focus": run.maxSp += 20; run.sp = min(run.maxSp, run.sp + 20)
            default: continue
            }
            log.append("\(deal.icon) Daily Deal: \(deal.name). \(deal.desc)")
        }
        return log
    }

    /// A new Endless Descent run: its boosts, used up.
    public static func applyEndless(_ store: GameStore, to run: inout AFKRun) -> [String] {
        var log: [String] = []
        for id in consume(.endless, store) {
            guard let deal = endlessPool.first(where: { $0.id == id }) else { continue }
            switch id {
            case "d-afk-feast": run.maxHp += 300; run.hp = run.maxHp
            case "d-afk-whetstone": run.atk += 25
            case "d-afk-potions": run.potions += 4
            case "d-afk-points": run.pointsMult = (run.pointsMult ?? 1) * 1.5
            case "d-afk-ward": run.deathWard = true
            case "d-afk-xp": run.xpMult = (run.xpMult ?? 1) * 2
            default: continue
            }
            log.append("\(deal.icon) Daily Deal: \(deal.name). \(deal.desc)")
        }
        return log
    }
}

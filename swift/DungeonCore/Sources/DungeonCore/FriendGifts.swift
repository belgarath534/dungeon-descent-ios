import Foundation

/// 12.8: GIFTS BETWEEN FRIENDS. A signed-in player can send a friend gold,
/// Mystery Coins, an item from their saved items, a gun or a gun part, five
/// gifts a day. Spirits stay with their owner, and so do levels, skills,
/// prestige stars, achievements and boss relics: those are earned, not owned.
///
/// Gifted gear is capped near the friend's level so a brand-new hero can't
/// carry a level 53 sword through the first dungeon: it works at most
/// `levelLead` levels above them, and grows back to its full level as they
/// level up (`release`). Its full level rides along in `fullLevelKey`.
///
/// The app takes the gift out of the sender's save first (`take`), sends it,
/// and the friend's game hands it out once (`receive`).
public enum FriendGifts {
    /// Gifts one player can send each day (UTC). The server checks it too.
    public static let perDay = 5
    /// Gifted gear works up to this many levels above the friend's level.
    public static let levelLead = 10
    /// The most gold one gift carries.
    public static let maxGold = 100_000
    /// The most Mystery Coins one gift carries.
    public static let maxCoins = 10
    /// The most gun parts of one kind one gift carries.
    public static let maxParts = 10
    /// Where a capped item keeps its full level.
    public static let fullLevelKey = "giftFullLevel"

    static let claimedKey = "swift_friend_gifts_claimed"
    static let sentKey = "swift_friend_gifts_sent"

    /// One gift. Exactly one of gold, coins, item, gun or part is set.
    public struct Gift: Codable, Sendable, Equatable {
        /// The sender's username.
        public var from: String
        public var gold = 0
        public var coins = 0
        public var item: Item? = nil
        public var gun: String? = nil
        public var part: String? = nil
        public var parts = 0
        /// A short note from the sender.
        public var note = ""

        public init(from: String, gold: Int = 0, coins: Int = 0, item: Item? = nil, gun: String? = nil,
                    part: String? = nil, parts: Int = 0, note: String = "") {
            self.from = from
            self.gold = gold
            self.coins = coins
            self.item = item
            self.gun = gun
            self.part = part
            self.parts = parts
            self.note = note
        }

        /// "500 gold", "a Mythic Sword, level 30", "the Hand Cannon".
        public var spoken: String {
            if gold > 0 { return "\(gold) gold" }
            if coins > 0 { return coins == 1 ? "a Mystery Coin" : "\(coins) Mystery Coins" }
            if let item {
                let full = FriendGifts.fullLevel(item)
                return (item.isWeapon || item.isArmor) ? "\(item.name), level \(full)" : item.name
            }
            if let gun, let g = Guns.gun(gun) { return "the \(g.name)" }
            if let part, let p = Guns.part(part) { return parts == 1 ? "a \(p.name)" : "\(parts) \(p.name)s" }
            return "a gift"
        }
    }

    // MARK: What can be sent

    /// Items that can't be given: boss relics and quest items (spirits aren't
    /// items, so they never show up here).
    public static func canGive(_ i: Item) -> Bool {
        !BossRelics.isRelic(i) && i.type != "quest" && i.type != "relic"
    }

    /// The saved items that can be gifted (what's equipped stays put).
    public static func giftableItems(_ store: GameStore) -> [Item] {
        GlobalInventory(store: store).items.filter(canGive)
    }

    /// Guns you own that aren't equipped.
    public static func giftableGuns(_ store: GameStore) -> [Gun] {
        let on = Guns.equipped(store)?.id
        return Guns.owned(store).filter { $0 != on }.compactMap(Guns.gun)
    }

    /// An item's level before any gift cap.
    public static func fullLevel(_ i: Item) -> Int {
        if case .number(let n)? = i.extra[fullLevelKey] { return max(i.level ?? 1, Int(n)) }
        return i.level ?? 1
    }

    // MARK: Sending

    /// The UTC day number (days since 1970), the same one the server uses.
    public static func day(_ now: Date = Date()) -> Int { Int(floor(now.timeIntervalSince1970 / 86_400)) }

    /// Gifts sent today.
    public static func sentToday(_ store: GameStore, now: Date = Date()) -> Int {
        let parts = (store.getItem(sentKey) ?? "").split(separator: ":")
        guard parts.count == 2, Int(parts[0]) == day(now) else { return 0 }
        return Int(parts[1]) ?? 0
    }

    public static func leftToday(_ store: GameStore, now: Date = Date()) -> Int { max(0, perDay - sentToday(store, now: now)) }

    /// What's wrong with a gift before it's sent (nil: it can go).
    public static func problem(_ g: Gift, store: GameStore, wallet: Wallet, now: Date = Date()) -> String? {
        if leftToday(store, now: now) == 0 { return "You've sent \(perDay) gifts today. You can send more tomorrow." }
        let kinds = [g.gold > 0, g.coins > 0, g.item != nil, g.gun != nil, g.part != nil].filter { $0 }.count
        guard kinds == 1 else { return "Pick one thing to send." }
        if g.gold > 0 {
            if g.gold > maxGold { return "One gift can carry up to \(maxGold) gold." }
            if g.gold > wallet.gold { return "You don't have that much gold." }
        }
        if g.coins > 0 {
            if g.coins > maxCoins { return "One gift can carry up to \(maxCoins) Mystery Coins." }
            if g.coins > CoinShop.coins(store) { return "You don't have that many Mystery Coins." }
        }
        if let i = g.item {
            guard canGive(i) else { return "\(i.name) can't be given." }
            guard GlobalInventory(store: store).items.contains(i) else { return "\(i.name) isn't in your saved items." }
        }
        if let id = g.gun {
            guard giftableGuns(store).contains(where: { $0.id == id }) else { return "You can't send that gun. Unequip it first." }
        }
        if let p = g.part {
            guard Guns.part(p) != nil, g.parts >= 1, g.parts <= maxParts else { return "Pick 1 to \(maxParts) parts." }
            guard Guns.partCounts(store)[p, default: 0] >= g.parts else { return "You don't have that many." }
        }
        return nil
    }

    /// Takes the gift out of the sender's save and counts it for today.
    /// Returns false (and changes nothing) if it can't be sent.
    @discardableResult
    public static func take(_ g: Gift, store: GameStore, wallet: Wallet, now: Date = Date()) -> Bool {
        guard problem(g, store: store, wallet: wallet, now: now) == nil else { return false }
        if g.gold > 0 {
            // Not spendGold: a gift isn't gold spent in a shop.
            wallet.setGold(wallet.gold - g.gold)
        } else if g.coins > 0 {
            let left = CoinShop.coins(store) - g.coins
            store.setItem("dd_mystery_coins", String(left))
            RaidSave(store: store).syncCoins(left)
        } else if let i = g.item {
            let inv = GlobalInventory(store: store)
            var items = inv.items
            guard let at = items.firstIndex(of: i) else { return false }
            items.remove(at: at)
            inv.save(items)
        } else if let id = g.gun {
            let left = Guns.owned(store).filter { $0 != id }
            if let d = try? JSONEncoder().encode(left), let s = String(data: d, encoding: .utf8) { store.setItem("dd_owned_guns", s) }
            var r = Guns.rarities(store)
            r[id] = nil
            Guns.saveRarities(r, store)
        } else if let p = g.part {
            var counts = Guns.partCounts(store)
            counts[p] = max(0, counts[p, default: 0] - g.parts)
            Guns.savePartCounts(counts, store)
        }
        store.setItem(sentKey, "\(day(now)):\(sentToday(store, now: now) + 1)")
        return true
    }

    /// Puts a gift that couldn't be delivered back in the sender's save, and
    /// gives back today's count.
    public static func refund(_ g: Gift, store: GameStore, wallet: Wallet, now: Date = Date()) {
        _ = add(g, store: store, wallet: wallet)
        let n = sentToday(store, now: now)
        if n > 0 { store.setItem(sentKey, "\(day(now)):\(n - 1)") }
    }

    // MARK: Receiving

    /// The friend's highest level, for the gear cap.
    public static func highestLevel(_ store: GameStore) -> Int {
        CharacterRoster(store: store).characters.map { max(1, $0.persistLevel ?? 1) }.max() ?? 1
    }

    /// Gear above `level + levelLead` is capped there, keeping its full level.
    public static func capped(_ item: Item, level: Int) -> Item {
        guard item.isWeapon || item.isArmor else { return item }
        let full = fullLevel(item)
        let cap = max(1, level) + levelLead
        var i = item
        if full > cap {
            i.level = cap
            i.extra[fullLevelKey] = .number(Double(full))
        } else {
            i.level = full
            i.extra[fullLevelKey] = nil
        }
        return i
    }

    /// Gifted gear grows back toward its full level as the hero levels up.
    /// Never lowers a level (a Blacksmith upgrade on a capped item stays).
    public static func released(_ item: Item, level: Int) -> Item {
        guard case .number(let n)? = item.extra[fullLevelKey] else { return item }
        var i = item
        let full = Int(n)
        let now = max(item.level ?? 1, min(full, max(1, level) + levelLead))
        i.level = now
        if now >= full { i.extra[fullLevelKey] = nil }
        return i
    }

    /// Applies `released` to everything the run carries.
    public static func release(_ run: inout Run) {
        let lv = run.level
        run.inventory = run.inventory.map { released($0, level: lv) }
        run.equippedWeapon = run.equippedWeapon.map { released($0, level: lv) }
        run.equippedArmor = run.equippedArmor.map { released($0, level: lv) }
    }

    /// Cleans a gift from the network: amounts in range, names trimmed, gear
    /// within sane bounds. Nil if nothing is left to give.
    public static func sanitized(_ raw: Gift) -> Gift? {
        var g = Gift(from: String(raw.from.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                     note: String(raw.note.prefix(140)))
        if g.from.isEmpty { g.from = "A friend" }
        if raw.gold > 0 { g.gold = min(raw.gold, maxGold) }
        else if raw.coins > 0 { g.coins = min(raw.coins, maxCoins) }
        else if let i = raw.item { g.item = sanitized(i) }
        else if let id = raw.gun, Guns.gun(id) != nil { g.gun = id }
        else if let p = raw.part, Guns.part(p) != nil, raw.parts > 0 { g.part = p; g.parts = min(raw.parts, maxParts) }
        return g.gold > 0 || g.coins > 0 || g.item != nil || g.gun != nil || g.part != nil ? g : nil
    }

    static func sanitized(_ item: Item) -> Item? {
        guard canGive(item) else { return nil }
        var i = item
        func cap(_ v: Int?, _ hi: Int) -> Int? { v.map { min(max(0, $0), hi) } }
        i.name = String(item.name.prefix(60))
        i.desc = String(item.desc.prefix(240))
        i.icon = String(item.icon.prefix(4))
        i.level = cap(item.level, 1000).map { max(1, $0) }
        i.atkBase = item.atkBase.map { $0.prefix(2).map { min(max(0, $0), 200) } }
        i.defBase = cap(item.defBase, 100)
        i.atkBonus = cap(item.atkBonus, 100)
        i.defBonus = cap(item.defBonus, 60)
        i.atk = cap(item.atk, 200)
        i.def = cap(item.def, 100)
        i.heal = cap(item.heal, 1000)
        i.healPct = item.healPct.map { min(max(0, $0), 1) }
        i.sp = cap(item.sp, 200)
        i.gold = cap(item.gold, 10_000)
        i.cost = cap(item.cost, 1_000_000)
        if case .number(let n)? = item.extra[fullLevelKey] {
            i.extra[fullLevelKey] = .number(Double(min(max(1, Int(n)), 1000)))
        }
        return i
    }

    /// Hands out gifts from friends, each once. Gear is capped near the
    /// player's level. Returns one line per gift, to read out.
    public static func receive(_ gifts: [(id: String, gift: Gift)], store: GameStore, wallet: Wallet) -> [String] {
        var claimed = (try? JSONDecoder().decode([String].self, from: Data((store.getItem(claimedKey) ?? "[]").utf8))) ?? []
        var lines: [String] = []
        let level = highestLevel(store)
        for (id, raw) in gifts where !claimed.contains(id) {
            claimed.append(id)
            guard var g = sanitized(raw) else { continue }
            g.item = g.item.map { capped($0, level: level) }
            let kept = add(g, store: store, wallet: wallet)
            var line = "🎁 \(g.from) sent you \(g.spoken)."
            if let i = g.item, kept {
                line += " It's in your saved items."
                if i.extra[fullLevelKey] != nil {
                    line += " It works at level \(i.level ?? 1) for now, and grows back to level \(fullLevel(i)) as you level up."
                }
            } else if !kept {
                line += " You already had one, so it became \(fallbackGold(g)) gold."
            }
            if !g.note.isEmpty { line += " Their note: \(g.note)" }
            lines.append(line)
        }
        if let d = try? JSONEncoder().encode(Array(claimed.suffix(500))), let s = String(data: d, encoding: .utf8) {
            store.setItem(claimedKey, s)
        }
        return lines
    }

    static func fallbackGold(_ g: Gift) -> Int {
        if let i = g.item { return max(50, min(i.cost ?? 100, 100_000)) }
        if let id = g.gun, let gun = Guns.gun(id) { return max(500, gun.diamondCost * 100) }
        return 100
    }

    /// Adds a gift to a save. False when it couldn't be kept as itself (a
    /// second enchanter, a gun you already own): then it's paid out as gold.
    @discardableResult
    static func add(_ g: Gift, store: GameStore, wallet: Wallet) -> Bool {
        if g.gold > 0 { wallet.addGold(g.gold); return true }
        if g.coins > 0 {
            let total = CoinShop.coins(store) + g.coins
            store.setItem("dd_mystery_coins", String(total))
            RaidSave(store: store).syncCoins(total)
            return true
        }
        if let i = g.item {
            let inv = GlobalInventory(store: store)
            let before = inv.items
            inv.add(i)
            if inv.items == before { wallet.addGold(fallbackGold(g)); return false }
            return true
        }
        if let id = g.gun {
            if Guns.owned(store).contains(id) { wallet.addGold(fallbackGold(g)); return false }
            Guns.addOwned(id, store)
            return true
        }
        if let p = g.part {
            var counts = Guns.partCounts(store)
            counts[p, default: 0] += g.parts
            Guns.savePartCounts(counts, store)
            return true
        }
        return false
    }
}

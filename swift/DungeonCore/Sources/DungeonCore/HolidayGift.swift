import Foundation

/// 12.8: Leo's holiday gift. Opening the game before the end of the first
/// week of January 2027 gives it once per save: Mystery Coins, gold, diamonds
/// and a festive item for the saved items.
public enum HolidayGift {
    static let key = "swift_holiday_gift_2026"
    /// The last moment it can be claimed (the end of 7 January 2027, UTC).
    public static let until = Date(timeIntervalSince1970: 1_799_366_400)
    public static let coins = 10
    public static let gold = 2_500
    public static let diamonds = 10

    /// A Rune of Vitality in holiday colors (+20 max HP for a run).
    public static var lantern: Item {
        var i = Item(id: "rune-vitality", name: "Frostlight Lantern", icon: "🏮", type: "rune",
                     desc: "Leo's holiday gift, 2026. A warm light for the dark: plus 20 max HP for the rest of a run.")
        i.extra["holiday"] = .number(2026)
        return i
    }

    public static func waiting(_ store: GameStore, now: Date = Date()) -> Bool {
        now < until && store.getItem(key) == nil
    }

    /// Gives the gift once. Returns the lines to show, or nil if there's none.
    public static func claim(_ store: GameStore, wallet: Wallet, now: Date = Date()) -> [String]? {
        guard waiting(store, now: now) else { return nil }
        store.setItem(key, "1")
        let total = CoinShop.coins(store) + coins
        store.setItem("dd_mystery_coins", String(total))
        RaidSave(store: store).syncCoins(total)
        wallet.addGold(gold)
        wallet.addDiamonds(diamonds)
        GlobalInventory(store: store).add(lantern)
        return [
            "🎄 Happy holidays from Leo! Thank you for playing Dungeon Descent this year.",
            "🎁 \(coins) Mystery Coins, \(gold) gold and \(diamonds) diamonds are yours.",
            "🏮 And a Frostlight Lantern, in your saved items.",
        ]
    }
}

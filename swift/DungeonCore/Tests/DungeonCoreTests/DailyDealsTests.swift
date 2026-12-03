import XCTest
@testable import DungeonCore

/// 12.4.2: Daily Deals and the shops' new upgrades.
final class DailyDealsTests: XCTestCase {
    func hero() -> PlayerCharacter {
        PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer)
    }

    func testTheDaysDealsAreFixedForTheDayAndChange() {
        let a = DailyDeals.today(.coins, day: "2026-12-03")
        XCTAssertEqual(a.count, 3)
        XCTAssertEqual(a, DailyDeals.today(.coins, day: "2026-12-03"), "the same all day, for everyone")
        XCTAssertEqual(Set(a.map(\.id)).count, 3, "three different deals")
        let week = (1...7).map { DailyDeals.today(.coins, day: "2026-12-0\($0)").map(\.id) }
        XCTAssertGreaterThan(Set(week).count, 1, "they change from day to day")
        XCTAssertEqual(DailyDeals.today(.endless, day: "2026-12-03").count, 3)
        // The web version's numbers (js/49-daily-deals.js) come from the same rule.
        XCTAssertEqual(DailyDeals.hash("a"), 177670)
        // The web picks these for December 3, 2026 (checked in a browser).
        XCTAssertEqual(DailyDeals.today(.coins, day: "2026-12-03").map(\.id), ["d-cu-potions", "d-cu-vigor", "d-cu-focus"])
        XCTAssertEqual(DailyDeals.today(.endless, day: "2026-12-03").map(\.id), ["d-afk-ward", "d-afk-whetstone", "d-afk-potions"])
    }

    func testBuyingADealForTheNextRun() {
        let store = MemoryStore()
        let wallet = Wallet(store: store)
        store.setItem("dd_mystery_coins", "20")
        let day = "2026-12-03"
        guard let deal = DailyDeals.today(.coins, day: day).first(where: { !$0.now }) ?? DailyDeals.today(.coins, day: "2026-12-04").first(where: { !$0.now }) else { return XCTFail() }
        let dayUsed = DailyDeals.today(.coins, day: day).contains(deal) ? day : "2026-12-04"
        XCTAssertTrue(DailyDeals.buy(deal, .coins, store: store, wallet: wallet, day: dayUsed).ok)
        XCTAssertEqual(CoinShop.coins(store), 20 - deal.cost)
        XCTAssertFalse(DailyDeals.buy(deal, .coins, store: store, wallet: wallet, day: dayUsed).ok, "once a day")
        XCTAssertEqual(DailyDeals.pending(.coins, store), [deal.id])
        var r = Run(character: hero())
        let before = (r.atkBonus, r.maxHp, r.maxSp, r.inventory.count, r.gold)
        let log = DailyDeals.applyDungeon(store, to: &r, wallet: wallet)
        XCTAssertEqual(log.count, 1)
        XCTAssertFalse(before == (r.atkBonus, r.maxHp, r.maxSp, r.inventory.count, r.gold), "the boost was given")
        XCTAssertTrue(DailyDeals.pending(.coins, store).isEmpty, "used up")
        XCTAssertTrue(DailyDeals.applyDungeon(store, to: &r, wallet: wallet).isEmpty, "only once")
    }

    func testDealsGivenAtOnce() {
        let store = MemoryStore()
        let wallet = Wallet(store: store)
        store.setItem("dd_mystery_coins", "50")
        for day in (1...28).map({ String(format: "2026-11-%02d", $0) }) {
            for deal in DailyDeals.today(.coins, day: day) where deal.now {
                _ = DailyDeals.buy(deal, .coins, store: store, wallet: wallet, day: day)
            }
        }
        XCTAssertTrue(wallet.rubies > 0 || CustomSpirits.fragments(store) > 0 || GlobalInventory(store: store).items.contains { $0.type == "enchanted-tome" })
    }

    func testEndlessDealsAndUpgrades() {
        let store = MemoryStore()
        var save = AFKSave.load(store)
        save.totalPoints = 1000
        save.save(store)
        let day = "2026-12-03"
        let deals = DailyDeals.today(.endless, day: day)
        for d in deals { XCTAssertTrue(DailyDeals.buy(d, .endless, store: store, wallet: Wallet(store: store), day: day).ok) }
        XCTAssertEqual(AFKSave.load(store).totalPoints, 1000 - deals.reduce(0) { $0 + $1.cost })
        var u = AFKSave.load(store)
        u.upgrades = ["afk-heavy-hands": 2, "afk-plating": 1, "afk-point-sense": 3]
        let plain = AFKRun(character: hero(), index: 0, save: AFKSave(raw: [:]), weapon: nil, armor: nil)
        var run = AFKRun(character: hero(), index: 0, save: u, weapon: nil, armor: nil)
        XCTAssertEqual(run.atk, plain.atk + 16)
        XCTAssertEqual(run.def, plain.def + 3)
        XCTAssertEqual(run.pointsMult ?? 1, 1.3, accuracy: 0.001)
        XCTAssertEqual(DailyDeals.applyEndless(store, to: &run).count, deals.count)
        XCTAssertTrue(DailyDeals.pending(.endless, store).isEmpty)
    }

    func testTheNewCoinUpgrades() {
        let store = MemoryStore()
        var r = Run(character: hero())
        let base = r
        var dice = SeededDice(seed: 1)
        _ = CoinShop.apply(["cu-war-banner", "cu-stoneheart", "cu-mana-well", "cu-field-medic", "cu-deep-pockets", "cu-swift-feet"], to: &r, dice: &dice, wallet: Wallet(store: store))
        XCTAssertEqual(r.atkBonus, base.atkBonus + 2)
        XCTAssertEqual(r.maxHp, base.maxHp + 25)
        XCTAssertEqual(r.maxSp, base.maxSp + 15)
        XCTAssertEqual(r.potionMult, base.potionMult * 1.15, accuracy: 0.001)
        XCTAssertEqual(r.luckBonus, base.luckBonus + 0.10, accuracy: 0.001)
        XCTAssertTrue(CoinShop.isEndless(CoinShop.upgrades.first { $0.id == "cu-endless-edge" }!))
    }
}

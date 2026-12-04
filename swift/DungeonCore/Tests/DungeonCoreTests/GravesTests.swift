import XCTest
@testable import DungeonCore

/// 12.5: other players' graves, the gifts left at them, and receiving gifts.
final class GravesTests: XCTestCase {
    func freshRun(_ dungeon: String = "Crypt of Malachar") -> Run {
        Run(character: PlayerCharacter(name: "Leo", cls: "Warrior", race: "Human", prof: "Thief",
                                       dungeon: dungeon, difficulty: .wanderer))
    }

    func grave(_ id: String, _ dungeon: String = "Crypt of Malachar") -> Graves.Grave {
        Graves.Grave(id: id, name: "Mira", cls: "Bard", dungeon: dungeon, killedBy: "a Bone Golem", floor: 7)
    }

    let sword = Item(name: "Frostbrand Sword", icon: "🗡️", type: "weapon", desc: "Cold steel.", atkBase: [9, 14], level: 3)

    func testRunGravesSkipMineAndVisitedAndPreferThisDungeon() {
        let store = MemoryStore()
        Graves.savePool([grave("a", "The Hollow"), grave("b"), grave("mine"), grave("seen"), grave("c", "The Hollow")], store: store)
        Graves.rememberMine("mine", store: store)
        Graves.markVisited("seen", store: store)
        let g = Graves.forRun(dungeon: "Crypt of Malachar", store: store)
        XCTAssertEqual(g.map(\.id), ["b", "a", "c"])
    }

    func testAGraveCanBeRolledAndReadsTheHero() {
        var r = freshRun()
        r.graves = [grave("g1")]
        var found = false
        for seed in 0..<400 {
            var d = SeededDice(seed: UInt64(seed))
            if Encounters.rollEvent(r, dice: &d)?.id == "grave-g1" { found = true; break }
        }
        XCTAssertTrue(found)
        let ev = Encounters.event("grave-g1", run: r)
        XCTAssertNotNil(ev)
        XCTAssertTrue(ev!.text.contains("Here lies Mira, a Bard, who fell on floor 7 of Crypt of Malachar to a Bone Golem."))
        XCTAssertEqual(ev!.choices.count, 5)
        XCTAssertNil(Encounters.event("grave-g1"))   // without the run it's unknown
    }

    func testNoGravesNoGraveEvents() {
        let r = freshRun()
        for seed in 0..<400 {
            var d = SeededDice(seed: UInt64(seed))
            XCTAssertFalse(Encounters.rollEvent(r, dice: &d)?.id.hasPrefix("grave-") ?? false)
        }
    }

    func testLeavingGoldCostsTheGiverAndBlesses() {
        let store = MemoryStore(); let wallet = Wallet(store: store)
        var r = freshRun()
        r.graves = [grave("g1")]
        r.gold = 10
        r.pendingEvent = "grave-g1"
        var d = LoadedDice()
        let poor = Encounters.choose(0, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertTrue(poor.retry)
        XCTAssertNil(poor.graveGift)

        wallet.addGold(200); r.gold = 200
        r.pendingEvent = "grave-g1"
        r.hp = 1
        let atk = r.atkBonus
        let o = Encounters.choose(0, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertEqual(o.graveGift, Graves.Gift(graveId: "g1", from: "Leo", gold: 50))
        XCTAssertEqual(r.gold, 150)
        XCTAssertEqual(wallet.gold, 150)
        XCTAssertEqual(r.atkBonus, atk + 2)
        XCTAssertGreaterThan(r.hp, 1)
        XCTAssertEqual(r.graves, [])                       // found once
        XCTAssertTrue(Graves.visited(store).contains("g1")) // and never again
    }

    func testLeavingAMysteryCoin() {
        let store = MemoryStore(["dd_mystery_coins": "3"]); let wallet = Wallet(store: store)
        var r = freshRun()
        r.graves = [grave("g1")]
        r.pendingEvent = "grave-g1"
        var d = LoadedDice()
        let o = Encounters.choose(1, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertEqual(o.graveGift?.coins, 1)
        XCTAssertEqual(CoinShop.coins(store), 2)

        let broke = MemoryStore(); var r2 = freshRun()
        r2.graves = [grave("g2")]
        r2.pendingEvent = "grave-g2"
        XCTAssertTrue(Encounters.choose(1, &r2, dice: &d, wallet: Wallet(store: broke), store: broke).retry)
    }

    func testLeavingAnItemIsTwoStepsAndTakesItFromTheBag() {
        let store = MemoryStore(); let wallet = Wallet(store: store)
        var r = freshRun()
        r.graves = [grave("g1")]
        r.inventory = [sword, Mountainbreaker.weapon]
        r.pendingEvent = "grave-g1"
        var d = LoadedDice()
        let open = Encounters.choose(2, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertNil(open.graveGift)
        XCTAssertEqual(r.pendingEvent, "grave-items-g1")
        let pick = Encounters.event("grave-items-g1", run: r)!
        // The Mountainbreaker can't be given (the stash would bring it back).
        XCTAssertEqual(pick.choices, ["Frostbrand Sword, attack 14 to 19", "Never mind"])

        // Never mind goes back to the grave.
        _ = Encounters.choose(1, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertEqual(r.pendingEvent, "grave-g1")
        _ = Encounters.choose(2, &r, dice: &d, wallet: wallet, store: store)
        let o = Encounters.choose(0, &r, dice: &d, wallet: wallet, store: store)
        XCTAssertEqual(o.graveGift?.item?.name, "Frostbrand Sword")
        XCTAssertFalse(r.inventory.contains { $0.name == "Frostbrand Sword" })
        XCTAssertNil(r.pendingEvent)
        XCTAssertEqual(r.graves, [])
    }

    func testNothingToGiveWaits() {
        let store = MemoryStore()
        var r = freshRun()
        r.graves = [grave("g1")]
        r.inventory = []
        r.pendingEvent = "grave-g1"
        var d = LoadedDice()
        XCTAssertTrue(Encounters.choose(2, &r, dice: &d, wallet: Wallet(store: store), store: store).retry)
    }

    func testRespectsAndWalkingOn() {
        let store = MemoryStore()
        var r = freshRun()
        r.graves = [grave("g1"), grave("g2")]
        r.sp = 0
        r.pendingEvent = "grave-g1"
        var d = LoadedDice()
        let o = Encounters.choose(3, &r, dice: &d, wallet: Wallet(store: store), store: store)
        XCTAssertNil(o.graveGift)
        XCTAssertEqual(r.sp, min(r.maxSp, 10))
        r.pendingEvent = "grave-g2"
        _ = Encounters.choose(4, &r, dice: &d, wallet: Wallet(store: store), store: store)
        XCTAssertEqual(r.graves, [])
    }

    func testReceivingGiftsOnlyForMyGravesAndOnlyOnce() {
        let store = MemoryStore(); let wallet = Wallet(store: store)
        Graves.rememberMine("me", store: store)
        let gifts: [(id: String, gift: Graves.Gift)] = [
            ("x1", Graves.Gift(graveId: "me", from: "Mira", gold: 50)),
            ("x2", Graves.Gift(graveId: "me", from: "Kai", coins: 1)),
            ("x3", Graves.Gift(graveId: "me", from: "Sol", item: sword)),
            ("x4", Graves.Gift(graveId: "someone-else", from: "Bob", gold: 50)),
        ]
        let lines = Graves.receive(gifts, store: store, wallet: wallet)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0], "🪦 Mira found your grave and left you 50 gold.")
        XCTAssertEqual(wallet.gold, 50)
        XCTAssertEqual(CoinShop.coins(store), 1)
        XCTAssertTrue(GlobalInventory(store: store).has(named: "Frostbrand Sword"))
        // The same gifts again: nothing new.
        XCTAssertEqual(Graves.receive(gifts, store: store, wallet: wallet), [])
        XCTAssertEqual(wallet.gold, 50)
    }

    func testForgedGiftsAreCapped() {
        let store = MemoryStore(); let wallet = Wallet(store: store)
        Graves.rememberMine("me", store: store)
        var god = Item(name: "Cheat Blade", icon: "⚔️", type: "weapon", desc: "x", atkBase: [9999, 99999], level: 999)
        god.extra["legendary"] = .bool(false)
        let gifts: [(id: String, gift: Graves.Gift)] = [
            ("y1", Graves.Gift(graveId: "me", from: "Cheater", gold: 1_000_000)),
            ("y2", Graves.Gift(graveId: "me", from: "Cheater", coins: 500)),
            ("y3", Graves.Gift(graveId: "me", from: "Cheater", item: god)),
            ("y4", Graves.Gift(graveId: "me", from: "Cheater", item: Item(name: "?", icon: "?", type: "made-up", desc: ""))),
        ]
        let lines = Graves.receive(gifts, store: store, wallet: wallet)
        XCTAssertEqual(lines.count, 3)                 // the made-up item type is dropped
        XCTAssertEqual(wallet.gold, 50)
        XCTAssertEqual(CoinShop.coins(store), 1)
        let blade = GlobalInventory(store: store).items.first { $0.name == "Cheat Blade" }!
        XCTAssertEqual(blade.level, 50)
        XCTAssertEqual(blade.atkBase, [40, 40])
    }

    func testOldRunSavesStillLoad() throws {
        // A 12.4 run save has no "graves".
        var r = freshRun()
        r.graves = nil
        let data = try JSONEncoder().encode(r)
        let back = try JSONDecoder().decode(Run.self, from: data)
        XCTAssertNil(back.graves)
        r.graves = [grave("g1")]
        let back2 = try JSONDecoder().decode(Run.self, from: try JSONEncoder().encode(r))
        XCTAssertEqual(back2.graves, [grave("g1")])
    }
}

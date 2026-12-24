import XCTest
@testable import DungeonCore

final class FriendGiftsTests: XCTestCase {
    func sword(_ level: Int) -> Item {
        Item(name: "Mythic Sword", icon: "⚔️", type: "weapon", desc: "Sharp.", atkBase: [10, 14], level: level, weaponType: "sword")
    }

    func testGoldGoesFromSenderToFriend() {
        let a = MemoryStore(), b = MemoryStore()
        let wa = Wallet(store: a), wb = Wallet(store: b)
        wa.setGold(1000)
        let g = FriendGifts.Gift(from: "Jared", gold: 400)
        XCTAssertTrue(FriendGifts.take(g, store: a, wallet: wa))
        XCTAssertEqual(wa.gold, 600)
        let lines = FriendGifts.receive([("g1", g)], store: b, wallet: wb)
        XCTAssertEqual(wb.gold, 400)
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].contains("Jared sent you 400 gold"))
        // Each gift once.
        XCTAssertTrue(FriendGifts.receive([("g1", g)], store: b, wallet: wb).isEmpty)
        XCTAssertEqual(wb.gold, 400)
    }

    func testCantSendWhatYouDontHave() {
        let a = MemoryStore(); let wa = Wallet(store: a)
        wa.setGold(10)
        XCTAssertNotNil(FriendGifts.problem(.init(from: "x", gold: 50), store: a, wallet: wa))
        XCTAssertFalse(FriendGifts.take(.init(from: "x", gold: 50), store: a, wallet: wa))
        XCTAssertEqual(wa.gold, 10)
        XCTAssertNotNil(FriendGifts.problem(.init(from: "x", item: sword(5)), store: a, wallet: wa))
        XCTAssertNotNil(FriendGifts.problem(.init(from: "x", gold: 5, coins: 1), store: a, wallet: wa), "one thing per gift")
        wa.setGold(1_000_000)
        XCTAssertNotNil(FriendGifts.problem(.init(from: "x", gold: FriendGifts.maxGold + 1), store: a, wallet: wa))
    }

    func testFiveADay() {
        let a = MemoryStore(); let wa = Wallet(store: a)
        wa.setGold(100)
        let day = Date(timeIntervalSince1970: 86_400 * 20_000 + 3600)
        for _ in 0..<5 { XCTAssertTrue(FriendGifts.take(.init(from: "x", gold: 1), store: a, wallet: wa, now: day)) }
        XCTAssertEqual(FriendGifts.leftToday(a, now: day), 0)
        XCTAssertFalse(FriendGifts.take(.init(from: "x", gold: 1), store: a, wallet: wa, now: day))
        XCTAssertEqual(wa.gold, 95)
        // A failed send gives the day's gift back.
        FriendGifts.refund(.init(from: "x", gold: 1), store: a, wallet: wa, now: day)
        XCTAssertEqual(wa.gold, 96)
        XCTAssertEqual(FriendGifts.leftToday(a, now: day), 1)
        let tomorrow = day.addingTimeInterval(86_400)
        XCTAssertEqual(FriendGifts.leftToday(a, now: tomorrow), 5)
    }

    func testItemLeavesStashAndIsCappedNearFriendsLevel() {
        let a = MemoryStore(), b = MemoryStore()
        let wa = Wallet(store: a), wb = Wallet(store: b)
        GlobalInventory(store: a).save([sword(53)])
        let g = FriendGifts.Gift(from: "Jared", item: sword(53))
        XCTAssertTrue(FriendGifts.take(g, store: a, wallet: wa))
        XCTAssertTrue(GlobalInventory(store: a).items.isEmpty)
        // A brand-new friend: level 1, so the sword works at level 11.
        let lines = FriendGifts.receive([("g2", g)], store: b, wallet: wb)
        let got = GlobalInventory(store: b).items.first
        XCTAssertEqual(got?.level, 11)
        XCTAssertEqual(got.map(FriendGifts.fullLevel), 53)
        XCTAssertTrue(lines[0].contains("grows back to level 53"))
        // It grows as they level, and never shrinks.
        var r = Run(character: PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.inventory = [got!]
        r.level = 30
        FriendGifts.release(&r)
        XCTAssertEqual(r.inventory[0].level, 40)
        r.level = 45
        FriendGifts.release(&r)
        XCTAssertEqual(r.inventory[0].level, 53)
        XCTAssertNil(r.inventory[0].extra[FriendGifts.fullLevelKey], "fully grown: no cap left")
        r.level = 2
        FriendGifts.release(&r)
        XCTAssertEqual(r.inventory[0].level, 53)
    }

    func testLowGearIsntCapped() {
        let i = FriendGifts.capped(sword(8), level: 1)
        XCTAssertEqual(i.level, 8)
        XCTAssertNil(i.extra[FriendGifts.fullLevelKey])
    }

    func testRelicsCantBeGiven() {
        var relic = Item(name: "Crown", icon: "👑", type: "relic", desc: "A boss's.")
        relic.extra["bossRelic"] = .bool(true)
        XCTAssertFalse(FriendGifts.canGive(relic))
        XCTAssertNil(FriendGifts.sanitized(.init(from: "x", item: relic)))
    }

    func testSanitizedClampsHackedGifts() {
        let g = FriendGifts.sanitized(.init(from: "  ", gold: 999_999_999))
        XCTAssertEqual(g?.gold, FriendGifts.maxGold)
        XCTAssertEqual(g?.from, "A friend")
        var huge = sword(1)
        huge.level = 99_999
        huge.atkBase = [1_000_000, 2_000_000]
        let s = FriendGifts.sanitized(.init(from: "x", item: huge))?.item
        XCTAssertEqual(s?.level, 1000)
        XCTAssertEqual(s?.atkBase, [200, 200])
        XCTAssertNil(FriendGifts.sanitized(.init(from: "x", gun: "not-a-gun")))
    }

    func testGunAndDuplicateBecomesGold() {
        let a = MemoryStore(), b = MemoryStore()
        let wa = Wallet(store: a), wb = Wallet(store: b)
        guard let gun = Guns.all.first else { return XCTFail("no guns") }
        Guns.addOwned(gun.id, a)
        Guns.equip(gun.id, store: a)
        XCTAssertNotNil(FriendGifts.problem(.init(from: "x", gun: gun.id), store: a, wallet: wa), "equipped guns stay")
        Guns.equip(nil, store: a)
        XCTAssertTrue(FriendGifts.take(.init(from: "x", gun: gun.id), store: a, wallet: wa))
        XCTAssertFalse(Guns.owned(a).contains(gun.id))
        _ = FriendGifts.receive([("g3", .init(from: "x", gun: gun.id))], store: b, wallet: wb)
        XCTAssertTrue(Guns.owned(b).contains(gun.id))
        // A second copy is paid out as gold instead of lost.
        let lines = FriendGifts.receive([("g4", .init(from: "x", gun: gun.id))], store: b, wallet: wb)
        XCTAssertTrue(lines[0].contains("became"))
        XCTAssertGreaterThan(wb.gold, 0)
    }

    func testGiftRoundTripsThroughJSON() throws {
        var i = sword(20)
        i.extra[FriendGifts.fullLevelKey] = .number(40)
        let g = FriendGifts.Gift(from: "Leo", item: i, note: "For the Abyss")
        let back = try JSONDecoder().decode(FriendGifts.Gift.self, from: JSONEncoder().encode(g))
        XCTAssertEqual(back, g)
        XCTAssertEqual(FriendGifts.fullLevel(back.item!), 40)
    }
}

/// 12.8 additions: the holiday gift, gun rarity and selling, armor rarity,
/// Endless potions, the skill catch-up and difficulty descriptions.
final class Update128Tests: XCTestCase {
    func hero() -> PlayerCharacter {
        PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer)
    }

    func testHolidayGiftOnceAndOnlyUntilJanuary() {
        let s = MemoryStore(); let w = Wallet(store: s)
        let dec = Date(timeIntervalSince1970: 1_798_200_000)  // 25 Dec 2026
        XCTAssertNotNil(HolidayGift.claim(s, wallet: w, now: dec))
        XCTAssertEqual(CoinShop.coins(s), HolidayGift.coins)
        XCTAssertEqual(w.gold, HolidayGift.gold)
        XCTAssertEqual(w.diamonds, HolidayGift.diamonds)
        XCTAssertTrue(GlobalInventory(store: s).items.contains { $0.name == "Frostlight Lantern" })
        XCTAssertNil(HolidayGift.claim(s, wallet: w, now: dec), "once")
        let late = MemoryStore()
        XCTAssertNil(HolidayGift.claim(late, wallet: Wallet(store: late), now: HolidayGift.until.addingTimeInterval(1)))
    }

    func testLanternWorksAsARune() {
        var r = Run(character: hero())
        let hp = r.maxHp
        r.inventory = [HolidayGift.lantern]
        let out = Inventory.use(&r, at: 0)
        XCTAssertTrue(out.used)
        XCTAssertEqual(r.maxHp, hp + 20)
    }

    func testGunRarityAndSellBack() {
        let s = MemoryStore(); let w = Wallet(store: s)
        guard let g = Guns.gun("revolver") else { return XCTFail() }
        Guns.addOwned(g.id, s)
        w.setDiamonds(1000)
        let cost = Guns.rarityUpCost(g, s)!
        _ = Guns.raiseRarity(g.id, wallet: w, store: s)
        XCTAssertEqual(w.diamonds, 1000 - cost)
        XCTAssertEqual(Guns.rarity(g.id, s), 1)
        let up = Guns.atRarity(g, s)
        XCTAssertGreaterThan(up.damage.upperBound, g.damage.upperBound)
        Guns.equip(g.id, store: s)
        XCTAssertEqual(Guns.equipped(s)?.damage, up.damage, "the equipped gun hits at its rarity")
        XCTAssertTrue(Guns.sell(g.id, wallet: w, store: s).contains("Unequip"))
        Guns.equip(nil, store: s)
        let before = w.diamonds
        _ = Guns.sell(g.id, wallet: w, store: s)
        XCTAssertEqual(w.diamonds, before + Guns.sellPrice(g))
        XCTAssertFalse(Guns.owned(s).contains(g.id))
        XCTAssertEqual(Guns.rarity(g.id, s), 0, "its rarity goes with it")
    }

    func testDifficultiesAreDescribed() {
        for d in CharacterTuning.difficulties { XCTAssertFalse(CharacterTuning.describe(d).isEmpty, d.rawValue) }
    }

    func testSkillCatchUpForEndlessLevels() {
        var r = Run(character: hero())
        var d = SystemDice()
        Skills.start(&r, dice: &d)
        r.level = 30
        let owed = Skills.catchUp(&r)
        XCTAssertGreaterThan(owed, 0)
        XCTAssertEqual(r.skillRepicks, owed)
        XCTAssertEqual(Skills.catchUp(&r), 0, "not counted twice")
        var fresh = Run(character: hero())
        Skills.start(&fresh, dice: &d)
        XCTAssertEqual(Skills.catchUp(&fresh), 0, "level 1 owes nothing")
    }
}

import XCTest
@testable import DungeonCore

/// 12.4: enchantments, the Sanctum's prices, Rubies (docs/12.4-CORRUPTION.md 5–7).
final class EnchantmentsTests: XCTestCase {
    func sword(_ rarity: String = "common") -> Item {
        var i = Item(name: "Iron Sword", icon: "🗡️", type: "weapon", desc: "A sword.", atkBase: [5, 9], level: 1)
        i.extra["rarity"] = .string(rarity)
        return i
    }
    func armor() -> Item { Item(name: "Leather Armor", icon: "🛡️", type: "armor", desc: "Armor.", defBase: 3, level: 1) }
    func wallet(gold: Int = 10_000, diamonds: Int = 100, rubies: Int = 50) -> Wallet {
        let w = Wallet(store: MemoryStore())
        w.setGold(gold); w.setDiamonds(diamonds); w.setRubies(rubies)
        return w
    }
    func newRun() -> Run {
        Run(character: PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer))
    }
    func foe(_ name: String = "Grave Rat", hp: Int = 100) -> Enemy { Enemy(name: name, icon: "👾", hp: hp, maxHp: hp, atk: 5...8, gold: 1...2) }

    func testEnchantingCostsAndSlots() {
        let w = wallet()
        var s = sword()
        XCTAssertEqual(Enchantments.slots(s), 1, "common: one slot")
        XCTAssertTrue(Enchantments.enchant(&s, "emberbrand", wallet: w).ok)
        XCTAssertEqual(w.gold, 8000)
        XCTAssertFalse(Enchantments.enchant(&s, "twinstrike", wallet: w).ok, "no free slot")
        var legendary = sword("legendary")
        XCTAssertEqual(Enchantments.slots(legendary), 3)
        XCTAssertTrue(Enchantments.enchant(&legendary, "rimebite", wallet: w).ok)
        XCTAssertFalse(Enchantments.enchant(&legendary, "emberbrand", wallet: w).ok, "one damage type per weapon")
        XCTAssertTrue(Enchantments.enchant(&legendary, "executioner", wallet: w).ok)
        XCTAssertEqual(w.rubies, 42)
        XCTAssertFalse(Enchantments.enchant(&legendary, "briarguard", wallet: w).ok, "armor enchantments don't go on weapons")
        XCTAssertEqual(Enchantments.describe(legendary), "Enchanted: ❄️ Rimebite, 🪦 Executioner")
    }

    func testCantAffordIt() {
        let w = wallet(gold: 0, diamonds: 0, rubies: 0)
        var s = sword()
        let out = Enchantments.enchant(&s, "corrupting", wallet: w)
        XCTAssertFalse(out.ok)
        XCTAssertTrue(out.message.contains("12 Rubies"))
        XCTAssertTrue(Enchantments.list(s).isEmpty)
    }

    func testRemovingCostsGoldAndFreesTheSlot() {
        let w = wallet()
        var s = sword()
        _ = Enchantments.enchant(&s, "twinstrike", wallet: w)
        XCTAssertTrue(Enchantments.remove(&s, "twinstrike", wallet: w).ok)
        XCTAssertEqual(w.gold, 10_000 - Enchantments.removeCost)
        XCTAssertTrue(Enchantments.enchant(&s, "bloodthirst", wallet: w).ok)
    }

    func testATomeIsFree() {
        let w = wallet(gold: 0, diamonds: 0, rubies: 0)
        var s = sword()
        var d = SeededDice(seed: 4)
        XCTAssertTrue(Enchantments.useTome(on: &s, wallet: w, dice: &d).ok)
        XCTAssertEqual(Enchantments.list(s).count, 1)
    }

    func testElementalWeaponsChangeYourAttacks() {
        var r = newRun()
        XCTAssertEqual(Enchantments.attackType(r), .physical)
        var s = sword()
        _ = Enchantments.enchant(&s, "hallowed", wallet: wallet())
        r.equippedWeapon = s
        XCTAssertEqual(Enchantments.attackType(r), .holy)
        XCTAssertEqual(Combat.attackType(r), .holy)
    }

    func testExecutionerAndBloodthirst() {
        var r = newRun()
        var s = sword("rare")
        let w = wallet()
        _ = Enchantments.enchant(&s, "executioner", wallet: w)
        _ = Enchantments.enchant(&s, "bloodthirst", wallet: w)
        r.equippedWeapon = s
        var e = foe(hp: 100); e.hp = 15
        r.enemy = e
        var log: [String] = []
        var calm = LoadedDice(rolls: [], chances: Array(repeating: false, count: 10))
        XCTAssertEqual(Enchantments.beforeHit(&r, 10, dice: &calm, log: &log), 25)
        r.hp = 50; r.maxHp = 100
        Enchantments.afterHit(&r, 50, dice: &calm, log: &log)
        XCTAssertEqual(r.hp, 56, "12% of 50")
    }

    func testWardingAndSecondWind() {
        var r = newRun()
        var a = armor()
        a.extra["rarity"] = .string("rare")
        let w = wallet()
        _ = Enchantments.enchant(&a, "warding-fire", wallet: w)
        _ = Enchantments.enchant(&a, "second-wind", wallet: w)
        r.equippedArmor = a
        r.dungeon = "The Ashbound Wastes"
        r.enemy = foe("Cinder Imp")
        var log: [String] = []
        XCTAssertEqual(Enchantments.attackElement(foe("Cinder Imp"), dungeon: r.dungeon), .fire)
        XCTAssertEqual(Enchantments.incoming(&r, 20, log: &log), 10)
        r.enemy = foe("Grave Rat")
        r.dungeon = "Crypt of Malachar"
        XCTAssertEqual(Enchantments.incoming(&r, 20, log: &log), 20, "plain blows aren't warded")
        r.maxHp = 100; r.hp = 20
        Enchantments.afterHurt(&r, 5, log: &log)
        XCTAssertEqual(r.hp, 50)
        r.hp = 10
        Enchantments.afterHurt(&r, 5, log: &log)
        XCTAssertEqual(r.hp, 10, "once a fight")
    }

    func testClearmindHalvesDarkness() {
        var r = newRun()
        var a = armor()
        _ = Enchantments.enchant(&a, "clearmind", wallet: wallet())
        r.equippedArmor = a
        var log: [String] = []
        CorruptionDamage.addDarkness(&r, 10, log: &log)
        XCTAssertEqual(r.darkness, 5)
    }

    func testRubiesFromBossesByDifficulty() {
        XCTAssertEqual(Enchantments.bossRubies(.wanderer), 1)
        XCTAssertEqual(Enchantments.bossRubies(.nightmare), 3)
        XCTAssertEqual(Enchantments.bossRubies(.impossible), 5)
        var r = newRun()
        var boss = foe("Malachar the Undying"); boss.isBoss = true
        var log: [String] = []
        var d = LoadedDice(rolls: [], chances: [false, false, false])
        XCTAssertEqual(Enchantments.onKill(&r, boss, dice: &d, log: &log), 1)
        XCTAssertEqual(r.rubiesFound, 1)
    }

    func testTheMineHasRubies() {
        let deep = Mine.tables.last!.1
        XCTAssertTrue(deep.contains { $0.type == "mine-ruby" })
        var m = MineRun(name: "T", cls: "Warrior", level: 1, skills: [], hp: 100, maxHp: 100)
        m.chest = deep.filter { $0.type == "mine-ruby" }
        XCTAssertEqual(Mine.surface(m, defeated: false).rubies, 4)
    }

    func testAWalletKeepsRubies() {
        let w = wallet(rubies: 0)
        w.addRubies(3)
        XCTAssertTrue(w.spendRubies(2))
        XCTAssertFalse(w.spendRubies(2))
        XCTAssertEqual(w.rubies, 1)
    }
}

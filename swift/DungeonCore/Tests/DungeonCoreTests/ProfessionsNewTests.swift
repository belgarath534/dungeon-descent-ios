import XCTest
@testable import DungeonCore

/// 12.9: the seven new professions.
final class ProfessionsNewTests: XCTestCase {
    func hero(_ prof: String, dungeon: String = "Crypt of Malachar", hunter: Bool = false) -> Run {
        var ch = PlayerCharacter(name: "P", cls: "Warrior", race: "Human", prof: prof, dungeon: dungeon, difficulty: .wanderer)
        ch.hunterMode = hunter
        return Run(character: ch)
    }

    func testListed() {
        for p in ["Songweaver", "Hunter", "Brewmaster", "Enchanter", "Sailor", "Locksmith", "Cartographer"] {
            XCTAssertTrue(GameData.professions.contains { $0.id == p }, p)
        }
    }

    func testStartBonuses() {
        XCTAssertEqual(hero("Songweaver").atkBonus, hero("Blacksmith").atkBonus + 2)
        let sea = hero("Sailor", dungeon: "The Sunken Archives"), land = hero("Sailor")
        XCTAssertEqual(sea.atkBonus, land.atkBonus + 2)
        XCTAssertEqual(sea.defBonus, land.defBonus + 3)
        XCTAssertEqual(hero("Cartographer").fleeBonus, hero("Blacksmith").fleeBonus + 0.10, accuracy: 0.0001)
        XCTAssertEqual(hero("Hunter", hunter: true).hunter?.dist, (hero("Songweaver", hunter: true).hunter?.dist ?? 0) + 3)
    }

    func testSongweaverHealsAfterWin() {
        var r = hero("Songweaver")
        r.hp = r.maxHp - 20
        XCTAssertTrue(Professions.afterWin(&r).contains("5 HP"))
        XCTAssertEqual(r.hp, r.maxHp - 15)
        var full = hero("Songweaver")
        XCTAssertEqual(Professions.afterWin(&full), "")
    }

    func testHunterAndEnchanterDamage() {
        let wolf = Enemy(name: "Dire Wolf", icon: "", hp: 100, maxHp: 100, atk: 1...1, gold: 1...1)
        let ghost = Enemy(name: "Ghost", icon: "", hp: 100, maxHp: 100, atk: 1...1, gold: 1...1)
        XCTAssertTrue(Professions.isBeast(wolf))
        XCTAssertFalse(Professions.isBeast(ghost))
        XCTAssertEqual(Professions.dealt(hero("Hunter"), 100, against: wolf), 120)
        XCTAssertEqual(Professions.dealt(hero("Hunter"), 100, against: ghost), 100)
        var e = hero("Enchanter")
        XCTAssertEqual(Professions.dealt(e, 100, against: ghost), 100)
        var w = Item(name: "Sword", icon: "", type: "weapon", desc: "")
        w.extra["enchants"] = .array([.string("staggering-blow")])
        e.equippedWeapon = w
        XCTAssertFalse(Enchantments.list(w).isEmpty)
        XCTAssertEqual(Professions.dealt(e, 100, against: ghost), 110)
    }

    func testFloorGifts() {
        var a = hero("Brewmaster")
        let before = a.inventory.count
        XCTAssertEqual(Professions.onFloor(&a).count, 1)
        XCTAssertEqual(a.inventory.count, before + 1)
        var en = hero("Enchanter")
        en.floor = 2
        XCTAssertTrue(Professions.onFloor(&en).isEmpty)
        en.floor = 3
        XCTAssertEqual(Professions.onFloor(&en).count, 1)
        XCTAssertTrue(en.inventory.contains { $0.type == "enchanted-tome" })
        var c = hero("Cartographer")
        c.floorRoomsNeeded = 6
        c.roomPlan = ["treasure", "merchant", "normal", "normal", "normal", "normal"]
        let line = Professions.onFloor(&c).first ?? ""
        XCTAssertTrue(line.contains("6 rooms") && line.contains("a treasure room") && line.contains("a merchant") && line.contains("4 others"), line)
    }

    func testLocksmithVault() {
        var raid = Lair.Raid(lairId: "l", lairName: "L", owner: "O", theme: "Crypt of Malachar", steps: [], vault: 1000)
        XCTAssertEqual(raid.loot, 300)
        raid.locksmith = true
        XCTAssertEqual(raid.loot, 345)
        raid.jammed = true
        XCTAssertEqual(raid.loot, 258)
        var r = hero("Locksmith")
        Lair.start(&r, Lair.Raid(lairId: "l", lairName: "L", owner: "O", theme: "Crypt of Malachar", steps: [], vault: 1000))
        XCTAssertEqual(r.lairRaid?.locksmith, true)
    }
}

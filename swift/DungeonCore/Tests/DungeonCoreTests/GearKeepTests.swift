import XCTest
@testable import DungeonCore

/// 12.4.1: a level 50 weapon swapped out for another came back at level 21,
/// because an old copy with the same name was first in the saved items.
final class GearKeepTests: XCTestCase {
    private func newRun() -> Run {
        Run(character: PlayerCharacter(name: "G", cls: "Warrior", race: "Human", prof: "Thief",
                                       dungeon: "Crypt of Malachar", difficulty: .wanderer))
    }
    private func mb(_ level: Int) -> Item { var w = Mountainbreaker.weapon; w.level = level; return w }

    func testSwappingOutKeepsTheUpgradedCopyOnVictory() {
        let s = MountainbreakerTests.Mem()
        let stash = GlobalInventory(store: s)
        stash.save([mb(21)])
        stash.saveEquipped(weapon: mb(50), armor: nil)
        var r = newRun()
        stash.load(into: &r)
        r.inventory.append(Item(name: "Dagger", icon: "🗡", type: "weapon", desc: "", atkBase: [3, 5], level: 1, weaponType: "dagger", isEquippable: true))
        _ = Inventory.equip(&r, at: r.inventory.count - 1)
        stash.keep(from: r)
        let saved = stash.items.filter { $0.name == Mountainbreaker.weapon.name }
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.level, 50)
    }

    func testDeathKeepsTheUpgradedCopy() {
        let s = MountainbreakerTests.Mem()
        let stash = GlobalInventory(store: s)
        stash.save([mb(21)])
        var r = newRun()
        r.inventory = [mb(50)]
        stash.keepOnDeath(from: r)
        XCTAssertEqual(stash.items.filter { $0.name == Mountainbreaker.weapon.name }.map { $0.level }, [50])
    }

    func testALowerCopyNeverReplacesAHigherOne() {
        let s = MountainbreakerTests.Mem()
        let stash = GlobalInventory(store: s)
        stash.save([mb(50)])
        stash.add(mb(21))
        XCTAssertEqual(stash.items.map { $0.level }, [50])
        var r = newRun()
        s.d["dd_global_inv"] = String(data: try! JSONEncoder().encode([mb(21), mb(50)]), encoding: .utf8)
        stash.load(into: &r)
        XCTAssertEqual(r.inventory.map { $0.level }, [50])
    }
}

final class SorrySaleTests: XCTestCase {
    func testFourDaysHalfOffOnceWithoutTouchingABirthdayDiscount() {
        let s = MountainbreakerTests.Mem()
        s.setItem("dd_blacksmith_discount", #"{"pct":0.15,"source":"Birthday 2025"}"#)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(Blacksmith.grantSorry(s, now: now))
        XCTAssertFalse(Blacksmith.grantSorry(s, now: now.addingTimeInterval(86400)))
        XCTAssertEqual(Blacksmith.discount(s, now: now.addingTimeInterval(3 * 86400)).pct, 0.5)
        XCTAssertEqual(Blacksmith.discount(s, now: now.addingTimeInterval(3 * 86400)).source, "Apology")
        XCTAssertEqual(Blacksmith.upgradeCost(level: 5, prof: nil, store: s, now: now) * 2,
                       Blacksmith.upgradeCost(level: 5, prof: nil, store: MountainbreakerTests.Mem(), now: now), accuracy: 1)
        // After 4 days the birthday discount is still there.
        XCTAssertEqual(Blacksmith.discount(s, now: now.addingTimeInterval(4 * 86400 + 1)).pct, 0.15)
    }
}

import XCTest
@testable import DungeonCore

/// 12.5: saved gear is shared by every character, but a run keeps the copy it
/// started with. A player's Artificer, mid-run with a level 21 Mountainbreaker,
/// would have turned the Death Knight's level 49 one back into level 21 by
/// winning.
final class SharedGearTests: XCTestCase {
    func hammer(_ lvl: Int) -> Item { var w = Mountainbreaker.weapon; w.level = lvl; return w }
    func artificerRun() -> Run {
        Run(character: PlayerCharacter(name: "Arti", cls: "Artificer", race: "Human", prof: "Thief",
                                       dungeon: "Crypt of Malachar", difficulty: .wanderer))
    }
    func levels(_ g: GlobalInventory) -> [Int] {
        (g.items + [g.equippedWeapon].compactMap { $0 }).filter(Mountainbreaker.isIt).map { $0.level ?? 1 }
    }

    func testWinningWithAnOldCopyKeepsTheBetterOne() {
        let g = GlobalInventory(store: MemoryStore())
        g.saveEquipped(weapon: hammer(49), armor: nil)
        var a = artificerRun(); a.equippedWeapon = hammer(21)
        g.keep(from: a)
        XCTAssertEqual(levels(g), [49])
    }

    func testAnOldCopyInTheBagToo() {
        let g = GlobalInventory(store: MemoryStore())
        g.save([hammer(49)])
        var a = artificerRun(); a.inventory = [hammer(21)]
        g.keep(from: a)
        XCTAssertEqual(levels(g), [49])
    }

    func testAHigherCopyFromTheRunStillWins() {
        let g = GlobalInventory(store: MemoryStore())
        g.saveEquipped(weapon: hammer(21), armor: nil)
        var a = artificerRun(); a.equippedWeapon = hammer(30)
        g.keep(from: a)
        XCTAssertEqual(levels(g), [30])
    }

    func testOtherGearIsUntouched() {
        let g = GlobalInventory(store: MemoryStore())
        let sword = Item(name: "Iron Sword", icon: "⚔️", type: "weapon", desc: "", atkBase: [5, 8], level: 3)
        g.save([sword])
        let mail = Item(name: "Chain Mail", icon: "🛡", type: "armor", desc: "", defBase: 5, level: 2)
        var a = artificerRun(); a.inventory = [sword, mail]
        g.keep(from: a)
        XCTAssertEqual(g.items.map(\.name), ["Iron Sword", "Chain Mail"])
        XCTAssertEqual(g.items.map { $0.level ?? 1 }, [3, 2])
    }

    func testResumingARunPicksUpTheBetterCopy() {
        let g = GlobalInventory(store: MemoryStore())
        g.saveEquipped(weapon: hammer(49), armor: nil)
        var a = artificerRun(); a.equippedWeapon = hammer(21); a.inventory = [hammer(21)]
        let changed = g.refresh(&a)
        XCTAssertEqual(a.equippedWeapon?.level, 49)
        XCTAssertEqual(a.inventory.first?.level, 49)
        XCTAssertEqual(changed, ["Mountainbreaker, now level 49", "Mountainbreaker, now level 49"])
        XCTAssertEqual(g.refresh(&a), [])   // nothing more to catch up on
    }
}

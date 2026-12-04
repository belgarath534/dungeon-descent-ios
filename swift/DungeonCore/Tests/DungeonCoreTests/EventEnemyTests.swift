import XCTest
@testable import DungeonCore

/// 12.5: event enemies are as strong as the floor and the hero (the Sunken
/// Ship's monster and the Siren used to come at their floor 1 strength).
final class EventEnemyTests: XCTestCase {
    func abyssRun(level: Int, floor: Int) -> Run {
        var r = Run(character: PlayerCharacter(name: "Big", cls: "Warrior", race: "Human", prof: "Thief",
                                               dungeon: "The Abyssal Deep", difficulty: .wanderer))
        r.level = level
        r.floor = floor
        return r
    }

    func shipMonster(_ r: Run) -> Enemy {
        var run = r
        run.pendingEvent = "abyssal-ship"
        var d = LoadedDice(rolls: [9, 0])   // the monster, the first one
        let store = MemoryStore()
        return Encounters.choose(0, &run, dice: &d, wallet: Wallet(store: store), store: store).enemy!
    }

    func testTheSunkenShipMonsterScales() {
        let t = Bestiary.enemies(for: "The Abyssal Deep").t2[0]
        let low = shipMonster(abyssRun(level: 1, floor: 1))
        let high = shipMonster(abyssRun(level: 50, floor: 9))
        XCTAssertEqual(low.name, t.name)
        XCTAssertEqual(low.hp, t.hp)
        XCTAssertGreaterThan(high.hp, t.hp * 5)
        XCTAssertGreaterThan(high.atk.lowerBound, t.atk.lowerBound * 3)
    }

    func testTheSirenScales() {
        var r = abyssRun(level: 50, floor: 9)
        r.pendingEvent = "abyssal-singing"
        var d = LoadedDice(chances: [false])
        let store = MemoryStore()
        let siren = Encounters.choose(0, &r, dice: &d, wallet: Wallet(store: store), store: store).enemy!
        XCTAssertEqual(siren.name, "Siren")
        XCTAssertGreaterThan(siren.hp, 65 * 5)
    }
}

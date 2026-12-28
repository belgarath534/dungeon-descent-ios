import XCTest
@testable import DungeonCore

/// 12.9: the six new races.
final class RacesNewTests: XCTestCase {
    func hero(_ race: String, dungeon: String = "Crypt of Malachar") -> Run {
        var r = Run(character: PlayerCharacter(name: "R", cls: "Warrior", race: race, prof: "Blacksmith", dungeon: dungeon, difficulty: .wanderer))
        _ = Races.start(&r, classTraits: true, wallet: Wallet(store: MemoryStore()))
        return r
    }

    func testListed() {
        for r in ["Catfolk", "Lizardfolk", "Centaur", "Fairy", "Minotaur", "Werewolf"] {
            XCTAssertTrue(GameData.races.contains { $0.id == r }, r)
        }
    }

    func testStats() {
        let human = Run(character: PlayerCharacter(name: "R", cls: "Warrior", race: "Halfling", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer))
        XCTAssertEqual(hero("Lizardfolk").defBonus, 3)
        XCTAssertEqual(hero("Fairy").maxHp, jsRound(Double(GameData.classInfo("Warrior").maxHp) * 0.85))
        XCTAssertEqual(hero("Minotaur").maxHp, jsRound(Double(GameData.classInfo("Warrior").maxHp) * 1.10))
        XCTAssertGreaterThan(hero("Centaur").fleeBonus, 0.09)
        _ = human
    }

    func testNineLivesOncePerFloor() {
        var r = hero("Catfolk")
        var log: [String] = []
        r.hp = 0
        XCTAssertTrue(Races.nineLives(&r, log: &log))
        XCTAssertEqual(r.hp, 1)
        r.hp = 0
        XCTAssertFalse(Races.nineLives(&r, log: &log))
        r.floor += 1
        XCTAssertTrue(Races.nineLives(&r, log: &log))
    }

    func testLizardfolkHealsOnKill() {
        var r = hero("Lizardfolk")
        r.hp = r.maxHp - 10
        XCTAssertTrue(Races.onKill(&r).contains("+3 HP"))
        XCTAssertEqual(r.hp, r.maxHp - 7)
    }

    func testCentaurChargeAndWerewolf() {
        var d = SeededDice(seed: 1)
        var log: [String] = []
        var c = hero("Centaur")
        c.enemy = Enemy(name: "Target", icon: "", hp: 100, maxHp: 100, atk: 1...1, gold: 1...1)
        XCTAssertEqual(Races.attack(c, 100, dice: &d, log: &log), 150)
        c.enemy?.hitsTaken = 1
        XCTAssertEqual(Races.attack(c, 100, dice: &d, log: &log), 100)

        var w = hero("Werewolf")
        Races.hourNow = { 23 }
        XCTAssertEqual(Races.attack(w, 100, dice: &d, log: &log), 120)
        Races.hourNow = { 12 }
        XCTAssertEqual(Races.attack(w, 100, dice: &d, log: &log), 100)
        w.hp = w.maxHp / 5
        XCTAssertEqual(Races.attack(w, 100, dice: &d, log: &log), 125)
        Races.hourNow = { Calendar.current.component(.hour, from: Date()) }
    }

    func testMinotaurSense() {
        var m = hero("Minotaur")
        m.floorRoomsNeeded = 5
        m.roomPlan = ["merchant", "normal", "normal", "normal", "normal"]
        let lines = Professions.onFloor(&m)
        XCTAssertTrue(lines.first?.contains("Labyrinth sense") == true, "\(lines)")
        XCTAssertTrue(lines.first?.contains("a merchant") == true)
    }
}

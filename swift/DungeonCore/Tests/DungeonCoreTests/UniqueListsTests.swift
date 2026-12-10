import XCTest
@testable import DungeonCore

/// 12.6: SwiftUI lists need each row's identity once. A skill listed twice
/// gave two combat buttons with the same identity, which can crash SwiftUI
/// with only Apple's code in the crash report.
final class UniqueListsTests: XCTestCase {
    func hero() -> Run {
        Run(character: PlayerCharacter(name: "U", cls: "Warrior", race: "Human", prof: "Mercenary",
                                       dungeon: "Crypt of Malachar", difficulty: .wanderer))
    }

    func testASkillListedTwiceShowsOnce() {
        var r = hero()
        let a = Skills.all(for: "Warrior")[0].effect, b = Skills.all(for: "Warrior")[1].effect
        r.unlockedSkills = [a, b, a]
        XCTAssertEqual(Skills.unlocked(r).map(\.effect), [a, b])
    }

    func testPickingAKnownSkillDoesNotAddItAgain() {
        var r = hero()
        let a = Skills.all(for: "Warrior")[0].effect
        r.unlockedSkills = [a]
        r.skillChoices = [a]
        Skills.pick(&r, a)
        XCTAssertEqual(r.unlockedSkills, [a])
    }

    func testSoulReaperDoesNotStealAnOfferedSkill() {
        var r = hero()
        let all = Skills.all(for: "Warrior").map(\.effect)
        r.unlockedSkills = [all[0]]
        r.skillPool = [all[1], all[2]]
        r.skillChoices = [all[1]]
        r.subclass = "soul-reaper"
        var e = Enemy(name: "Elite", icon: "👾", hp: 10, maxHp: 10, atk: 5...8, gold: 1...2)
        e.isElite = true
        var log: [String] = []
        Subclasses.onKill(&r, e, log: &log)
        XCTAssertEqual(r.unlockedSkills, [all[0], all[2]])
        Skills.pick(&r, all[1])
        XCTAssertEqual(Set(r.unlockedSkills).count, r.unlockedSkills.count)
    }

    func testHeistListsHaveUniqueIds() {
        XCTAssertEqual(Set(Lair.traps.map(\.id)).count, Lair.traps.count)
        XCTAssertEqual(Set(Lair.events.map(\.id)).count, Lair.events.count)
        XCTAssertEqual(Set(Lair.puzzles.map(\.id)).count, Lair.puzzles.count)
    }
}

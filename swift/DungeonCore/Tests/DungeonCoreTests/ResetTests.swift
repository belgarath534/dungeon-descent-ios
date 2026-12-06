import XCTest
@testable import DungeonCore

/// 12.5: resetting a Legacy hero's level or skills without a prestige
/// (jared, who has every star and wanted his Sentinel skills).
final class ResetTests: XCTestCase {
    func legacyHero(level: Int = 30, skills: [String]) -> PlayerCharacter {
        var c = PlayerCharacter(name: "Jared", cls: "Warrior", race: "Human", prof: "Thief",
                                dungeon: "Crypt of Malachar", difficulty: .wanderer, runMode: "legacy")
        c.persistLevel = level
        c.extra["persistXp"] = .number(120)
        c.extra["persistSkills"] = .array(skills.map { .string($0) })
        c.extra["prestige"] = .number(10)
        c.dungeonTier = 6
        return c
    }

    var warriorSkills: [String] { Array(Skills.all(for: "Warrior").map(\.effect).prefix(5)) }

    /// A run started the way the app starts one.
    func start(_ c: PlayerCharacter, seed: UInt64 = 4) -> Run {
        var r = Run(character: c)
        _ = Legacy.start(&r, c)
        Multiclass.start(&r, c)
        var d = SeededDice(seed: seed)
        Skills.start(&r, dice: &d)
        Skills.offerRepick(&r, dice: &d)
        return r
    }

    func testResetLevelKeepsTheStars() {
        var c = legacyHero(skills: warriorSkills)
        let o = CharacterTuning.resetLevel(&c)
        XCTAssertTrue(o.ok, o.message)
        XCTAssertEqual(c.persistLevel, 1)
        XCTAssertEqual(c.dungeonTier, 1)
        XCTAssertEqual(Prestige.stars(c), 10, "no star taken, none given")
        XCTAssertTrue(CharacterTuning.savedSkills(c).isEmpty)
        XCTAssertFalse(CharacterTuning.resetLevel(&c).ok, "already level 1")
        XCTAssertEqual(start(c).level, 1)
    }

    func testResetSkillsHandsThePicksBack() {
        var c = legacyHero(skills: warriorSkills)
        let o = CharacterTuning.resetSkills(&c)
        XCTAssertTrue(o.ok, o.message)
        XCTAssertEqual(c.persistLevel, 30, "the level stays")
        XCTAssertTrue(o.message.contains("4 skills"), o.message)
        var r = start(c)
        XCTAssertEqual(r.unlockedSkills.count, 1, "the class's first skill")
        XCTAssertEqual(r.skillRepicks, 4)
        XCTAssertFalse(r.skillChoices.isEmpty, "the first choice is waiting")
        for _ in 0..<4 {
            XCTAssertNotNil(Skills.pick(&r, r.skillChoices[0]))
        }
        XCTAssertEqual(r.unlockedSkills.count, 5)
        XCTAssertNil(r.skillRepicks)
        XCTAssertTrue(r.skillChoices.isEmpty, "done: nothing more on offer")
        Legacy.keepSkills(&c, run: r)
        XCTAssertEqual(CharacterTuning.savedSkills(c).count, 5)
        XCTAssertNil(c.extra["skillRepicks"])
    }

    func testUnfinishedPicksWaitForTheNextRun() {
        var c = legacyHero(skills: warriorSkills)
        _ = CharacterTuning.resetSkills(&c)
        var r = start(c)
        _ = Skills.pick(&r, r.skillChoices[0])
        Legacy.keepSkills(&c, run: r)
        XCTAssertEqual(c.extra["skillRepicks"], .number(3))
        let again = start(c)
        XCTAssertEqual(again.unlockedSkills.count, 2)
        XCTAssertEqual(again.skillRepicks, 3)
    }

    func testRepicksOfferTheSecondClassToo() {
        var c = legacyHero(skills: warriorSkills)
        _ = CharacterTuning.setSecondClass(&c, "Assassin")
        c.extra["classLevels"] = .object(["Warrior": .number(25), "Assassin": .number(5)])
        _ = CharacterTuning.resetSkills(&c)
        let assassin = Set(Skills.all(for: "Assassin").filter { $0.tier != "legendary" }.map(\.effect))
        let assassinLegendary = Set(Skills.all(for: "Assassin").filter { $0.tier == "legendary" }.map(\.effect))
        var saw = false
        for seed in 0..<30 {
            let r = start(c, seed: UInt64(seed))
            XCTAssertFalse(r.skillChoices.contains { assassinLegendary.contains($0) }, "Assassin level 5: no legendary Assassin skills")
            if r.skillChoices.contains(where: { assassin.contains($0) }) { saw = true }
        }
        XCTAssertTrue(saw, "Assassin skills are offered")
    }

    func testOnlyLegacyHeroesAndNotMidRun() {
        var plain = PlayerCharacter(name: "A", cls: "Warrior", race: "Human", prof: "Thief",
                                    dungeon: "Crypt of Malachar", difficulty: .wanderer)
        XCTAssertFalse(CharacterTuning.resetLevel(&plain).ok)
        XCTAssertFalse(CharacterTuning.resetSkills(&plain).ok)
        var busy = legacyHero(skills: warriorSkills)
        busy.extra["midRunSave"] = .object([:])
        XCTAssertFalse(CharacterTuning.resetLevel(&busy).ok)
        XCTAssertFalse(CharacterTuning.resetSkills(&busy).ok)
        var one = legacyHero(skills: Array(warriorSkills.prefix(1)))
        XCTAssertFalse(CharacterTuning.resetSkills(&one).ok, "only the first skill: nothing to reset")
    }
}

import XCTest
@testable import DungeonCore

/// 12.5: D&D-style multiclass.
final class MulticlassTests: XCTestCase {
    /// A Legacy hero (levels up to 50) unless `legacy` is false (up to 10).
    func hero(second: String? = "Assassin", legacy: Bool = true) -> PlayerCharacter {
        var c = PlayerCharacter(name: "Leo", cls: "Warrior", race: "Human", prof: "Thief",
                                dungeon: "Crypt of Malachar", difficulty: .wanderer,
                                runMode: legacy ? "legacy" : "classic")
        if let second { _ = CharacterTuning.setSecondClass(&c, second) }
        return c
    }

    /// A run at `level`, set up like the app does it.
    func run(_ c: PlayerCharacter, level: Int = 1, seed: UInt64 = 3) -> Run {
        var r = Run(character: c)
        r.level = level
        Multiclass.start(&r, c)
        var d = SeededDice(seed: seed)
        Skills.start(&r, dice: &d)
        return r
    }

    /// Levels the run up once and offers what a level-up offers.
    func levelUp(_ r: inout Run, seed: UInt64 = 5) {
        r.level += 1
        r.skillChoices = []
        var d = SeededDice(seed: seed)
        Skills.offer(&r, dice: &d)
    }

    func assassin(_ effect: String) -> Skill? { Skills.all(for: "Assassin").first { $0.effect == effect } }

    func testSingleClassHeroesAreUnchanged() {
        var r = run(hero(second: nil), level: 12)
        XCTAssertNil(r.classLevels)
        XCTAssertFalse(Multiclass.isMulticlass(r))
        XCTAssertEqual(Multiclass.level(r, "Warrior"), 12)
        levelUp(&r)
        XCTAssertFalse(r.skillChoices.isEmpty, "skills offered right away")
        XCTAssertFalse(Multiclass.choosing(r))
    }

    func testANewSecondClassStartsAtLevelZero() {
        let r = run(hero(), level: 14)
        XCTAssertEqual(r.classLevels, ["Warrior": 14, "Assassin": 0])
        XCTAssertEqual(Multiclass.summary(r), "Warrior 14, Assassin 0")
    }

    func testTheFirstTenLevelsAreTheMainClasss() {
        var r = run(hero(), level: 1)
        for _ in 0..<9 { levelUp(&r) }
        XCTAssertEqual(r.level, 10)
        XCTAssertEqual(r.classLevels?["Warrior"], 10)
        XCTAssertFalse(Multiclass.choosing(r))
        levelUp(&r)
        XCTAssertTrue(Multiclass.choosing(r), "level 11 asks")
        XCTAssertTrue(r.skillChoices.isEmpty, "no skills until a class is chosen")
    }

    func testAClassLevelOffersThatClasssSkillsAndRareOnesWait() {
        var r = run(hero(), level: 10)
        levelUp(&r)
        var d = SeededDice(seed: 9)
        XCTAssertNotNil(Multiclass.take(&r, "Assassin", dice: &d))
        XCTAssertEqual(r.classLevels?["Assassin"], 1)
        XCTAssertFalse(r.skillChoices.isEmpty)
        for s in r.skillChoices {
            let skill = assassin(s)
            XCTAssertNotNil(skill, "\(s) is an Assassin skill")
            XCTAssertEqual(skill?.tier, "common", "Assassin level 1: commons only")
        }
    }

    func testRareAtLevelFourLegendaryAtNine() {
        var c = hero()
        c.extra["classLevels"] = .object(["Warrior": .number(10), "Assassin": .number(3)])
        var r = run(c, level: 13)
        XCTAssertEqual(r.classLevels?["Assassin"], 3)
        var sawRare = false
        for seed in 0..<40 {
            var t = r
            levelUp(&t, seed: UInt64(seed))
            var d = SeededDice(seed: UInt64(seed))
            _ = Multiclass.take(&t, "Assassin", dice: &d)
            XCTAssertEqual(t.classLevels?["Assassin"], 4)
            XCTAssertFalse(t.skillChoices.contains { assassin($0)?.tier == "legendary" })
            if t.skillChoices.contains(where: { assassin($0)?.tier == "rare" }) { sawRare = true }
        }
        XCTAssertTrue(sawRare, "rare Assassin skills at Assassin level 4")
        r.classLevels = ["Warrior": 10, "Assassin": 8]
        r.level = 18
        levelUp(&r)
        var d = SeededDice(seed: 2)
        _ = Multiclass.take(&r, "Assassin", dice: &d)
        XCTAssertTrue(r.skillChoices.contains { assassin($0)?.tier == "legendary" }, "level 9: legendary")
    }

    func testTheMainClassKeepsItsOwnSkills() {
        var r = run(hero(), level: 10)
        levelUp(&r)
        var d = SeededDice(seed: 4)
        _ = Multiclass.take(&r, "Warrior", dice: &d)
        XCTAssertEqual(r.classLevels?["Warrior"], 11)
        let warrior = Set(Skills.all(for: "Warrior").map(\.effect))
        XCTAssertFalse(r.skillChoices.isEmpty)
        XCTAssertTrue(r.skillChoices.allSatisfy { warrior.contains($0) })
    }

    func testTwoLevelsAtOnceAskTwice() {
        var r = run(hero(), level: 11)
        r.classLevels = ["Warrior": 11, "Assassin": 0]
        r.level = 13
        var d = SeededDice(seed: 1)
        Skills.offer(&r, dice: &d)
        XCTAssertEqual(Multiclass.owed(r), 2)
        _ = Multiclass.take(&r, "Assassin", dice: &d)
        XCTAssertTrue(r.skillChoices.isEmpty, "one more to choose")
        _ = Multiclass.take(&r, "Warrior", dice: &d)
        XCTAssertFalse(r.skillChoices.isEmpty)
        XCTAssertEqual(r.classLevels, ["Warrior": 12, "Assassin": 1])
        XCTAssertNil(Multiclass.take(&r, "Warrior", dice: &d), "nothing left to take")
    }

    func testTheSecondClasssTraitWakesAtLevelThree() {
        var c = hero()
        c.extra["classLevels"] = .object(["Warrior": .number(10), "Assassin": .number(2)])
        var r = run(c, level: 12)
        r.classTraits = true
        XCTAssertTrue(ClassTraits.on(r, "Warrior"))
        XCTAssertFalse(ClassTraits.on(r, "Assassin"))
        r.classLevels = ["Warrior": 10, "Assassin": 3]
        XCTAssertTrue(ClassTraits.on(r, "Assassin"))
    }

    func testEachClassChoosesItsPathAtItsOwnLevelFive() {
        var c = hero()
        c.extra["classLevels"] = .object(["Warrior": .number(10), "Assassin": .number(4)])
        var r = run(c, level: 14)
        XCTAssertEqual(Subclasses.pendingClass(r), "Warrior", "the main path first")
        let warriorPath = Subclasses.options(for: "Warrior")[0].id
        _ = Subclasses.choose(&r, warriorPath)
        XCTAssertEqual(r.subclass, warriorPath)
        XCTAssertNil(Subclasses.pendingClass(r), "Assassin is only level 4")
        r.classLevels = ["Warrior": 10, "Assassin": 5]
        XCTAssertEqual(Subclasses.pendingClass(r), "Assassin")
        let assassinPath = Subclasses.options(for: "Assassin")[1].id
        _ = Subclasses.choose(&r, assassinPath)
        XCTAssertEqual(r.subclass2, assassinPath)
        XCTAssertEqual(r.subclass, warriorPath, "the main path stays")
        XCTAssertTrue(Subclasses.has(r, warriorPath) && Subclasses.has(r, assassinPath))
        XCTAssertNil(Subclasses.pendingClass(r))
        XCTAssertEqual(Subclasses.current2(r)?.id, assassinPath)
    }

    func testSingleClassPathAtLevelFiveAsBefore() {
        var r = run(hero(second: nil), level: 4)
        XCTAssertFalse(Subclasses.pending(r))
        r.level = 5
        XCTAssertTrue(Subclasses.pending(r))
    }

    func testClassLevelsTravelWithTheCharacter() {
        var c = hero()
        var r = run(c, level: 12)
        r.classLevels = ["Warrior": 10, "Assassin": 2]
        Multiclass.keep(&c, run: r)
        let back = run(c, level: 12)
        XCTAssertEqual(back.classLevels, ["Warrior": 10, "Assassin": 2])
        // Saved levels that don't add up (a prestige reset) start over.
        let reset = run(c, level: 1)
        XCTAssertEqual(reset.classLevels, ["Warrior": 1, "Assassin": 0])
    }

    func testChangingTheSecondClassClearsItsLevels() {
        var c = hero()
        c.extra["classLevels"] = .object(["Warrior": .number(10), "Assassin": .number(2)])
        _ = CharacterTuning.setSecondClass(&c, "Bard")
        XCTAssertNil(c.extra["classLevels"])
        XCTAssertEqual(run(c, level: 12).classLevels, ["Warrior": 12, "Bard": 0])
        _ = CharacterTuning.setSecondClass(&c, nil)
        XCTAssertNil(run(c, level: 12).classLevels)
    }

    func testAHeroCappedAtTenChoosesAfterLevelThree() {
        var r = run(hero(legacy: false), level: 1)
        XCTAssertEqual(r.levelCap, 10)
        levelUp(&r); levelUp(&r)
        XCTAssertEqual(r.classLevels?["Warrior"], 3)
        XCTAssertFalse(Multiclass.choosing(r))
        levelUp(&r)
        XCTAssertTrue(Multiclass.choosing(r), "level 4 asks")
        var d = SeededDice(seed: 1)
        _ = Multiclass.take(&r, "Assassin", dice: &d)
        XCTAssertEqual(r.classLevels, ["Warrior": 3, "Assassin": 1])
    }

    func testNames() {
        XCTAssertEqual(Multiclass.name("BloodKnight"), "Blood Knight")
        XCTAssertEqual(Multiclass.name("Warrior"), "Warrior")
    }
}

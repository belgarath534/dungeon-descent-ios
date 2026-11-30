import XCTest
@testable import DungeonCore

/// 12.4: the Character menu, the Fairy's Bargain and the Relic Altar.
final class CharacterTuningTests: XCTestCase {
    func hero(_ cls: String = "Warrior") -> PlayerCharacter {
        PlayerCharacter(name: "T", cls: cls, race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer)
    }

    func testResetStatsClearsWhatWasSpent() {
        var c = hero()
        XCTAssertFalse(CharacterTuning.resetStats(&c).ok, "nothing to reset")
        Progression.recordSpend(&c, .defense)
        Progression.recordSpend(&c, .defense)
        Progression.recordSpend(&c, .stamina)
        XCTAssertEqual(CharacterTuning.spentPoints(c), 3)
        let out = CharacterTuning.resetStats(&c)
        XCTAssertTrue(out.ok)
        XCTAssertEqual(CharacterTuning.spentPoints(c), 0)
        // The next run at level 4 has all nine points free.
        var r = Run(character: c)
        r.level = 4
        Progression.restore(&r, Progression.savedSpend(c))
        XCTAssertEqual(r.levelPoints, 9)
        XCTAssertEqual(r.defBonus, 0)
    }

    func testNothingChangesWhileARunIsSaved() {
        var c = hero()
        Progression.recordSpend(&c, .strength)
        c.extra["midRunSave"] = .object(["floor": .number(3)])
        XCTAssertFalse(CharacterTuning.resetStats(&c).ok)
        XCTAssertFalse(CharacterTuning.setDifficulty(&c, .forsaken).ok)
        XCTAssertFalse(CharacterTuning.setSecondClass(&c, "Mage").ok)
        XCTAssertEqual(CharacterTuning.spentPoints(c), 1)
        c.extra["midRunSave"] = .null
        XCTAssertTrue(CharacterTuning.resetStats(&c).ok, "a cleared save counts as no run")
    }

    func testChangingDifficulty() {
        var c = hero()
        XCTAssertFalse(CharacterTuning.setDifficulty(&c, .wanderer).ok, "already on it")
        XCTAssertTrue(CharacterTuning.setDifficulty(&c, .impossible).ok)
        XCTAssertEqual(c.difficultyLevel, .impossible)
        XCTAssertEqual(Run(character: c).lives, 1)
        XCTAssertFalse(CharacterTuning.setDifficulty(&c, .endless).ok, "Endless is a mode")
        var e = hero(); e.difficulty = "Endless"
        XCTAssertFalse(CharacterTuning.setDifficulty(&e, .wanderer).ok)
    }

    func testASecondClassMixesItsSkillsIn() {
        var c = hero("Warrior")
        let choices = CharacterTuning.classChoices(for: c)
        XCTAssertFalse(choices.contains("Warrior"))
        guard let other = choices.first(where: { $0 != "Warrior" && !Skills.all(for: $0).isEmpty }) else { return XCTFail("no other class") }
        XCTAssertFalse(CharacterTuning.setSecondClass(&c, "Warrior").ok, "not your own class")
        XCTAssertFalse(CharacterTuning.setSecondClass(&c, "Nonsense").ok)
        XCTAssertTrue(CharacterTuning.setSecondClass(&c, other).ok)
        XCTAssertEqual(CharacterTuning.secondClass(c), other)
        var r = Run(character: c)
        XCTAssertEqual(r.secondClass, other)
        var dice = SeededDice(seed: 7)
        Skills.start(&r, dice: &dice)
        let theirs = Set(Skills.all(for: other).map(\.effect))
        XCTAssertTrue(r.skillPool.contains { theirs.contains($0) }, "the second class's skills are in the pool")
        // Taking one resolves to a real skill.
        let pick = r.skillPool.first { theirs.contains($0) }!
        r.skillChoices = [pick]
        XCTAssertNotNil(Skills.pick(&r, pick))
        XCTAssertTrue(Skills.unlocked(r).contains { $0.effect == pick })
        XCTAssertTrue(CharacterTuning.setSecondClass(&c, nil).ok)
        XCTAssertNil(CharacterTuning.secondClass(c))
        XCTAssertNil(Run(character: c).secondClass)
    }

    func testTheFairyAndTheAltarTradeOneThingForAnother() {
        var r = Run(character: hero())
        r.atkBonus = 5; r.defBonus = 2; r.maxHp = 100; r.hp = 100
        var o = Bargains.choose(Bargains.fairyId, 0, &r)!
        XCTAssertEqual(r.maxHp, 125); XCTAssertEqual(r.atkBonus, 3); XCTAssertFalse(o.message.isEmpty)
        _ = Bargains.choose(Bargains.fairyId, 1, &r)
        XCTAssertEqual(r.maxHp, 110); XCTAssertEqual(r.atkBonus, 6)
        _ = Bargains.choose(Bargains.fairyId, 2, &r)
        XCTAssertEqual(r.atkBonus, 9); XCTAssertEqual(r.defBonus, 0)
        let before = (r.maxHp, r.atkBonus, r.defBonus)
        o = Bargains.choose(Bargains.fairyId, 3, &r)!
        XCTAssertTrue(before == (r.maxHp, r.atkBonus, r.defBonus), "sending her away changes nothing")
        _ = Bargains.choose(Bargains.altarId, 0, &r)
        XCTAssertEqual(r.defBonus, 4); XCTAssertEqual(r.maxHp, 100)
        _ = Bargains.choose(Bargains.altarId, 1, &r)
        XCTAssertEqual(r.maxHp, 130); XCTAssertEqual(r.atkBonus, 8)
        _ = Bargains.choose(Bargains.altarId, 2, &r)
        XCTAssertEqual(r.atkBonus, 11); XCTAssertEqual(r.defBonus, 2)
        XCTAssertNil(Bargains.choose("shrine", 0, &r))
    }

    func testATradeNeverLeavesYouUnableToPlay() {
        var r = Run(character: hero())
        r.maxHp = 35; r.hp = 5; r.atkBonus = 0; r.defBonus = 0
        for _ in 0..<5 { _ = Bargains.choose(Bargains.fairyId, 1, &r) }
        XCTAssertGreaterThanOrEqual(r.maxHp, 30)
        XCTAssertGreaterThanOrEqual(r.hp, 1)
        for _ in 0..<5 { _ = Bargains.choose(Bargains.altarId, 1, &r) }
        XCTAssertGreaterThanOrEqual(r.atkBonus, 0)
        for _ in 0..<5 { _ = Bargains.choose(Bargains.altarId, 2, &r) }
        XCTAssertGreaterThanOrEqual(r.defBonus, -3)
    }

    func testTheBargainsCanBeFound() {
        XCTAssertNotNil(Encounters.event(Bargains.fairyId))
        XCTAssertNotNil(Encounters.event(Bargains.altarId))
        var r = Run(character: hero())
        r.pendingEvent = Bargains.altarId
        var dice = SeededDice(seed: 1)
        let out = Encounters.choose(0, &r, dice: &dice, wallet: Wallet(store: MemoryStore()))
        XCTAssertTrue(out.message.contains("Stoneheart"))
    }
}

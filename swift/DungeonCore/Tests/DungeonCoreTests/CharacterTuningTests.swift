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

    func testNoHitTakesMoreThanAThirdOfYourHealth() {
        var r = Run(character: hero())
        r.maxHp = 1000; r.hp = 1000
        r.debuffImmune = true   // 12.5: a boss's poison is damage over time, not part of the hit
        var boss = Enemy(name: "Queen Verdana", icon: "🌹", hp: 18000, maxHp: 18000, atk: 2000...2400, gold: 1...2)
        boss.isBoss = true
        r.inCombat = true
        r.enemy = boss
        var dice = SeededDice(seed: 3)
        for _ in 0..<5 {
            let before = r.hp
            r.hp = 1000
            _ = Combat.takeTurn(&r, .defend, dice: &dice)
            XCTAssertLessThanOrEqual(1000 - r.hp, 350, "one hit took \(1000 - r.hp)")
            _ = before
        }
    }

    func testSkillUpgradesHelpSkillsThatDontDealDamage() {
        var r = Run(character: hero("VoidWalker"))
        r.inCombat = true
        r.enemy = Enemy(name: "Rat", icon: "🐀", hp: 500, maxHp: 500, atk: 1...1, gold: 1...1)
        r.unlockedSkills = ["shadow-meld"]
        r.maxHp = 500; r.hp = 100; r.sp = 50; r.maxSp = 100
        var dice = SeededDice(seed: 1)
        _ = Skills.use(&r, "shadow-meld", dice: &dice)
        let plain = r.hp
        var u = Run(character: hero("VoidWalker"))
        u.inCombat = true
        u.enemy = Enemy(name: "Rat", icon: "🐀", hp: 500, maxHp: 500, atk: 1...1, gold: 1...1)
        u.unlockedSkills = ["shadow-meld"]
        u.maxHp = 500; u.hp = 100; u.sp = 50; u.maxSp = 100
        u.skillLevels[Home.skillKey(cls: "VoidWalker", name: "Shadow Meld")] = 5
        var dice2 = SeededDice(seed: 1)
        _ = Skills.use(&u, "shadow-meld", dice: &dice2)
        XCTAssertGreaterThan(u.hp, plain, "level 5 heals more than level 1")
    }
}

final class CommunityRegenTests: XCTestCase {
    func testARegeneratingCommunityEnemyHealsEachTurnWithinItsChoice() {
        var ce = CommunityEnemies.Entry(name: "Troll", desc: "It heals.", type: "rare", dungeon: "all", music: nil,
                                        creator: "Tester", icon: "💀", hp: 100, atk: 1, def: 0)
        ce.regen = 2
        var e = CommunityEnemies.fight(ce)
        e.hp = 50
        var r = Run(character: PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief", dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.enemy = e
        XCTAssertNotNil(CommunityEnemies.regenerate(&r))
        XCTAssertEqual(r.enemy?.hp, 54, "fast: 4% of 100")
        ce.regen = 0
        r.enemy = CommunityEnemies.fight(ce)
        r.enemy?.hp = 50
        XCTAssertNil(CommunityEnemies.regenerate(&r))
        ce.regen = 9
        XCTAssertNil(CommunityEnemies.fight(ce).mechanics["regen"], "only the three choices")
    }
}

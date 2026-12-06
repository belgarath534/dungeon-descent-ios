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

/// 12.5: buying several things at once in the Endless Descent shop.
final class EndlessShopManyTests: XCTestCase {
    func item(_ id: String) -> AFKRun.ShopItem { AFKRun.shop.first { $0.id == id }! }

    func testBuysAsManyAsThePointsAndRoomAllow() {
        let store = MemoryStore()
        var s = AFKSave(raw: [:])
        s.totalPoints = 350
        let plating = item("afk-plating")   // 100 points, up to 5
        XCTAssertEqual(s.affordable(plating), 3)
        let (msg, n) = s.buy(plating, count: 3, store: store)
        XCTAssertEqual(n, 3)
        XCTAssertEqual(s.upgrades["afk-plating"], 3)
        XCTAssertEqual(s.totalPoints, 50)
        XCTAssertTrue(msg.contains("3 of 5"), msg)
        s.totalPoints = 10_000
        XCTAssertEqual(s.affordable(plating), 2, "only 2 left before it's maxed")
    }

    func testCoinCachesAreNotCappedByWhatYouOwn() {
        var s = AFKSave(raw: [:])
        s.totalPoints = 1000
        let cache = item("afk-mystery-coins")
        XCTAssertEqual(s.affordable(cache), 5)
        let (msg, n) = s.buy(cache, count: 5, store: MemoryStore())
        XCTAssertEqual(n, 5)
        XCTAssertEqual(s.totalPoints, 0)
        XCTAssertTrue(msg.contains("10 Mystery Coins"), msg)
    }
}

/// 12.5: Spell Book tabs and rearranging.
final class SpellTypeTests: XCTestCase {
    func testEverySpellHasExactlyOneListedType() {
        for s in Spells.scrolls {
            guard let id = s.spellId else { continue }
            let homes = Spells.SpellType.allCases.filter { Spells.types[$0]?.contains(id) == true }
            XCTAssertEqual(homes.count, 1, "\(id) is in \(homes)")
        }
        XCTAssertEqual(Spells.type("void-bolt"), .void)
        XCTAssertEqual(Spells.type("time-stop"), .time)
    }

    func testTabsAndMoving() {
        var ids = ["void-bolt", "fireball", "time-stop"]
        XCTAssertEqual(Spells.typesPresent(ids), [.elemental, .void, .time])
        XCTAssertEqual(Spells.move(&ids, "time-stop", by: -1), 1)
        XCTAssertEqual(ids, ["void-bolt", "time-stop", "fireball"])
        XCTAssertNil(Spells.move(&ids, "void-bolt", by: -1), "already first")
    }
}

/// 12.5: the equipped spirit helps in Endless Descent.
final class EndlessSpiritTests: XCTestCase {
    func run(_ spirit: String?) -> AFKRun {
        var c = PlayerCharacter(name: "B", cls: "Warrior", race: "Human", prof: "Thief",
                                dungeon: "Crypt of Malachar", difficulty: .endless)
        c.lastSpirit = spirit
        return AFKRun(character: c, index: 0, save: AFKSave(raw: [:]), weapon: nil, armor: nil, now: 0)
    }

    func testTheSpiritComesAlong() {
        let r = run("ember-fox")
        XCTAssertEqual(r.spirit, "ember-fox")
        XCTAssertTrue(r.log.contains { $0.text.contains("Ember Fox descends with you") })
        XCTAssertNil(run(nil).spirit)
    }

    func testAStrikingSpiritStrikesAfterYou() {
        var r = run("ember-fox")
        var d = SeededDice(seed: 1)
        var f = AFKRun.SpiritFight()
        var hp = 100
        let extra = r.spiritAfterHit(40, eHp: &hp, f: &f, dice: &d)
        XCTAssertEqual(extra.dmg, 6, "15% of a 40 hit")
        XCTAssertEqual(hp, 94)
        var none = run(nil)
        hp = 100
        XCTAssertEqual(none.spiritAfterHit(40, eHp: &hp, f: &f, dice: &d).dmg, 0)
    }

    func testShellsAndGuards() {
        var r = run("stone-turtle")
        var d = SeededDice(seed: 1)
        var f = AFKRun.SpiritFight()
        var hp = 100, mx = 100
        var atk = 10...12
        f = r.spiritStart(eHp: &hp, eMax: mx, eAtk: &atk)
        XCTAssertEqual(r.spiritGuard(10, f: &f, dice: &d), 0)
        XCTAssertEqual(r.spiritGuard(10, f: &f, dice: &d), 5, "15-point shell used up")
        var m = run("medusa-spirit")
        f = m.spiritStart(eHp: &hp, eMax: mx, eAtk: &atk)
        XCTAssertEqual(m.spiritGuard(40, f: &f, dice: &d), 0)
        XCTAssertEqual(m.spiritGuard(40, f: &f, dice: &d), 40)
        var s = run("shadow-stalker")
        atk = 10...20
        _ = s.spiritStart(eHp: &hp, eMax: mx, eAtk: &atk)
        XCTAssertEqual(atk, 10...20, "a rare spirit sleeps until level 5")
        s.level = 5
        _ = s.spiritStart(eHp: &hp, eMax: mx, eAtk: &atk)
        XCTAssertEqual(atk, 8...16)
        mx = 200; hp = 200
        var founder = run("birthday-spirit")
        _ = founder.spiritStart(eHp: &hp, eMax: mx, eAtk: &atk)
        XCTAssertEqual(hp, 180)
    }

    func testOldRunsLoadWithoutASpirit() throws {
        let r = run("ember-fox")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as! [String: Any]
        json.removeValue(forKey: "spirit")
        let old = try JSONDecoder().decode(AFKRun.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.spirit)
    }
}

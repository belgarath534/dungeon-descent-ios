import XCTest
@testable import DungeonCore

/// 12.3: Plague Doctor, Artificer, Aarakocra, Goliath and Impossible mode.
final class NewHeroesTests: XCTestCase {
    func run(_ cls: String, race: String = "Human", _ diff: GameData.Difficulty = .wanderer) -> Run {
        var r = Run(character: PlayerCharacter(name: "H", cls: cls, race: race, prof: "Thief",
                                               dungeon: "Crypt of Malachar", difficulty: diff))
        _ = Races.start(&r, classTraits: true, wallet: Wallet(store: MemoryStore()))
        return r
    }

    func testTheNewClassesHaveStatsAndTwentyFiveWorkingSkills() {
        for (cls, hp) in [("PlagueDoctor", 95), ("Artificer", 100)] {
            XCTAssertEqual(GameData.classInfo(cls).maxHp, hp)
            let skills = Skills.all(for: cls)
            XCTAssertEqual(skills.count, 25, cls)   // 15, plus 10 in 12.5
            for s in skills {
                XCTAssertNotNil(SkillTable.specs["\(cls)/\(s.effect)"], "\(cls) \(s.name) has no rule")
            }
        }
    }

    func testRacesChangeHealth() {
        let human = run("Artificer", race: "Human").maxHp
        let bird = run("Artificer", race: "Aarakocra").maxHp
        let giant = run("Artificer", race: "Goliath").maxHp
        XCTAssertLessThan(bird, human)
        XCTAssertGreaterThan(giant, human)
    }

    func testImpossible() {
        let r = run("Warrior", .impossible)
        XCTAssertEqual(r.lives, 1)
        XCTAssertEqual(GameData.Difficulty.impossible.enemyDamageMultiplier, 2.2)
        XCTAssertGreaterThan(GameData.Difficulty.impossible.enemyDamageMultiplier, GameData.Difficulty.nightmare.enemyDamageMultiplier, "the hardest")
        XCTAssertEqual(Combat.maxHitShare(r), 0.60)
        XCTAssertEqual(Combat.maxHitShare(run("Warrior", .nightmare)), 0.55)
        XCTAssertEqual(Combat.maxHitShare(.wanderer), 0.35)
        XCTAssertEqual(Combat.maxHitShare(.forsaken), 0.50)
        // Each difficulty's cap is at least the one before.
        let order: [GameData.Difficulty] = [.wanderer, .ironblood, .condemned, .forsaken, .nightmare, .insane, .impossible]
        XCTAssertEqual(order.map { Combat.maxHitShare($0) }, order.map { Combat.maxHitShare($0) }.sorted())
        XCTAssertEqual(Races.potionHeal(r, 40), 20)
        var fight = r
        var dice = SeededDice(seed: 4)
        let foe = Combat.nextEnemy(for: fight, dice: &dice)
        Combat.begin(&fight, against: foe)
        XCTAssertEqual(fight.enemy?.maxHp, jsRound(Double(foe.maxHp) * 2.2))
        // No revives: the Seed of the Undying does nothing.
        fight.inventory.append(SkyRuins.seed)
        fight.hp = 0
        var log: [String] = []
        XCTAssertFalse(SkyRuins.seedSaves(&fight, log: &log))
    }

    /// 12.4.1: no revives, no healing in a fight, no merchant on floors 4 to 6.
    func testImpossibleRules() {
        var r = run("Warrior", .impossible)
        // A Phoenix Feather, Second Wind and Death's Bargain don't save you.
        r.inventory.append(Item(name: "Phoenix Feather", icon: "🪶", type: "phoenix-feather", desc: ""))
        r.secondWind = true
        r.deathsBargain = true
        r.resurrection = true
        r.inCombat = true
        r.hp = 0
        XCTAssertEqual(Progression.handleDeath(&r), .runOver)
        XCTAssertEqual(r.lives, 0)
        // The same on Wanderer: the feather burns.
        var w = run("Warrior", .wanderer)
        w.inventory.append(Item(name: "Phoenix Feather", icon: "🪶", type: "phoenix-feather", desc: ""))
        w.inCombat = true
        w.hp = 0
        XCTAssertNotEqual(Progression.handleDeath(&w), .runOver)
        // No potion in a fight; between fights it works.
        var p = run("Warrior", .impossible)
        p.inventory = [Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40)]
        p.hp = 10
        p.inCombat = true
        let refused = Inventory.use(&p, at: 0)
        XCTAssertFalse(refused.used)
        XCTAssertEqual(refused.message, Impossible.potionMessage)
        p.inCombat = false
        XCTAssertTrue(Inventory.use(&p, at: 0).used)
        XCTAssertGreaterThan(p.hp, 10)
        // No merchant on floors 4 to 6.
        XCTAssertTrue(Impossible.noMerchant(p, floor: 5))
        XCTAssertFalse(Impossible.noMerchant(p, floor: 7))
        XCTAssertFalse(Impossible.noMerchant(run("Warrior", .nightmare), floor: 5))
    }

    func testBothNewClassesFightWithEverySkill() {
        let bots = makeCreationBots()
        for cls in ["PlagueDoctor", "Artificer"] {
            var dice = SeededDice(seed: 21)
            var r = run(cls, race: cls == "PlagueDoctor" ? "Goliath" : "Aarakocra")
            if let p = bots.fight(&r, dice: &dice, fights: 12) { XCTFail("\(cls): \(p)") }
        }
    }
}

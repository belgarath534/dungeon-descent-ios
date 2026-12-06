import XCTest
@testable import DungeonCore

/// 12.5: bosses with a move rotation and a big hit they warn you about, and a
/// move for every enemy that had none.
final class EnemyMovesTests: XCTestCase {
    func run(_ e: Enemy) -> Run {
        var r = Run(character: PlayerCharacter(name: "M", cls: "Warrior", race: "Human", prof: "Mercenary",
                                               dungeon: "Crypt of Malachar", difficulty: .wanderer))
        Combat.begin(&r, against: e)
        r.sp = 40
        return r
    }

    func boss(_ name: String = "The Test Tyrant") -> Enemy {
        var e = Enemy(name: name, icon: "", hp: 1000, maxHp: 1000, atk: 10...10, gold: 0...0)
        e.isBoss = true
        return e
    }

    /// One enemy turn's opening: the move it makes, and what it said.
    func turn(_ r: inout Run) -> (EnemyAbilities.Move, [String]) {
        var dice = LoadedDice()
        var log: [String] = []
        let m = EnemyAbilities.beforeAttack(&r, dice: &dice, log: &log)
        return (m, log)
    }

    func testEachBossHasThreeDifferentMovesThatNeverChange() {
        for name in ["Malachar the Undying", "The Frost Queen", "Leviathan", "The Test Tyrant"] {
            let a = EnemyMoves.bossMoves(name)
            XCTAssertEqual(a.count, 3)
            XCTAssertEqual(Set(a).count, 3, name)
            XCTAssertEqual(a, EnemyMoves.bossMoves(name))
            XCTAssertEqual(EnemyMoves.bigHitName(name), EnemyMoves.bigHitName(name))
        }
    }

    func testTheRotationWarnsThenLandsTheBigHit() {
        var r = run(boss())
        let moves = EnemyMoves.bossMoves("The Test Tyrant")
        var said: [String] = []
        for t in 1...7 {
            let (m, log) = turn(&r)
            if t % 2 == 1 {
                XCTAssertFalse(log.contains { $0.hasPrefix("⚡") || $0.hasPrefix("⚠️") }, "turn \(t) is a plain attack")
            } else {
                said += log
            }
            XCTAssertFalse(m.skipAttack)
            r.enemy!.hp = 1000
        }
        for (i, move) in moves.enumerated() {
            XCTAssertTrue(said.contains { $0.contains(move.name) }, "move \(i + 1), \(move.name), was used: \(said)")
        }
        // Turn 8: the warning. It gathers power instead of attacking.
        let (warn, wlog) = turn(&r)
        XCTAssertTrue(warn.skipAttack)
        XCTAssertTrue(wlog.contains { $0.contains("⚠️") && $0.contains("Defend") }, "\(wlog)")
        XCTAssertEqual(r.enemy!.windup, true)
        // Turn 9: the big hit, through your guard.
        let (big, blog) = turn(&r)
        XCTAssertEqual(big.multiplier, EnemyMoves.bigHitMultiplier, accuracy: 0.001)
        XCTAssertTrue(big.ignoreDefense)
        XCTAssertTrue(blog.contains { $0.contains(EnemyMoves.bigHitName("The Test Tyrant")) })
        XCTAssertNil(r.enemy!.windup)
    }

    func testDefendingBracesAgainstTheBigHit() {
        var r = run(boss())
        r.enemy!.windup = true
        r.defending = true
        let (m, log) = turn(&r)
        XCTAssertEqual(m.multiplier, 1, accuracy: 0.001)
        XCTAssertFalse(m.ignoreDefense)
        XCTAssertTrue(log.contains { $0.contains("braced") })
    }

    func testTheBigHitReallyHurtsMoreThroughTheWholeTurn() {
        var plain = run(boss())
        plain.enemy!.turnsTaken = 2   // its next turn is odd: a plain attack
        var dice = LoadedDice(rolls: [10])
        var log: [String] = []
        let normal = Combat.enemyTurn(&plain, dice: &dice, options: .init(), log: &log)
        var hit = run(boss())
        hit.enemy!.windup = true
        var dice2 = LoadedDice(rolls: [10])
        let bigHit = Combat.enemyTurn(&hit, dice: &dice2, options: .init(), log: &log)
        XCTAssertGreaterThan(bigHit, normal)
    }

    func testBelowHalfHealthTheBossUsesAMoveEveryTurn() {
        var r = run(boss())
        r.enemy!.hp = 400
        for _ in 1...3 {
            let (m, log) = turn(&r)
            XCTAssertTrue(m.skipAttack || log.contains { $0.hasPrefix("⚡") }, "\(log)")
        }
    }

    func testEnemiesGetAMoveThatFitsThem() {
        XCTAssertEqual(EnemyMoves.kind("Ash Imp"), .fire)
        XCTAssertEqual(EnemyMoves.kind("Frost Yeti"), .frost)
        XCTAssertEqual(EnemyMoves.kind("Cave Spider"), .poison)
        XCTAssertEqual(EnemyMoves.kind("Brittle Skeleton"), .dead)
        XCTAssertEqual(EnemyMoves.kind("Dire Wolf"), .beast)
        XCTAssertEqual(EnemyMoves.kind("Bandit Captain"), .fighter)
    }

    func testOnlyEnemiesWithoutAMoveGetOne() {
        let plain = Enemy(name: "Plain Bandit", icon: "", hp: 50, maxHp: 50, atk: 5...8, gold: 0...0)
        XCTAssertTrue(EnemyMoves.needsMove(plain))
        var burner = plain
        burner.mechanics["burn"] = .number(4)
        XCTAssertFalse(EnemyMoves.needsMove(burner), "it already burns")
        var elite = plain
        elite.mechanics["isElite"] = .bool(true)
        XCTAssertTrue(EnemyMoves.needsMove(elite), "being an elite is not a move")
        let special = Enemy(name: "Death Knight", icon: "", hp: 50, maxHp: 50, atk: 5...8, gold: 0...0)
        XCTAssertFalse(EnemyMoves.needsMove(special), "it has Shield Slam")
        XCTAssertFalse(EnemyMoves.needsMove(boss()), "bosses have their rotation")
    }

    func testVenomBitePoisonsYou() {
        var r = run(Enemy(name: "Cave Spider", icon: "", hp: 50, maxHp: 50, atk: 8...12, gold: 0...0))
        var dice = LoadedDice(chances: [true])
        var log: [String] = []
        _ = EnemyAbilities.beforeAttack(&r, dice: &dice, log: &log)
        XCTAssertTrue(log.contains { $0.contains("Venom Bite") }, "\(log)")
        XCTAssertEqual(r.poisonTurns, 3)
        XCTAssertEqual(r.poisonDamage, 3)
    }

    func testMostOfTheGamesEnemiesNowHaveAMove() {
        var total = 0, given = 0
        for name in GameData.dungeons {
            let d = Bestiary.enemies(for: name)
            for t in d.t1 + d.t2 + d.t3 + d.elites {
                total += 1
                var e = Enemy(name: t.name, icon: t.icon, hp: t.hp, maxHp: t.hp, atk: t.atk, gold: t.gold)
                e.mechanics = t.mechanics
                if EnemyMoves.needsMove(e) { given += 1 }
            }
        }
        XCTAssertGreaterThan(given, 40, "of \(total)")
        print("12.5 enemy moves: \(given) of \(total) dungeon enemies get a new move")
    }

    func testHarderDifficultiesGiveBossesAFourthMove() {
        XCTAssertEqual(EnemyMoves.moveCount(.wanderer), 3)
        XCTAssertEqual(EnemyMoves.moveCount(.nightmare), 4)
        XCTAssertEqual(EnemyMoves.moveCount(.impossible), 4)
        let four = EnemyMoves.bossMoves("Leviathan", count: 4)
        XCTAssertEqual(Set(four).count, 4)
        XCTAssertEqual(Array(four.prefix(3)), EnemyMoves.bossMoves("Leviathan"), "the same three, plus one")
    }

    func testABossEnragesOnceBelowThirtyPercent() {
        var r = run(boss())
        r.enemy!.hp = 250
        r.enemy!.turnsTaken = 2   // an odd turn next
        let (_, log) = turn(&r)
        XCTAssertTrue(log.contains { $0.contains("enraged") })
        XCTAssertEqual(r.enemy!.atk, 13...13)
        let (_, again) = turn(&r)
        XCTAssertFalse(again.contains { $0.contains("enraged") }, "only once")
    }

    func testStoneShieldBlocksYourNextHit() {
        var r = run(boss())
        r.enemy!.guardUp = true
        var dice = LoadedDice()
        var log: [String] = []
        XCTAssertEqual(EnemyAbilities.onPlayerHit(&r, 50, basic: true, dice: &dice, log: &log), 0)
        XCTAssertEqual(EnemyAbilities.onPlayerHit(&r, 50, basic: true, dice: &dice, log: &log), 50, "it shatters")
    }

    func testEveryNewBossMoveDoesSomething() {
        for move in EnemyMoves.BossMove.allCases {
            // A boss whose first move is this one.
            guard let name = (0..<5000).lazy.map({ "Boss \($0)" }).first(where: { EnemyMoves.bossMoves($0)[0] == move }) else {
                XCTFail("no boss opens with \(move)"); continue
            }
            var r = run(boss(name))
            r.gold = 500
            r.enemy!.hp = 900
            r.enemy!.turnsTaken = 1   // its next turn is even: a move
            let before = r
            let (m, log) = turn(&r)
            XCTAssertTrue(log.contains { $0.contains(move.name) }, "\(move): \(log)")
            let changed = m.multiplier != 1 || m.extra > 0 || m.ignoreDefense || r.poisonTurns != before.poisonTurns
                || r.sp != before.sp || r.gold != before.gold || r.enemy!.hp != 900 || r.enemy!.atk != before.enemy!.atk
                || r.enemy!.guardUp == true || r.enemy!.minionTurns != nil || HollowAbyssal.silenced(r)
            XCTAssertTrue(changed, "\(move) did nothing")
            if move == .plunder { XCTAssertEqual(r.enemy!.plundered, 25) }
        }
    }
}

/// 12.5: player reports. Free skills could be cast again and again in one turn
/// (Shadow Meld), and The Void doubled your damage again every fight.
final class SkillLimitTests: XCTestCase {
    func walker() -> Run {
        var r = Run(character: PlayerCharacter(name: "V", cls: "VoidWalker", race: "Human", prof: "Mercenary",
                                               dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.unlockedSkills = ["shadow-meld", "the-void", "void-mastery"]
        r.sp = 200; r.maxSp = 200
        Combat.begin(&r, against: Enemy(name: "D", icon: "", hp: 9999, maxHp: 9999, atk: 1...1, gold: 1...1))
        return r
    }

    func testAFreeSkillWorksOnceATurn() {
        var r = walker()
        var d = LoadedDice()
        XCTAssertTrue(Skills.use(&r, "shadow-meld", dice: &d).acted)
        let again = Skills.use(&r, "shadow-meld", dice: &d)
        XCTAssertFalse(again.acted)
        XCTAssertTrue(again.announcement?.contains("already used this turn") == true)
        _ = Combat.takeTurn(&r, .attack, dice: &d)   // the enemy takes its turn
        XCTAssertTrue(Skills.use(&r, "shadow-meld", dice: &d).acted, "a new turn")
    }

    func testTheVoidAndVoidMasteryCountOnceARun() {
        var r = walker()
        var d = LoadedDice()
        XCTAssertTrue(Skills.use(&r, "the-void", dice: &d).acted)
        XCTAssertTrue(Skills.use(&r, "void-mastery", dice: &d).acted)
        let bonus = r.allDamageBonus, atk = r.atkBonus
        // The next fight.
        Combat.begin(&r, against: Enemy(name: "D2", icon: "", hp: 9999, maxHp: 9999, atk: 1...1, gold: 1...1))
        XCTAssertFalse(Skills.use(&r, "the-void", dice: &d).acted)
        XCTAssertFalse(Skills.use(&r, "void-mastery", dice: &d).acted)
        XCTAssertEqual(r.allDamageBonus, bonus)
        XCTAssertEqual(r.atkBonus, atk)
    }
}

/// 12.5: the Jinn race (The Big Guy's idea).
final class JinnTests: XCTestCase {
    func jinn(_ dungeon: String = "Crypt of Malachar") -> Run {
        var r = Run(character: PlayerCharacter(name: "J", cls: "Sorcerer", race: "Jinn", prof: "Mercenary",
                                               dungeon: dungeon, difficulty: .wanderer))
        r.raceTraits = true
        return r
    }
    func foe(_ name: String) -> Enemy { Enemy(name: name, icon: "", hp: 100, maxHp: 100, atk: 5...5, gold: 0...0) }

    func testTheJinnIsARace() {
        XCTAssertTrue(GameData.races.contains { $0.id == "Jinn" })
    }

    func testFireAndWindHitHarderAndFrostEnemiesTakeMore() {
        let r = jinn()
        XCTAssertEqual(Races.jinnDealt(r, 100, .fire, against: foe("Cave Bandit")), 120)
        XCTAssertEqual(Races.jinnDealt(r, 100, .storm, against: foe("Cave Bandit")), 120)
        XCTAssertEqual(Races.jinnDealt(r, 100, .physical, against: foe("Cave Bandit")), 100)
        XCTAssertEqual(Races.jinnDealt(r, 100, .physical, against: foe("Frost Wraith")), 120)
        var human = r; human.race = "Human"
        XCTAssertEqual(Races.jinnDealt(human, 100, .fire, against: foe("Frost Wraith")), 100)
    }

    func testFireHurtsLessAndWaterAndSpiritsHurtMore() {
        let r = jinn()
        XCTAssertEqual(Races.jinnTaken(r, 100, from: foe("Ash Imp")), 70)
        XCTAssertEqual(Races.jinnTaken(r, 100, from: foe("Abyssal Eel")), 115)
        XCTAssertEqual(Races.jinnTaken(r, 100, from: foe("Wailing Wraith")), 115)
        XCTAssertEqual(Races.jinnTaken(r, 100, from: foe("Cave Bandit")), 100)
    }

    func testTheJinnTurnsToSmoke() {
        var log: [String] = []
        var yes = LoadedDice(chances: [true])
        XCTAssertTrue(Races.dodges(jinn(), foe("Cave Bandit"), dice: &yes, log: &log))
        XCTAssertTrue(log.contains { $0.contains("smoke") })
        var no = LoadedDice(chances: [false])
        XCTAssertFalse(Races.dodges(jinn(), foe("Cave Bandit"), dice: &no, log: &log))
    }
}

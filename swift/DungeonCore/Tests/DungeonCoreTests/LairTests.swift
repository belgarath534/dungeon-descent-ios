import XCTest
@testable import DungeonCore

/// 12.6 Heist Mode: building a Lair, raiding one, and the vault.
final class LairTests: XCTestCase {
    func hero(level: Int = 1, cls: String = "Warrior") -> Run {
        var r = Run(character: PlayerCharacter(name: "Leo", cls: cls, race: "Human", prof: "Blacksmith",
                                               dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.level = level
        return r
    }

    var skeleton: Lair.Monster { Lair.monsters(in: "Crypt of Malachar")[0].list[0] }
    var boss: Lair.Monster { Lair.monsters(in: "Crypt of Malachar").first { $0.tier == "bosses" }!.list[0] }

    func plan() -> Lair.Plan {
        var p = Lair.Plan(name: "The Bone Vault")
        Lair.add(.monster(skeleton), to: &p)
        Lair.add(.trap("lair-blade"), to: &p)
        Lair.add(.event("shrine"), to: &p)
        Lair.add(.puzzle("riddle-gate"), to: &p)
        Lair.add(.monster(boss), to: &p)
        return p
    }

    // MARK: Building

    func testEveryDungeonHasMonstersInEveryTier() {
        for d in GameData.dungeons {
            let groups = Lair.monsters(in: d)
            XCTAssertEqual(groups.map(\.tier), Lair.tiers, d)
            XCTAssertFalse(groups[0].list.isEmpty, "\(d) has no common monsters")
        }
    }

    func testAGoodPlanHasNoProblem() {
        XCTAssertNil(Lair.problem(plan()))
        XCTAssertEqual(plan().summary, "2 monsters, 1 trap, 1 event and a puzzle.")
    }

    func testLimits() {
        var p = Lair.Plan(name: "Too Much")
        for _ in 0..<Lair.maxMonsters { XCTAssertNil(Lair.add(.monster(skeleton), to: &p)) }
        XCTAssertNotNil(Lair.add(.monster(skeleton), to: &p), "16th monster")
        for _ in 0..<Lair.maxTraps { XCTAssertNil(Lair.add(.trap("lair-pit"), to: &p)) }
        XCTAssertNotNil(Lair.add(.trap("lair-pit"), to: &p), "16th trap")
        for e in Lair.events.prefix(Lair.maxEvents) { XCTAssertNil(Lair.add(.event(e.id), to: &p)) }
        XCTAssertNotNil(Lair.add(.event("chest"), to: &p), "6th event")
        XCTAssertNil(Lair.add(.puzzle("rune-lock"), to: &p))
        XCTAssertNotNil(Lair.add(.puzzle("riddle-gate"), to: &p), "2nd puzzle")
        XCTAssertNil(Lair.problem(p))
    }

    func testOnlyOneBoss() {
        var p = Lair.Plan(name: "Two Kings")
        XCTAssertNil(Lair.add(.monster(boss), to: &p))
        XCTAssertNotNil(Lair.add(.monster(boss), to: &p))
        p.steps.append(.monster(boss))
        XCTAssertNotNil(Lair.problem(p))
    }

    func testNeedsANameAndAMonster() {
        XCTAssertNotNil(Lair.problem(Lair.Plan(name: "  ")))
        var p = Lair.Plan(name: "Empty")
        Lair.add(.trap("lair-blade"), to: &p)
        XCTAssertNotNil(Lair.problem(p))
    }

    func testMovingUpAndDown() {
        var p = plan()
        let first = p.steps[0].id, second = p.steps[1].id
        XCTAssertTrue(Lair.move(&p, at: 1, up: true))
        XCTAssertEqual(p.steps.map(\.id).prefix(2), [second, first])
        XCTAssertFalse(Lair.move(&p, at: 0, up: true), "already first")
        XCTAssertFalse(Lair.move(&p, at: p.steps.count - 1, up: false), "already last")
        XCTAssertTrue(Lair.move(&p, at: 0, up: false))
        XCTAssertEqual(p.steps.map(\.id).prefix(2), [first, second])
    }

    func testEveryEventAndPuzzleAndTrapExists() {
        for e in Lair.events {
            let id = e.id == "shadow-two-doors" ? "shadow-two-doors-0" : e.id
            XCTAssertNotNil(Encounters.event(id), e.id)
        }
        XCTAssertGreaterThanOrEqual(Lair.traps.count, 12)
        XCTAssertEqual(Set(Lair.traps.map(\.id)).count, Lair.traps.count, "trap ids are unique")
        XCTAssertFalse(Lair.traps.contains { $0.effect == "pushback" })
        XCTAssertEqual(Lair.puzzles.count, 3)
    }

    func testAPlanSurvivesBeingSaved() throws {
        let p = plan()
        let back = try JSONDecoder().decode(Lair.Plan.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back, p)
    }

    // MARK: The vault

    func testTheVaultFillsAndStopsAtItsCap() {
        let p = plan()
        XCTAssertEqual(Lair.rate(p), 10 + 2 + 1 + 2 + 3)
        XCTAssertEqual(Lair.vault(stored: 0, since: 0, now: 3600, plan: p), Lair.rate(p))
        XCTAssertEqual(Lair.vault(stored: 0, since: 0, now: 3600 * 100, plan: p), Lair.cap(p))
        XCTAssertEqual(Lair.vault(stored: 5, since: 100, now: 50, plan: p), 5, "time never runs backwards")
    }

    func testCollectingEmptiesTheVaultIntoTheWallet() {
        let store = MemoryStore()
        let wallet = Wallet(store: store)
        var s = Lair.Save(id: "lair_me")
        Lair.setPlan(plan(), &s, now: 0)
        let before = wallet.gold
        let got = Lair.collect(&s, now: 7200, wallet: wallet)
        XCTAssertEqual(got, 2 * Lair.rate(plan()))
        XCTAssertEqual(wallet.gold, before + got)
        XCTAssertEqual(Lair.vault(s, now: 7200), 0)
        XCTAssertEqual(Lair.collect(&s, now: 7200, wallet: wallet), 0)
    }

    func testRaidsComeOutOfTheVaultAndFeesGoIn() {
        var s = Lair.Save(id: "lair_me")
        Lair.setPlan(plan(), &s, now: 0)
        s.stored = 300
        let theft = Lair.Report(id: "a", raider: "Mira", won: true, gold: 90, at: 10, note: "")
        let fall = Lair.Report(id: "b", raider: "Rook", won: false, gold: Lair.entryFee, at: 20, note: "")
        let fresh = Lair.receive([theft, fall], &s, now: 20)
        XCTAssertEqual(fresh.map(\.id), ["b", "a"], "newest first")
        XCTAssertEqual(Lair.vault(s, now: 20), 300 - 90 + Lair.entryFee)
        XCTAssertEqual(s.robbed, 1)
        XCTAssertEqual(s.defended, 1)
        XCTAssertTrue(Lair.shielded(s, now: 20))
        XCTAssertFalse(Lair.shielded(s, now: 10 + Lair.shieldHours * 3600 + 1))
        XCTAssertTrue(Lair.receive([theft, fall], &s, now: 30).isEmpty, "a report only counts once")
        let greedy = Lair.Report(id: "c", raider: "Vex", won: true, gold: 99_999, at: 40, note: "")
        Lair.receive([greedy], &s, now: 40)
        XCTAssertEqual(Lair.vault(s, now: 40), 0, "never below empty")
    }

    func testTheSaveRoundTrips() {
        let store = MemoryStore()
        var s = Lair.load(store)
        XCTAssertTrue(s.id.hasPrefix("lair_"))
        Lair.setPlan(plan(), &s, now: 5)
        Lair.save(s, store)
        XCTAssertEqual(Lair.load(store), s)
    }

    // MARK: Finding a Lair

    func testTargetsSkipMineShieldedAndFarAwayLevels() {
        let p = plan()
        func l(_ id: String, level: Int, stored: Int, shield: Double = 0) -> Lair.Listing {
            Lair.Listing(id: id, owner: id, level: level, plan: p, stored: stored, since: 1000, shieldUntil: shield)
        }
        let all = [l("mine", level: 10, stored: 900), l("near", level: 12, stored: 100), l("rich", level: 8, stored: 500),
                   l("far", level: 40, stored: 999), l("shielded", level: 10, stored: 999, shield: 5000)]
        XCTAssertEqual(Lair.targets(all, mine: "mine", level: 10, now: 1000).map(\.id), ["rich", "near"])
        // Nobody near your level: anyone who's open.
        XCTAssertEqual(Lair.targets([l("far", level: 40, stored: 1)], mine: "mine", level: 1, now: 1000).map(\.id), ["far"])
    }

    // MARK: Raiding

    func testARaidWalksThePlanInOrderToTheVault() {
        var run = hero(level: 5)
        let p = plan()
        Lair.start(&run, Lair.Raid(lairId: "x", lairName: p.name, owner: "Mira", theme: p.theme, steps: p.steps, vault: 400))
        XCTAssertEqual(run.floorRoomsNeeded, p.steps.count + 1)
        XCTAssertEqual(run.lives, 1)
        var d = SeededDice(seed: 3)
        guard case .monster(let e)? = Lair.enter(&run, dice: &d) else { return XCTFail("monster first") }
        XCTAssertEqual(e.name, skeleton.name)
        XCTAssertEqual(e.mechanics["lairMonster"], .bool(true))
        guard case .event(let trap)? = Lair.enter(&run, dice: &d) else { return XCTFail("trap second") }
        XCTAssertEqual(trap, Lair.trapEventId)
        XCTAssertEqual(Encounters.event(trap, run: run)?.choices.count, 2)
        guard case .event(let ev)? = Lair.enter(&run, dice: &d) else { return XCTFail("event third") }
        XCTAssertEqual(ev, "shrine")
        guard case .event(let pz)? = Lair.enter(&run, dice: &d) else { return XCTFail("puzzle fourth") }
        XCTAssertEqual(pz, Lair.puzzleEventId)
        XCTAssertEqual(Encounters.event(pz, run: run)?.choices.count, 3)
        guard case .monster(let b)? = Lair.enter(&run, dice: &d) else { return XCTFail("boss fifth") }
        XCTAssertTrue(b.isBoss)
        guard case .vault(let gold)? = Lair.enter(&run, dice: &d) else { return XCTFail("then the vault") }
        XCTAssertEqual(gold, 120)
    }

    func testMonstersScaleWithTheRaider() {
        let weak = Lair.enemy(skeleton, for: hero(level: 1), alarm: false)
        let strong = Lair.enemy(skeleton, for: hero(level: 20), alarm: false)
        XCTAssertGreaterThan(strong.hp, weak.hp)
        let alarmed = Lair.enemy(skeleton, for: hero(level: 1), alarm: true)
        XCTAssertGreaterThan(alarmed.hp, weak.hp)
    }

    func testCustomMonstersKeepTheirStats() {
        let m = Lair.Monster(tier: "custom", dungeon: "", name: "Gorp", icon: "👾", hp: 77, atkLo: 5, atkHi: 9, creator: "Leo")
        let e = Lair.enemy(m, for: hero(level: 30), alarm: false)
        XCTAssertEqual(e.hp, 77)
        XCTAssertEqual(e.atk, 5...9)
    }

    func raidRun(_ steps: [Lair.Step], cls: String = "Warrior") -> Run {
        var run = hero(cls: cls)
        Lair.start(&run, Lair.Raid(lairId: "x", lairName: "L", owner: "Mira", theme: "Crypt of Malachar", steps: steps, vault: 100))
        return run
    }

    func testTrapsSpringOrGetDisarmed() {
        var sprung = 0, disarmed = 0
        for seed in 0..<200 {
            var run = raidRun([.trap("lair-blade")])
            var d = SeededDice(seed: UInt64(seed))
            _ = Lair.enter(&run, dice: &d)
            run.pendingEvent = Lair.trapEventId
            let hp = run.hp
            let out = Encounters.choose(0, &run, dice: &d, wallet: Wallet(store: MemoryStore()))
            XCTAssertFalse(out.message.isEmpty)
            if run.hp < hp { sprung += 1; XCTAssertEqual(run.hp, hp - 18) } else { disarmed += 1 }
        }
        XCTAssertGreaterThan(sprung, 40)
        XCTAssertGreaterThan(disarmed, 60)
    }

    func testTheAlarmBellToughensTheNextMonster() {
        var run = raidRun([.trap("lair-alarm"), .monster(skeleton)])
        var d = SeededDice(seed: 1)
        _ = Lair.enter(&run, dice: &d)
        _ = Lair.spring(Lair.trap("lair-alarm")!, &run, prefix: "")
        XCTAssertEqual(run.lairRaid?.alarm, true)
        guard case .monster(let e)? = Lair.enter(&run, dice: &d) else { return XCTFail() }
        XCTAssertGreaterThan(e.hp, Lair.enemy(skeleton, for: run, alarm: false).hp)
        XCTAssertEqual(run.lairRaid?.alarm, false, "only the next one")
    }

    func testAWrongAnswerJamsTheVault() {
        for id in ["riddle-gate", "rune-lock", "lever-room"] {
            var run = raidRun([.puzzle(id)])
            var d = SeededDice(seed: 7)
            _ = Lair.enter(&run, dice: &d)
            run.pendingEvent = Lair.puzzleEventId
            let q = run.lairRaid!.question!
            XCTAssertEqual(q.answers.count, 3, id)
            XCTAssertFalse(q.question.isEmpty, id)
            let wrong = (q.correct + 1) % 3
            _ = Encounters.choose(wrong, &run, dice: &d, wallet: Wallet(store: MemoryStore()))
            XCTAssertEqual(run.lairRaid?.jammed, true, id)
            XCTAssertEqual(run.lairRaid?.loot, 15, "half of 30% of 100")
            if id == "rune-lock" { XCTAssertEqual(run.lairRaid?.alarm, true) }
        }
        var run = raidRun([.puzzle("rune-lock")])
        var d = SeededDice(seed: 7)
        _ = Lair.enter(&run, dice: &d)
        run.pendingEvent = Lair.puzzleEventId
        _ = Encounters.choose(run.lairRaid!.question!.correct, &run, dice: &d, wallet: Wallet(store: MemoryStore()))
        XCTAssertEqual(run.lairRaid?.jammed, false)
        XCTAssertEqual(run.lairRaid?.loot, 30)
    }

    func testTheRuneLockAnswerIsTheNextInTheSequence() {
        var d = SeededDice(seed: 11)
        for _ in 0..<20 {
            let q = Lair.question("rune-lock", dice: &d)
            let nums = q.question.components(separatedBy: ": ")[1].components(separatedBy: ".")[0]
                .components(separatedBy: ", ").compactMap { Int($0) }
            XCTAssertEqual(nums.count, 4)
            XCTAssertEqual(Int(q.answers[q.correct]), nums[3] + (nums[1] - nums[0]))
        }
    }

    func testAReportSaysWhatHappened() {
        var raid = Lair.Raid(lairId: "x", lairName: "L", owner: "Mira", theme: "Crypt of Malachar", steps: plan().steps, vault: 200)
        raid.index = 3
        raid.monstersBeaten = 1
        let lost = Lair.report(raid, raider: "Rook", won: false, killedBy: "a Bone Spike", id: "r1", now: 9)
        XCTAssertEqual(lost.gold, Lair.entryFee)
        XCTAssertTrue(lost.note.contains("a Bone Spike"))
        let won = Lair.report(raid, raider: "Rook", won: true, killedBy: nil, id: "r2", now: 9)
        XCTAssertEqual(won.gold, 60)
        XCTAssertTrue(won.line.contains("stole 60 gold"))
    }

    func testARaidSurvivesSavingTheRun() throws {
        let run = raidRun(plan().steps)
        let back = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run))
        XCTAssertEqual(back.lairRaid, run.lairRaid)
    }
}

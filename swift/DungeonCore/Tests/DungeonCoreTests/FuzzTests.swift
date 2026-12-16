import XCTest
@testable import DungeonCore

/// Crash sweep: bots play many seeded runs with random choices through the
/// game rules (rooms, fights, skills, items, events, special rooms, floors).
/// Any trap (index out of range, a bad dice range) fails the whole suite,
/// so a pass means none of these runs could crash the game rules.
/// FUZZ_RUNS sets how many runs (default 100 so the normal suite stays quick).
final class FuzzTests: XCTestCase {
    func testRandomRunsNeverCrash() {
        let runs = Int(ProcessInfo.processInfo.environment["FUZZ_RUNS"] ?? "") ?? 100
        var deaths = 0, clears = 0, steps = 0, deepest = 0
        for seed in 0..<runs {
            let result = Self.play(seed: UInt64(seed))
            steps += result.steps
            deepest = max(deepest, result.floor)
            if result.died { deaths += 1 }
            if result.cleared { clears += 1 }
        }
        print("Fuzz: \(runs) runs, \(steps) steps, \(deaths) deaths, \(clears) boss kills, deepest floor \(deepest)")
        XCTAssertGreaterThan(steps, runs)
    }

    struct Result { var steps = 0; var died = false; var cleared = false; var floor = 1 }

    static func play(seed: UInt64) -> Result {
        var d = SeededDice(seed: seed &* 7919 &+ 17)
        let store = MemoryStore()
        let wallet = Wallet(store: store)
        let classes = GameData.classes.map(\.id)
        let races = GameData.races.map(\.id)
        let profs = GameData.professions.map(\.id)
        let dungeons = GameData.dungeons
        let diffs = GameData.Difficulty.allCases
        let ch = PlayerCharacter(
            name: "Bot\(seed)",
            cls: classes[d.roll(0...(classes.count - 1))],
            race: races[d.roll(0...(races.count - 1))],
            prof: profs[d.roll(0...(profs.count - 1))],
            dungeon: dungeons[d.roll(0...(dungeons.count - 1))],
            difficulty: diffs[d.roll(0...(diffs.count - 1))],
            runMode: d.chance(0.2) ? "legacy" : "classic",
            corruptionMode: d.chance(0.2), hunterMode: d.chance(0.15), hardcoreMode: d.chance(0.15))
        var run = Run(character: ch, gold: d.roll(0...500))
        // Half the bots are tough, so they reach the deep floors and the bosses.
        let tough = seed % 2 == 1
        if tough { run.maxHp *= 40; run.hp = run.maxHp; run.atkBonus += 25 }
        run.floorRoomsNeeded = Rooms.roomsNeeded(floor: run.floor, difficulty: run.difficulty,
                                                 bossFloor: Challenges.bossFloor(run), dice: &d)
        Encounters.planFloor(&run, dice: &d)
        var res = Result()
        let maxSteps = run.difficulty == .endless ? 8000 : 1500
        while res.steps < maxSteps {
            res.steps += 1
            if tough && run.hp > 0 && run.hp < run.maxHp * 2 / 3 { run.hp = run.maxHp }
            if run.isDead { res.died = true; break }

            // Now and then, fiddle with the bag the way a player would.
            if !run.inventory.isEmpty && d.chance(0.12) {
                let i = d.roll(0...(run.inventory.count - 1))
                switch d.roll(0...3) {
                case 0: _ = Inventory.use(&run, at: i, dice: &d)
                case 1: _ = Inventory.equip(&run, at: i)
                case 2: _ = Inventory.sell(&run, at: i, wallet: wallet, store: store)
                default: _ = Inventory.combineElixirs(&run)
                }
                continue
            }

            if run.inCombat {
                guard run.enemy != nil else { run.inCombat = false; continue }
                if run.foes.count > 0 && d.chance(0.1) {
                    Combat.retarget(&run, to: d.roll(0...run.foes.count))
                }
                let r: TurnResult
                let skills = Skills.unlocked(run)
                let pick = d.roll(0...9)
                if pick < 3, !skills.isEmpty {
                    r = Skills.use(&run, skills[d.roll(0...(skills.count - 1))].effect, dice: &d)
                } else if pick == 3 {
                    r = Combat.throwBomb(&run, dice: &d)
                } else {
                    let actions: [PlayerAction] = [.attack, .attack, .heavy, .defend, d.chance(0.2) ? .flee : .attack]
                    r = Combat.takeTurn(&run, actions[d.roll(0...(actions.count - 1))], dice: &d)
                }
                if r.playerDied || run.isDead { res.died = true; break }
                if run.enemy == nil || r.enemyDied || r.fled || r.enemyFled {
                    if !run.foes.isEmpty && !r.fled {
                        run.enemy = run.foes.removeFirst()
                        run.inCombat = true
                    } else {
                        if r.enemyDied, run.difficulty != .endless, run.floor >= Challenges.bossFloor(run), run.roomsOnFloor >= run.floorRoomsNeeded {
                            if run.guardianDone { res.cleared = true; break }
                            run.guardianDone = true
                        }
                        run.enemy = nil
                        run.inCombat = false
                        run.foes = []
                        if r.enemyDied { _ = Inventory.equipmentDrop(&run, dice: &d) }
                    }
                }
                continue
            }

            if let id = run.pendingEvent {
                let choices = Encounters.event(id)?.choices.count ?? 2
                let out = Encounters.choose(d.roll(0...max(0, choices - 1)), &run, dice: &d, wallet: wallet, store: store)
                if let e = out.enemy { _ = Combat.begin(&run, against: e) }
                continue
            }

            let bossFloor = run.floor >= Challenges.bossFloor(run) && run.difficulty != .endless
            if run.roomsOnFloor >= run.floorRoomsNeeded && !bossFloor {
                // Floor cleared: maybe shop, then go down.
                if d.chance(0.3) {
                    var stock = Inventory.shopStock(for: run, dice: &d)
                    if !stock.isEmpty {
                        let i = d.roll(0...(stock.count - 1))
                        _ = Inventory.buy(&run, &stock[i], wallet: wallet, hour: d.roll(0...23))
                    }
                }
                run.floor += 1
                run.roomsOnFloor = 0
                run.guardianDone = false
                run.floorRoomsNeeded = Rooms.roomsNeeded(floor: run.floor, difficulty: run.difficulty,
                                                         bossFloor: Challenges.bossFloor(run), dice: &d)
                run.hp = min(run.maxHp, run.hp + run.maxHp / 3)
                if tough { run.hp = run.maxHp }
                Encounters.planFloor(&run, dice: &d)
                continue
            }

            if bossFloor && run.roomsOnFloor >= run.floorRoomsNeeded {
                let foe = run.guardianDone ? Combat.nextBoss(for: run, dice: &d) : Combat.eliteGuardian(for: run, dice: &d)
                _ = Combat.begin(&run, against: foe)
                continue
            }

            run.roomsOnFloor += 1
            run.totalRooms += 1
            run.searched = false
            _ = Rooms.description(for: run, dice: &d)
            if let special = Encounters.plannedRoom(run) {
                let out = Encounters.enterSpecial(special, &run, dice: &d, wallet: wallet, store: store)
                if let e = out.enemy { _ = Combat.begin(&run, against: e) }
                if out.playerDied { res.died = true; break }
                continue
            }
            switch Rooms.next(&run, dice: &d) {
            case .fight:
                if d.chance(0.15) {
                    let group = Combat.ambushers(for: run, dice: &d)
                    if !group.isEmpty { _ = Combat.beginAmbush(&run, group); continue }
                }
                _ = Combat.begin(&run, against: Combat.nextEnemy(for: run, dice: &d))
            case .loot:
                _ = Inventory.lootRoom(&run, dice: &d, wallet: wallet)
                if d.chance(0.3) { _ = Inventory.search(&run, dice: &d, wallet: wallet) }
            case .event:
                if let ev = Encounters.rollEvent(run, dice: &d) { run.pendingEvent = ev.id }
            }
        }
        res.floor = run.floor
        return res
    }
}

/// Every random pick needs something to pick from: an empty list in the game
/// data would crash the moment the dice rolled on it.
final class ContentCoverageTests: XCTestCase {
    func testEveryDungeonHasSomethingToRollOnEveryFloor() {
        for dungeon in GameData.dungeons {
            for diff in GameData.Difficulty.allCases {
                let t = Bestiary.enemies(for: dungeon, difficulty: diff)
                XCTAssertFalse(t.t3.isEmpty, "\(dungeon) \(diff) has no tier 3 (Elite Guardian)")
                for floor in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 25, 50, 100, 500] {
                    XCTAssertFalse(t.pool(forFloor: floor).isEmpty, "\(dungeon) \(diff) floor \(floor) has no enemies")
                }
                XCTAssertFalse(ItemTables.traps(for: dungeon, difficulty: diff).isEmpty, "\(dungeon) \(diff) has no traps")
            }
            XCTAssertFalse(ItemTables.loot(for: dungeon).isEmpty, "\(dungeon) has no loot")
            var d = SeededDice(seed: 1)
            _ = Weather.roll(for: dungeon, dice: &d)
        }
    }
}

/// 12.7 crash sweep: numbers that used to be able to close the game.
final class CrashGuardTests: XCTestCase {
    func testJsRoundNeverTraps() {
        XCTAssertEqual(jsRound(2.5), 3)
        XCTAssertEqual(jsRound(-2.5), -2)
        XCTAssertEqual(jsRound(.nan), 0)
        XCTAssertEqual(jsRound(Double(5) / Double(0) * 0), 0)
        XCTAssertEqual(jsRound(.infinity), Int.max)
        XCTAssertEqual(jsRound(-.infinity), Int.min)
        XCTAssertEqual(jsRound(1e30), Int.max)
    }

    func testAGiantLairMonsterIsHeldToSaneNumbers() {
        let ch = PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Thief",
                                 dungeon: "Crypt of Malachar", difficulty: .wanderer)
        let run = Run(character: ch)
        let m = Lair.Monster(tier: "custom", dungeon: "", name: "Huge", icon: "👹",
                             hp: Int.max, atkLo: Int.max - 1, atkHi: Int.max)
        let e = Lair.enemy(m, for: run, alarm: true)
        XCTAssertLessThanOrEqual(e.maxHp, Lair.maxMonsterHp * 2)
        XCTAssertLessThanOrEqual(e.atk.upperBound, Lair.maxMonsterAtk * 2)
        let tiny = Lair.Monster(tier: "custom", dungeon: "", name: "Tiny", icon: "👹", hp: -50, atkLo: -9, atkHi: -20)
        let t = Lair.enemy(tiny, for: run, alarm: false)
        XCTAssertGreaterThan(t.maxHp, 0)
        XCTAssertGreaterThan(t.atk.lowerBound, 0)
    }

    func testABrokenVaultCannotOverflow() {
        let plan = Lair.Plan(name: "Test")
        XCTAssertLessThanOrEqual(Lair.vault(stored: Int.max, since: 0, now: 1e9, plan: plan), Lair.maxVault + Lair.cap(plan))
        XCTAssertEqual(Lair.vault(stored: 0, since: -.infinity, now: 1e9, plan: plan), 0)
        XCTAssertEqual(Lair.vault(stored: 0, since: -1e300, now: 1e9, plan: plan), Lair.cap(plan))
        XCTAssertEqual(Lair.vault(stored: -40, since: 100, now: 100, plan: plan), 0)
        let raid = Lair.Raid(lairId: "x", lairName: "x", owner: "o", theme: "", steps: [], vault: Int.max)
        XCTAssertEqual(raid.vault, Lair.maxVault)
    }
}

extension CrashGuardTests {
    func testAnExtremeLairLevelStillMatches() {
        var plan = Lair.Plan(name: "Odd")
        plan.steps = [Lair.Step(kind: .monster, ref: "x", monster: Lair.Monster(tier: "custom", dungeon: "", name: "x", icon: "👹", hp: 10, atkLo: 1, atkHi: 2))]
        let odd = Lair.Listing(id: "a", owner: "o", level: Int.min, plan: plan, stored: 0, since: 0, shieldUntil: 0)
        let big = Lair.Listing(id: "b", owner: "o", level: Int.max, plan: plan, stored: 0, since: 0, shieldUntil: 0)
        _ = Lair.targets([odd, big], mine: "me", level: 5, now: 0)
        _ = Lair.targets([odd, big], mine: "me", level: Int.min, now: 0)
    }
}

extension CrashGuardTests {
    func testAGiantSavedNumberLoadsSafely() throws {
        let data = Data(#"{"a": 1e300, "b": -1e300, "c": 42.5}"#.utf8)
        let v = try JSONDecoder().decode([String: JSONValue].self, from: data)
        guard case .number(let a)? = v["a"], case .number(let b)? = v["b"], case .number(let c)? = v["c"] else {
            return XCTFail("numbers expected")
        }
        XCTAssertEqual(a, JSONValue.largest)
        XCTAssertEqual(b, -JSONValue.largest)
        XCTAssertEqual(c, 42.5)
        _ = Int(a); _ = Int(b)
    }
}

/// 12.8: every dungeon's boss has its own death sound, and the file is there.
final class BossDeathSoundTests: XCTestCase {
    func testEveryDungeonHasABossDeathSound() {
        let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../www/audio").standardized
        var seen = Set<String>()
        for d in GameData.dungeons {
            let id = Soundtrack.bossDeath(dungeon: d)
            XCTAssertTrue(id.hasPrefix("sfx-boss-death-"), d)
            XCTAssertTrue(FileManager.default.fileExists(atPath: audio.appendingPathComponent(id + ".mp3").path), "\(d): \(id).mp3 missing")
            seen.insert(id)
        }
        XCTAssertGreaterThanOrEqual(seen.count, 10)
        XCTAssertEqual(Soundtrack.bossDeath(dungeon: "Somewhere Unknown"), "sfx-boss-death-undead")
    }
}

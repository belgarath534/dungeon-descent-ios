import XCTest
@testable import DungeonCore

/// 12.4.1: Endless Descent's enchantments, stances, skills, chests and report.
final class AFKPlusTests: XCTestCase {
    private func champ(_ cls: String = "Warrior") -> PlayerCharacter {
        PlayerCharacter(name: "Ivy", cls: cls, race: "Human", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer)
    }
    private func newRun(_ cls: String = "Warrior", weapon: Item? = nil) -> AFKRun {
        AFKRun(character: champ(cls), index: 0, save: AFKSave(raw: [:]), weapon: weapon, armor: nil, now: 0)
    }
    private func sword(_ enchant: String?) -> Item {
        var w = Item(name: "Iron Sword", icon: "🗡️", type: "weapon", desc: "")
        if let enchant { w.extra["enchants"] = .array([.string(enchant)]) }
        return w
    }

    func testOldRunsStillLoad() throws {
        let r = newRun()
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as! [String: Any]
        for k in ["stance", "weaponEnchants", "armorEnchants", "fights", "sunder", "rubiesFound", "diamondsFound", "chests", "chestFloor", "bestFind", "bestFindRank"] {
            obj.removeValue(forKey: k)
        }
        let back = try JSONDecoder().decode(AFKRun.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertEqual(back.currentStance, .balanced)
        XCTAssertEqual(back.attackType, .physical)
    }

    func testStances() {
        var a = newRun(), c = newRun()
        _ = a.setStance(.aggressive)
        _ = c.setStance(.careful)
        let foe = AFKRun.foe("Skeleton", icon: "💀", hp: 1000, atk: 5...9)
        var d1 = SeededDice(seed: 1), d2 = SeededDice(seed: 1)
        XCTAssertGreaterThan(a.hit(100, foe: foe, eHp: 1000, eMax: 1000, dice: &d1).dmg, c.hit(100, foe: foe, eHp: 1000, eMax: 1000, dice: &d2).dmg)
        XCTAssertGreaterThan(a.hurt(100).taken, c.hurt(100).taken)
        XCTAssertEqual(AFKRun.Stance.careful.potionAt, 0.45)
    }

    func testHolyAgainstUndeadAndCorruptionAgainstVoid() {
        var holy = newRun(weapon: sword("hallowed")), plain = newRun()
        XCTAssertEqual(holy.attackType, .holy)
        let lich = AFKRun.foe("Skeleton Warrior", icon: "💀", hp: 1000, atk: 5...9)
        var d1 = SeededDice(seed: 2), d2 = SeededDice(seed: 2)
        let h = holy.hit(100, foe: lich, eHp: 1000, eMax: 1000, dice: &d1).dmg
        let p = plain.hit(100, foe: lich, eHp: 1000, eMax: 1000, dice: &d2).dmg
        if DamageTypes.multiplier(.holy, against: lich, dungeon: "Endless Descent") > 1 { XCTAssertGreaterThan(h, p) }
        var corr = newRun(weapon: sword("corrupting"))
        let voidFoe = AFKRun.foe("Void Leech", icon: "🌑", hp: 1000, atk: 5...9)
        var d3 = SeededDice(seed: 3)
        XCTAssertLessThan(corr.hit(100, foe: voidFoe, eHp: 1000, eMax: 1000, dice: &d3).dmg, 0, "the void drinks it in")
    }

    func testMilestoneChestOncePerFiftyFloors() {
        var r = newRun()
        var s = AFKRun.Step()
        r.floor = 50
        r.milestoneChest(&s)
        XCTAssertEqual(s.diamonds, 3)
        XCTAssertEqual(s.rubies, 1)
        r.milestoneChest(&s)
        XCTAssertEqual(r.chests, 1, "once per milestone")
        r.floor = 51
        var s2 = AFKRun.Step()
        r.milestoneChest(&s2)
        XCTAssertEqual(s2.diamonds, 0)
    }

    func testLongRunsUseSkillsFindRubiesAndReport() {
        var total = 0, skills = 0
        for seed in UInt64(1)...12 {
            var r = newRun(["Warrior", "Cleric", "Wizard"][Int(seed) % 3], weapon: sword(["emberbrand", "bloodthirst", "twinstrike", nil][Int(seed) % 4]))
            var dice = SeededDice(seed: seed)
            let before = r.tally
            var t = 0.0, fought = 0
            while r.running && fought < 4000 {
                t += r.fightSeconds
                let step = r.fight(dice: &dice, save: AFKSave(raw: [:]), now: t)
                total += step.rubies
                fought += 1
                XCTAssertLessThanOrEqual(r.hp, r.maxHp)
            }
            skills += r.log.filter { $0.color == 0xffcc66 }.count
            XCTAssertGreaterThan(r.floor, 10, "seed \(seed)")
            let rep = r.report(since: before, fights: fought)
            XCTAssertTrue(rep.hasPrefix("While you were away:"))
        }
        XCTAssertGreaterThan(total, 0, "Rubies drop in Endless")
    }
}

/// 12.4.1: the Spire's Ascension, the Time Eater, Unbound, and the Spire Beyond.
final class SpireBeyondTests: XCTestCase {
    private func champ() -> PlayerCharacter {
        PlayerCharacter(name: "Ivy", cls: "Warrior", race: "Human", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer)
    }

    func testAscension() {
        let store = MemoryStore(), wallet = Wallet(store: store)
        XCTAssertFalse(Spire.canAscend(store))
        Spire.saveBest(Spire.top, store: store)
        XCTAssertTrue(Spire.canAscend(store))
        XCTAssertTrue(Spire.beyondUnlocked(store))
        _ = Spire.ascend(store: store)
        XCTAssertEqual(Spire.ascension(store), 1)
        XCTAssertEqual(Spire.bestFloor(store), 1, "climb again from floor 1")
        XCTAssertTrue(Spire.beyondUnlocked(store), "Beyond stays open")
        // Enemies 25% stronger on the same floor.
        var a = Spire.start(champ(), store: store, wallet: wallet)
        var base = a; base.ascension = nil
        var d1 = SeededDice(seed: 5), d2 = SeededDice(seed: 5)
        a.floor = 7; base.floor = 7
        _ = Spire.enter(&a, store: store, wallet: wallet, dice: &d1)
        _ = Spire.enter(&base, store: store, wallet: wallet, dice: &d2)
        XCTAssertEqual(Double(a.enemy!.maxHp), Double(base.enemy!.maxHp) * 1.25, accuracy: 2)
    }

    func testTheTimeEaterUnbound() {
        let store = MemoryStore(), wallet = Wallet(store: store)
        var r = Spire.start(champ(), store: store, wallet: wallet)
        r.ascension = 2
        r.floor = Spire.top
        r.hp = 1_000_000; r.maxHp = 1_000_000; r.atk = 50
        var dice = SeededDice(seed: 1)
        _ = Spire.enter(&r, store: store, wallet: wallet, dice: &dice)
        XCTAssertEqual(r.enemy?.name, Spire.unbound)
        var lines: [String] = []
        for _ in 0..<8 { lines += Spire.turn(&r, .attack, store: store, wallet: wallet, dice: &dice) }
        XCTAssertTrue(lines.contains { $0.contains("rewinds") }, "it rewinds every fourth turn")
        // Win it: Timebreaker, and the best Ascension is saved.
        r.enemy!.hp = 1
        r.bossTurns = 0
        r.atk = 1_000_000
        _ = Spire.turn(&r, .attack, store: store, wallet: wallet, dice: &dice)
        XCTAssertTrue(r.won)
        XCTAssertTrue(Spire.isTimebreaker(store))
        XCTAssertEqual(Spire.bestAscension(store), 2)
    }

    func testTheSpireBeyond() {
        var r = AFKRun(character: champ(), index: 0, save: AFKSave(raw: [:]), weapon: nil, armor: nil, now: 0, beyond: true)
        XCTAssertEqual(r.floor, Spire.top + 1)
        XCTAssertEqual(r.depth, 41)
        var dice = SeededDice(seed: 3)
        var t = 0.0, n = 0
        var save = AFKSave(raw: [:])
        while r.running && n < 3000 {
            t += 15
            _ = r.fight(dice: &dice, save: save, now: t)
            XCTAssertNil(save.checkChallenge(&r), "Endless's daily challenge isn't for the Beyond")
            n += 1
        }
        XCTAssertGreaterThan(r.floor, Spire.top + 1, "it climbs")
        XCTAssertTrue(r.log.contains { $0.text.contains("Beyond") || $0.text.contains("Echo of") })
        save.finish(r)
        XCTAssertEqual(save.bestFloor, 0, "the Endless record is untouched")
    }
}

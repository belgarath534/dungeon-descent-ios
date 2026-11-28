import XCTest
@testable import DungeonCore

/// 12.4: Corruption as a weapon, and your Darkness (docs/12.4-CORRUPTION.md 3–4).
final class CorruptionDamageTests: XCTestCase {
    func newRun(_ dungeon: String = "Crypt of Malachar") -> Run {
        Run(character: PlayerCharacter(name: "T", cls: "Warlock", race: "Human", prof: "Thief", dungeon: dungeon, difficulty: .wanderer))
    }
    func enemy(_ name: String = "Grave Rat", hp: Int = 1000, boss: Bool = false) -> Enemy {
        var e = Enemy(name: name, icon: "👾", hp: hp, maxHp: hp, atk: 5...8, gold: 1...2)
        e.isBoss = boss
        return e
    }
    /// Never loses control (no dice chance passes).
    var calm: LoadedDice { LoadedDice(rolls: Array(repeating: 6, count: 50), chances: Array(repeating: false, count: 50)) }

    func testTheMeterFillsByStage() {
        var r = newRun(), e = enemy(), log: [String] = [], d = calm
        _ = DamageTypes.apply(10, .corruption, enemy: &e, run: &r, sp: 15, dice: &d, log: &log)
        XCTAssertEqual(e.corruptionMeter, 25, "a 15 SP skill adds 25")
        XCTAssertTrue(log.contains { $0.contains("Unsettled") })
        _ = DamageTypes.apply(10, .corruption, enemy: &e, run: &r, sp: 15, dice: &d, log: &log)
        XCTAssertTrue(log.contains { $0.contains("Maddened") })
        XCTAssertEqual(CorruptionDamage.stage(e.corruptionMeter ?? 0), "Maddened")
    }

    func testConsumedKillsAtOnce() {
        var r = newRun(), e = enemy(hp: 5000), log: [String] = [], d = calm
        for _ in 0..<4 { _ = DamageTypes.apply(10, .corruption, enemy: &e, run: &r, sp: 30, dice: &d, log: &log) }
        XCTAssertEqual(e.hp, 0)
        XCTAssertTrue(log.contains { $0.contains("consumes") && $0.contains("corrupted damage") })
        XCTAssertEqual(r.consumedKills, 1)
    }

    func testBossesAreNotConsumed() {
        var r = newRun(), e = enemy("Malachar the Undying", hp: 1000, boss: true), log: [String] = [], d = calm
        for _ in 0..<4 { _ = DamageTypes.apply(10, .corruption, enemy: &e, run: &r, sp: 30, dice: &d, log: &log) }
        XCTAssertGreaterThan(e.hp, 0)
        XCTAssertEqual(e.hp, 850, "15% of its health, once")
        XCTAssertEqual(e.maddenedTurns, CorruptionDamage.bossMaddenedTurns)
        XCTAssertLessThan(e.corruptionMeter ?? 0, CorruptionDamage.consumed, "the meter restarts")
    }

    func testVoidThingsNeverFill() {
        var r = newRun("The Shadow World"), e = enemy("Void Crawler"), log: [String] = [], d = calm
        _ = DamageTypes.apply(50, .corruption, enemy: &e, run: &r, sp: 30, dice: &d, log: &log)
        XCTAssertNil(e.corruptionMeter)
        XCTAssertNil(r.darkness, "absorbed hits give you no Darkness")
    }

    func testMaddenedEnemiesHitThemselves() {
        var r = newRun(), e = enemy(hp: 100), log: [String] = []
        e.corruptionMeter = 60
        r.enemy = e
        var d = LoadedDice(rolls: [7], chances: [true])
        XCTAssertTrue(CorruptionDamage.enemyActs(&r, dice: &d, log: &log))
        XCTAssertEqual(r.enemy?.hp, 93)
        e.corruptionMeter = 30
        r.enemy = e
        var d2 = LoadedDice(rolls: [], chances: [true])
        XCTAssertTrue(CorruptionDamage.enemyActs(&r, dice: &d2, log: &log), "Unsettled: it misses")
    }

    func testDarknessBuildsHitsHarderAndBreaksOut() {
        var r = newRun(), log: [String] = []
        r.hp = 100; r.maxHp = 100
        for _ in 0..<5 { CorruptionDamage.addDarkness(&r, 5, log: &log) }
        XCTAssertEqual(CorruptionDamage.darkness(r), 25)
        XCTAssertEqual(CorruptionDamage.damageBonus(r), 1.1)
        r.darkness = 95
        CorruptionDamage.addDarkness(&r, 5, log: &log)
        XCTAssertEqual(r.hp, 75, "it breaks out for 25%")
        XCTAssertEqual(r.darkness, 50)
        XCTAssertEqual(r.darknessPeaks, 1)
    }

    func testAPotionClearsDarknessEvenAtFullHealth() {
        var r = newRun()
        r.darkness = 60
        r.hp = r.maxHp
        r.inventory.append(Item(name: "Health Potion", icon: "🧪", type: "potion", desc: "Restores 40 HP.", heal: 40))
        var d = SeededDice(seed: 2)
        let out = Inventory.use(&r, at: r.inventory.count - 1, dice: &d)
        XCTAssertTrue(out.used)
        XCTAssertEqual(r.darkness, 0)
        XCTAssertTrue(out.message.contains("darkness"))
    }
}

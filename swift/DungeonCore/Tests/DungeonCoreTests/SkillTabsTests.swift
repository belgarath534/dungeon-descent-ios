import XCTest
@testable import DungeonCore

/// 12.5: skill tabs.
final class SkillTabsTests: XCTestCase {
    func testSkillsSpreadAcrossTheTabs() {
        var count: [SkillTabs.Tab: Int] = [:]
        for cls in GameContent.shared.classSkills.keys {
            for s in Skills.all(for: cls) { count[SkillTabs.tab(s.effect, cls: cls), default: 0] += 1 }
        }
        print("12.5 skill tabs:", SkillTabs.Tab.allCases.map { "\($0.name) \(count[$0] ?? 0)" }.joined(separator: ", "))
        for t in SkillTabs.Tab.allCases { XCTAssertGreaterThan(count[t] ?? 0, 40, t.name) }
    }

    func testSomeSkillsLandWhereTheyShould() {
        XCTAssertEqual(SkillTabs.tab("pd-scalpel", cls: "PlagueDoctor"), .attack)
        XCTAssertEqual(SkillTabs.tab("sh-healing-totem", cls: "Shaman"), .healing)
        XCTAssertEqual(SkillTabs.tab("arc-null-field", cls: "Arcanist"), .defense)
        XCTAssertEqual(SkillTabs.tab("ar-power-armor", cls: "Artificer"), .buffs)
        XCTAssertEqual(SkillTabs.tab("shadow-meld", cls: "VoidWalker"), .healing)
        XCTAssertEqual(SkillTabs.present(["pd-scalpel", "pd-poultice"], cls: "PlagueDoctor"), [.attack, .healing])
    }
}

/// 12.5: the Endless shop's Daily Supplies.
final class DailySuppliesTests: XCTestCase {
    let day1 = 1_765_000_000.0
    var day2: Double { day1 + 86_400 }

    func testADailySupplyIsBoughtOnceADayAndComesBack() {
        let store = MemoryStore()
        var save = AFKSave(raw: [:])
        save.totalPoints = 1000
        let fury = AFKRun.shop.first { $0.id == "afk-daily-fury" }!
        XCTAssertTrue(save.buy(fury, store: store, now: day1).1)
        let again = save.buy(fury, store: store, now: day1)
        XCTAssertFalse(again.1)
        XCTAssertTrue(again.0.contains("tomorrow"))
        XCTAssertEqual(save.affordable(fury), 0)
        save.refreshDaily(now: day2)
        XCTAssertEqual(save.affordable(fury), 1, "back the next day")
        XCTAssertTrue(save.buy(fury, store: store, now: day2).1)
    }

    func testDailySuppliesOnlyWorkOnTheirDay() {
        let ch = PlayerCharacter(name: "E", cls: "Warrior", race: "Human", prof: "Mercenary",
                                 dungeon: "Crypt of Malachar", difficulty: .wanderer)
        var save = AFKSave(raw: [:])
        let plain = AFKRun(character: ch, index: 0, save: save, weapon: nil, armor: nil, now: day1)
        save.totalPoints = 1000
        for id in ["afk-daily-fury", "afk-daily-ward", "afk-daily-tonic"] {
            _ = save.buy(AFKRun.shop.first { $0.id == id }!, store: MemoryStore(), now: day1)
        }
        let today = AFKRun(character: ch, index: 0, save: save, weapon: nil, armor: nil, now: day1)
        XCTAssertGreaterThan(today.atk, plain.atk)
        XCTAssertGreaterThan(today.maxHp, plain.maxHp)
        XCTAssertEqual(today.potions, plain.potions + 2)
        let tomorrow = AFKRun(character: ch, index: 0, save: save, weapon: nil, armor: nil, now: day2)
        XCTAssertEqual(tomorrow.atk, plain.atk, "yesterday's supplies are gone")
    }
}

/// 12.5: the familiar helps a little after each win.
final class FamiliarHelpTests: XCTestCase {
    func hero() -> Run {
        var r = Run(character: PlayerCharacter(name: "F", cls: "Warrior", race: "Human", prof: "Mercenary",
                                               dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.maxHp = 200; r.hp = 100; r.maxSp = 50; r.sp = 10; r.floor = 4
        return r
    }
    func pet(_ id: String, bond: Int = 0) -> Familiar.State {
        Familiar.State(speciesId: id, startingSpeciesId: id, bond: bond, name: "")
    }

    func testEachFamiliarHelps() {
        var r = hero()
        XCTAssertNotNil(Familiar.afterWin(&r, pet("raven")))
        XCTAssertEqual(r.sp, 13)
        r = hero()
        _ = Familiar.afterWin(&r, pet("wisp"))
        XCTAssertEqual(r.hp, 104)
        r = hero()
        let imp = Familiar.afterWin(&r, pet("imp"))
        XCTAssertEqual(imp?.gold, 7)
        r = hero()
        _ = Familiar.afterWin(&r, pet("cat"))
        XCTAssertGreaterThan(r.hp, 100)
        XCTAssertGreaterThan(r.sp, 10)
    }

    func testAStrongerBondHelpsMore() {
        var a = hero(), b = hero()
        _ = Familiar.afterWin(&a, pet("raven"))
        _ = Familiar.afterWin(&b, pet("raven", bond: 30 * 9))   // level 10
        XCTAssertGreaterThan(b.sp, a.sp)
    }

    func testNothingWhenAlreadyFull() {
        var r = hero()
        r.sp = r.maxSp
        XCTAssertNil(Familiar.afterWin(&r, pet("raven")))
    }
}

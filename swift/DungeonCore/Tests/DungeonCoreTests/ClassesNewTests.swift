import XCTest
@testable import DungeonCore

/// 12.9: the five new classes.
final class ClassesNewTests: XCTestCase {
    let new = ["Gunslinger", "Beastmaster", "RuneKnight", "Illusionist", "Samurai"]

    func testEachHasItsSkillsTraitAndPaths() {
        for c in new {
            let skills = Skills.all(for: c)
            XCTAssertEqual(skills.count, 25, c)
            XCTAssertEqual(skills.filter { $0.tier == "common" }.count, 9, c)
            for s in skills { XCTAssertNotNil(SkillTable.specs["\(c)/\(s.effect)"], "\(c)/\(s.effect)") }
            XCTAssertNotNil(ClassTraits.trait(c), c)
            XCTAssertEqual(Subclasses.options(for: c).count, 2, c)
            XCTAssertTrue(GameData.classes.contains { $0.id == c }, c)
        }
        XCTAssertEqual(Multiclass.name("RuneKnight"), "Rune Knight")
    }

    func testEverySkillWorksInAFight() {
        for c in new {
            for s in Skills.all(for: c) {
                var r = Run(character: PlayerCharacter(name: "T", cls: c, race: "Human", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer))
                r.sp = 999; r.maxSp = 999
                r.unlockedSkills = [s.effect]
                Combat.begin(&r, against: Enemy(name: "Training Dummy", icon: "🎯", hp: 5000, maxHp: 5000, atk: 5...8, gold: 1...1))
                var d = SeededDice(seed: 3)
                _ = Skills.use(&r, s.effect, dice: &d)
                XCTAssertGreaterThan(r.hp, 0, "\(c)/\(s.effect)")
            }
        }
    }

    func testTraits() {
        func run(_ c: String) -> Run {
            var r = Run(character: PlayerCharacter(name: "T", cls: c, race: "Human", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer))
            _ = ClassTraits.start(&r, classTraits: true)
            return r
        }
        XCTAssertEqual(run("Beastmaster").minion?.name, "Loyal Wolf")
        XCTAssertEqual(run("RuneKnight").defBonus, 3)
        XCTAssertEqual(run("Gunslinger").critBonus, 0.10, accuracy: 1e-9)
        var s = run("Samurai")
        s.enemy = Enemy(name: "T", icon: "", hp: 100, maxHp: 100, atk: 1...1, gold: 1...1)
        var d = SeededDice(seed: 1); var log: [String] = []
        XCTAssertEqual(ClassTraits.attack(&s, 100, dice: &d, log: &log), 120)
        s.hp = s.maxHp / 2
        XCTAssertEqual(ClassTraits.attack(&s, 100, dice: &d, log: &log), 100)
        var rk = run("RuneKnight")
        rk.floor = 3
        XCTAssertTrue(ClassTraits.onFloor(&rk).contains { $0.contains("Runic Ward") })
        XCTAssertEqual(rk.defBonus, 4)
    }
}

import XCTest
@testable import DungeonCore

/// 12.9: captured minions use their own special moves (hyper warrior's review).
final class MinionPowersTests: XCTestCase {
    func minion(_ name: String, atk: Int = 20) -> Minion {
        Minion(id: name.lowercased(), name: name, icon: "👾", atk: atk, tier: "common", capturedOn: 0)
    }

    func fight(_ m: Minion) -> Run {
        var r = Run(character: PlayerCharacter(name: "T", cls: "Warrior", race: "Human", prof: "Blacksmith", dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.minion = m
        r.enemy = Enemy(name: "Target", icon: "", hp: 1000, maxHp: 1000, atk: 20...30, gold: 1...1)
        return r
    }

    func testEveryEffectHasAWord() {
        for n in ["Death Knight", "Brood Mother", "The Watcher", "Soul Eater", "Crypt Banshee", "Blizzard Wraith", "The Unmaking", "Nightmare Colossus"] {
            let d = MinionPowers.describe(minion(n))
            XCTAssertNotNil(d, n)
            XCTAssertFalse(d!.contains("uses its special move"), n)
        }
        XCTAssertNil(MinionPowers.describe(minion("Plain Rat")))
    }

    func testMovesWork() {
        func use(_ n: String) -> (Run, Int, [String]) {
            var r = fight(minion(n))
            var e = r.enemy!
            var log: [String] = []
            let d = MinionPowers.use(MinionPowers.special(minion(n))!, minion(n), 20, &r, &e, log: &log)
            r.enemy = e
            return (r, d, log)
        }
        XCTAssertEqual(use("Nightmare Colossus").1, 40)
        XCTAssertEqual(use("Death Knight").1, 30)
        XCTAssertEqual(use("Brood Mother").1, 25)
        XCTAssertEqual(use("The Unmaking").0.enemy?.maxHp, 900)
        XCTAssertEqual(use("Blizzard Wraith").0.enemy?.stunTurns, 1)
        XCTAssertEqual(use("Crypt Banshee").0.enemy?.atk, 17...26)
        var low = fight(minion("Soul Eater")); low.sp = 0
        var e = low.enemy!; var log: [String] = []
        _ = MinionPowers.use(MinionPowers.special(minion("Soul Eater"))!, minion("Soul Eater"), 20, &low, &e, log: &log)
        XCTAssertEqual(low.sp, min(6, low.maxSp))
        XCTAssertTrue(use("Death Knight").2.first?.contains("uses") == true)
    }

    func testUsedInFights() {
        var r = fight(minion("Nightmare Colossus"))
        var d = SeededDice(seed: 7)
        var used = 0
        for _ in 0..<60 {
            r.enemy?.hp = 1000
            var log: [String] = []
            Combat.minionAttack(&r, dice: &d, log: &log)
            if log.contains(where: { $0.contains(" uses ") }) { used += 1 }
        }
        XCTAssertTrue(used > 5 && used < 35, "used \(used) of 60")
    }
}

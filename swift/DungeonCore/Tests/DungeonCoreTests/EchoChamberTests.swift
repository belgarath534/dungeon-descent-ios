import XCTest
@testable import DungeonCore

/// 12.5: the Echo Chamber, a sound memory event.
final class EchoChamberTests: XCTestCase {
    func freshRun(_ difficulty: GameData.Difficulty = .wanderer) -> Run {
        var r = Run(character: PlayerCharacter(name: "Leo", cls: "Warrior", race: "Human", prof: "Thief",
                                               dungeon: "Crypt of Malachar", difficulty: difficulty))
        r.floor = 4
        return r
    }

    /// Steps into the chamber.
    func entered(_ difficulty: GameData.Difficulty = .wanderer, seed: UInt64 = 1) -> Run {
        var r = freshRun(difficulty)
        r.pendingEvent = EchoChamber.id
        var d = SeededDice(seed: seed)
        _ = Encounters.choose(0, &r, dice: &d, wallet: Wallet(store: MemoryStore()))
        return r
    }

    /// Plays this round's notes back right.
    func playRound(_ r: inout Run) -> EchoChamber.Press? {
        var last: EchoChamber.Press?
        for n in r.echo!.notes { last = EchoChamber.press(n, &r) }
        return last
    }

    func wrongNote(_ r: Run) -> Int { (r.echo!.notes[r.echo!.entered] + 1) % EchoChamber.notes }

    func testItCanBeRolledInOrdinaryDungeonsButNotTheAbyss() {
        var found = false
        for seed in 0..<600 {
            var d = SeededDice(seed: UInt64(seed))
            if Encounters.rollEvent(freshRun(), dice: &d)?.id == EchoChamber.id { found = true; break }
        }
        XCTAssertTrue(found)
        var abyss = freshRun()
        abyss.dungeon = "The Abyssal Deep"
        for seed in 0..<600 {
            var d = SeededDice(seed: UInt64(seed))
            XCTAssertNotEqual(Encounters.rollEvent(abyss, dice: &d)?.id, EchoChamber.id)
        }
        XCTAssertEqual(Encounters.event(EchoChamber.id)?.choices.count, 2)
    }

    func testLeavingStartsNothing() {
        var r = freshRun()
        r.pendingEvent = EchoChamber.id
        var d = SeededDice(seed: 3)
        let o = Encounters.choose(1, &r, dice: &d, wallet: Wallet(store: MemoryStore()))
        XCTAssertNil(r.echo)
        XCTAssertNil(r.pendingEvent)
        XCTAssertTrue(o.message.contains("back away"))
    }

    func testSongLengthsFollowDifficulty() {
        XCTAssertEqual(entered(.wanderer).echo?.notes.count, 3)
        XCTAssertEqual(entered(.forsaken).echo?.notes.count, 4)
        XCTAssertEqual(entered(.nightmare).echo?.notes.count, 5)
        XCTAssertEqual(entered(.nightmare).echo?.pattern.count, 8)
    }

    func testNoNoteThreeTimesInARow() {
        for seed in 0..<200 {
            var d = SeededDice(seed: UInt64(seed))
            let s = EchoChamber.song(length: 30, dice: &d)
            XCTAssertTrue(s.allSatisfy { (0..<EchoChamber.notes).contains($0) })
            for i in 2..<s.count { XCTAssertFalse(s[i] == s[i - 1] && s[i] == s[i - 2]) }
        }
    }

    func testEachRoundIsTheSameSongOneNoteLonger() {
        var r = entered()
        let song = r.echo!.pattern
        XCTAssertEqual(playRound(&r), .roundCleared(nextRound: 2, length: 4))
        XCTAssertEqual(r.echo!.notes, Array(song.prefix(4)))
        XCTAssertEqual(r.echo!.entered, 0)
        XCTAssertEqual(playRound(&r), .roundCleared(nextRound: 3, length: 5))
        XCTAssertEqual(playRound(&r), .roundCleared(nextRound: 4, length: 6))
        XCTAssertEqual(playRound(&r), .won(perfect: true))
    }

    func testRightNotesCount() {
        var r = entered()
        let n = r.echo!.notes
        XCTAssertEqual(EchoChamber.press(n[0], &r), .right(count: 1, of: 3))
        XCTAssertEqual(EchoChamber.press(n[1], &r), .right(count: 2, of: 3))
    }

    func testAWrongNoteStartsTheRoundOverAndThreeBringTheBeast() {
        var r = entered()
        _ = EchoChamber.press(r.echo!.notes[0], &r)
        XCTAssertEqual(EchoChamber.press(wrongNote(r), &r), .wrong(missesLeft: 2))
        XCTAssertEqual(r.echo!.entered, 0)
        XCTAssertEqual(r.echo!.round, 0)
        XCTAssertEqual(EchoChamber.press(wrongNote(r), &r), .wrong(missesLeft: 1))
        XCTAssertEqual(EchoChamber.press(wrongNote(r), &r), .monster)
        let beast = EchoChamber.beast(&r)
        XCTAssertNil(r.echo)
        XCTAssertEqual(beast.name, "The Echo Beast")
        XCTAssertGreaterThan(beast.hp, 0)
    }

    func testMissesCarryAcrossRounds() {
        var r = entered()
        _ = EchoChamber.press(wrongNote(r), &r)
        _ = playRound(&r)
        _ = EchoChamber.press(wrongNote(r), &r)
        XCTAssertEqual(EchoChamber.press(wrongNote(r), &r), .monster)
    }

    func testYouHearEachRoundTwiceAtMostAndAWrongNoteLetsYouHearItAgain() {
        var r = entered()
        XCTAssertTrue(EchoChamber.listen(&r))
        _ = EchoChamber.press(r.echo!.notes[0], &r)
        XCTAssertTrue(EchoChamber.listen(&r))
        XCTAssertEqual(r.echo!.entered, 0)   // hearing it again starts the round over
        XCTAssertFalse(EchoChamber.listen(&r))
        _ = EchoChamber.press(wrongNote(r), &r)
        XCTAssertTrue(EchoChamber.listen(&r))
        _ = playRound(&r)
        XCTAssertEqual(r.echo!.listens, 0)   // a new round: two more
    }

    func testThePerfectChestIsBiggerAndBetter() {
        let wallet = Wallet(store: MemoryStore())
        var perfect = entered(seed: 9)
        while case .roundCleared = playRound(&perfect)! {}
        let before = perfect.inventory.count
        var d = SeededDice(seed: 5)
        let o = EchoChamber.chest(&perfect, dice: &d, wallet: wallet)
        XCTAssertNil(perfect.echo)
        XCTAssertEqual(o.gold, (25 + 4 * 6) * 3 / 2)
        XCTAssertEqual(o.stat, "echoChamberPerfect")
        XCTAssertTrue(o.message.contains("perfect"))
        XCTAssertGreaterThan(perfect.inventory.count, before)
        for i in perfect.inventory.dropFirst(before) where i.isWeapon || i.isArmor {
            guard case .string(let tier) = i.extra["rarity"] else { return XCTFail("\(i.name) has no rarity") }
            XCTAssertTrue(["rare", "epic", "legendary", "mythic"].contains(tier), i.name)
        }

        var sloppy = entered(seed: 9)
        _ = EchoChamber.press(wrongNote(sloppy), &sloppy)
        while case .roundCleared = playRound(&sloppy)! {}
        var d2 = SeededDice(seed: 5)
        let o2 = EchoChamber.chest(&sloppy, dice: &d2, wallet: wallet)
        XCTAssertEqual(o2.gold, 25 + 4 * 6)
        XCTAssertEqual(o2.stat, "echoChamberCleared")
    }

    func testTheChamberSurvivesSavingTheRun() throws {
        var r = entered()
        _ = EchoChamber.press(r.echo!.notes[0], &r)
        let back = try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back.echo, r.echo)
        // A save from before 12.5 has no chamber.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(freshRun())) as! [String: Any]
        json.removeValue(forKey: "echo")
        let old = try JSONDecoder().decode(Run.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.echo)
    }
}

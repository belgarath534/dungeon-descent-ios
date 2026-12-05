import Foundation

/// 12.5: THE ECHO CHAMBER, a sound memory event (Leo's idea).
///
/// A round stone room plays a pattern of notes, each its own pitch and its
/// own side (low on the far left, high on the far right), and you play it
/// back on one button per note. Four rounds, each one note longer than the
/// last, the same pattern growing like a song. Every wrong note brings a
/// growl from the dark, closer each time, and the round starts over. Three
/// wrong notes: the thing in the dark comes out and you fight it. Get through
/// every round: a chest. You hear each round's notes once, and may ask to
/// hear them once more. Harder difficulties start with longer patterns.
///
/// The game's state lives in the run (`Run.echo`), so closing the app in the
/// middle brings you back to the same round.
public enum EchoChamber {
    public static let id = "echo-chamber"
    /// How many different notes (buttons).
    public static let notes = 4
    public static let rounds = 4
    public static let maxMisses = 3
    /// Times you may hear a round's notes: once, then once more.
    public static let listensPerRound = 2

    /// The notes from left to right, lowest to highest.
    public static let noteNames = ["Low", "Middle low", "Middle high", "High"]

    public struct Game: Codable, Equatable, Sendable {
        /// The whole song: each round plays the first `length` notes.
        public var pattern: [Int]
        public var startLength: Int
        /// 0-based.
        public var round = 0
        /// Notes played back right so far this round.
        public var entered = 0
        public var misses = 0
        /// Times this round's notes have been played to you.
        public var listens = 0

        public var length: Int { startLength + round }
        /// This round's notes.
        public var notes: [Int] { Array(pattern.prefix(length)) }
        public var canListen: Bool { listens < EchoChamber.listensPerRound }
        public var missesLeft: Int { EchoChamber.maxMisses - misses }
    }

    /// The first round's length: 3 notes, 4 on the middle difficulties,
    /// 5 on the hardest (so the last round is 6, 7 or 8 notes).
    static func startLength(_ d: GameData.Difficulty) -> Int {
        switch d {
        case .wanderer, .ironblood: return 3
        case .condemned, .forsaken, .endless: return 4
        case .nightmare, .insane, .impossible: return 5
        }
    }

    /// A song with no note three times in a row (too easy, and dull to hear).
    static func song(length: Int, dice: inout some Dice) -> [Int] {
        var s: [Int] = []
        while s.count < length {
            let n = dice.roll(0...(notes - 1))
            if s.count >= 2 && s[s.count - 1] == n && s[s.count - 2] == n { continue }
            s.append(n)
        }
        return s
    }

    static func newGame(_ run: Run, dice: inout some Dice) -> Game {
        let start = startLength(run.difficulty)
        return Game(pattern: song(length: start + rounds - 1, dice: &dice), startLength: start)
    }

    // MARK: The event

    public static let event = Encounters.Event(
        id: id, title: "🎵 The Echo Chamber",
        text: "A round room of smooth black stone. When you step in, the walls answer you: a low note from your far left, a high one from your far right, and two between. Something set this room to sing. Something else is breathing in the dark beyond it.",
        choices: ["Step in and listen", "Leave it be"],
        weight: 0, dungeons: nil)

    /// For Encounters.rollEvent: as likely as most events.
    static func rollable(_ run: Run) -> [Encounters.Event] {
        run.echo == nil ? [event, event] : []
    }

    static func choose(_ choice: Int, _ run: inout Run, dice: inout some Dice) -> Encounters.Outcome {
        guard choice == 0 else {
            return Encounters.Outcome(message: "You back away. As you go, the chamber hums one last note, low and patient, as if it will wait for you.")
        }
        let g = newGame(run, dice: &dice)
        run.echo = g
        return Encounters.Outcome(message: "You step inside and the door grinds shut. The notes will play, and you play them back. \(rounds) rounds, starting with \(g.startLength) notes, each round one note longer. Get one wrong and something in the dark growls. Get \(maxMisses) wrong and it comes for you.")
    }

    // MARK: Playing

    public enum Press: Equatable, Sendable {
        /// Right; `count` of this round's `of` notes done.
        case right(count: Int, of: Int)
        /// Round done; the next one has `length` notes.
        case roundCleared(nextRound: Int, length: Int)
        /// Wrong; the round starts over.
        case wrong(missesLeft: Int)
        /// The third wrong note: the beast comes (EchoChamber.beast).
        case monster
        /// Every round done: open the chest (EchoChamber.chest).
        case won(perfect: Bool)
    }

    /// The notes are being played to you. False when you've heard them enough.
    @discardableResult
    public static func listen(_ run: inout Run) -> Bool {
        guard var g = run.echo, g.canListen else { return false }
        g.listens += 1
        g.entered = 0
        run.echo = g
        return true
    }

    /// You pressed a note's button.
    public static func press(_ note: Int, _ run: inout Run) -> Press? {
        guard var g = run.echo else { return nil }
        let want = g.notes
        guard want.indices.contains(g.entered) else { return nil }
        if note != want[g.entered] {
            g.misses += 1
            g.entered = 0
            g.listens = 0
            run.echo = g
            if g.misses >= maxMisses { return .monster }
            return .wrong(missesLeft: g.missesLeft)
        }
        g.entered += 1
        if g.entered < want.count {
            run.echo = g
            return .right(count: g.entered, of: want.count)
        }
        if g.round + 1 >= rounds {
            return .won(perfect: g.misses == 0)
        }
        g.round += 1
        g.entered = 0
        g.listens = 0
        run.echo = g
        return .roundCleared(nextRound: g.round + 1, length: g.length)
    }

    // MARK: Endings

    /// Three wrong notes: the room's listener. Bigger than the floor's
    /// usual monsters, scaled like any other.
    public static func beast(_ run: inout Run) -> Enemy {
        run.echo = nil
        var e = Encounters.scaled(EnemyTemplate(name: "The Echo Beast", icon: "🦇", hp: 110, atk: 16...26, gold: 30...45), run)
        e.desc = "It has no eyes. It found you by the wrong notes."
        return e
    }

    /// Every round done: a chest with gold and items (better, and one more,
    /// when you made no mistakes; one more on the harder difficulties).
    public static func chest(_ run: inout Run, dice: inout some Dice, wallet: Wallet) -> Encounters.Outcome {
        let perfect = run.echo?.misses == 0
        let start = run.echo?.startLength ?? 3
        run.echo = nil
        var gold = 25 + run.floor * 6
        if perfect { gold += gold / 2 }
        run.gold += gold
        wallet.addGold(gold)
        var lines = [perfect
            ? "🎵 The last note rings out, perfect, and the whole chamber sings it back. A chest rises out of the floor."
            : "🎵 The last note rings out and the chamber falls silent. A chest rises out of the floor.",
            "+\(gold) gold."]
        let count = 2 + (perfect ? 1 : 0) + (start >= 4 ? 1 : 0)
        // At least uncommon, and at least rare for a perfect song.
        let lowest = perfect ? 2 : 1
        var first: Item?
        let table = ItemTables.loot(for: run.dungeon)
        for _ in 0..<count where !table.isEmpty {
            var item = table[dice.roll(0...(table.count - 1))]
            if item.isWeapon || item.isArmor {
                var tier = Rarity.roll(dice: &dice)
                if let i = Rarity.tiers.firstIndex(where: { $0.id == tier.id }), i < lowest { tier = Rarity.tiers[lowest] }
                item = Rarity.apply(tier, to: item, dice: &dice)
            }
            let found = Inventory.lootRoomFind(&run, item, wallet: wallet)
            lines.append(found.message)
            if first == nil, let kept = found.item { first = kept }
        }
        var o = Encounters.Outcome(message: lines.joined(separator: " "), item: first, gold: gold)
        o.stat = perfect ? "echoChamberPerfect" : "echoChamberCleared"
        return o
    }
}

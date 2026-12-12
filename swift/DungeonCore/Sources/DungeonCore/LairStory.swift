import Foundation

/// 12.7 RAID STORIES: the raider's game keeps a short log of the raid, room
/// by room (`Raid.log`), and sends it with the report. The owner's game turns
/// the log into a story (`story`), and the Raid Reports player reads it
/// aloud, a scene at a time, over the music the owner picked.
///
/// The log is the same JSON on every version of the game, so a raid from the
/// website or Android tells its story on the iPhone too. A report without a
/// log (an older game, or the website before it keeps one) still has its one
/// line (`Report.line`), and the story is that line.
extension Lair {
    /// One moment of a raid. Short keys keep a whole raid to a few kilobytes online.
    public struct Beat: Codable, Equatable, Sendable {
        /// What happened: see `Kind`.
        public var k: String
        /// A name: the monster, trap, event or puzzle; the raider's race and
        /// class at the start; what killed them at the end.
        public var n: String?
        /// A number: the raider's level at the start, a monster's HP, a trap's damage, the vault's gold.
        public var v: Int?
        /// The raider's HP after this moment, and their most.
        public var hp: Int?
        public var mx: Int?
        /// The room it happened in (1 is the first); at the start, how many rooms the Lair has.
        public var r: Int?
        /// The vault's lock was jammed.
        public var b: Bool?

        public init(_ kind: Kind, n: String? = nil, v: Int? = nil, hp: Int? = nil, mx: Int? = nil, r: Int? = nil, b: Bool? = nil) {
            self.k = kind.rawValue; self.n = n; self.v = v; self.hp = hp; self.mx = mx; self.r = r; self.b = b
        }

        public var kind: Kind? { Kind(rawValue: k) }

        public enum Kind: String, Sendable {
            case start, monster, boss, beaten
            case trapSprung = "trap", trapDisarmed = "disarm", trapSprite = "sprite", trapBell = "bell", trapRushed = "rush"
            case event, puzzleRight = "right", puzzleWrong = "wrong"
            case vault, fell
        }
    }

    /// The most a log keeps: more than a full Lair's rooms, so nothing real is cut.
    public static let logLimit = 80

    /// Adds a moment to the raid's log.
    static func note(_ run: inout Run, _ beat: Beat) {
        run.lairRaid?.addBeat(beat)
    }

    /// The room the raider is in now (1 is the first).
    static func roomNumber(_ run: Run) -> Int { max(1, run.lairRaid?.index ?? 1) }

    // MARK: The story

    /// A part of the story, read as one: the raider arriving, a room, or the end.
    public struct Scene: Equatable, Sendable, Identifiable {
        public var id: Int
        /// "The Raider", "Room 3", "The Vault"…
        public var title: String
        public var text: String
    }

    /// The story of a raid, told to the Lair's owner.
    public static func story(_ report: Report) -> [Scene] {
        guard let log = report.log, !log.isEmpty else {
            return [Scene(id: 0, title: report.won ? "The Vault" : "The Raid", text: report.line)]
        }
        var pick = Picker(seed: report.id)
        let who = report.raider
        var scenes: [(String, [String])] = []
        var rooms = 0
        var bossRoom = false
        func add(_ title: String, _ line: String) {
            if let i = scenes.lastIndex(where: { $0.0 == title }), i == scenes.count - 1 {
                scenes[i].1.append(line)
            } else {
                scenes.append((title, [line]))
            }
        }
        func hpLeft(_ b: Beat) -> String {
            guard let hp = b.hp else { return "" }
            if let mx = b.mx, mx > 0, hp * 4 <= mx { return pick.one(["barely standing, with \(hp) HP", "with only \(hp) HP left", "bleeding, \(hp) HP left"]) }
            return "with \(hp)\(b.mx.map { " of \($0)" } ?? "") HP"
        }
        for b in log {
            let room = "Room \(b.r ?? 1)"
            let name = plain(b.n ?? "")
            switch b.kind {
            case .start?:
                rooms = b.r ?? 0
                let what = [b.v.map { "a level \($0)" }, name.isEmpty ? nil : name].compactMap { $0 }.joined(separator: " ")
                add("The Raider", pick.one([
                    "A raid on your Lair. \(who)\(what.isEmpty ? "" : ", \(what),") paid the \(entryFee) gold entry fee and slipped through your gate\(b.hp.map { " with \($0) HP" } ?? "").",
                    "Someone came for your vault. \(who)\(what.isEmpty ? "" : ", \(what),") paid \(entryFee) gold at your gate and stepped into the dark\(b.hp.map { " with \($0) HP" } ?? "").",
                ]) + (rooms > 0 ? " \(rooms) room\(rooms == 1 ? "" : "s") stood between them and your gold." : ""))
            case .monster?:
                bossRoom = false
                add(room, pick.one(["Your \(name) was waiting.", "Your \(name) stepped out of the shadows.", "Your \(name) blocked the way."]))
            case .boss?:
                bossRoom = true
                add(room, pick.one(["Before the vault stood your boss, \(name).", "Your boss, \(name), rose to guard the vault."]))
            case .beaten?:
                add(room, bossRoom
                    ? pick.one(["After a hard fight, \(name) fell. \(who) pressed on, \(hpLeft(b)).", "\(who) defeated \(name) and went on, \(hpLeft(b))."])
                    : pick.one(["\(who) cut it down and walked on, \(hpLeft(b)).", "Your \(name) fell. \(who) moved on, \(hpLeft(b)).", "After a hard fight, your \(name) went down. \(who) pressed on, \(hpLeft(b))."]))
            case .trapSprung?:
                let dead = (b.hp ?? 1) <= 0
                add(room, (b.v ?? 0) > 0
                    ? "Your \(name) caught them: \(b.v ?? 0) damage." + (dead ? "" : " They limped on, \(hpLeft(b)).")
                    : "Your \(name) caught them." + (dead ? "" : " They went on, \(hpLeft(b))."))
            case .trapDisarmed?:
                add(room, pick.one(["\(who) searched slowly, found your \(name), and disarmed it.", "\(who) spotted your \(name) and took it apart."]))
            case .trapSprite?:
                add(room, "A Frost Sprite warned \(who) about your \(name). They stepped around it.")
            case .trapBell?:
                add(room, "A Warding Bell rang, and \(who) stepped around your \(name).")
            case .trapRushed?:
                add(room, "\(who) sprinted through. Your \(name) clicked, a moment too late.")
            case .event?:
                add(room, pick.one(["\(who) found \(the(name)).", "In this room, \(who) came upon \(the(name))."]))
            case .puzzleRight?:
                add(room, "At your \(name), \(who) answered correctly. Deep in the Lair, the vault's lock opened.")
            case .puzzleWrong?:
                add(room, "At your \(name), \(who) got it wrong. Your vault's lock jammed.")
            case .vault?:
                let gold = b.v ?? report.gold
                add("The Vault", pick.one(["\(who) cracked your vault and carried off \(gold) gold.", "Your vault swung open. \(who) took \(gold) gold."])
                    + (b.b == true ? " The jammed lock kept the rest safe: they only got half." : "")
                    + " Your Lair is shielded for \(Int(shieldHours)) hours.")
            case .fell?:
                let at = b.r.map { rooms > 0 ? " in room \($0) of \(rooms)" : " in room \($0)" } ?? ""
                add("The End", "\(who) fell to \(name.isEmpty ? "your Lair" : name)\(at). Their \(entryFee) gold entry fee is in your vault.")
            case nil:
                continue
            }
        }
        if scenes.isEmpty { return [Scene(id: 0, title: "The Raid", text: report.line)] }
        return scenes.enumerated().map { Scene(id: $0.offset, title: $0.element.0, text: $0.element.1.joined(separator: " ")) }
    }

    /// "the Ancient Shrine", but "The Fairy's Bargain" and "A Familiar Stranger" as they are.
    static func the(_ name: String) -> String {
        let lower = name.lowercased()
        return lower.hasPrefix("the ") || lower.hasPrefix("a ") || lower.hasPrefix("an ") ? name : "the " + name
    }

    /// A name as it's spoken: without its emoji ("⛩ Ancient Shrine" → "Ancient Shrine").
    public static func plain(_ s: String) -> String {
        let kept = s.unicodeScalars.filter { u in
            !(u.properties.isEmojiPresentation || (u.properties.isEmoji && u.value > 0x238C) || u.value == 0xFE0F || u.value == 0x200D)
        }
        return String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
    }

    /// Picks the wording, the same way every time for the same raid.
    struct Picker {
        var state: UInt64
        init(seed: String) {
            var h: UInt64 = 0xcbf29ce484222325
            for b in seed.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            state = h
        }
        mutating func one(_ options: [String]) -> String {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return options[Int((state >> 33) % UInt64(options.count))]
        }
    }

    // MARK: Music

    /// The music a raid story can play under Lewis: the heist tracks, then each dungeon's.
    public static let storyTracks: [(id: String, name: String)] = [
        (sneakTrack, "Heist: Sneaking"), (fightTrack, "Heist: The Fight"), (vaultTrack, "Heist: The Vault"),
        ("floor1", "Crypt of Malachar"), ("ash1", "The Ashbound Wastes"), ("frost1", "Frosthold Abyss"),
        ("sunken1", "The Sunken Archives"), ("hollow1", "The Hollow"), ("whisper1", "The Whispering Forest"),
        ("infernal1", "The Infernal Descent"), ("abyssal1", "The Abyssal Deep"), ("shadow1", "The Shadow World"),
        ("skyruins1", "The Sky Ruins"), ("boss", "Boss Battle"),
    ]
}

extension Lair.Raid {
    /// Adds a moment to the log (up to `Lair.logLimit`).
    mutating func addBeat(_ beat: Lair.Beat) {
        var l = log ?? []
        guard l.count < Lair.logLimit else { return }
        l.append(beat)
        log = l
    }
}

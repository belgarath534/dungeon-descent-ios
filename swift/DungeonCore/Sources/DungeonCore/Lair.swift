import Foundation

/// 12.6 HEIST MODE: every player can build a Lair, a dungeon of their own
/// guarding a vault of gold, and raid other players' Lairs while they're away.
///
/// The owner picks up to 15 monsters (from the dungeons they've unlocked,
/// their own community enemies and their minions, one of them a boss at
/// most), up to 15 traps, up to 5 of the game's dungeon events and one
/// puzzle, and puts them in the order raiders meet them. The vault fills
/// over time; a raider who reaches it takes part of what the owner hasn't
/// collected, and the Lair gets a shield for a while. A raider who falls
/// leaves their entry fee in the vault instead.
///
/// A raid is a run (`Run.lairRaid`) whose rooms follow the plan: monsters
/// fight like any enemy, at the raider's level; traps, events and the puzzle
/// are events (`Encounters.event`), so the game's own event screen shows them.
public enum Lair {
    public static let maxMonsters = 15
    public static let maxTraps = 15
    public static let maxEvents = 5
    public static let maxPuzzles = 1
    public static let maxBosses = 1
    public static let nameLimit = 30
    /// Gold a raider puts down to enter. Lost if they fall; it goes to the Lair's vault.
    public static let entryFee = 25
    /// The share of the vault a successful raid takes.
    public static let stealShare = 0.30
    /// A failed puzzle jams the vault's lock: half as much.
    public static let jammedShare = 0.5
    /// After a successful raid, nobody can raid the Lair for this long.
    public static let shieldHours = 4.0
    /// Raiders are matched with Lairs whose owners are within this many levels.
    public static let levelRange = 5
    /// Gold the vault keeps at most: this many hours of its rate.
    public static let capHours = 24.0

    /// Heist music: sneaking through a Lair (Dark Ambience Loop, Iwan Gabovitch, CC0),
    /// its fights (It's Time To Run, Varon Kein, CC-BY 3.0) and the vault
    /// (Creed of Course, Eldritch Grim, CC0), all from OpenGameArt.
    public static let sneakTrack = "heist-sneak"
    public static let fightTrack = "heist-fight"
    public static let vaultTrack = "heist-vault"

    // MARK: The plan

    public enum Kind: String, Codable, Sendable, CaseIterable { case monster, trap, event, puzzle }

    /// A monster as the Lair keeps it: a game enemy (found again by dungeon,
    /// tier and name, with its abilities) or a fixed one (a community enemy
    /// or a minion).
    public struct Monster: Codable, Equatable, Sendable {
        /// "t1", "t2", "t3", "elites", "bosses", or "custom".
        public var tier: String
        /// The dungeon it comes from ("" for custom ones).
        public var dungeon: String
        public var name: String
        public var icon: String
        public var hp: Int
        public var atkLo: Int
        public var atkHi: Int
        public var desc: String?
        /// Who made a community enemy.
        public var creator: String?

        public init(tier: String, dungeon: String, name: String, icon: String, hp: Int, atkLo: Int, atkHi: Int,
                    desc: String? = nil, creator: String? = nil) {
            self.tier = tier; self.dungeon = dungeon; self.name = name; self.icon = icon
            self.hp = hp; self.atkLo = atkLo; self.atkHi = max(atkLo, atkHi); self.desc = desc; self.creator = creator
        }

        public var isBoss: Bool { tier == "bosses" }

        /// "Boss", "Elite", "Deadly"… for the builder's list.
        public var tierLabel: String { Lair.tierLabel(tier) }
    }

    public struct Step: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var kind: Kind
        /// The trap, event or puzzle id; a monster's name.
        public var ref: String
        public var monster: Monster?

        public init(id: String = UUID().uuidString, kind: Kind, ref: String, monster: Monster? = nil) {
            self.id = id; self.kind = kind; self.ref = ref; self.monster = monster
        }

        public static func monster(_ m: Monster) -> Step { Step(kind: .monster, ref: m.name, monster: m) }
        public static func trap(_ id: String) -> Step { Step(kind: .trap, ref: id) }
        public static func event(_ id: String) -> Step { Step(kind: .event, ref: id) }
        public static func puzzle(_ id: String) -> Step { Step(kind: .puzzle, ref: id) }

        /// How the builder reads it: "Monster: 💀 Brittle Skeleton, Common, from Crypt of Malachar."
        public var label: String {
            switch kind {
            case .monster:
                guard let m = monster else { return "Monster: \(ref)" }
                let from = m.dungeon.isEmpty ? (m.creator.map { ", made by \($0)" } ?? "") : ", from \(m.dungeon)"
                return "Monster: \(m.icon) \(m.name), \(m.tierLabel)\(from)"
            case .trap: return "Trap: " + (Lair.trap(ref).map { "\($0.icon) \($0.name)" } ?? ref)
            case .event: return "Event: " + (Lair.eventChoice(ref)?.name ?? ref)
            case .puzzle: return "Puzzle: " + (Lair.puzzle(ref).map { "\($0.icon) \($0.name)" } ?? ref)
            }
        }
    }

    public struct Plan: Codable, Equatable, Sendable {
        public var name: String
        /// The dungeon whose rooms and sounds the Lair uses.
        public var theme: String
        public var steps: [Step]

        public init(name: String, theme: String = GameData.dungeons[0], steps: [Step] = []) {
            self.name = name; self.theme = theme; self.steps = steps
        }

        public func count(_ k: Kind) -> Int { steps.filter { $0.kind == k }.count }
        public var bosses: Int { steps.filter { $0.monster?.isBoss == true }.count }

        /// "8 monsters, 6 traps, 2 events and a puzzle."
        public var summary: String {
            func n(_ c: Int, _ one: String, _ many: String) -> String { "\(c) \(c == 1 ? one : many)" }
            var parts = [n(count(.monster), "monster", "monsters"), n(count(.trap), "trap", "traps"),
                         n(count(.event), "event", "events")]
            parts.append(count(.puzzle) > 0 ? "a puzzle" : "no puzzle")
            return parts.dropLast().joined(separator: ", ") + " and " + parts.last! + "."
        }
    }

    /// What's wrong with a plan, or nil when it can be saved.
    public static func problem(_ p: Plan) -> String? {
        let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Give your Lair a name." }
        if name.count > nameLimit { return "The name can be up to \(nameLimit) letters." }
        if name.count < 2 { return "The name is too short." }
        if CommunityEnemies.hasBadWord(name) { return "That name isn't allowed. Please choose another." }
        if !GameData.dungeons.contains(p.theme) { return "Choose what your Lair looks like." }
        if p.count(.monster) == 0 { return "Add at least one monster to guard your vault." }
        if p.count(.monster) > maxMonsters { return "Up to \(maxMonsters) monsters." }
        if p.bosses > maxBosses { return "Only one boss can guard a Lair." }
        if p.count(.trap) > maxTraps { return "Up to \(maxTraps) traps." }
        if p.count(.event) > maxEvents { return "Up to \(maxEvents) events." }
        if p.count(.puzzle) > maxPuzzles { return "Only one puzzle." }
        for s in p.steps {
            switch s.kind {
            case .monster: if s.monster == nil { return "A monster in your Lair is missing. Remove it and add it again." }
            case .trap: if trap(s.ref) == nil { return "A trap in your Lair no longer exists. Remove it." }
            case .event: if eventChoice(s.ref) == nil { return "An event in your Lair no longer exists. Remove it." }
            case .puzzle: if puzzle(s.ref) == nil { return "The puzzle in your Lair no longer exists. Remove it." }
            }
        }
        return nil
    }

    /// Whether one more of this kind fits ("Up to 15 traps." when it doesn't).
    public static func canAdd(_ step: Step, to p: Plan) -> String? {
        switch step.kind {
        case .monster:
            if p.count(.monster) >= maxMonsters { return "Your Lair already has \(maxMonsters) monsters." }
            if step.monster?.isBoss == true && p.bosses >= maxBosses { return "Your Lair already has a boss. Only one boss can guard it." }
        case .trap: if p.count(.trap) >= maxTraps { return "Your Lair already has \(maxTraps) traps." }
        case .event: if p.count(.event) >= maxEvents { return "Your Lair already has \(maxEvents) events." }
        case .puzzle: if p.count(.puzzle) >= maxPuzzles { return "Your Lair already has a puzzle. Remove it to choose another." }
        }
        return nil
    }

    /// Adds a step at the end (a boss goes last, guarding the vault, unless moved).
    @discardableResult
    public static func add(_ step: Step, to p: inout Plan) -> String? {
        if let no = canAdd(step, to: p) { return no }
        p.steps.append(step)
        return nil
    }

    /// Moves a step one place up (toward the entrance) or down (toward the vault).
    @discardableResult
    public static func move(_ p: inout Plan, at i: Int, up: Bool) -> Bool {
        let j = up ? i - 1 : i + 1
        guard p.steps.indices.contains(i), p.steps.indices.contains(j) else { return false }
        p.steps.swapAt(i, j)
        return true
    }

    // MARK: Monsters

    public static func tierLabel(_ tier: String) -> String {
        switch tier {
        case "t1": return "Common"
        case "t2": return "Strong"
        case "t3": return "Deadly"
        case "elites": return "Elite"
        case "bosses": return "Boss"
        default: return "Custom"
        }
    }

    /// The tiers in the order the builder lists them.
    public static let tiers = ["t1", "t2", "t3", "elites", "bosses"]

    static func templates(_ dungeon: String, _ tier: String) -> [EnemyTemplate] {
        let t = Bestiary.enemies(for: dungeon)
        switch tier {
        case "t1": return t.t1
        case "t2": return t.t2
        case "t3": return t.t3
        case "elites": return t.elites
        case "bosses": return t.bosses
        default: return []
        }
    }

    /// A dungeon's monsters for the builder, tier by tier.
    public static func monsters(in dungeon: String) -> [(tier: String, list: [Monster])] {
        tiers.map { tier in
            (tier, templates(dungeon, tier).map {
                Monster(tier: tier, dungeon: dungeon, name: $0.name, icon: $0.icon, hp: $0.hp,
                        atkLo: $0.atk.lowerBound, atkHi: $0.atk.upperBound, desc: $0.desc)
            })
        }
    }

    /// One of your community enemies.
    public static func monster(_ ce: CommunityEnemies.Entry) -> Monster {
        let hp = max(1, ce.hp)
        return Monster(tier: "custom", dungeon: "", name: ce.name, icon: ce.icon.isEmpty ? "👤" : ce.icon, hp: hp,
                       atkLo: max(1, Int(Double(ce.atk) * 0.8)), atkHi: Int(Double(ce.atk) * 1.2),
                       desc: ce.desc, creator: ce.creator)
    }

    /// One of your minions: as tough as its tier.
    public static func monster(_ m: Minion) -> Monster {
        let hpPer: Int
        switch m.tier {
        case "elite", "boss": hpPer = 9
        case "t3": hpPer = 7
        case "t2": hpPer = 6
        default: hpPer = 5
        }
        return Monster(tier: "custom", dungeon: "", name: m.name, icon: m.icon, hp: max(10, m.atk * hpPer),
                       atkLo: max(1, m.atk - 2), atkHi: m.atk + 3, desc: "Your own minion, guarding your vault.")
    }

    /// The most HP and attack a Lair's monster can bring to a raid.
    static let maxMonsterHp = 1_000_000
    static let maxMonsterAtk = 100_000

    /// The floor whose strength a tier fights at.
    static func floor(for tier: String) -> Int {
        switch tier {
        case "t1": return 2
        case "t2": return 5
        case "t3", "elites": return 8
        default: return 10
        }
    }

    /// The enemy a raider meets: game monsters at the raider's level, with
    /// their abilities; custom ones as they were made. An alarm makes it 25% tougher.
    public static func enemy(_ m: Monster, for run: Run, alarm: Bool) -> Enemy {
        // A Lair comes from someone else's phone: numbers that big would
        // overflow the fight's sums and close the raider's game.
        var m = m
        m.hp = min(max(m.hp, 1), maxMonsterHp)
        m.atkLo = min(max(m.atkLo, 1), maxMonsterAtk)
        m.atkHi = min(max(m.atkHi, m.atkLo), maxMonsterAtk)
        var e: Enemy
        let template = templates(m.dungeon, m.tier).first { $0.name == m.name }
            ?? EnemyTemplate(name: m.name, icon: m.icon, hp: m.hp, atk: m.atkLo...max(m.atkLo, m.atkHi), gold: 3...9, desc: m.desc)
        if m.tier == "custom" {
            let hp = max(1, m.hp)
            e = Enemy(name: m.name, icon: m.icon, hp: hp, maxHp: hp, atk: max(1, m.atkLo)...max(1, m.atkLo, m.atkHi),
                      gold: (hp / 4)...(hp / 4))
            e.desc = m.desc
            if let c = m.creator { e.mechanics["creator"] = .string(c) }
        } else if m.isBoss {
            e = Enemy.spawnBoss(template, playerLevel: run.level, playerMaxAtk: run.atk.upperBound)
            e.desc = template.desc
        } else {
            e = Enemy.spawn(template, floor: floor(for: m.tier), playerLevel: run.level)
            e.desc = template.desc
            if m.tier == "elites" { e.isElite = true }
        }
        if alarm {
            e.hp = Int((Double(e.hp) * 1.25).rounded())
            e.maxHp = e.hp
        }
        e.mechanics["lairMonster"] = .bool(true)
        return e
    }

    // MARK: Traps

    public struct TrapInfo: Sendable, Equatable {
        public let id: String
        public let name: String
        public let icon: String
        public let desc: String
        public let damage: Int
        /// "none", "poison", "burn", "sp", "freeze" or "alarm" (the next monster is tougher).
        public let effect: String
        public let turns: Int
        public let msg: String
    }

    /// The game's own traps, then traps made for Lairs.
    public static let traps: [TrapInfo] = {
        var list: [TrapInfo] = []
        let t = GameContent.shared.traps
        let icons = ["poison": "🧪", "burn": "🔥", "sp": "🌀", "freeze": "❄️", "pushback": "💨"]
        for key in ["crypt", "ashbound", "frosthold", "nightmare"] {
            for trap in t[key] ?? [] {
                let id = "game-" + trap.name.lowercased().replacingOccurrences(of: " ", with: "-")
                guard !list.contains(where: { $0.id == id }) else { continue }
                // Pushing you back a room means nothing in a Lair: those hurt instead.
                let effect = trap.effect == "pushback" ? "none" : trap.effect
                list.append(TrapInfo(id: id, name: trap.name, icon: icons[trap.effect] ?? "⚠️", desc: trap.msg,
                                     damage: trap.effect == "pushback" ? max(trap.damage, 12) : trap.damage,
                                     effect: effect, turns: trap.turns, msg: trap.msg))
            }
        }
        list += [
            TrapInfo(id: "lair-blade", name: "Swinging Blade", icon: "🪓", desc: "A blade swings out of the dark. 18 damage.",
                     damage: 18, effect: "none", turns: 0, msg: "A blade swings out of the dark and cuts you for 18 damage!"),
            TrapInfo(id: "lair-pit", name: "Spike Pit", icon: "🕳️", desc: "The floor gives way over spikes. 22 damage.",
                     damage: 22, effect: "none", turns: 0, msg: "The floor gives way! You land on spikes for 22 damage!"),
            TrapInfo(id: "lair-ceiling", name: "Crushing Ceiling", icon: "🧱", desc: "The ceiling drops. 26 damage.",
                     damage: 26, effect: "none", turns: 0, msg: "The ceiling drops on you! 26 damage!"),
            TrapInfo(id: "lair-gas", name: "Poison Gas", icon: "☠️", desc: "Green gas fills the room. 6 damage a turn for 4 turns.",
                     damage: 4, effect: "poison", turns: 4, msg: "Green gas fills the room. You're poisoned for 4 turns."),
            TrapInfo(id: "lair-glyph", name: "Flame Glyph", icon: "🔥", desc: "A glyph bursts into flame. 10 damage, then burning.",
                     damage: 10, effect: "burn", turns: 3, msg: "A glyph bursts into flame! 10 damage, and you're burning."),
            TrapInfo(id: "lair-frost", name: "Frost Rune", icon: "❄️", desc: "A rune freezes you in place: you lose your first move in the next fight.",
                     damage: 8, effect: "freeze", turns: 0, msg: "A frost rune freezes you! 8 damage, and you're frozen."),
            TrapInfo(id: "lair-leech", name: "Soul Leech", icon: "🌀", desc: "A glyph drains your spirit. Minus 8 SP.",
                     damage: 0, effect: "sp", turns: 0, msg: "A glyph drains your spirit. You lose 8 SP."),
            TrapInfo(id: "lair-alarm", name: "Alarm Bell", icon: "🔔", desc: "A bell rings out. The next monster is ready for you: 25% more HP.",
                     damage: 0, effect: "alarm", turns: 0, msg: "A bell rings out through the Lair! The next monster knows you're coming."),
        ]
        return list
    }()

    public static func trap(_ id: String) -> TrapInfo? { traps.first { $0.id == id } }

    // MARK: Events

    public struct EventChoice: Sendable, Equatable {
        public let id: String
        public let name: String
        /// The dungeon it comes from, or "Any dungeon".
        public let from: String
    }

    /// The game's dungeon events a Lair can hold: ones that play out in a
    /// room of their own (not the ones that drop you a floor, give a spirit
    /// or a minion for good, or need a timer).
    public static let events: [EventChoice] = [
        EventChoice(id: "shrine", name: "⛩ Ancient Shrine", from: "Any dungeon"),
        EventChoice(id: "chest", name: "📦 Mysterious Chest", from: "Any dungeon"),
        EventChoice(id: "wounded", name: "🩸 Wounded Adventurer", from: "Any dungeon"),
        EventChoice(id: "inscription", name: "📜 Ancient Inscription", from: "Any dungeon"),
        EventChoice(id: "julio", name: "🧍 A Familiar Stranger (Julio)", from: "Any dungeon"),
        EventChoice(id: Bargains.fairyId, name: "🧚 The Fairy's Bargain", from: "Any dungeon"),
        EventChoice(id: Bargains.altarId, name: "🗿 The Relic Altar", from: "Any dungeon"),
        EventChoice(id: "abyssal-singing", name: "🧜 The Singing", from: "The Abyssal Deep"),
        EventChoice(id: "abyssal-crack", name: "🌊 Pressure Crack", from: "The Abyssal Deep"),
        EventChoice(id: "abyssal-ship", name: "⚓ The Sunken Ship", from: "The Abyssal Deep"),
        EventChoice(id: "abyssal-shrine", name: "✨ Bioluminescent Shrine", from: "The Abyssal Deep"),
        EventChoice(id: "weeping-child", name: "👶 The Weeping Child", from: "The Hollow"),
        EventChoice(id: "weeping-mother", name: "👩 The Weeping Mother", from: "The Hollow"),
        EventChoice(id: "shadow-mirror", name: "🪞 The Mirror", from: "The Shadow World"),
        EventChoice(id: "shadow-voice", name: "🗣 The Voice", from: "The Shadow World"),
        EventChoice(id: "shadow-handwriting", name: "✍️ The Handwriting", from: "The Shadow World"),
        EventChoice(id: "shadow-offering", name: "🎁 The Offering", from: "The Shadow World"),
        EventChoice(id: "shadow-two-doors", name: "🚪 The Two Doors", from: "The Shadow World"),
        EventChoice(id: "sky-ivy", name: "🌿 Strangling Ivy", from: "The Sky Ruins"),
        EventChoice(id: "sky-spore", name: "🍄 Spore Pod", from: "The Sky Ruins"),
        EventChoice(id: "sky-thornwall", name: "🌹 Thornwall", from: "The Sky Ruins"),
        EventChoice(id: "sky-siren", name: "🌸 Siren Bloom", from: "The Sky Ruins"),
    ]

    public static func eventChoice(_ id: String) -> EventChoice? { events.first { $0.id == id } }

    // MARK: Puzzles

    public struct Puzzle: Sendable, Equatable {
        public let id: String
        public let name: String
        public let icon: String
        public let desc: String
    }

    public static let puzzles: [Puzzle] = [
        Puzzle(id: "riddle-gate", name: "Riddle Gate", icon: "🗝️",
               desc: "A stone face asks the raider a riddle. A wrong answer jams the vault: they take half as much."),
        Puzzle(id: "rune-lock", name: "Rune Lock", icon: "🔢",
               desc: "Glowing runes count out a pattern; the raider picks the next one. A wrong answer jams the vault and rings the alarm."),
        Puzzle(id: "lever-room", name: "Three Levers", icon: "🎚️",
               desc: "Three levers, and a hint scratched on the wall. The wrong lever jams the vault and drops a trap."),
    ]

    public static func puzzle(_ id: String) -> Puzzle? { puzzles.first { $0.id == id } }

    /// A question for the puzzle, with three answers (the right one at `correct`).
    static func question(_ id: String, dice: inout some Dice) -> BossRiddles.Riddle {
        func shuffled(_ right: String, _ wrong: [String]) -> BossRiddles.Riddle {
            var answers = [right] + wrong
            for i in stride(from: answers.count - 1, to: 0, by: -1) { answers.swapAt(i, dice.roll(0...i)) }
            return BossRiddles.Riddle(question: "", answers: answers, correct: answers.firstIndex(of: right) ?? 0)
        }
        switch id {
        case "rune-lock":
            let start = dice.roll(1...9), step = dice.roll(2...7)
            let seq = (0..<4).map { start + $0 * step }
            let next = start + 4 * step
            let r = shuffled(String(next), [String(next + step), String(next - 1)])
            return BossRiddles.Riddle(question: "The runes glow one by one: \(seq.map(String.init).joined(separator: ", ")). Which rune comes next?",
                                      answers: r.answers, correct: r.correct)
        case "lever-room":
            let hints: [(String, String, [String])] = [
                ("Scratched on the wall: the one that is not first and not last.", "The middle lever", ["The left lever", "The right lever"]),
                ("Scratched on the wall: where the sun sets.", "The left lever", ["The middle lever", "The right lever"]),
                ("Scratched on the wall: the hand most people write with.", "The right lever", ["The left lever", "The middle lever"]),
            ]
            let h = hints[dice.roll(0...(hints.count - 1))]
            let order = ["The left lever", "The middle lever", "The right lever"]
            return BossRiddles.Riddle(question: "Three levers stand in a row. \(h.0) Which do you pull?",
                                      answers: order, correct: order.firstIndex(of: h.1) ?? 1)
        default:
            let all = BossRiddles.all
            let q = all[dice.roll(0...(all.count - 1))]
            let r = shuffled(q.a[0], Array(q.a.dropFirst()))
            return BossRiddles.Riddle(question: q.q, answers: r.answers, correct: r.correct)
        }
    }

    // MARK: A raid

    /// The raid a run is playing (`Run.lairRaid`).
    public struct Raid: Codable, Equatable, Sendable {
        public var lairId: String
        public var lairName: String
        public var owner: String
        public var theme: String
        public var steps: [Step]
        /// The next step to meet.
        public var index = 0
        /// Gold in the vault when the raid began.
        public var vault: Int
        public var jammed = false
        /// An Alarm Bell rang: the next monster is tougher.
        public var alarm = false
        /// The puzzle's question while it's being asked.
        public var question: BossRiddles.Riddle?
        public var monstersBeaten = 0
        public var trapsDisarmed = 0
        public var trapsSprung = 0
        /// 12.7: what happened, room by room, for the owner's raid story (`LairStory.swift`).
        /// Optional so a raid saved by 12.6 still loads.
        public var log: [Beat]? = nil
        /// 12.9: the raider is a Locksmith (more gold, a jammed lock gives 75%).
        public var locksmith: Bool? = nil

        public init(lairId: String, lairName: String, owner: String, theme: String, steps: [Step], vault: Int) {
            self.lairId = lairId; self.lairName = lairName; self.owner = owner; self.theme = theme
            self.steps = steps; self.vault = min(max(0, vault), Lair.maxVault)
        }

        /// Rooms left before the vault (the vault counts as one).
        public var roomsLeft: Int { max(0, steps.count - index) + 1 }
        /// The gold the vault gives when reached.
        public var loot: Int {
            let lock = locksmith == true
            let share = Lair.stealShare * (lock ? 1.15 : 1) * (jammed ? (lock ? 0.75 : Lair.jammedShare) : 1)
            return Int((Double(vault) * share).rounded(.down))
        }
    }

    /// A run set up for the raid: the Lair's look, one floor of rooms ending
    /// at the vault, one life.
    public static func start(_ run: inout Run, _ raid: Raid) {
        var raid = raid
        if run.prof == "Locksmith" { raid.locksmith = true }
        run.lairRaid = raid
        run.dungeon = raid.theme
        run.floor = 1
        run.roomsOnFloor = 0
        run.floorRoomsNeeded = raid.steps.count + 1
        run.roomPlan = []
        run.upcomingRooms = []
        run.lives = 1
        run.maxLives = 1
        note(&run, Beat(.start, n: "\(run.race) \(run.cls)", v: run.level, hp: run.hp, mx: run.maxHp, r: raid.steps.count))
    }

    public enum Room: Sendable {
        case monster(Enemy)
        /// An event id for `run.pendingEvent` (a trap, the puzzle, or a dungeon event).
        case event(String)
        case vault(gold: Int)
    }

    public static let trapEventId = "lair-trap"
    public static let puzzleEventId = "lair-puzzle"

    /// The next room of the raid. Moves the raid on.
    public static func enter(_ run: inout Run, dice: inout some Dice) -> Room? {
        guard var raid = run.lairRaid else { return nil }
        guard raid.steps.indices.contains(raid.index) else { return .vault(gold: raid.loot) }
        let step = raid.steps[raid.index]
        raid.index += 1
        defer { run.lairRaid = raid }
        switch step.kind {
        case .monster:
            let m = step.monster ?? Monster(tier: "t1", dungeon: raid.theme, name: step.ref, icon: "👹", hp: 30, atkLo: 4, atkHi: 9)
            let e = enemy(m, for: run, alarm: raid.alarm)
            raid.alarm = false
            raid.addBeat(Beat(e.isBoss ? .boss : .monster, n: e.name, v: e.hp, hp: run.hp, mx: run.maxHp, r: raid.index))
            return .monster(e)
        case .trap:
            return .event(trapEventId)
        case .puzzle:
            raid.question = question(step.ref, dice: &dice)
            return .event(puzzleEventId)
        case .event:
            raid.addBeat(Beat(.event, n: eventChoice(step.ref)?.name ?? step.ref, hp: run.hp, mx: run.maxHp, r: raid.index))
            if step.ref == "shadow-two-doors" { return .event("shadow-two-doors-\(dice.roll(0...(ShadowEvents.doors.count - 1)))") }
            return .event(step.ref)
        }
    }

    /// The step the raider is in now.
    static func current(_ run: Run) -> Step? {
        guard let r = run.lairRaid, r.steps.indices.contains(r.index - 1) else { return nil }
        return r.steps[r.index - 1]
    }

    /// A monster of the Lair fell.
    public static func monsterBeaten(_ run: inout Run) {
        run.lairRaid?.monstersBeaten += 1
        let name = current(run)?.monster?.name ?? current(run)?.ref
        note(&run, Beat(.beaten, n: name, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
    }

    /// The trap and puzzle rooms, as events.
    public static func event(_ id: String, run: Run) -> Encounters.Event? {
        guard let raid = run.lairRaid else { return nil }
        switch id {
        case trapEventId:
            return Encounters.Event(id: id, title: "⚠️ Something Feels Wrong",
                                    text: "The floor here is too clean, and the air too still. \(raid.owner) set a trap in this room.",
                                    choices: ["Search carefully and try to disarm it", "Rush through"], weight: 0, dungeons: nil)
        case puzzleEventId:
            let p = current(run).flatMap { puzzle($0.ref) }
            let q = raid.question
            return Encounters.Event(id: id, title: "\(p?.icon ?? "🗝️") \(p?.name ?? "The Puzzle")",
                                    text: (q?.question ?? "") + " Get it wrong and the vault's lock jams.",
                                    choices: q?.answers ?? ["Go on"], weight: 0, dungeons: nil)
        default: return nil
        }
    }

    /// The chance to disarm a trap by searching: better for nimble classes.
    public static func disarmChance(_ run: Run) -> Double {
        var c = 0.55
        if ["Rogue", "Thief", "Ranger", "Assassin", "Monk"].contains(run.cls) { c += 0.20 }
        if run.prof == "Thief" { c += 0.10 }
        return min(0.9, c)
    }

    /// Carries out the raider's choice in a trap or puzzle room.
    public static func choose(_ id: String, _ choice: Int, _ run: inout Run, dice: inout some Dice) -> Encounters.Outcome? {
        guard run.lairRaid != nil else { return nil }
        switch id {
        case trapEventId:
            guard let step = current(run), let t = trap(step.ref) else { return Encounters.Outcome(message: "The room is empty.") }
            // The Frost Sprite and a Warding Bell find traps, as in any dungeon.
            if run.spirit == "frost-sprite" {
                run.lairRaid?.trapsDisarmed += 1
                note(&run, Beat(.trapSprite, n: t.name, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
                return Encounters.Outcome(message: "❄️ Frost Sprite senses the \(t.name) and you step around it.")
            }
            if run.wardingBell > 0 {
                run.wardingBell -= 1
                run.lairRaid?.trapsDisarmed += 1
                note(&run, Beat(.trapBell, n: t.name, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
                return Encounters.Outcome(message: "🔔 The Warding Bell rings sharply. You find the \(t.name) and step around it.")
            }
            if choice == 0 {
                if dice.chance(disarmChance(run)) {
                    run.lairRaid?.trapsDisarmed += 1
                    note(&run, Beat(.trapDisarmed, n: t.name, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
                    return Encounters.Outcome(message: "You search slowly and find it: \(t.icon) \(t.name). You disarm it.")
                }
                return spring(t, &run, prefix: "You search, but miss it.")
            }
            if dice.chance(0.30) {
                note(&run, Beat(.trapRushed, n: t.name, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
                return Encounters.Outcome(message: "You sprint through. Something clicks behind you, too late. You made it.")
            }
            return spring(t, &run, prefix: "You rush in.")
        case puzzleEventId:
            guard let q = run.lairRaid?.question else { return Encounters.Outcome(message: "") }
            run.lairRaid?.question = nil
            let step = current(run)
            let pname = step.flatMap { puzzle($0.ref)?.name } ?? "puzzle"
            if choice == q.correct {
                note(&run, Beat(.puzzleRight, n: pname, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
                return Encounters.Outcome(message: "Correct. Something heavy unlocks deep in the Lair. The way to the vault is clear.")
            }
            run.lairRaid?.jammed = true
            defer { note(&run, Beat(.puzzleWrong, n: pname, hp: run.hp, mx: run.maxHp, r: roomNumber(run))) }
            let right = q.answers.indices.contains(q.correct) ? q.answers[q.correct] : ""
            var msg = "Wrong. The answer was \(right). Deep in the Lair, the vault's lock jams: you'll only get half as much."
            if step?.ref == "rune-lock" {
                run.lairRaid?.alarm = true
                msg += " An alarm rings: the next monster is ready for you."
            }
            if step?.ref == "lever-room" {
                run.hp = max(0, run.hp - 12)
                msg += " A trapdoor drops you onto stone: 12 damage. HP: \(run.hp) of \(run.maxHp)."
                return Encounters.Outcome(message: msg, playerDied: run.isDead)
            }
            return Encounters.Outcome(message: msg)
        default:
            return nil
        }
    }

    static func spring(_ t: TrapInfo, _ run: inout Run, prefix: String) -> Encounters.Outcome {
        run.lairRaid?.trapsSprung += 1
        run.hp = max(0, run.hp - t.damage)
        switch t.effect {
        case "poison" where Races.immune(run): break
        case "poison", "burn":
            run.poisonTurns = t.turns
            run.poisonDamage = t.effect == "burn" ? 6 : 6
        case "sp": run.sp = max(0, run.sp - 8)
        case "freeze": if run.armorEffect != "juggernaut" && !Races.immune(run) { run.frozen = true }
        case "alarm": run.lairRaid?.alarm = true
        default: break
        }
        note(&run, Beat(.trapSprung, n: t.name, v: t.damage, hp: run.hp, mx: run.maxHp, r: roomNumber(run)))
        return Encounters.Outcome(message: "\(prefix) Trap! \(t.icon) \(t.name): \(t.msg) HP: \(run.hp) of \(run.maxHp).",
                                  playerDied: run.isDead)
    }

    // MARK: The vault

    /// Gold an hour: more defenses, more gold.
    public static func rate(_ p: Plan) -> Int {
        10 + p.count(.monster) + p.count(.trap) + 2 * p.count(.event) + 3 * p.count(.puzzle)
    }

    public static func cap(_ p: Plan) -> Int { Int(Double(rate(p)) * capHours) }

    /// What's in the vault now: what was there, plus what it earned since (up to the cap).
    public static func vault(stored: Int, since: Double, now: Double, plan: Plan) -> Int {
        // Clamped: a Lair's numbers come from the network, and a broken time
        // or a giant stored amount must not overflow the sum.
        let stored = min(max(0, stored), maxVault)
        let gap = now - since
        let hours = gap.isFinite ? min(max(0, gap) / 3600, capHours) : 0
        let earned = Int((Double(rate(plan)) * hours).rounded(.down))
        return min(max(cap(plan), stored), stored + earned)
    }

    /// The most gold a vault can hold, whatever the network says.
    static let maxVault = 10_000_000

    // MARK: Your Lair (saved on this device, "dd_lair")

    public struct Report: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var raider: String
        /// True when the raider reached the vault.
        public var won: Bool
        /// Gold they took, or the entry fee they left behind.
        public var gold: Int
        public var at: Double
        /// What stopped them, or how far they got.
        public var note: String
        /// 12.7: the raid, room by room, for its story (nil from a game that doesn't keep one).
        public var log: [Beat]? = nil

        public init(id: String, raider: String, won: Bool, gold: Int, at: Double, note: String, log: [Beat]? = nil) {
            self.id = id; self.raider = raider; self.won = won; self.gold = gold; self.at = at; self.note = note; self.log = log
        }

        public var line: String {
            won ? "\(raider) broke into your vault and stole \(gold) gold. \(note)"
                : "\(raider) raided your Lair and fell. \(note) Their \(gold) gold entry fee is in your vault."
        }
    }

    public struct Save: Codable, Equatable, Sendable {
        /// The Lair's id online.
        public var id: String
        public var plan: Plan?
        public var stored = 0
        public var since: Double = 0
        public var shieldUntil: Double = 0
        public var reports: [Report] = []
        public var collected = 0
        public var defended = 0
        public var robbed = 0
        public var raidsWon = 0
        public var raidsLost = 0
        public var goldStolen = 0

        public init(id: String) { self.id = id }
    }

    public static let key = "dd_lair"

    public static func load(_ store: GameStore) -> Save {
        if let s = store.getItem(key), let d = s.data(using: .utf8), let v = try? JSONDecoder().decode(Save.self, from: d) { return v }
        return Save(id: "lair_" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12)))
    }

    public static func save(_ v: Save, _ store: GameStore) {
        if let d = try? JSONEncoder().encode(v), let s = String(data: d, encoding: .utf8) { store.setItem(key, s) }
    }

    /// The gold in your vault now.
    public static func vault(_ s: Save, now: Double) -> Int {
        guard let p = s.plan else { return 0 }
        return vault(stored: s.stored, since: s.since, now: now, plan: p)
    }

    /// Saves a new plan; the vault keeps what it had.
    public static func setPlan(_ p: Plan, _ s: inout Save, now: Double) {
        let had = s.plan == nil ? 0 : vault(s, now: now)
        s.plan = p
        s.stored = had
        s.since = now
    }

    /// Moves the vault's gold into your wallet.
    @discardableResult
    public static func collect(_ s: inout Save, now: Double, wallet: Wallet) -> Int {
        let g = vault(s, now: now)
        guard g > 0 else { return 0 }
        wallet.addGold(g)
        s.stored = 0
        s.since = now
        s.collected += g
        return g
    }

    /// Raids reported since you last looked: thefts come out of the vault
    /// (never below empty), fallen raiders' fees go in, and a theft raises
    /// the shield. Returns the new reports, newest first.
    @discardableResult
    public static func receive(_ incoming: [Report], _ s: inout Save, now: Double) -> [Report] {
        let seen = Set(s.reports.map(\.id))
        let fresh = incoming.filter { !seen.contains($0.id) }.sorted { $0.at < $1.at }
        guard !fresh.isEmpty else { return [] }
        var v = vault(s, now: now)
        for r in fresh {
            if r.won {
                let taken = min(v, max(0, r.gold))
                v -= taken
                s.robbed += 1
                s.shieldUntil = max(s.shieldUntil, r.at + shieldHours * 3600)
            } else {
                v += max(0, min(r.gold, entryFee))
                s.defended += 1
            }
        }
        s.stored = v
        s.since = now
        s.reports = Array((fresh.reversed() + s.reports).prefix(30))
        return fresh.reversed()
    }

    public static func shielded(_ s: Save, now: Double) -> Bool { s.shieldUntil > now }

    // MARK: Finding a Lair to raid

    /// A Lair as others see it online.
    public struct Listing: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var owner: String
        public var level: Int
        public var plan: Plan
        public var stored: Int
        public var since: Double
        public var shieldUntil: Double

        public init(id: String, owner: String, level: Int, plan: Plan, stored: Int, since: Double, shieldUntil: Double) {
            self.id = id; self.owner = owner; self.level = level; self.plan = plan
            self.stored = stored; self.since = since; self.shieldUntil = shieldUntil
        }

        public func vault(now: Double) -> Int { Lair.vault(stored: stored, since: since, now: now, plan: plan) }

        public func summary(now: Double) -> String {
            "\(plan.name), \(owner)'s Lair. Level \(level). About \(vault(now: now)) gold in the vault. \(plan.summary)"
        }
    }

    /// Lairs you can raid: not yours, not shielded, near your level (any
    /// level if none are near), richest first.
    public static func targets(_ all: [Listing], mine: String, level: Int, now: Double) -> [Listing] {
        let open = all.filter { $0.id != mine && $0.shieldUntil <= now && problem($0.plan) == nil }
        // Overflow-safe: a level read off the network can be anything.
        let near = open.filter {
            let gap = $0.level.subtractingReportingOverflow(level)
            return !gap.overflow && gap.partialValue.magnitude <= UInt(levelRange)
        }
        return (near.isEmpty ? open : near).sorted { $0.vault(now: now) > $1.vault(now: now) }
    }

    /// The raid on a listing.
    public static func raid(on l: Listing, now: Double) -> Raid {
        Raid(lairId: l.id, lairName: l.plan.name, owner: l.owner, theme: l.plan.theme, steps: l.plan.steps, vault: l.vault(now: now))
    }

    /// What the owner hears about a raid.
    public static func report(_ raid: Raid, raider: String, won: Bool, killedBy: String?, id: String, now: Double) -> Report {
        let got = "\(raid.monstersBeaten) monster\(raid.monstersBeaten == 1 ? "" : "s") beaten, \(raid.trapsDisarmed) trap\(raid.trapsDisarmed == 1 ? "" : "s") disarmed."
        let note = won ? got : "Stopped by \(killedBy ?? "your Lair") after \(max(0, raid.index - 1)) of \(raid.steps.count) rooms."
        var log = raid.log ?? []
        if log.count < logLimit {
            log.append(won ? Beat(.vault, v: raid.loot, r: raid.steps.count + 1, b: raid.jammed)
                           : Beat(.fell, n: killedBy, hp: 0, r: max(1, raid.index)))
        }
        return Report(id: id, raider: raider, won: won, gold: won ? raid.loot : entryFee, at: now, note: note, log: log)
    }
}

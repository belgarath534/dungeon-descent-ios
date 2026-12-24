import Foundation

/// 12.4: the Character menu. Players asked to undo a character: put their
/// level points back, change the difficulty, and mix a second class's skills
/// into the first's. Nothing here touches a run in progress: a character with
/// a saved run has to finish or leave it first.
public enum CharacterTuning {
    public struct Outcome: Equatable, Sendable {
        public let ok: Bool
        public let message: String
        public init(ok: Bool, message: String) { self.ok = ok; self.message = message }
    }

    /// A character with a run saved in the middle can't be changed.
    public static func hasSavedRun(_ ch: PlayerCharacter) -> Bool {
        guard let v = ch.extra["midRunSave"] else { return false }
        if case .null = v { return false }
        return true
    }

    static let busy = "Finish or leave your current run first. Stats, difficulty and class can only change between runs."

    // MARK: Level points

    /// Points the character has spent on stats and still has on them.
    public static func spentPoints(_ ch: PlayerCharacter) -> Int {
        Progression.savedSpend(ch).values.reduce(0, +)
    }

    /// Takes every spent level point back off the stats. The next run that
    /// carries the character's level (Legacy, Continue Journey) hands them
    /// all back to spend again, so nothing is lost.
    public static func resetStats(_ ch: inout PlayerCharacter) -> Outcome {
        if hasSavedRun(ch) { return Outcome(ok: false, message: busy) }
        let n = spentPoints(ch)
        guard n > 0 else { return Outcome(ok: false, message: "\(ch.name) has no level points spent. Nothing to reset.") }
        ch.extra["lpSpent"] = nil
        return Outcome(ok: true, message: "\(n) level point\(n == 1 ? "" : "s") taken off \(ch.name)'s stats. You can spend \(n == 1 ? "it" : "them") again at the start of your next run.")
    }

    // MARK: Level and skills (12.5, jared: "let us reset our level back to
    // one or let us reset our skills and choose new ones")

    /// The skills a Legacy hero brings into each run.
    public static func savedSkills(_ ch: PlayerCharacter) -> [String] {
        guard case .array(let a)? = ch.extra["persistSkills"] else { return [] }
        return a.compactMap { if case .string(let s) = $0 { return s }; return nil }
    }

    static let notLegacy = "Only Legacy heroes keep their level and skills between runs. Every other run starts at level 1 with fresh skills anyway."

    /// Back to level 1, like a prestige but with no star and no reward: for a
    /// hero with every star, or one who wants to start over. Stars, gold and
    /// items stay. The Dungeon Tier goes back to 1 too, so a level-1 hero
    /// doesn't meet tier 10 monsters.
    public static func resetLevel(_ ch: inout PlayerCharacter) -> Outcome {
        if hasSavedRun(ch) { return Outcome(ok: false, message: busy) }
        guard Legacy.isLegacy(ch) else { return Outcome(ok: false, message: notLegacy) }
        let level = ch.persistLevel ?? 1
        guard level > 1 else { return Outcome(ok: false, message: "\(ch.name) is already level 1.") }
        ch.persistLevel = 1
        ch.extra["persistXp"] = .number(0)
        ch.extra["persistSkills"] = .array([])
        ch.extra["skillRepicks"] = nil
        ch.extra["classLevels"] = nil
        ch.extra["lpSpent"] = nil
        ch.extra["carryLevel"] = nil
        ch.extra["carryXp"] = nil
        ch.floor = 0
        if ch.dungeonTier != nil { ch.dungeonTier = 1 }
        return Outcome(ok: true, message: "\(ch.name) goes from level \(level) back to level 1, with new skills to learn along the way. Stars, gold and items stay. The Dungeon Tier is back to 1.")
    }

    /// Forgets every learned skill but the class's first one. At the start
    /// of the next run, the hero chooses that many skills again, from every
    /// class they have (a second class added later gets its chance). The
    /// level stays.
    public static func resetSkills(_ ch: inout PlayerCharacter) -> Outcome {
        if hasSavedRun(ch) { return Outcome(ok: false, message: busy) }
        guard Legacy.isLegacy(ch) else { return Outcome(ok: false, message: notLegacy) }
        let skills = savedSkills(ch)
        var owed = 0
        if case .number(let n)? = ch.extra["skillRepicks"] { owed = Int(n) }
        let n = max(0, skills.count - 1) + owed
        guard n > 0 else { return Outcome(ok: false, message: "\(ch.name) has no learned skills to reset.") }
        ch.extra["persistSkills"] = .array([])
        ch.extra["skillRepicks"] = .number(Double(n))
        let classes = [ch.cls] + (secondClass(ch).map { [$0] } ?? [])
        return Outcome(ok: true, message: "\(ch.name) forgets \(n) skill\(n == 1 ? "" : "s"). At the start of your next run you'll choose \(n == 1 ? "it" : "them") again, one at a time, from the \(classes.map(Multiclass.name).joined(separator: " and ")) skills.")
    }

    // MARK: Difficulty

    /// The difficulties a character can be moved between (Endless is a mode).
    public static let difficulties: [GameData.Difficulty] = [.wanderer, .ironblood, .condemned, .forsaken, .nightmare, .insane, .impossible]

    /// 12.8 (The Big Guy): what each difficulty means, said when you change
    /// it in the Character menu (the same words as character creation).
    public static func describe(_ d: GameData.Difficulty) -> String {
        switch d {
        case .wanderer: return "3 lives, normal enemy damage. Recommended for new players."
        case .ironblood: return "1 life, 10 percent more enemy damage."
        case .condemned: return "1 life, 25 percent more enemy damage."
        case .forsaken: return "1 life, 50 percent more enemy damage. Most never return."
        case .nightmare: return "1 life, 75 percent more damage, and enemies found nowhere else in the game."
        case .insane: return "A sanity bar drains as you descend; at zero the dungeon ends. New enemies and a corrupted screen. Not recommended."
        case .impossible: return "One life, no revives. Enemies have 120 percent more health and hit 2.2 times as hard. No potions in a fight, and potions heal half. No merchant on floors 4 to 6. Double gold and experience."
        default: return ""
        }
    }

    public static func setDifficulty(_ ch: inout PlayerCharacter, _ d: GameData.Difficulty) -> Outcome {
        if hasSavedRun(ch) { return Outcome(ok: false, message: busy) }
        guard difficulties.contains(d) else { return Outcome(ok: false, message: "\(d.rawValue) is a mode, not a difficulty.") }
        guard ch.difficulty != d.rawValue else { return Outcome(ok: false, message: "\(ch.name) is already on \(d.rawValue).") }
        guard ch.difficultyLevel != .endless else { return Outcome(ok: false, message: "\(ch.name) is an Endless character. Make a new character for another difficulty.") }
        ch.difficulty = d.rawValue
        let lives = d.lives
        return Outcome(ok: true, message: "\(ch.name) now plays on \(d.rawValue): \(lives) \(lives == 1 ? "life" : "lives").")
    }

    // MARK: A second class

    public static func secondClass(_ ch: PlayerCharacter) -> String? {
        guard case .string(let s)? = ch.extra["secondClass"], !s.isEmpty, s != ch.cls else { return nil }
        return s
    }

    /// The classes a character can add (any other class with skills).
    public static func classChoices(for ch: PlayerCharacter) -> [String] {
        GameContent.shared.classSkills.keys.filter { $0 != ch.cls && !(GameContent.shared.classSkills[$0] ?? []).isEmpty }.sorted()
    }

    /// nil takes the second class away.
    public static func setSecondClass(_ ch: inout PlayerCharacter, _ cls: String?) -> Outcome {
        if hasSavedRun(ch) { return Outcome(ok: false, message: busy) }
        guard let cls else {
            guard secondClass(ch) != nil else { return Outcome(ok: false, message: "\(ch.name) has no second class.") }
            ch.extra["secondClass"] = nil
            ch.extra["classLevels"] = nil
            return Outcome(ok: true, message: "\(ch.name) goes back to the \(ch.cls) skills alone.")
        }
        guard classChoices(for: ch).contains(cls) else { return Outcome(ok: false, message: "\(cls) can't be added to \(ch.name).") }
        ch.extra["secondClass"] = .string(cls)
        // A new second class starts at level 0.
        ch.extra["classLevels"] = nil
        let main = Multiclass.name(ch.cls), other = Multiclass.name(cls)
        return Outcome(ok: true, message: "\(ch.name) is now a \(main) and \(other). From the next run, each level-up after level \(Multiclass.mainOnly(cap: ch.levelCap)) asks which class takes it. \(other) rare skills come at \(other) level \(Multiclass.rareAt), legendary at \(Multiclass.legendaryAt), its trait at level \(Multiclass.traitAt) and its path at level \(Multiclass.pathAt).")
    }
}

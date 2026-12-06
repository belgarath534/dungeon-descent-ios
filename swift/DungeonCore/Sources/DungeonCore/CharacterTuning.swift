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

    // MARK: Difficulty

    /// The difficulties a character can be moved between (Endless is a mode).
    public static let difficulties: [GameData.Difficulty] = [.wanderer, .ironblood, .condemned, .forsaken, .nightmare, .insane, .impossible]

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
        return Outcome(ok: true, message: "\(ch.name) is now a \(main) and \(other). From the next run, each level-up after level \(Multiclass.mainOnlyLevels) asks which class takes it. \(other) rare skills come at \(other) level \(Multiclass.rareAt), legendary at \(Multiclass.legendaryAt), its trait at level \(Multiclass.traitAt) and its path at level \(Multiclass.pathAt).")
    }
}

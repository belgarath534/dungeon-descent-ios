import Foundation

/// 12.5: MULTICLASS, the D&D way.
///
/// 12.4's Character menu mixed a second class's skills into the first's. Now
/// each class has its own level, and a multiclass hero chooses which class
/// takes each new level:
///
/// - The first 10 levels always go to the main class (3 for a hero whose
///   level stops at 10, so the second class has room to grow). After that,
///   each level-up asks: "Warrior or Rogue?"
/// - The skills offered at a level-up come from the class that took the
///   level. A class's rare skills need that class at level 4, its legendary
///   ones level 9. (A single-class hero is never held back: this only
///   applies to multiclass heroes, whose levels are split.)
/// - The second class's trait wakes at its level 3.
/// - Each class picks its path (subclass) at its own level 5.
///
/// The class levels travel with the character like the level does (Legacy
/// Mode, Continue Journey). A 12.4 second class keeps its learned skills;
/// its levels start at 0.
public enum Multiclass {
    /// Levels that always go to the main class (Legacy heroes, up to level 50).
    public static let mainOnlyLevels = 10
    /// The same for heroes whose level stops at 10.
    public static let shortMainOnlyLevels = 3

    /// Levels that always go to the main class for a hero with this level cap.
    public static func mainOnly(cap: Int) -> Int { cap > 10 ? mainOnlyLevels : shortMainOnlyLevels }
    public static let rareAt = 4
    public static let legendaryAt = 9
    public static let traitAt = 3
    public static let pathAt = 5

    /// "BloodKnight" → "Blood Knight", for reading aloud.
    public static func name(_ cls: String) -> String {
        var out = ""
        for (i, ch) in cls.enumerated() {
            if i > 0 && ch.isUppercase { out.append(" ") }
            out.append(ch)
        }
        return out
    }

    public static func isMulticlass(_ run: Run) -> Bool { run.secondClass != nil && run.classLevels != nil }

    /// A class's own level. A single-class hero's class is the hero's level.
    public static func level(_ run: Run, _ cls: String) -> Int {
        guard let levels = run.classLevels else { return cls == run.cls ? run.level : 0 }
        return levels[cls] ?? 0
    }

    /// Levels gained that no class has taken yet.
    public static func owed(_ run: Run) -> Int {
        guard let levels = run.classLevels else { return 0 }
        return max(0, run.level - levels.values.reduce(0, +))
    }

    /// Waiting for the player to choose which class takes a level.
    public static func choosing(_ run: Run) -> Bool { isMulticlass(run) && owed(run) > 0 }

    /// The two classes, main first.
    public static func classes(_ run: Run) -> [String] { [run.cls] + (run.secondClass.map { [$0] } ?? []) }

    /// "Warrior 12, Rogue 5".
    public static func summary(_ run: Run) -> String {
        classes(run).map { "\(name($0)) \(level(run, $0))" }.joined(separator: ", ")
    }

    // MARK: Starting a run

    /// Sets up the class levels at the start of a run. Saved ones are used
    /// when they add up to the run's level; otherwise every level so far is
    /// the main class's.
    public static func start(_ run: inout Run, _ ch: PlayerCharacter) {
        guard let second = run.secondClass else { run.classLevels = nil; return }
        if case .object(let saved)? = ch.extra["classLevels"] {
            var levels: [String: Int] = [:]
            for c in [run.cls, second] {
                if case .number(let n)? = saved[c] { levels[c] = max(0, Int(n)) }
            }
            if levels.values.reduce(0, +) == run.level, (levels[run.cls] ?? 0) >= min(run.level, mainOnly(cap: run.levelCap)) {
                run.classLevels = [run.cls: levels[run.cls] ?? 0, second: levels[second] ?? 0]
                return
            }
        }
        run.classLevels = [run.cls: run.level, second: 0]
    }

    /// Saves the class levels on the character (with its level).
    public static func keep(_ ch: inout PlayerCharacter, run: Run) {
        guard let levels = run.classLevels else { ch.extra["classLevels"] = nil; return }
        ch.extra["classLevels"] = .object(levels.mapValues { .number(Double($0)) })
    }

    // MARK: Levelling up

    /// The first levels (mainOnly) go to the main class by themselves. Returns true when
    /// the player must now choose a class for the next level.
    @discardableResult
    public static func autoAssign(_ run: inout Run) -> Bool {
        guard isMulticlass(run), var levels = run.classLevels else { return false }
        while owed(run) > 0 {
            let next = levels.values.reduce(0, +) + 1
            guard next <= mainOnly(cap: run.levelCap) else { break }
            levels[run.cls, default: 0] += 1
            run.classLevels = levels
            run.levelClass = run.cls
        }
        return owed(run) > 0
    }

    /// The player chose a class for the next level. When every level is
    /// taken, the skills on offer come from that class.
    @discardableResult
    public static func take(_ run: inout Run, _ cls: String, dice: inout some Dice) -> String? {
        guard choosing(run), classes(run).contains(cls), var levels = run.classLevels else { return nil }
        levels[cls, default: 0] += 1
        run.classLevels = levels
        run.levelClass = cls
        let lv = levels[cls] ?? 0
        var line = "\(name(cls)) is now level \(lv)."
        if cls == run.secondClass && lv == traitAt, let t = ClassTraits.trait(cls) {
            line += " Its trait wakes: \(t.name). \(t.desc)"
        }
        if lv == pathAt && Subclasses.pendingClass(run) == cls {
            line += " Choose a \(name(cls)) path."
        }
        if lv == rareAt { line += " Its rare skills can now be learned." }
        if lv == legendaryAt { line += " Its legendary skills can now be learned." }
        if owed(run) == 0 && run.skillChoices.isEmpty { Skills.offer(&run, dice: &dice) }
        return line
    }

    /// For Skills.offer: may this skill be offered now? (Single-class heroes:
    /// always.)
    static func offerable(_ run: Run, _ effect: String, tier: String?) -> Bool {
        guard isMulticlass(run) else { return true }
        func open(_ lv: Int) -> Bool { tier == "rare" ? lv >= rareAt : tier == "legendary" ? lv >= legendaryAt : true }
        // Choosing forgotten skills again: either class's, at its own level.
        if (run.skillRepicks ?? 0) > 0 {
            return classes(run).contains { c in
                Skills.all(for: c).contains { $0.effect == effect } && open(level(run, c))
            }
        }
        let cls = run.levelClass ?? run.cls
        guard Skills.all(for: cls).contains(where: { $0.effect == effect }) else { return false }
        let lv = level(run, cls)
        switch tier {
        case "rare": return lv >= rareAt
        case "legendary": return lv >= legendaryAt
        default: return true
        }
    }
}

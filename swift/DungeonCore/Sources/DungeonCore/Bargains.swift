import Foundation

/// 12.4: two rare rooms where power costs something, for the rest of the run.
///
/// - The Fairy's Bargain: trade strength for life, or life for strength.
/// - The Relic Altar: three relics, each giving one thing and taking another.
public enum Bargains {
    public static let fairyId = "fairy-bargain"
    public static let altarId = "relic-altar"

    static let events: [Encounters.Event] = [
        Encounters.Event(
            id: fairyId, title: "🧚 The Fairy's Bargain",
            text: "A fairy no bigger than a lantern hangs in the air, laughing at you. \"I can give you what you're missing,\" she says. \"I only take what you can spare.\"",
            choices: ["Trade strength for life: plus 25 max HP, minus 2 attack",
                      "Trade life for strength: plus 3 attack, minus 15 max HP",
                      "Trade armor for sharpness: plus 3 attack, minus 2 defense",
                      "Send her away"], weight: 1, dungeons: nil),
        Encounters.Event(
            id: altarId, title: "🗿 The Relic Altar",
            text: "Three relics rest on a stone altar, each worn smooth by the hands that took it. Each gives something, and each takes something back. They are yours for the rest of this run.",
            choices: ["Stoneheart Idol: plus 4 defense, minus 10 max HP",
                      "Titan's Heart: plus 30 max HP, minus 1 attack",
                      "Wolfclaw Charm: plus 3 attack, minus 2 defense",
                      "Leave the relics"], weight: 1, dungeons: nil),
    ]

    /// Keeps a stat from dropping below what a character can live with.
    static func adjust(_ run: inout Run, hp: Int = 0, atk: Int = 0, def: Int = 0) {
        if hp != 0 {
            run.maxHp = max(30, run.maxHp + hp)
            run.hp = hp > 0 ? min(run.maxHp, run.hp + hp) : min(run.hp, run.maxHp)
            run.hp = max(1, run.hp)
        }
        if atk != 0 { run.atkBonus = max(0, run.atkBonus + atk) }
        if def != 0 { run.defBonus = max(-3, run.defBonus + def) }
    }

    static func choose(_ id: String, _ choice: Int, _ run: inout Run) -> Encounters.Outcome? {
        typealias Outcome = Encounters.Outcome
        switch (id, choice) {
        case (fairyId, 0):
            adjust(&run, hp: 25, atk: -2)
            return Outcome(message: "The fairy kisses the air and your arms feel lighter, your chest fuller. Plus 25 max HP, minus 2 attack, for the rest of this run.")
        case (fairyId, 1):
            adjust(&run, hp: -15, atk: 3)
            return Outcome(message: "She pinches something out of you, and your fists burn. Plus 3 attack, minus 15 max HP, for the rest of this run.")
        case (fairyId, 2):
            adjust(&run, atk: 3, def: -2)
            return Outcome(message: "She taps your armor and it goes thin, and your blade goes keen. Plus 3 attack, minus 2 defense, for the rest of this run.")
        case (fairyId, _):
            return Outcome(message: "You wave her away. She sticks out her tongue and is gone.")
        case (altarId, 0):
            adjust(&run, hp: -10, def: 4)
            return Outcome(message: "🗿 You take the Stoneheart Idol. It is heavy, and cold, and you feel harder to hurt. Plus 4 defense, minus 10 max HP, for the rest of this run.")
        case (altarId, 1):
            adjust(&run, hp: 30, atk: -1)
            return Outcome(message: "❤️ You take the Titan's Heart. It beats once in your hand. Plus 30 max HP, minus 1 attack, for the rest of this run.")
        case (altarId, 2):
            adjust(&run, atk: 3, def: -2)
            return Outcome(message: "🐺 You take the Wolfclaw Charm. You feel quick and careless. Plus 3 attack, minus 2 defense, for the rest of this run.")
        case (altarId, _):
            return Outcome(message: "You leave the relics where they lie. The altar does not mind.")
        default:
            return nil
        }
    }
}

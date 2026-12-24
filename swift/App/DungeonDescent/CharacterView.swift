import SwiftUI
import DungeonCore

/// 12.4: the Character menu. Put a character's level points back, change its
/// difficulty, and mix a second class's skills into its own. Nothing here
/// works on a character with a run saved in the middle.
@MainActor
final class CharacterModel: ObservableObject {
    let game: GameModel
    @Published var index: Int?
    @Published var message = ""

    init(game: GameModel) {
        self.game = game
        if game.characters.count == 1 { index = 0 }
    }

    var character: PlayerCharacter? {
        guard let i = index, game.characters.indices.contains(i) else { return nil }
        return game.characters[i]
    }

    private func apply(_ change: (inout PlayerCharacter) -> CharacterTuning.Outcome) {
        guard let i = index, game.characters.indices.contains(i) else { return }
        var out = CharacterTuning.Outcome(ok: false, message: "")
        game.updateCharacter(i) { out = change(&$0) }
        message = out.message
        Sound.sfx(out.ok ? "sfx-confirm" : "sfx-select")
        Feedback.announce(out.message)
    }

    func resetStats() { apply { CharacterTuning.resetStats(&$0) } }
    func setDifficulty(_ d: GameData.Difficulty) { apply { CharacterTuning.setDifficulty(&$0, d) } }
    func setSecondClass(_ cls: String?) { apply { CharacterTuning.setSecondClass(&$0, cls) } }

    /// 12.5: a reset that can't be undone asks to be pressed a second time.
    @Published var armed: String?

    private func confirm(_ what: String, _ ask: String, _ change: (inout PlayerCharacter) -> CharacterTuning.Outcome) {
        guard armed == what else {
            armed = what
            message = ask
            Sound.sfx("sfx-select")
            Feedback.announce(ask)
            return
        }
        armed = nil
        apply(change)
    }

    func resetLevel() {
        confirm("level", "Back to level 1, with no prestige star? Press Reset my level again to confirm.") { CharacterTuning.resetLevel(&$0) }
    }

    func resetSkills() {
        confirm("skills", "Forget your learned skills and choose them again next run? Press Reset my skills again to confirm.") { CharacterTuning.resetSkills(&$0) }
    }
}

@MainActor
struct CharacterView: View {
    @EnvironmentObject var game: GameModel
    @EnvironmentObject var router: Router
    @State private var model: CharacterModel?

    var body: some View {
        ZStack {
            WebBackground()
            if let model { CharacterScreen(model: model) { router.goTo(.menu) } }
        }
        .onAppear {
            if model == nil { model = CharacterModel(game: game) }
            Feedback.announce("Character. Put your level points back, change your difficulty, or add a second class.")
        }
    }
}

@MainActor
private struct CharacterScreen: View {
    @ObservedObject var model: CharacterModel
    let close: () -> Void

    var body: some View {
        DungeonDialog(dim: 0.97, maxWidth: 560) {
            Button("← Back to Menu", action: close)
                .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888))
                .padding(.vertical, 6).padding(.horizontal, 10).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                .accessibilityLabel("Close the Character menu and return to the main menu")
                .padding(.bottom, 12)
            Text("🧙 Character").font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
            Text("Not happy with how a character turned out? Put its level points back, change its difficulty, or give it a second class.")
                .font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textSecondary).padding(.bottom, 8)

            if let ch = model.character {
                detail(ch)
            } else {
                list
            }
            if !model.message.isEmpty {
                Text(model.message).font(Theme.cinzel(10.9)).foregroundStyle(Color(hex: 0xc0a0ff))
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 12)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    // MARK: Choose a character

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose a character").font(Theme.cinzel(12.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            if model.game.characters.isEmpty {
                Text("You have no characters yet. Make one from Play, then come back.").font(Theme.crimson(13)).foregroundStyle(Theme.textDim)
            }
            ForEach(Array(model.game.characters.enumerated()), id: \.offset) { i, ch in
                Button {
                    model.index = i; model.message = ""; model.armed = nil
                    Sound.sfx("sfx-select")
                    Feedback.announce("\(ch.name), \(ch.race) \(ch.cls), \(ch.difficulty).")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ch.name) — \(ch.race) \(ch.cls)" as String).font(Theme.cinzel(12)).foregroundStyle(Theme.gold)
                        Text("Level \(ch.persistLevel ?? 1) · \(ch.difficulty)" + (CharacterTuning.hasSavedRun(ch) ? " · run in progress" : ""))
                            .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
                }
                .accessibilityLabel("\(ch.name), \(ch.race) \(ch.cls), level \(ch.persistLevel ?? 1), \(ch.difficulty)." + (CharacterTuning.hasSavedRun(ch) ? " Run in progress." : ""))
            }
        }
    }

    /// " Now Warrior 12, Assassin 3." from the saved class levels.
    static func classLevelLine(_ ch: PlayerCharacter, _ second: String) -> String {
        guard case .object(let o)? = ch.extra["classLevels"] else { return "" }
        func lv(_ c: String) -> Int {
            if case .number(let n)? = o[c] { return Int(n) }
            return 0
        }
        return " Now \(Multiclass.name(ch.cls)) \(lv(ch.cls)), \(Multiclass.name(second)) \(lv(second))."
    }

    // MARK: One character

    private func detail(_ ch: PlayerCharacter) -> some View {
        let busy = CharacterTuning.hasSavedRun(ch)
        let spent = Progression.savedSpend(ch)
        let n = CharacterTuning.spentPoints(ch)
        let second = CharacterTuning.secondClass(ch)
        return VStack(alignment: .leading, spacing: 10) {
            if model.game.characters.count > 1 {
                Button("← All characters") { model.index = nil; model.message = ""; model.armed = nil }
                    .buttonStyle(SmallGhostStyle(color: Color(hex: 0x888888)))
                    .accessibilityLabel("Back to all your characters")
            }
            Text("\(ch.name) — \(ch.race) \(ch.cls)" + (second.map { " + \($0)" } ?? "")).font(Theme.cinzel(14, weight: .semibold))
                .foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
            Text("Level \(ch.persistLevel ?? 1) · \(ch.difficulty)").font(Theme.cinzel(10.9)).foregroundStyle(Theme.goldDim)
            if busy {
                Text("\(ch.name) has a run in progress. Finish it, or leave it from the dungeon menu, before changing anything here.")
                    .font(Theme.crimson(13)).foregroundStyle(Color(hex: 0xcc8866)).accessibilityAddTraits(.isStaticText)
            }

            // Level points
            Text("Level points").font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            let summary = Progression.Stat.allCases.compactMap { s in spent[s].map { "\(s.label) \($0)" } }.joined(separator: ", ")
            Text(n == 0 ? "No level points spent." : "\(n) spent: \(summary).").font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
            Button("↺ Reset my stats") { model.resetStats() }
                .buttonStyle(SmallGoldStyle()).disabled(busy || n == 0)
                .accessibilityLabel(n == 0 ? "Reset stats. Nothing to reset." : "Reset stats. Take back the \(n) level points you spent so you can spend them again.")

            // 12.5: Level and skills (Legacy heroes keep them between runs)
            if Legacy.isLegacy(ch) {
                let level = ch.persistLevel ?? 1
                let known = CharacterTuning.savedSkills(ch).count
                Text("Level and skills").font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
                Text("Start over without a prestige: go back to level 1 (no star, no reward; stars, gold and items stay), or forget your skills and choose them again at the start of your next run, from every class you have.")
                    .font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
                Button(model.armed == "level" ? "↺ Reset my level (press again to confirm)" : "↺ Reset my level") { model.resetLevel() }
                    .buttonStyle(SmallGoldStyle()).disabled(busy || level <= 1)
                    .accessibilityLabel(level <= 1 ? "Reset level. Already level 1."
                        : model.armed == "level" ? "Reset my level. Press again to confirm going back to level 1."
                        : "Reset my level. Go from level \(level) back to level 1, without a prestige star.")
                Button(model.armed == "skills" ? "↺ Reset my skills (press again to confirm)" : "↺ Reset my skills") { model.resetSkills() }
                    .buttonStyle(SmallGoldStyle()).disabled(busy || known <= 1)
                    .accessibilityLabel(known <= 1 ? "Reset skills. No learned skills to reset."
                        : model.armed == "skills" ? "Reset my skills. Press again to confirm."
                        : "Reset my skills. Forget \(known - 1) learned skills and choose them again next run.")
            }

            // Difficulty
            Text("Difficulty").font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            ForEach(CharacterTuning.difficulties, id: \.rawValue) { d in
                let here = ch.difficulty == d.rawValue
                Button { model.setDifficulty(d) } label: {
                    HStack {
                        Text(d.rawValue).font(Theme.cinzel(11.5)).foregroundStyle(here ? Theme.gold : Theme.textSecondary)
                        Spacer()
                        Text(here ? "current" : "\(d.lives) \(d.lives == 1 ? "life" : "lives")").font(Theme.cinzel(10)).foregroundStyle(Theme.goldDim)
                    }
                    .padding(10).background(Theme.bgPanel).overlay(Rectangle().stroke(here ? Theme.gold : Theme.borderDim))
                }
                .disabled(busy || here || ch.difficultyLevel == .endless)
                .accessibilityLabel("\(d.rawValue)." + (here ? " Current difficulty. " : " ") + CharacterTuning.describe(d))
                .accessibilityHint(here ? "" : "Switches to it.")
                // 12.8: what it means, on screen too.
                Text(CharacterTuning.describe(d)).font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
                    .accessibilityHidden(true)
            }

            // Second class
            Text("Second class").font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            Text(second.map { s -> String in
                "Multiclass: \(Multiclass.name(ch.cls)) and \(Multiclass.name(s)).\(Self.classLevelLine(ch, s)) After level \(Multiclass.mainOnly(cap: ch.levelCap)), each level-up asks which class takes it. A class's rare skills come at its level \(Multiclass.rareAt), legendary at \(Multiclass.legendaryAt); the second class's trait at its level \(Multiclass.traitAt), and each class's path at its own level \(Multiclass.pathAt)."
            } ?? "Multiclass, like in D&D: pick a second class. After level \(Multiclass.mainOnly(cap: ch.levelCap)), each level-up asks which class takes it, and that class's skills are offered.")
                .font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
            if second != nil {
                Button("✕ Remove the second class") { model.setSecondClass(nil) }
                    .buttonStyle(SmallGhostStyle(color: Color(hex: 0x996666))).disabled(busy)
                    .accessibilityLabel("Remove the second class and go back to \(ch.cls) skills only")
            }
            ForEach(CharacterTuning.classChoices(for: ch), id: \.self) { c in
                Button { model.setSecondClass(c) } label: {
                    HStack {
                        Text(c).font(Theme.cinzel(11.5)).foregroundStyle(second == c ? Theme.gold : Theme.textSecondary)
                        Spacer()
                        if second == c { Text("current").font(Theme.cinzel(10)).foregroundStyle(Theme.goldDim) }
                    }
                    .padding(10).background(Theme.bgPanel).overlay(Rectangle().stroke(second == c ? Theme.gold : Theme.borderDim))
                }
                .disabled(busy || second == c)
                .accessibilityLabel("\(Multiclass.name(c))." + (second == c ? " Current second class." : " Press to make it \(ch.name)'s second class. Its levels start at 0."))
            }
        }
    }
}

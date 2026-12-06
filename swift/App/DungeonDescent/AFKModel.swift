import SwiftUI
import DungeonCore

/// Runs Endless Descent. A fight happens every 15 seconds. While the app is
/// open, or in the background with music playing, the timer fights them as
/// they come and keeps the Live Activity current. When iOS has paused the
/// app, the fights it missed are fought the moment it's opened again, so the
/// run comes out where it would have been. The run is saved after every
/// fight, so closing the app doesn't lose it either.
@MainActor
final class AFKModel: ObservableObject {
    enum Phase { case setup, running, skills, summary, shop }

    @Published var phase: Phase = .setup
    @Published private(set) var run: AFKRun?
    @Published var picked = 0
    @Published private(set) var skillChoices: [Skill] = []
    @Published private(set) var skillsChosen: Set<String> = []
    /// What happened while the app wasn't looking, until the next fight.
    @Published private(set) var awayReport: String?
    @Published private(set) var shopMessage = ""

    /// False while the app is in the background: big moments then also alert
    /// on the Lock Screen.
    var inForeground = true

    private let game: GameModel
    private var timer: Timer?
    static let saveKey = "swift_afk_run"

    init(game: GameModel) {
        self.game = game
        if let r = Self.saved(game.store), r.running {
            run = r
            phase = .running
            startTimer()
        } else {
            AFKLiveActivity.endAll()
        }
    }

    static func saved(_ store: GameStore) -> AFKRun? {
        guard let s = store.getItem(saveKey), let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AFKRun.self, from: d)
    }

    /// A run is in progress (for the menu and the Live Activity's link).
    static func isRunning(_ store: GameStore) -> Bool { saved(store)?.running == true }

    var save: AFKSave { AFKSave.load(game.store) }

    private func persist() {
        guard let r = run, let d = try? JSONEncoder().encode(r), let s = String(data: d, encoding: .utf8) else { return }
        game.store.setItem(Self.saveKey, s)
        WatchBridge.shared.push()
    }

    // MARK: Running

    /// startAFKRun. Quiet when the Apple Watch starts it with the phone in a
    /// pocket: no music and nothing spoken on the phone.
    /// 12.4.1: the Spire's win screen sends you here to climb the Spire Beyond.
    static var beyondNext = false

    func begin(quiet: Bool = false, beyond: Bool = false) {
        guard game.characters.indices.contains(picked) else {
            Feedback.announce("Select a character first.")
            return
        }
        let ch = game.characters[picked]
        let inv = game.globalInventory
        var r = AFKRun(character: ch, index: picked, save: save, weapon: inv.equippedWeapon, armor: inv.equippedArmor, beyond: beyond)
        r.diceState = UInt64.random(in: 1...UInt64.max)
        // 12.4.2: the Mystery Coin Shop's Endless upgrades and today's Endless deals.
        CoinShop.applyEndless(game.store, to: &r)
        for line in DailyDeals.applyEndless(game.store, to: &r) { r.addLine(line) }
        run = r
        awayReport = nil
        phase = .running
        persist()
        game.saveNow()
        if !quiet {
            Sound.track("afk")
            Feedback.announce(beyond ? "The Spire Beyond. \(ch.name) climbs from floor \(r.floor). HP: \(r.hp). Auto-combat every \(Int(r.fightSeconds)) seconds."
                              : "Endless Descent started. \(ch.name). Floor 1. HP: \(r.hp). Auto-combat every \(Int(r.fightSeconds)) seconds.")
        }
        AFKLiveActivity.start(r)
        AFKLiveActivity.loadRivals(best: save.bestFloor, name: ch.name) { [weak self] in
            if let r = self?.run, r.running { AFKLiveActivity.update(r) }
        }
        startTimer()
    }

    /// Back on the AFK screen with a run going (or the app reopened).
    func resume() {
        guard let r = run, r.running else { return }
        Sound.track("afk")
        startTimer()
        if r.fightsDue(at: Date().timeIntervalSince1970) == 0 {
            Feedback.announce("\(r.beyond == true ? "The Spire Beyond" : "Endless Descent"). Floor \(r.floor). HP \(r.hp) of \(r.maxHp). \(r.points) points this run.")
        }
        catchUp()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.catchUp() }
        }
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// Seconds until the next fight, for the timer bar.
    var nextFightIn: Double {
        guard let r = run, r.running else { return 0 }
        return max(0, r.lastFightAt + r.fightSeconds - Date().timeIntervalSince1970)
    }

    /// Fights every fight that's due: one on a normal tick, many after time away.
    func catchUp() {
        guard var r = run, r.running else { return }
        let due = r.fightsDue(at: Date().timeIntervalSince1970)
        guard due > 0 else { return }
        let floor0 = r.floor
        let before = r.tally
        var rubies = 0, diamonds = 0
        var s = save
        var dice = SeededDice(seed: r.diceState ?? UInt64.random(in: 1...UInt64.max))
        var spoken: [String] = []
        var alert: String?
        var fought = 0
        for _ in 0..<min(due, 50_000) {
            let at = r.lastFightAt + r.fightSeconds
            let step = r.fight(dice: &dice, save: s, now: at)
            r.diceState = dice.state
            fought += 1
            rubies += step.rubies
            diamonds += step.diamonds
            spoken += step.spoken
            if let a = step.alert { alert = a }
            if let c = s.checkChallenge(&r) {
                spoken.append(c)
                alert = alert ?? "Daily challenge complete"
            }
            if !r.running { break }
        }
        s.save(game.store)
        // 12.4.1: Rubies and milestone-chest diamonds go to the wallet.
        if rubies > 0 { game.wallet.addRubies(rubies) }
        if diamonds > 0 { game.wallet.addDiamonds(diamonds) }
        run = r
        persist()
        // Battle Pass: each new floor of the descent.
        if r.floor > floor0 { game.pass(.endlessFloor, times: r.floor - floor0) }
        if fought == 1 {
            awayReport = nil
            if inForeground { Feedback.announce(spoken.joined(separator: " ")) }
        } else {
            let report = r.report(since: before, fights: fought)
                + (r.running ? "" : " " + (spoken.last ?? ""))
            awayReport = report
            if inForeground { Feedback.announce(report) }
        }
        if r.running {
            AFKLiveActivity.update(r, alert: inForeground ? nil : alert)
        } else {
            if !inForeground { AFKLiveActivity.update(r, alert: alert) }
            finish()
        }
    }

    /// The next fights, worked out now with the run's own dice: the Live
    /// Activity's plan while the app is closed. catchUp() rolls the same
    /// dice later, so the game comes out exactly where the Lock Screen was.
    func plannedFights(_ count: Int) -> [(run: AFKRun, alert: String?)] {
        guard var r = run, r.running else { return [] }
        if r.diceState == nil {
            r.diceState = UInt64.random(in: 1...UInt64.max)
            run = r
            persist()
        }
        var s = save
        var dice = SeededDice(seed: r.diceState!)
        var out: [(run: AFKRun, alert: String?)] = []
        for _ in 0..<count {
            let at = r.lastFightAt + r.fightSeconds
            let step = r.fight(dice: &dice, save: s, now: at)
            var alert = step.alert
            if let c = s.checkChallenge(&r, date: Date(timeIntervalSince1970: at)) { alert = alert ?? c }
            out.append((r, alert))
            if !r.running { break }
        }
        return out
    }

    /// 12.4.1: Aggressive, Balanced or Careful, any time in a run.
    func setStance(_ st: AFKRun.Stance) {
        guard var r = run else { return }
        let msg = r.setStance(st)
        run = r
        persist()
        Sound.sfx("sfx-select")
        Feedback.announce(msg)
    }

    /// afkUsePotion
    @discardableResult
    func usePotion() -> String {
        guard var r = run else { return "No run going." }
        let msg = r.usePotion()
        run = r
        persist()
        if r.running { AFKLiveActivity.update(r) }
        Sound.sfx("sfx-potion")
        Feedback.announce(msg)
        return msg
    }

    /// endAFKRun: the End Run button.
    func endRun() {
        guard var r = run, r.running else { phase = .setup; return }
        r.running = false
        run = r
        finish()
    }

    /// afkEndRun: points, best floor, the character's level, then skills or the summary.
    private func finish() {
        stopTimer()
        guard let r = run else { return }
        var s = save
        s.finish(r)
        s.save(game.store)
        if r.beyond == true { AFKRun.saveBeyondBest(r.floor, game.store) }
        let a = game.achievements
        if r.beyond != true { a.setMax("afkBestFloor", Double(r.floor)) }
        a.setMax("afkTotalPoints", Double(s.totalPoints))
        a.setMax("afkMaxLevel", Double(r.level))
        if r.level >= 10 && r.floor >= 50 { a.setMax("afkLevel10Floor50", 1) }
        a.check()
        savePersistentLevel(r)
        // One stat point for every level gained, spent on the summary.
        if game.characters.indices.contains(r.charIndex), game.characters[r.charIndex].name == r.charName {
            game.updateCharacter(r.charIndex) { AFKStats.earn(r.levelsGainedThisRun, &$0) }
        }
        game.store.removeItem(Self.saveKey)
        game.saveNow()
        AFKLiveActivity.end(r)
        AFKLiveActivity.loadRivals(best: s.bestFloor, name: r.charName) {}
        if r.beyond != true {
            GameCenter.submit(s.bestFloor, to: .endlessFloor)
            game.postFloorLegend("endless", best: s.bestFloor, every: 25)
        }
        WatchBridge.shared.push()

        let learned = Set(r.skills)
        let available = Skills.all(for: r.cls).filter { !learned.contains($0.effect) }
        if r.levelsGainedThisRun > 0 && !available.isEmpty {
            skillChoices = Array(available.shuffled().prefix(6))
            skillsChosen = []
            phase = .skills
            let n = r.levelsGainedThisRun
            Feedback.announce("Level up skill selection. You gained \(n) level\(n > 1 ? "s" : ""). Choose \(n) skill\(n > 1 ? "s" : "") for your character.")
        } else {
            showSummary()
        }
    }

    /// saveCharPersistentLevel: the level carries into every mode.
    private func savePersistentLevel(_ r: AFKRun) {
        guard game.characters.indices.contains(r.charIndex), game.characters[r.charIndex].name == r.charName else { return }
        game.updateCharacter(r.charIndex) { ch in
            // Never lower: a level from the dungeon or Legacy can be above
            // Endless Descent's own cap of 10.
            ch.persistLevel = max(ch.persistLevel ?? 1, r.level)
            ch.extra["persistXp"] = .number(Double(r.xp))
            ch.extra["persistSkills"] = .array(r.skills.map { .string($0) })
            ch.extra["persistMaxHp"] = .number(Double(r.maxHp))
            ch.extra["persistAtk"] = .number(Double(r.atk - 20))
        }
    }

    // MARK: Stat points (12.0.1)

    /// The character the stat points belong to: the run's, or the one picked.
    var statsIndex: Int? {
        let i = run?.charIndex ?? picked
        return game.characters.indices.contains(i) ? i : nil
    }

    var trained: AFKStats.Trained {
        statsIndex.map { AFKStats.trained(game.characters[$0]) } ?? AFKStats.Trained()
    }

    func train(_ s: AFKStats.Stat) {
        guard let i = statsIndex else { return }
        var ok = false
        game.updateCharacter(i) { ok = AFKStats.spend(s, &$0) }
        guard ok else { Feedback.announce("No stat points left."); return }
        objectWillChange.send()
        Sound.sfx("sfx-select")
        let t = trained
        Feedback.announce("\(s.spoken) for every Endless run. \(t.points) point\(t.points == 1 ? "" : "s") left.")
    }

    var skillsToChoose: Int { min(run?.levelsGainedThisRun ?? 0, skillChoices.count) }

    func pickSkill(_ s: Skill) {
        guard var r = run, !skillsChosen.contains(s.effect), skillsChosen.count < skillsToChoose else { return }
        skillsChosen.insert(s.effect)
        if !r.skills.contains(s.effect) { r.skills.append(s.effect) }
        run = r
        savePersistentLevel(r)
        Sound.sfx("sfx-select")
        Feedback.announce("\(s.name) selected.")
        if skillsChosen.count >= skillsToChoose {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showSummary() }
        }
    }

    private func showSummary() {
        guard let r = run else { phase = .setup; return }
        phase = .summary
        Sound.track("menu")
        let pts = trained.points
        Feedback.announce("Run ended. Floor \(r.floor) reached. Level \(r.level). \(r.levelsGainedThisRun) levels gained. \(r.points) descent points earned. Your progress is saved and carries into all game modes."
                          + (pts > 0 ? " You have \(pts) stat point\(pts == 1 ? "" : "s") to spend below." : ""))
    }

    // MARK: Shop

    /// 12.4.2: a Daily Deal was bought (the shop shows what it said).
    func dealBought(_ msg: String) { shopMessage = msg }

    func buy(_ item: AFKRun.ShopItem, count: Int = 1) {
        var s = save
        let (msg, n) = s.buy(item, count: count, store: game.store)
        if n > 0 {
            s.save(game.store)
            if item.id == "afk-mystery-coins" { game.addMysteryCoins(2 * n) }
            Sound.sfx("sfx-unlock")
        }
        shopMessage = msg
        Feedback.announce(msg)
    }
}

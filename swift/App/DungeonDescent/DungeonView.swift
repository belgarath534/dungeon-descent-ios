import SwiftUI
import DungeonCore

/// The web version's #screen-dungeon: top bar, daily quest, XP and SP,
/// room tracker, the room, then either combat or navigation, with the
/// inventory below. The shop, level up, skill choice, floor complete, flee,
/// pause, stats and run log open over it like the web overlays.
@MainActor
struct DungeonView: View {
    /// 12.1: the top bar and daily quest stack at the accessibility text sizes.
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Follows VoiceOver being turned on or off mid-game.
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(AppSettings.hunterEarsKey) private var hunterEars = false
    @StateObject private var model: RunModel
    @EnvironmentObject var router: Router
    @EnvironmentObject var game: GameModel

    @State private var showInventory = false
    /// 12.5: the fight's skill tab (nil: all).
    @State private var skillTab: SkillTabs.Tab?
    @State private var showStats = false
    @State private var showRunLog = false
    /// 12.4: Ask your Guide (GuideChat.swift); kept for the run so the talk goes on.
    @State private var guideChat: GuideChat?
    @State private var askingGuide = false
    @State private var askingFlee = false
    @State private var paused = false
    @State private var showSettings = false
    @State private var chatOpen = false
    @State private var showSpirits = false
    @State private var skillBookOpen = false
    /// The Arcane Shop or Spell Book (true) during the run, and the cast panel.
    @State private var spellScreen: Bool?
    @State private var casting = false
    /// 12.1: say your move.
    @StateObject private var voice = VoiceCommand()
    @State private var askAutoVoice = false
    @State private var autoVoiceToken = 0
    @State private var choosingPath = false
    @State private var choosingDungeon = false
    @State private var invTab = "all"
    @State private var invSearch = ""
    @State private var openDetails: Set<String> = []

    init(game: GameModel, characterIndex: Int, resume: Bool) {
        _model = StateObject(wrappedValue: RunModel(game: game, characterIndex: characterIndex, resume: resume))
    }

    private var run: Run { model.run }
    private var fighting: Bool { model.phase == .fighting }

    var body: some View {
        ZStack {
            WebBackground()
            dungeonKeys
            ScrollView {
                VStack(spacing: 12) {
                    topBar
                    eventBanner
                    spiritRow
                    dailyQuest
                    xpRow
                    roomTracker
                    if let w = run.weather {
                        Text("\(w.icon) \(w.name)" + (w.quiet ? "" : " — \(w.effect)"))
                            .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: w.quiet ? 0x888888 : 0xe0c080))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Conditions: \(w.name)." + (w.quiet ? "" : " \(w.effect)"))
                    }
                    if let h = run.hunter { hunterBar(h.dist) }
                    if let c = run.corruption, c > 0 { corruptionBar(c) }
                    if WhisperingForest.here(run) { forestBar(run.forestCorruption) }
                    if Sanity.active(run) { sanityBar(Sanity.value(run)) }
                    if CorruptionDamage.darkness(run) > 0 { darknessBar(CorruptionDamage.darkness(run)) }
                    if let b = model.bountyBanner {
                        Text(b).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x44ff88))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(hex: 0x0a1a0a)).overlay(Rectangle().stroke(Color(hex: 0x44aa44)))
                            .accessibilityLabel("Active bounty. " + String(b.dropFirst(2)))
                    }
                    if fighting, let e = run.enemy, e.isBoss { bossPhaseBar(e) }
                    roomSection
                    if fighting { combatSection } else if let h = run.conductor { conductorSection(h) } else if let s = run.stalker { stalkerSection(s) } else { navSection }
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 60)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            overlays
        }
        .foregroundStyle(Theme.textPrimary)
        // VoiceOver's two-finger double tap: Echo-Location while exploring in
        // 3D Mode, otherwise "what just happened" (the last 5 log lines).
        .accessibilityAction(.magicTap) {
            if model.threeD && model.phase == .exploring && run.stalker == nil { model.echoLocate() } else { model.recap() }
        }
        // 12.4: game controllers, and a rumble when a boss appears.
        .onReceive(Gamepad.shared.pressed) { padPressed($0) }
        .onChange(of: run.enemy?.isBoss == true ? run.enemy?.name : nil) { boss in
            if boss != nil { Feedback.boss() }
        }
        // 12.8: automatic voice commands, if chosen: a fight starts, and after
        // each turn (anyone's HP changed) it listens again.
        .onChange(of: model.phase == .fighting) { fighting in
            if fighting { fightStarted() } else { autoVoiceToken += 1; if voice.listening { voice.stop() } }
        }
        .onChange(of: "\(run.hp)-\(run.enemy?.hp ?? -1)") { _ in
            if model.phase == .fighting && !voice.listening { armAutoVoice() }
        }
        .alert("Voice commands in fights", isPresented: $askAutoVoice) {
            Button("Yes, listen automatically") {
                UserDefaults.standard.set(true, forKey: Self.autoVoiceKey)
                Feedback.announce("Automatic voice commands are on. After each turn, a soft tick means I'm listening. Say attack, heavy, defend, potion, or a skill. Turn it off in Settings, Accessibility.")
                armAutoVoice(after: 4)
            }
            Button("No, I'll press Speak", role: .cancel) {
                Feedback.announce("OK. Press Speak when you want to talk. You can turn on automatic voice commands in Settings, Accessibility.")
            }
        } message: {
            Text("Want me to listen for your move after every turn, so you don't have to press Speak? You can change this any time in Settings, Accessibility.")
        }
        .onAppear {
            let m = model
            ShakeDetector.shared.onShake = { [weak m] hard in m?.shakeAttack(hard: hard) }
            ShakeDetector.shared.start()
            if run.conductor != nil { model.conductorWake() }
            Friends.shared.doing("on floor \(run.floor) of \(run.dungeon)")
        }
        .onDisappear {
            model.conductorSleep()
            model.stopLowHp()
            ShakeDetector.shared.stop()
            ShakeDetector.shared.onShake = nil
        }
    }

    // MARK: Overlays

    @ViewBuilder
    private var overlays: some View {
        // 12.1.1: the inventory is its own page, not a list unfolding under
        // the room (30 items in the middle of the dungeon screen was hard to
        // find your way through with VoiceOver).
        if showInventory && model.phase != .victory && model.phase != .defeat {
            WebScreen {
                Button("← Back to the Dungeon") { toggleInventory() }
                    .buttonStyle(BackButtonStyle())
                    .accessibilityLabel("Close inventory and return to the dungeon")
                inventorySection
            }
            .accessibilityAddTraits(.isModal)
        }
        switch model.phase {
        case .shopping: ShopOverlay(model: model)
        case .floorCleared where model.levelUp == nil && run.skillChoices.isEmpty: floorComplete
        case .victory:
            RunSummaryView(model: model, victory: true, choosingPath: $choosingPath, choosingDungeon: $choosingDungeon)
        case .defeat:
            if model.showingDeathCinematic {
                DeathCinematic(model: model)
            } else {
                RunSummaryView(model: model, victory: false, choosingPath: $choosingPath, choosingDungeon: $choosingDungeon)
            }
        default: EmptyView()
        }
        if model.phase != .victory && model.phase != .defeat {
            if Subclasses.pending(run) {
                SubclassOverlay(model: model)
            } else if let lvl = model.levelUp {
                LevelUpOverlay(model: model, level: lvl)
            } else if Multiclass.choosing(run) {
                ClassLevelOverlay(model: model)
            } else if !run.skillChoices.isEmpty {
                SkillChoiceOverlay(model: model)
            }
        }
        if model.gambling { GambleOverlay(model: model) }
        if let book = spellScreen { RunSpellsOverlay(model: model, showingBook: book) { spellScreen = nil } }
        if casting { CastSpellOverlay(model: model) { casting = false } }
        if model.showingHome { HomeOverlay(model: model) }
        if let b = model.blacksmith { BlacksmithView(model: b) { model.closeBlacksmith() } }
        if showSpirits { SpiritsOverlay(model: model) { showSpirits = false } }
        if skillBookOpen { SkillBookOverlay(model: model) { skillBookOpen = false; Feedback.announce("Skill book closed.") } }
        if askingFlee { fleeOverlay }
        if paused { pauseOverlay }
        if model.musicBoxTutorial { MusicBoxTutorial { model.musicBoxTutorial = false; Feedback.announce("The fight begins.") } }
        if showStats {
            StatsOverlay(run: run, deaths: game.characters.first { $0.name == run.name }?.deaths ?? []) { showStats = false }
        }
        if showRunLog { runLogOverlay }
        if askingGuide, let chat = guideChat { GuideChatView(chat: chat) { askingGuide = false } }
        // 12.1: an event covers the whole screen until you choose, so the
        // direction buttons can't look like they stopped working.
        if model.phase == .event, let ev = model.pendingEvent { eventOverlay(ev) }
        if choosingPath { ngPlusChoice }
        if choosingDungeon { ChooseDungeonOverlay(model: model) { choosingDungeon = false } }
        if model.hunterChoice { hunterOverlay }
        if model.medusaChoice { medusaOverlay }
        if showSettings { WebSettingsView(run: model) { showSettings = false } }
        if let q = model.riddle { BossRiddleOverlay(model: model, riddle: q) }
        if let stage = model.rhythm { RhythmOverlay(model: model, stage: stage) }
        if model.phase == .event, let echo = model.run.echo { EchoChamberOverlay(model: model, game: echo) }
        if !model.bossCinematic.isEmpty {
            // #boss-death-cinematic
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 16) {
                    ForEach(Array(model.bossCinematic.enumerated()), id: \.offset) { i, l in
                        Text(l).font(Theme.cinzel(i == 4 ? 19 : 14.4))
                            .foregroundStyle(i == 4 ? Color(hex: 0xe0c080) : Color(hex: 0x666666))
                            .transition(.opacity)
                    }
                }
                .padding(30)
                .animation(.easeIn(duration: 0.4), value: model.bossCinematic.count)
            }
            .accessibilityHidden(true)
        }
        if let c = model.startCard { StartCardOverlay(card: c) { model.skipStartCard() } }
        // 12.1 Boss Retry.
        if let o = model.bossRetry {
            WebOverlay {
                OverlayTitle(text: "Fallen Before \(o.boss)")
                OverlayText(text: "You were struck down, but the dungeon offers one final chance. Retry \(o.boss) with half your maximum HP. Your items stay with you. The boss resets to full strength. It costs \(o.penalty) gold, and you only get this once per run.")
                Button("⚔ Retry the Boss (\(o.penalty) gold)" as String) { model.acceptBossRetry(true) }
                    .buttonStyle(WebButtonStyle(kind: .gold))
                Button("Accept Defeat") { model.acceptBossRetry(false) }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
            }
        }
        if let c = model.bossPreview { BossPreviewOverlay(card: c) { model.bossPreview = nil } }
        if model.trueEnding { TrueEndingOverlay(model: model) }
        if model.musicPlayerOpen {
            // #ov-music-player
            WebScreen {
                Button("✕ Back to Dungeon") { model.closeMusicPlayer() }.buttonStyle(BackButtonStyle())
                    .accessibilityLabel("Close music player and return to dungeon")
                Text("🎵 Music Player").font(Theme.decorative(20)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
                MusicPlayerPanel()
            }
        }
        if chatOpen {
            GlobalChatView(store: game.store) { chatOpen = false; model.playMusic() }
        }
    }

    // MARK: Top bar (.dg-topbar)

    private var topBar: some View {
        AdaptiveRow(spacing: 10) {
            HStack(spacing: 6) {
                smallButton("⏸", label: "Pause game") { openPause() }
                // dg-chat-btn: only with Settings → Chat → Show Chat in Dungeon.
                if game.store.getItem("dd_chat_dungeon") == "1" {
                    smallButton("💬", label: "Open global chat") { chatOpen = true; Sound.track("home") }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(run.name).font(Theme.cinzel(13.6, weight: .semibold)).foregroundStyle(Theme.ashLight)
                    Text("\(run.race) \(Multiclass.isMulticlass(run) ? Multiclass.summary(run) : run.cls)\(Subclasses.current(run).map { " · \($0.icon) \($0.name)" } ?? "")\(Subclasses.current2(run).map { " · \($0.icon) \($0.name)" } ?? "") · \(run.dungeon == "The Ashbound Wastes" ? "Ashbound Wastes" : run.dungeon)" as String)
                        .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
                }
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                Text("\(run.floor)" as String).font(Theme.decorative(22)).foregroundStyle(Theme.gold)
                    .shadow(color: Theme.gold.opacity(0.3), radius: 6)
                Text("Floor").font(Theme.cinzel(8.8)).tracking(2.6).textCase(.uppercase).foregroundStyle(Theme.goldDim)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Floor \(run.floor)" as String)
            VStack(alignment: .trailing, spacing: 3) {
                FlowRow(spacing: 10) {
                    Text("❤️×\(run.lives)" as String)
                    Text("💪\(run.hp)/\(run.maxHp)" as String)
                    Text("💰\(run.gold)g" as String)
                }
                if run.hardcore {
                    Text("💀 HC").font(Theme.cinzel(8.8)).tracking(0.9).foregroundStyle(Color(hex: 0xcc0000))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(hex: 0x0a0000)).overlay(Rectangle().stroke(Color(hex: 0xcc0000)))
                        .accessibilityLabel("Hardcore Mode active")
                }
            }
            .font(Theme.cinzel(11.2)).foregroundStyle(Theme.ashLight)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lives: \(run.lives). Health: \(run.hp) of \(run.maxHp). Gold: \(run.gold) gold.\(run.hardcore ? " HARDCORE MODE ACTIVE." : "")" as String)
        }
        .padding(.vertical, 10).padding(.horizontal, 16)
        .background(Theme.bgPanel)
        .overlay(Rectangle().stroke(Theme.borderDim))
        .overlay(alignment: .top) { Rectangle().fill(Theme.borderGlow).frame(height: 2) }
    }

    private func smallButton(_ t: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 15)).frame(minWidth: 36, minHeight: 36)
                .background(Theme.bgStone).overlay(Rectangle().stroke(Theme.borderDim))
        }
        .accessibilityLabel(label)
    }

    // MARK: Daily quest, XP and room tracker

    private var dailyQuest: some View {
        let dq = game.dailyQuests
        let q = dq.quest
        let done = dq.isComplete
        let pct = min(1, Double(dq.progress) / Double(max(q.target, 1)))
        return AdaptiveRow(spacing: 8) {
            Text("Daily").font(Theme.cinzel(9.6)).tracking(1.4).textCase(.uppercase).foregroundStyle(Theme.goldDim)
            Text(done ? "\(q.desc) ✦ Complete!" : "\(q.desc) (\(dq.progress)/\(q.target))")
                .font(Theme.cinzel(10.4)).foregroundStyle(done ? Color(hex: 0x7aaa7a) : Theme.ash)
                .frame(maxWidth: .infinity, alignment: .leading)
            Bar(value: done ? 1 : pct, colors: [Theme.goldDim, Theme.gold], track: Theme.gold.opacity(0.1), height: 4)
                .frame(width: 60)
        }
        .padding(.vertical, 6).padding(.horizontal, 12)
        .background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily quest: \(q.desc). Progress: \(dq.progress) of \(q.target)\(done ? ". Complete!" : ".")" as String)
    }

    /// #dg-event-banner: the event running this run, and its currency.
    @ViewBuilder
    private var eventBanner: some View {
        if let ev = Events.bonuses(run.event) {
            let cur = ev.currency.map { c in " · \(c.icon) \(Events.currency(c.key, store: game.store)) \(c.name)" } ?? ""
            Text("\(ev.label) active\(cur)" as String)
                .font(Theme.cinzel(10.4)).tracking(1.5).foregroundStyle(Theme.gold)
                .frame(maxWidth: .infinity).padding(.vertical, 5)
                .overlay(Rectangle().stroke(Theme.goldDim))
        }
    }

    /// #stalker-overlay: the Stalker Floor's moves and status.
    private func stalkerSection(_ s: StalkerFloor) -> some View {
        VStack(spacing: 10) {
            Text("🌑 The Darkness Swallower").font(Theme.decorative(14.4)).foregroundStyle(Color(hex: 0xcc88ff))
                .accessibilityAddTraits(.isHeader)
            Text(s.status).font(Theme.cinzel(11.5)).foregroundStyle(Color(hex: 0xcc88ff)).multilineTextAlignment(.center)
                .accessibilityLabel("Darkness Swallower \(s.distance) steps away to the \(s.direction). Escapes: \(s.escapes) of \(StalkerFloor.escapesNeeded)." as String)
            EagerGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach([("north", "↑ North"), ("south", "↓ South"), ("west", "← West"), ("east", "→ East")], id: \.0) { d in
                    Button(d.1) { model.stalkerMove(d.0) }
                        .font(Theme.cinzel(11.2)).foregroundStyle(Color(hex: 0xcc88ff))
                        .frame(maxWidth: .infinity).padding(10)
                        .background(Color(hex: 0x0a0008)).overlay(Rectangle().stroke(Color(hex: 0x9966cc)))
                        .accessibilityLabel("Move \(d.0)" as String)
                }
            }
            if s.distance <= 1 {
                Button("⚔ Turn and Fight") { model.stalkerFight() }
                    .font(Theme.cinzel(11.2)).foregroundStyle(Color(hex: 0xff8888))
                    .frame(maxWidth: .infinity).padding(10)
                    .background(Color(hex: 0x1a0022)).overlay(Rectangle().stroke(Color(hex: 0xff4444)))
                    .accessibilityLabel("Turn and fight the Darkness Swallower")
            }
        }
        .padding(16)
        .background(Color(hex: 0x050005)).overlay(Rectangle().stroke(Color(hex: 0x9966cc)))
    }

    /// 12.1: The Conductor's hall. One big button to step forward; you hear
    /// whether you may.
    private func conductorSection(_ h: ConductorHall) -> some View {
        VStack(spacing: 10) {
            Text("🎻 The Conductor").font(Theme.decorative(14.4)).foregroundStyle(Color(hex: 0xe8c890))
                .accessibilityAddTraits(.isHeader)
            Text(h.status).font(Theme.cinzel(11.5)).foregroundStyle(Color(hex: 0xe8c890)).multilineTextAlignment(.center)
                .accessibilityLabel("Step \(h.step) of \(h.length). Heard \(h.caught) of \(ConductorHall.catchesAllowed) times." as String)
            Button("👣 Step Forward") { model.conductorStep() }
                .font(Theme.cinzel(13)).foregroundStyle(Color(hex: 0xe8c890))
                .frame(maxWidth: .infinity, minHeight: 64).padding(10)
                .background(Color(hex: 0x120a04)).overlay(Rectangle().stroke(Color(hex: 0xb08850)))
                .accessibilityLabel("Step forward")
                .accessibilityHint("Only while the music plays.")
            Button("👂 Hold Still and Listen") { model.conductorListen() }
                .font(Theme.cinzel(11.2)).foregroundStyle(Color(hex: 0xb8a080))
                .frame(maxWidth: .infinity).padding(10)
                .background(Color(hex: 0x0a0604)).overlay(Rectangle().stroke(Color(hex: 0x6a5030)))
                .accessibilityLabel("Hold still and listen")
                .accessibilityHint("Doesn't move you. Says where you are.")
        }
        .padding(16)
        .background(Color(hex: 0x060402)).overlay(Rectangle().stroke(Color(hex: 0xb08850)))
    }

    /// .dg-spirit-row: your spirit companion.
    @ViewBuilder
    private var spiritRow: some View {
        if let sp = Spirits.current(run) {
            let asleep = run.level < sp.minLevel
            HStack(spacing: 12) {
                Text(sp.icon).font(.system(size: 21))
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(sp.name) · \(sp.passive)" as String).font(Theme.cinzel(11.5)).foregroundStyle(Color(hex: 0xc080f0))
                    Text(asleep ? "Dormant — wakes at level \(sp.minLevel)" : sp.rarity == "rare" ? "★ Rare Spirit" : sp.rarity == "elite" ? "★ Elite Spirit" : "Starter Spirit")
                        .font(Theme.crimson(10.4, italic: true)).foregroundStyle(Color(hex: 0x8040c0))
                }
                Spacer()
            }
            .padding(.vertical, 8).padding(.horizontal, 16)
            .background(Color(hex: 0x0a0616)).overlay(Rectangle().stroke(Color(hex: 0x3a1060)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Spirit companion: \(sp.name). \(sp.ability)\(asleep ? " Dormant until level \(sp.minLevel)." : "")" as String)
        }
    }

    private var xpRow: some View {
        let needed = Progression.xpNeeded(atLevel: run.level)
        // At the level cap the bar read "190000/2500" and looked stuck (a
        // one-star review). It says it's the top now, and how to go further.
        let maxed = run.level >= run.levelCap
        let maxNote = run.levelCap >= 50
            ? "That's the highest level. Prestige from Your Champions, on this character's card, to start over at level 1 for a permanent star."
            : "That's the highest level for this run."
        return FlowRow(spacing: 10) {
            Text("Lv \(run.level)" as String).font(Theme.decorative(13.6)).foregroundStyle(Theme.gold)
            HStack(spacing: 6) {
                Text("XP").font(Theme.cinzel(9.6)).tracking(1.4).foregroundStyle(Theme.textDim)
                Bar(value: maxed ? 1 : Double(run.xp) / Double(max(needed, 1)), colors: [Theme.goldDim, Theme.gold],
                    track: Theme.gold.opacity(0.1), height: 6).frame(width: 90)
                Text(maxed ? "MAX LEVEL" : "\(run.xp)/\(needed)" as String).font(Theme.cinzel(9.9)).foregroundStyle(Theme.goldDim)
            }
            HStack(spacing: 6) {
                Text("SP").font(Theme.cinzel(9.6)).tracking(1.4).foregroundStyle(Color(hex: 0x7090c0))
                Bar(value: Double(run.sp) / Double(max(run.maxSp, 1)), colors: [Color(hex: 0x3060a0), Color(hex: 0x6090d0)],
                    track: Color(red: 80 / 255, green: 120 / 255, blue: 200 / 255).opacity(0.15), height: 5).frame(width: 70)
                Text("\(run.sp)/\(run.maxSp)" as String).font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x7090c0))
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((maxed ? "Level \(run.level). \(maxNote)" : "Level \(run.level). XP \(run.xp) of \(needed).") + " SP \(run.sp) of \(run.maxSp)." as String)
    }

    private var roomTracker: some View {
        let left = max(0, run.floorRoomsNeeded - run.roomsOnFloor)
        let bossFloor = run.floor == Challenges.bossFloor(run) && run.difficulty != .endless
        let right = bossFloor ? "⚠ Boss Floor" : left <= 2 ? "Next floor soon" : "\(left) rooms on this floor"
        let color = bossFloor ? Color(hex: 0xcc4444) : left <= 2 ? Color(hex: 0xcc9944) : Color(hex: 0x555555)
        return HStack {
            Text("Room \(run.roomsOnFloor + 1) · Floor \(run.floor)" as String).foregroundStyle(Color(hex: 0x888888))
            Spacer()
            Text(right).foregroundStyle(color)
        }
        .font(Theme.cinzel(10.4))
        .padding(.vertical, 6).padding(.horizontal, 12)
        .background(Color(hex: 0x080808)).overlay(Rectangle().stroke(Color(hex: 0x1a1a1a)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Room \(run.roomsOnFloor + 1), floor \(run.floor). \(right)." as String)
    }

    private func bossPhaseBar(_ e: Enemy) -> some View {
        let phases = e.flag("fourPhase") || e.flag("isShapeshifter") ? 4 : 3
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Phase \(run.bossPhase) of \(phases)" as String).font(Theme.cinzel(10.4)).tracking(2).textCase(.uppercase)
                    .foregroundStyle(Theme.bloodBright)
                Spacer()
                // #boss-timer-wrap
                if model.bossTimerMinutes != nil { BossClockText(clock: model.bossClock) }
            }
            HStack(spacing: 6) {
                ForEach(1...phases, id: \.self) { i in
                    Rectangle().fill(i <= run.bossPhase ? Theme.bloodBright : Theme.bloodBright.opacity(0.2))
                        .frame(width: 24, height: 8)
                        .overlay(Rectangle().stroke(Theme.blood))
                }
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x1a0808)).overlay(Rectangle().stroke(Theme.bloodBright))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Boss phase \(run.bossPhase) of \(phases)" + (model.bossTimerMinutes.map { $0 > 0 ? ". Boss timer: about \($0 + 1) minutes left" : ". Boss timer: less than a minute left" } ?? ""))
    }

    // MARK: The room (.dg-room)

    private var roomSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(model.roomTitle.isEmpty ? "Chamber" : model.roomTitle)
                    .font(Theme.cinzel(12)).tracking(3.6).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                Text("Floor \(run.floor) · Room \(run.roomsOnFloor)" as String).font(Theme.cinzel(9.6)).foregroundStyle(Theme.textDim)
                if run.searched { Text("🔍 Searched").font(Theme.cinzel(9.6)).foregroundStyle(Theme.textDim) }
            }
            .accessibilityElement(children: .combine)
            // Only here, not on the whole screen: an action on the screen was
            // on every button and line in it, and VoiceOver turns the rotor to
            // Actions on anything with actions, so it kept leaving Containers
            // or whatever the player had chosen.
            .accessibilityAction(named: "What just happened") { model.recap() }
            Text(model.roomText.isEmpty ? "You stand at the entrance." : model.roomText)
                .font(Theme.crimson(16, italic: true)).foregroundStyle(Theme.textSecondary).lineSpacing(5)
            if model.phase == .event, let ev = model.pendingEvent {
                // The choices are in the full-screen event pop-up (eventOverlay).
                eventBox(text: "\(ev.title) — \(ev.text)", tone: "") { EmptyView() }
            } else if !model.eventText.isEmpty {
                eventBox(text: model.eventText, tone: model.eventTone) { EmptyView() }
            }
            if let tip = model.tip { TipBanner(text: tip.text, seconds: tip.seconds) { model.dismissTip() } }
        }
        .padding(.vertical, 22).padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Room description")
    }

    private func eventBox<Extra: View>(text: String, tone: String, @ViewBuilder extra: () -> Extra) -> some View {
        let (border, bg, fg): (Color, Color, Color) = tone == "danger"
            ? (Theme.blood, Theme.blood.opacity(0.06), Color(hex: 0xd4a0a0))
            : tone == "good" ? (Color(hex: 0x4a8a4a), Color(hex: 0x4a8a4a).opacity(0.06), Color(hex: 0xa0d4a0))
            : (Theme.borderGlow, Theme.gold.opacity(0.04), Theme.ashLight)
        return VStack(alignment: .leading, spacing: 0) {
            Text(text).font(Theme.crimson(14)).foregroundStyle(fg).lineSpacing(4)
            extra()
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
        .overlay(alignment: .leading) { Rectangle().fill(border).frame(width: 2) }
    }

    // MARK: Combat (.dg-combat)

    private var combatSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let e = run.enemy {
                Text(run.foes.isEmpty ? "⚔ \(e.name)" : "⚔ Ambush! Target: \(e.name)").font(Theme.decorative(14.4)).foregroundStyle(Theme.bloodBright)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    Text(e.icon).font(.system(size: 29)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(e.name).font(Theme.cinzel(14)).foregroundStyle(Color(hex: 0xd4a0a0))
                        Bar(value: Double(e.hp) / Double(max(e.maxHp, 1)), colors: [Theme.bloodBright, Theme.bloodBright],
                            track: .black.opacity(0.3), height: 6)
                        Text("HP: \(e.hp)/\(e.maxHp)" as String).font(Theme.cinzel(10.4)).foregroundStyle(Theme.blood)
                            .accessibilityLabel("\(e.name) health: \(e.hp) of \(e.maxHp)" as String)
                        if !enemyStatus(e).isEmpty {
                            Text(enemyStatus(e)).font(Theme.cinzel(9.6)).foregroundStyle(Color(hex: 0xcc8866))
                                .accessibilityLabel("Enemy status effects: \(enemyStatus(e))" as String)
                        }
                    }
                }
                .padding(.vertical, 10).padding(.horizontal, 14)
                .background(Theme.blood.opacity(0.08)).overlay(Rectangle().stroke(Theme.blood.opacity(0.2)))
            }
            // #dg-multi-enemies: the rest of an ambush, each with a Target button.
            if !run.foes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ALSO ATTACKING").font(Theme.cinzel(9.6)).tracking(2).foregroundStyle(Theme.textDim)
                    ForEach(Array(run.foes.enumerated()), id: \.offset) { i, f in
                        HStack(spacing: 10) {
                            Text("\(f.icon) \(f.name)" as String).font(Theme.cinzel(12)).foregroundStyle(Color(hex: 0xff8844))
                            Spacer()
                            Text("\(f.hp)/\(f.maxHp) HP" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888))
                            Button("🎯 Target") { model.target(i) }
                                .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xff8844))
                                .padding(.vertical, 5).padding(.horizontal, 10)
                                .background(Color(hex: 0x1a0800)).overlay(Rectangle().stroke(Color(hex: 0xff6622)))
                                .accessibilityLabel("Target \(f.name) with \(f.hp) HP" as String)
                        }
                        .padding(.vertical, 6).padding(.horizontal, 10)
                        .background(Color(hex: 0x0a0500)).overlay(Rectangle().stroke(Color(hex: 0x331100)))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Other enemies in the ambush")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Your Health").font(Theme.cinzel(9.9)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.textDim)
                    .accessibilityHidden(true)
                Bar(value: Double(run.hp) / Double(max(run.maxHp, 1)), colors: [Color(hex: 0x8b2020), Color(hex: 0xc03030)],
                    track: .black.opacity(0.3), height: 6)
                Text("HP: \(run.hp) / \(run.maxHp)" as String).font(Theme.cinzel(10.4)).foregroundStyle(Theme.blood)
                    .accessibilityLabel("Your health: \(run.hp) of \(run.maxHp)" as String)
                // #dg-shadow-corruption
                if run.dungeon == ShadowWorld.name && run.shadowCorruption > 0 {
                    let n = run.shadowCorruption
                    Text("🌑 Corruption: \(n)\(n >= 3 ? " — HALF DAMAGE" : "")" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xaa66ff))
                        .accessibilityLabel("Shadow corruption \(n) stack\(n != 1 ? "s" : "")\(n >= 3 ? ". Your attacks deal half damage." : ".")" as String)
                }
                // 12.3: #dg-sky-status (poison, the garden, bleeding)
                let sky = SkyRuins.status(run)
                if !sky.isEmpty {
                    Text(sky).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x88cc66))
                }
            }
            combatLog
            FlowRow(spacing: 8) {
                Button(voice.listening ? "🎙 Listening…" : "🎙 Speak") { speakCommand() }
                    .buttonStyle(DungeonButtonStyle(kind: .skill)).combatKey("v")
                    .accessibilityLabel(voice.listening ? "Listening" : "Speak your move")
                    .accessibilityHint("Say attack, heavy, defend, potion, shoot, flee, or a skill's name.")
                Button("⚔ Attack") { model.act(.attack) }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("a")
                    .accessibilityLabel("Attack")
                Button("💥 Heavy") { model.act(.heavy) }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("h")
                    .accessibilityLabel("Heavy strike, powerful but can miss")
                Button("🛡 Defend") { model.act(.defend) }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("d")
                    .accessibilityLabel("Defend, reduces incoming damage")
                Button("🧪 Potion") { drinkPotion() }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("p")
                    .accessibilityLabel("Use a health potion")
                if let g = model.gun {
                    GunButton(gun: g) { model.shoot(g) }
                }
                if model.canCast {
                    Button(run.spellCooldown > 0 ? "✨ Spells (\(run.spellCooldown))" : "✨ Spells") {
                        if run.spellCooldown > 0 {
                            Feedback.announce("Spells on cooldown. \(run.spellCooldown) turns remaining.")
                        } else {
                            Sound.sfx("sfx-select")
                            casting = true
                        }
                    }
                    .buttonStyle(DungeonButtonStyle(kind: .skill))
                    .combatKey("s")
                    .accessibilityLabel(run.spellCooldown > 0 ? "Spells, on cooldown, \(run.spellCooldown) turns" : "Cast a spell from your spell book")
                }
                if model.canPurge {
                    Button("✨ Purge (\(ShadowWorld.purgeCost) SP)" as String) { model.purge() }.buttonStyle(DungeonButtonStyle(kind: .skill))
                        .accessibilityLabel("Purge shadow corruption for \(ShadowWorld.purgeCost) SP. \(run.shadowCorruption) stacks." as String)
                }
                if model.canEaglesCry {
                    Button("🦅 Eagle's Cry") { model.eaglesCry() }.buttonStyle(DungeonButtonStyle(kind: .skill))
                        .accessibilityLabel("Eagle's Cry, Fourth of July skill. Reduces enemy attack 30 percent for 3 turns.")
                }
                if model.canGrito {
                    Button("🇲🇽 ¡El Grito!") { model.grito() }.buttonStyle(DungeonButtonStyle(kind: .skill))
                        .accessibilityLabel("El Grito, Mexican Independence battle cry. Plus 30 percent attack for 3 turns, once a fight.")
                }
                if model.canBomb {
                    Button("💣 Bomb") { model.throwBomb() }.buttonStyle(DungeonButtonStyle(kind: .combat))
                        .accessibilityLabel("Throw your bomb for 60 damage. Once per floor.")
                }
                if model.canSoulTrap {
                    Button("🪤 Soul Trap") { model.soulTrap() }.buttonStyle(DungeonButtonStyle(kind: .combat))
                        .accessibilityLabel("Use Soul Trap to capture this enemy as a minion")
                }
                if run.enemy?.isBoss != true {
                    Button("🏃 Flee") { model.act(.flee) }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("f")
                        .accessibilityLabel("Attempt to flee combat")
                }
                Button("🔍 Examine") { examine() }.buttonStyle(DungeonButtonStyle(kind: .combat)).combatKey("e")
                    .accessibilityLabel("Examine enemy to learn their weakness and abilities")
                Button("🎒 Inventory") { toggleInventory() }.buttonStyle(DungeonButtonStyle(kind: .combat))
                    .accessibilityLabel("Open inventory during combat")
                Button("💬 Ask \(Guide.name(model.game.store))") { openGuide() }.buttonStyle(DungeonButtonStyle(kind: .skill))
                    .accessibilityLabel("Ask your guide about this fight")
                // 12.8 (FightFireWithFire): silenced, the skills go away for
                // the turn instead of buttons that only say no.
                if run.skillsSilenced {
                    Text("🤐 Your skills are silenced this turn. Attack, defend, or use an item.")
                        .font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.bloodBright)
                } else {
                    SkillTabBar(effects: model.skills.map(\.effect), cls: run.cls, tab: $skillTab)
                }
                ForEach(shownSkills,
                        id: \.element.effect) { i, s in
                    let cost = model.skillCost(s)
                    Button("\(s.icon) \(s.name) (\(cost))" as String) { model.useSkill(s.effect) }
                        .buttonStyle(DungeonButtonStyle(kind: .skill))
                        .modifier(SkillKey(index: i))
                        .disabled(cost > run.sp)
                        .accessibilityLabel("\(s.name). \(s.desc) Costs \(cost) SP.\(cost > run.sp ? " Not enough SP." : "")" as String)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Combat actions")
        }
        .padding(.vertical, 18).padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x120a0a))
        .overlay(Rectangle().stroke(Theme.blood))
        .overlay(alignment: .top) { Rectangle().fill(Theme.bloodBright).frame(height: 2) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Combat")
    }

    private var combatLog: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(model.log.prefix(4).reversed())) { line in
                Text(line.text).font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.3)).overlay(Rectangle().stroke(Theme.blood.opacity(0.15)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Combat log")
    }

    private func enemyStatus(_ e: Enemy) -> String {
        var c: [String] = []
        if e.cursedTurns > 0 { c.append("Cursed (\(e.cursedTurns))") }
        if e.stunTurns > 0 { c.append("Stunned") }
        if e.dotTurns > 0 { c.append("Burning \(e.dotDamage)/turn (\(e.dotTurns))") }
        // 12.4: its corruption meter and madness.
        if let m = e.corruptionMeter, m > 0 { c.append("Corruption \(m)" + (CorruptionDamage.stage(m).map { ", \($0)" } ?? "")) }
        else if (e.maddenedTurns ?? 0) > 0 { c.append("Maddened") }
        return c.joined(separator: " · ")
    }

    /// 12.1 voice commands: listens for one move and makes it.
    /// The skill buttons on the current tab (none while silenced).
    private var shownSkills: [(offset: Int, element: Skill)] {
        guard !run.skillsSilenced else { return [] }
        return Array(model.skills.enumerated()).filter { skillTab == nil || SkillTabs.tab($0.element.effect, cls: run.cls) == skillTab }
            .map { (offset: $0.offset, element: $0.element) }
    }

    // MARK: 12.8 automatic voice commands (Settings, off unless chosen)

    static let autoVoiceKey = "swift_auto_voice"
    static let autoVoiceAskedKey = "swift_auto_voice_asked"
    static var autoVoice: Bool { UserDefaults.standard.bool(forKey: autoVoiceKey) }

    /// Each fight: ask once whether to listen automatically; then, if it's on,
    /// listen for a move a moment after each turn (when the turn's been read).
    private func fightStarted() {
        guard voice.available else { return }
        if !UserDefaults.standard.bool(forKey: Self.autoVoiceAskedKey) {
            UserDefaults.standard.set(true, forKey: Self.autoVoiceAskedKey)
            askAutoVoice = true
            return
        }
        armAutoVoice()
    }

    private func armAutoVoice(after delay: Double = 2.5) {
        guard Self.autoVoice, voice.available else { return }
        autoVoiceToken += 1
        let t = autoVoiceToken
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard t == autoVoiceToken, Self.autoVoice, model.phase == .fighting, !voice.listening else { return }
            speakCommand(auto: true)
        }
    }

    private func speakCommand(auto: Bool = false) {
        guard voice.available else { Feedback.announce("Voice commands aren't available on this device."); return }
        if voice.listening { voice.stop(); return }
        voice.start(seconds: auto ? 5 : 4, quiet: auto) { heard in
            guard model.phase == .fighting else { return }
            // Automatic: silence just means listen again after a moment.
            defer { if Self.autoVoice { armAutoVoice(after: heard == nil ? 1.0 : 3.0) } }
            guard let heard else {
                if !auto { Feedback.announce("I didn't catch that. Try again.") }
                return
            }
            var opts = model.skills.map { VoiceCommands.Option($0.name, "skill:" + $0.effect) }
            opts += [.init("flee", "flee"), .init("run away", "flee"), .init("escape", "flee"),
                     .init("examine", "examine"), .init("purge", "purge")]
            opts += VoiceCommands.basics
            switch VoiceCommands.match(heard, opts) {
            case "attack": model.act(.attack)
            case "heavy": model.act(.heavy)
            case "defend": model.act(.defend)
            case "flee":
                if run.enemy?.isBoss == true { Feedback.announce("You can't flee from a boss.") } else { model.act(.flee) }
            case "potion": drinkPotion()
            case "gun":
                if let g = model.gun { model.shoot(g) } else { Feedback.announce("You don't have a gun equipped.") }
            case "examine": examine()
            case "purge":
                if model.canPurge { model.purge() } else { Feedback.announce("Purge only works in the Shadow World.") }
            case let s? where s.hasPrefix("skill:"):
                let effect = String(s.dropFirst(6))
                if let sk = model.skills.first(where: { $0.effect == effect }), model.skillCost(sk) > run.sp {
                    Feedback.announce("Not enough SP for \(sk.name).")
                } else {
                    model.useSkill(effect)
                }
            default:
                Feedback.announce("I heard \(heard), but that isn't a move. Say attack, heavy, defend, potion, or a skill's name.")
            }
        }
    }

    private func drinkPotion() {
        if let i = run.inventory.firstIndex(where: { $0.type == "potion" }) {
            model.useItem(at: i)
        } else {
            model.setEvent("You reach for a potion — your satchel is empty.")
            Feedback.announce("No potions available.")
        }
    }

    private func examine() {
        guard let e = run.enemy else { Feedback.announce("No enemy to examine."); return }
        var lines = ["\(e.name).", "Health: \(max(0, e.hp)) of \(e.maxHp).",
                     "Attacks for \(e.currentAtk.lowerBound) to \(e.currentAtk.upperBound) damage."]
        if let d = e.desc, !d.isEmpty { lines.append(RunModel.sentence(d)) }
        if e.isBoss { lines.append("Boss. Phase \(run.bossPhase) of 3.") }
        if e.isElite { lines.append("Elite enemy.") }
        // 12.4: what you've learned about it, and its corruption.
        if let w = DamageTypes.bestiaryLine(e.name, store: game.store) { lines.append(w + ".") }
        if let m = e.corruptionMeter, m > 0 { lines.append("Corruption \(m)" + (CorruptionDamage.stage(m).map { ", \($0)." } ?? ".")) }
        Sound.sfx("sfx-select")
        Feedback.announce(lines.joined(separator: " "))
    }

    // MARK: Navigation (.dg-nav)

    /// 3D Mode: the rendered room (sighted play), the minimap, and which
    /// ways are open.
    @ViewBuilder
    private var view3D: some View {
        if model.threeD, let g = run.roomGraph {
            let settings = ThreeDMode.settings(game.store)
            // Not drawn with VoiceOver on: 3D Mode is then its 3D audio,
            // Echo-Location and directions. Turning VoiceOver on or off
            // mid-game takes the room away or brings it back.
            if !voiceOver {
            Dungeon3DView(graph: g, dungeon: run.dungeon, settings: settings)
                .frame(height: 240)
                .overlay(alignment: .topTrailing) {
                    if settings.minimap && !voiceOver { Minimap3D(graph: g).padding(6) }
                }
                .overlay(Rectangle().stroke(Theme.borderDim))
                .accessibilityHidden(true)
            }
            Text("🧊 " + g.exitsText).font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var navSection: some View {
        VStack(spacing: 10) {
            Text("Navigate the Crypt").font(Theme.cinzel(9.6)).tracking(3.4).textCase(.uppercase).foregroundStyle(Theme.textDim)
                .frame(maxWidth: .infinity, alignment: .leading)
            view3D
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    compass("▲ North", "Move north") { model.move("north") }
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                GridRow {
                    compass("◄ West", "Move west") { model.move("west") }
                    Button("🔍 Search") { model.search() }
                        .buttonStyle(DungeonButtonStyle(kind: .compassAccent))
                        .accessibilityLabel("Search this room")
                    compass("East ►", "Move east") { model.move("east") }
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    compass("▼ South", "Move south") { model.move("south") }
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
            }
            .frame(maxWidth: 260)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Directions")
            if model.threeD {
                Button("📡 Echo-Location") { model.echoLocate() }
                    .buttonStyle(DungeonButtonStyle(kind: .compassAccent))
                    .accessibilityLabel("Echo-location")
                    .accessibilityHint("Sends out a sonar pulse. Each direction answers: a long tone down open doorways, a sharp click off walls. Also works with a two-finger double tap.")
            }
            Button("🗺 Audio Map") { model.audioMap() }
                .buttonStyle(DungeonButtonStyle(kind: .compassAccent))
                .combatKey("m")
                .accessibilityLabel("Audio map")
                .accessibilityHint("Plays this floor as sounds around you, best with headphones. " + AudioMap.legend)
            FlowRow(spacing: 8) {
                act("🎒 Inventory", "Toggle inventory") { toggleInventory() }
                act("📊 Stats", "View character stats") { showStats = true; Feedback.announce(statsSpoken) }
                if model.run.levelPoints > 0 {
                    act("⬆ Level Points (\(model.run.levelPoints))", "Spend \(model.run.levelPoints) level points on your stats") { model.openLevelPoints() }
                }
                act("📖 Skills", "Open skill book, view and reorder your unlocked skills") { showSkillBook() }
                act("⚙ Settings", "Settings") { showSettings = true }
                act("📜 Run Log", "Open run log, see everything that happened this run") { showRunLog = true }
                act("💬 Ask \(Guide.name(model.game.store))", "Ask your guide a question about the game, your character, an enemy or an item") { openGuide() }
                act("💾 Save", "Save your progress right now") { model.manualSave() }
                act("⚒ Blacksmith", "Open blacksmith — upgrade your equipped weapon or armor") { model.openBlacksmith() }
                act("✨ Arcane Shop", "Open Arcane Shop — buy spell scrolls") { Sound.sfx("sfx-select"); spellScreen = false }
                act("📖 Spell Book", "Open Spell Book — view your learned spells") { Sound.sfx("sfx-select"); spellScreen = true }
                Button("🚪 Flee Dungeon") { askFlee() }
                    .buttonStyle(DungeonButtonStyle(kind: .red))
                    .accessibilityLabel("Flee the dungeon and return to character select")
                act("🏠 Home", "Go home — rest, store gold, upgrade skills") { model.openHome() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Dungeon actions")
        }
        .padding(.vertical, 16).padding(.horizontal, 18)
        .background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Navigation")
    }

    private func compass(_ t: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(t, action: action).buttonStyle(DungeonButtonStyle(kind: .compass)).accessibilityLabel(label)
    }

    private func act(_ t: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(t, action: action).buttonStyle(DungeonButtonStyle(kind: .action)).accessibilityLabel(label)
    }

    private func showSkillBook() {
        Sound.sfx("sfx-select")
        skillBookOpen = true
    }

    private var statsSpoken: String {
        let all = Skills.all(for: run.cls).count
        return "\(run.name) the \(run.race) \(run.cls) on \(run.difficulty.rawValue). Level \(run.level). HP \(run.hp) of \(run.maxHp). SP \(run.sp) of \(run.maxSp). Attack \(run.atk.lowerBound + run.totalAtkBonus) to \(run.atk.upperBound + run.totalAtkBonus). Defense \(run.totalDef). Gold \(run.gold). Kills \(run.kills). Floor \(run.floor) of 10. Skills unlocked: \(model.skills.count) of \(all)." + (Sanity.active(run) ? " Sanity: \(Sanity.value(run)) percent." : "")
    }

    // MARK: Inventory (.dg-inventory)

    private static let invTabs = [("all", "All"), ("favorites", "Fav"), ("weapons", "Weapons"), ("armor", "Armor"),
                                  ("potions", "Potions"), ("special", "Special"), ("equipment", "Equipment"),
                                  ("materials", "Materials")]

    private func toggleInventory() {
        Sound.sfx("sfx-select")
        withAnimation { showInventory.toggle() }
        Feedback.announce(showInventory ? "Inventory opened. \(run.inventory.count) items.\(fighting ? " Armor equipping is locked during combat." : "")"
                          : "Inventory closed.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    private var favorites: [String] {
        guard let s = game.store.getItem("dd_inv_favorites"), let d = s.data(using: .utf8),
              let v = try? JSONDecoder().decode([String].self, from: d) else { return [] }
        return v
    }

    private func toggleFavorite(_ name: String) {
        var f = favorites
        if let i = f.firstIndex(of: name) { f.remove(at: i) } else { f.append(name) }
        if let d = try? JSONEncoder().encode(f), let s = String(data: d, encoding: .utf8) { game.store.setItem("dd_inv_favorites", s) }
        model.objectWillChange.send()
        Feedback.announce(f.contains(name) ? "\(name) added to favorites." : "\(name) removed from favorites.")
    }

    private static func category(_ i: Item) -> String {
        if i.isWeapon { return "weapons" }
        if i.isArmor { return "armor" }
        if ["potion", "insanity", "elixir", "sp-potion", "luck-potion", "fire-potion", "curse-potion", "swift-potion", "def-potion",
            "atk-potion", "cursed", "heal"].contains(i.type) || Alchemy.tacticalTypes.contains(i.type) { return "potions" }
        if i.type == "material" { return "materials" }
        if ["relic", "mask"].contains(i.type) { return "equipment" }
        return "special"
    }

    private var inventorySection: some View {
        let favs = favorites
        // Stack by name, like renderInv; gear is never stacked.
        var stacks: [(item: Item, count: Int, index: Int)] = []
        for (i, item) in run.inventory.enumerated() {
            let fav = favs.contains(item.name)
            let tabOK = invTab == "all" || (invTab == "favorites" ? fav : Self.category(item) == invTab)
            let q = invSearch.lowercased()
            let searchOK = q.isEmpty || item.name.lowercased().contains(q) || item.desc.lowercased().contains(q)
            guard tabOK && searchOK else { continue }
            if !item.isWeapon && !item.isArmor, let s = stacks.firstIndex(where: { $0.item.name == item.name }) {
                stacks[s].count += 1
            } else {
                stacks.append((item, 1, i))
            }
        }
        // Favorites first, everything else in bag order. 12.2.1: ties keep
        // their order (Swift's sort doesn't promise to), so items no longer
        // trade places each time the dungeon screen refreshes.
        stacks = stacks.enumerated().sorted {
            let a = favs.contains($0.element.item.name) ? 0 : 1, b = favs.contains($1.element.item.name) ? 0 : 1
            return a != b ? a < b : $0.offset < $1.offset
        }.map(\.element)
        // A stable identity for each row: a stack by its name, gear by its
        // name and which copy it is. Rows keyed by position slid under
        // VoiceOver whenever something above was used or dropped.
        var copies: [String: Int] = [:]
        let rowIDs: [String] = stacks.map { s in
            guard s.item.isWeapon || s.item.isArmor else { return "stack:" + s.item.name }
            let k = s.item.type + ":" + s.item.name
            copies[k, default: 0] += 1
            return "gear:\(k)#\(copies[k]!)"
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("🎒 Inventory").font(Theme.cinzel(9.9)).tracking(3).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                Spacer()
                Button("Close ✕") { toggleInventory() }
                    .font(Theme.cinzel(10.4)).foregroundStyle(Theme.ash)
                    .padding(.vertical, 6).padding(.horizontal, 10).overlay(Rectangle().stroke(Theme.borderDim))
                    .accessibilityLabel("Close inventory")
            }
            HStack(spacing: 6) {
                TextField("", text: $invSearch, prompt: Text("Search items...").foregroundColor(Theme.textDim))
                    .font(Theme.cinzel(11)).padding(8).background(Color(hex: 0x080808)).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                    .accessibilityLabel("Search inventory items")
                Button("x") { invSearch = "" }.font(Theme.cinzel(11)).padding(8).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                    .accessibilityLabel("Clear search")
                Button("Sort") { sortInventory() }.font(Theme.cinzel(11)).padding(8).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                    .accessibilityLabel("Auto sort inventory by type")
            }
            .foregroundStyle(Theme.ash)
            FlowRow(spacing: 4) {
                ForEach(Self.invTabs.indices, id: \.self) { n in
                    let (id, label) = Self.invTabs[n]
                    let sel = invTab == id
                    Button(label) { invTab = id; Feedback.announce("\(label) tab.") }
                        .font(Theme.cinzel(9.3)).tracking(0.5)
                        .foregroundStyle(sel ? Color(hex: 0xcc9944) : Color(hex: 0x555555))
                        .padding(.vertical, 5).padding(.horizontal, 8).frame(minHeight: 32)
                        .background(sel ? Color(hex: 0x1a1000) : Color(hex: 0x080808))
                        .overlay(Rectangle().stroke(sel ? Color(hex: 0xcc9944) : Color(hex: 0x333333)))
                        .accessibilityLabel("\(label) tab" as String)
                        .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            // 12.1: three elixirs make a Golden Elixir (the web's combineElixirs).
            if Inventory.elixirCount(run) >= 3 {
                Button("🏆 Combine 3 Elixirs into a Golden Elixir") { model.combineElixirs() }
                    .font(Theme.cinzel(10.4)).foregroundStyle(Theme.gold)
                    .padding(.vertical, 6).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 36)
                    .background(Color(hex: 0x1a1200)).overlay(Rectangle().stroke(Theme.goldDim))
                    .accessibilityHint("Fully restores HP and gives 8 attack for 3 turns when you drink it.")
            }
            if (invTab == "all" || invTab == "weapons") && (run.equippedWeapon != nil || run.equippedArmor != nil) {
                Text("EQUIPPED").font(Theme.cinzel(9.6)).tracking(3).foregroundStyle(Theme.goldDim)
                if let w = run.equippedWeapon {
                    equippedRow("\(w.icon) \(w.name) · ATK \(w.weaponAttack.lowerBound)-\(w.weaponAttack.upperBound)", Theme.gold,
                                Color(hex: 0x1a1200), Theme.goldDim,
                                label: "Equipped weapon: \(w.name). Attack \(w.weaponAttack.lowerBound) to \(w.weaponAttack.upperBound). Press Unequip to remove.") {
                        model.unequipWeapon()
                    }
                }
                if let a = run.equippedArmor {
                    equippedRow("\(a.icon) \(a.name) · DEF +\(a.armorDefense)", Color(hex: 0x88aaff), Color(hex: 0x0a1220), Color(hex: 0x333344),
                                label: "Equipped armor: \(a.name). Defense plus \(a.armorDefense). Press Unequip to remove.") {
                        model.unequipArmor()
                    }
                }
                Text("INVENTORY").font(Theme.cinzel(9.6)).tracking(3).foregroundStyle(Theme.goldDim)
            }
            if !invSearch.isEmpty {
                Text("\(stacks.count) item\(stacks.count == 1 ? "" : "s") found for \"\(invSearch)\"" as String)
                    .font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x909090))
            }
            if run.inventory.isEmpty {
                Text("Your satchel is empty.").font(Theme.crimson(12.8, italic: true)).foregroundStyle(Theme.textDim)
            } else if stacks.isEmpty {
                Text("Nothing in this category.").font(Theme.crimson(12.8, italic: true)).foregroundStyle(Theme.textDim)
            }
            ForEach(Array(zip(rowIDs, stacks)), id: \.0) { _, s in
                itemRow(s.item, count: s.count, index: s.index, fav: favs.contains(s.item.name))
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 18)
        .background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inventory")
    }

    private func equippedRow(_ text: String, _ color: Color, _ bg: Color, _ border: Color, label: String,
                             unequip: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(text).font(Theme.cinzel(11.5)).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(label)
            Button("Unequip", action: unequip).buttonStyle(SmallGhostStyle())
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(bg).overlay(Rectangle().stroke(border))
    }

    private func itemRow(_ item: Item, count: Int, index: Int, fav: Bool) -> some View {
        let usable = !item.isWeapon && !item.isArmor && !["relic", "material", "ring", "phoenix"].contains(item.type)
        let stat = item.isWeapon ? " Attack \(item.weaponAttack.lowerBound) to \(item.weaponAttack.upperBound)"
            : item.isArmor ? " Defense plus \(item.armorDefense)" : ""
        let shown = "\(item.icon) \(item.name)\(item.raritySymbol.map { " " + $0 } ?? "")\(count > 1 ? " (x\(count))" : "")"
            + (item.isWeapon ? " ATK \(item.weaponAttack.lowerBound)-\(item.weaponAttack.upperBound)" : item.isArmor ? " DEF +\(item.armorDefense)" : "")
        let key = "\(index)-\(item.name)"
        let action = item.isWeapon || item.isArmor ? " Press Equip to equip." : usable ? " Press Use to consume one." : " Press Drop to discard."
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(shown).font(Theme.cinzel(11.5)).foregroundStyle(item.rarityColor.flatMap(webColor) ?? Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("\(item.name)\(stat)\(count > 1 ? " You have \(count)." : ""). \(Enchantments.describe(item).map { $0 + ". " } ?? "")\(item.desc)\(action)" as String)
                if !item.desc.isEmpty {
                    Button(openDetails.contains(key) ? "▲" : "?") {
                        if openDetails.contains(key) { openDetails.remove(key) } else {
                            openDetails.insert(key)
                            Feedback.announce("\(item.name). \(item.desc)")
                        }
                    }
                    .buttonStyle(SmallGhostStyle(color: Color(hex: 0x666666)))
                    .accessibilityLabel("Details for \(item.name): \(item.desc)" as String)
                }
                if item.isWeapon || item.isArmor {
                    Button("Equip") { model.useItem(at: index) }.buttonStyle(SmallGhostStyle(color: Theme.goldDim))
                        .accessibilityLabel("Equip \(item.name)" as String)
                } else if usable {
                    Button("Use") { model.useItem(at: index) }.buttonStyle(SmallGoldStyle())
                        .accessibilityLabel("Use \(item.name)" as String)
                } else if item.type == "relic" {
                    Text("Passive").font(Theme.cinzel(10.4)).foregroundStyle(Theme.ash).opacity(0.6)
                        .accessibilityLabel("\(item.name) — passive relic, always active" as String)
                } else {
                    Button("Drop") { model.drop(at: index) }.buttonStyle(SmallGhostStyle())
                        .accessibilityLabel("Drop \(item.name)" as String)
                }
                Button(fav ? "★" : "☆") { toggleFavorite(item.name) }
                    .font(.system(size: 12)).foregroundStyle(fav ? Color(hex: 0xffcc00) : Color(hex: 0x444444))
                    .padding(.vertical, 3).padding(.horizontal, 7).overlay(Rectangle().stroke(Color(hex: 0x2a2a2a)))
                    .accessibilityLabel(fav ? "Remove from favorites: \(item.name)" : "Add to favorites: \(item.name)")
            }
            if openDetails.contains(key) {
                Text(item.desc).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888)).lineSpacing(4)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0x050505)).overlay(Rectangle().stroke(Color(hex: 0x222222)))
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(Theme.bgStone).overlay(Rectangle().stroke(Theme.borderDim))
    }

    private func sortInventory() {
        model.sortInventory(favorites: favorites)
        Feedback.announce("Inventory sorted. Favorites first, then weapons, armor, potions, and materials.")
    }

    // MARK: Floor complete, flee, pause, run log, NG+ choice

    private var floorComplete: some View {
        let f = model.floorSummary
        let gold = max(0, run.gold - f.goldStart)
        return ZStack {
            Color.black.opacity(0.94).ignoresSafeArea().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("FLOOR \(run.floor) COMPLETE" as String).font(Theme.cinzel(9.6)).tracking(3.8).foregroundStyle(Color(hex: 0x446688))
                    .padding(.bottom, 6)
                Text(model.roomTitle.isEmpty ? "Floor \(run.floor)" : model.roomTitle).font(Theme.cinzel(16)).foregroundStyle(Color(hex: 0x88aacc))
                    .padding(.bottom, 16)
                VStack(alignment: .leading, spacing: 6) {
                    statLine("⚔️ Enemies killed: ", "\(f.kills)", Color(hex: 0xe0c080))
                    statLine("💥 Damage dealt: ", "\(f.damageDealt)", Color(hex: 0xe0c080))
                    statLine("🏆 Best hit: ", "\(f.bestHit)", Color(hex: 0xe0c080))
                    statLine("❤️ Damage taken: ", "\(f.damageTaken)", Color(hex: 0xcc4444))
                    statLine("💊 HP healed: ", "\(f.hpHealed)", Color(hex: 0x44cc44))
                    statLine("💰 Gold earned: ", "\(gold)", Color(hex: 0xe0c080))
                }
                .font(Theme.cinzel(10.9)).foregroundStyle(Color(hex: 0x909090))
                .padding(.bottom, 20)
                VStack(spacing: 10) {
                    Button { model.descend() } label: {
                        Text("⬇ Descend to Floor \(run.floor + 1)" as String).font(Theme.cinzel(12.5)).foregroundStyle(Color(hex: 0x88aacc))
                            .frame(maxWidth: .infinity).padding(14)
                            .background(Color(hex: 0x0a0a12)).overlay(Rectangle().stroke(Color(hex: 0x446688), lineWidth: 2))
                    }
                    .accessibilityLabel("Descend to floor \(run.floor + 1)" as String)
                    if model.canWander {
                        Button { model.wander() } label: {
                            Text("🗺 Wander This Floor").font(Theme.cinzel(12.5)).foregroundStyle(Color(hex: 0x888888))
                                .frame(maxWidth: .infinity).padding(14)
                                .background(Color(hex: 0x0a0800)).overlay(Rectangle().stroke(Color(hex: 0x443a10)))
                        }
                        .accessibilityLabel("Wander this floor, explore 3 more rooms")
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 380)
            .background(Color(hex: 0x08080a)).overlay(Rectangle().stroke(Color(hex: 0x444466)))
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityLabel("Floor \(run.floor) complete" as String)
        }
    }

    private func statLine(_ k: String, _ v: String, _ c: Color) -> some View {
        (Text(k) + Text(v).foregroundColor(c)).accessibilityElement(children: .combine)
    }

    private func askFlee() {
        askingFlee = true
        Feedback.announce("Flee dungeon? Press Flee to escape or Keep Fighting to continue. Your progress to floor \(run.floor) will be saved.")
    }

    /// #dg-hunter-row: how far behind the hunter is.
    private func hunterBar(_ dist: Int) -> some View {
        // Ears Only (hunterEars redraws this when it's switched)
        let hidden = hunterEars && AppSettings.hunterEarsOnly
        let color = Color(hex: hidden || dist >= 6 ? 0xcc4400 : dist >= 3 ? 0xff6600 : 0xff0000)
        let place = hidden ? "somewhere in the dark" : "\(dist) room\(dist == 1 ? "" : "s") away"
        return VStack(alignment: .leading, spacing: 4) {
            Text("🏹 Hunter: \(place)" as String).font(Theme.cinzel(10.4)).foregroundStyle(color)
            if !hidden { Bar(value: Double(dist) / 10, colors: [color, color], track: color.opacity(0.15), height: 4) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hunter: \(place)." as String)
    }

    /// #dg-corruption-row
    private func corruptionBar(_ c: Int) -> some View {
        let color = Color(hex: 0x7a207a)
        return VStack(alignment: .leading, spacing: 4) {
            Text("☠ Corruption: \(c)%" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xb060b0))
            Bar(value: Double(c) / 100, colors: [color, Color(hex: 0xb040b0)], track: color.opacity(0.15), height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Corruption: \(c) percent." as String)
    }

    /// 12.4: your Darkness from dealing Corruption (any potion clears it).
    private func darknessBar(_ d: Int) -> some View {
        let color = Color(hex: 0x5a3a8a)
        let bonus = Int(((CorruptionDamage.damageBonus(run) - 1) * 100).rounded())
        return VStack(alignment: .leading, spacing: 4) {
            Text("🌑 Darkness: \(d)" + (bonus > 0 ? " (+\(bonus)% damage)" : "") as String)
                .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x9a7ad0))
            Bar(value: Double(d) / 100, colors: [color, Color(hex: 0x8a5ad0)], track: color.opacity(0.15), height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Darkness \(d) of 100." + (bonus > 0 ? " You deal \(bonus) percent more damage." : "")
            + (d >= 50 ? " It may turn on you. A potion clears it." : "") as String)
    }

    /// #sanity-bar-wrap (Insane Mode).
    private func sanityBar(_ s: Int) -> some View {
        let color = Color(hex: s > 50 ? 0xff4444 : s > 25 ? 0xcc2222 : 0x880000)
        return VStack(alignment: .leading, spacing: 4) {
            Text("🕳️ Sanity: \(s)%" as String).font(Theme.cinzel(10.4)).foregroundStyle(color)
            Bar(value: Double(s) / 100, colors: [color, color.opacity(0.7)], track: color.opacity(0.15), height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sanity: \(s) percent." as String)
    }

    /// #corruption-bar-wrap: the Whispering Forest's meter.
    private func forestBar(_ c: Int) -> some View {
        let color = Color(hex: c < 50 ? 0x2d8a2d : c < 75 ? 0xa07000 : 0x8a0000)
        return VStack(alignment: .leading, spacing: 4) {
            Text("🌲 Forest Corruption: \(c)%" as String).font(Theme.cinzel(10.4)).foregroundStyle(color)
            Bar(value: Double(c) / 100, colors: [color, color.opacity(0.7)], track: color.opacity(0.15), height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Forest corruption: \(c) percent." as String)
    }

    /// #ov-medusa-choice
    private var medusaOverlay: some View {
        WebOverlay {
            Text("🐍").font(.system(size: 24)).accessibilityHidden(true)
            Text("MEDUSA IS DEFEATED").font(Theme.cinzel(9.6)).tracking(4).foregroundStyle(Color(hex: 0x909090))
            OverlayText(text: "She kneels. Her eyes are still closed. You have a choice.")
            VStack(spacing: 12) {
                Button("🛡 Raise the Shield") { model.medusaRaise() }
                    .buttonStyle(WebButtonStyle(kind: .red))
                    .accessibilityLabel("Raise the shield — reflect her gaze, end the fight")
                Button("🤝 Lower the Shield") { model.medusaLower() }
                    .buttonStyle(WebButtonStyle(kind: .gold))
                    .accessibilityLabel("Lower the shield — show mercy, she joins you")
            }
        }
    }

    /// showHunterChoice
    private var hunterOverlay: some View {
        WebOverlay(danger: true) {
            Text("🏹").font(.system(size: 32)).accessibilityHidden(true)
            OverlayTitle(text: "THE HUNTER IS HERE", red: true)
            OverlayText(text: "\(AppSettings.hunterEarsOnly ? "" : run.hunter?.dist == 1 ? "One room away. " : "Two rooms away. ")It has found you. You cannot outrun it forever. Choose now.")
            VStack(spacing: 12) {
                Button("⚔ FIGHT — Stand your ground. Face it.") { model.hunterFight() }
                    .buttonStyle(WebButtonStyle(kind: .red))
                    .accessibilityLabel("Fight the hunter")
                Button("🏃 RUN — Sprint away. Buy one more turn.") { model.hunterRun() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Run from the hunter. It will be one room behind you.")
            }
            Text("Running resets distance to 1. It will catch you next time.")
                .font(Theme.cinzel(9.6)).foregroundStyle(Color(hex: 0x909090))
        }
    }

    private var fleeOverlay: some View {
        WebOverlay(danger: true) {
            OverlayTitle(text: "Flee the Dungeon?", red: true)
            OverlayText(text: "\(run.name) is on floor \(run.floor). Your progress will be saved and you can return later.")
            HStack(spacing: 10) {
                Button("Flee") {
                    askingFlee = false
                    model.fleeDungeon()
                    router.goTo(.menu)
                    Feedback.announce("You fled the dungeon. Progress saved at floor \(run.floor).")
                }
                .buttonStyle(WebButtonStyle(kind: .red))
                Button("Keep Fighting") { askingFlee = false }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
            }
        }
    }

    /// Alt+R reads the status; I (or Ctrl+Shift+I) opens the inventory, K the
    /// Skill Book, C your stats, S saves, Escape closes them, and Backspace the pause
    /// menu, as in the web version.
    private var dungeonKeys: some View {
        Group {
            Button("Status") {
                Feedback.announce("Floor \(run.floor). \(run.dungeon). HP \(run.hp) of \(run.maxHp). SP \(run.sp). Gold \(run.gold).")
            }.keyboardShortcut("r", modifiers: .option)
            Button("Inventory") { toggleInventory() }.keyboardShortcut("i", modifiers: [])
            Button("Inventory ") { toggleInventory() }.keyboardShortcut("i", modifiers: [.control, .shift])
            Button("Pause") { openPause() }.keyboardShortcut(.delete, modifiers: [])
            // 12.1: K opens the Skill Book, C your stats, Escape closes them.
            Button("Skill book") { showSkillBook() }.keyboardShortcut("k", modifiers: [])
            Button("Character stats") { showStats = true }.keyboardShortcut("c", modifiers: [])
            Button("Save") { model.manualSave() }.keyboardShortcut("s", modifiers: [])
            Button("Close") {
                if skillBookOpen { skillBookOpen = false; Feedback.announce("Skill book closed.") }
                else if showStats { showStats = false }
                else if showInventory { toggleInventory() }
                else if showRunLog { showRunLog = false }
                else if askingGuide { askingGuide = false }
            }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// 12.4: Ask your Guide, with the run as it is right now.
    private func openGuide() {
        Sound.sfx("sfx-select")
        if guideChat == nil {
            let m = model
            guideChat = GuideChat(name: Guide.name(m.game.store), personality: m.run.guide ?? "encouraging") { [weak m] in
                guard let m else { return "" }
                return Self.situation(m)
            }
        }
        askingGuide = true
    }

    /// The run in plain words, for the Guide.
    static func situation(_ m: RunModel) -> String {
        let r = m.run
        var out = ["\(r.name), a level \(r.level) \(r.race) \(r.cls), on floor \(r.floor) of \(r.dungeon) (\(r.difficulty.rawValue)).",
                   "HP \(r.hp) of \(r.maxHp), SP \(r.sp) of \(r.maxSp), \(r.gold) gold, \(r.lives) lives left."]
        if let w = r.equippedWeapon { out.append("Weapon: \(w.name)" + (Enchantments.describe(w).map { " (\($0))" } ?? "") + ".") }
        if let a = r.equippedArmor { out.append("Armor: \(a.name)" + (Enchantments.describe(a).map { " (\($0))" } ?? "") + ".") }
        let potions = r.inventory.filter { $0.type == "potion" }.count
        out.append("Potions: \(potions). Items carried: \(r.inventory.prefix(12).map(\.name).joined(separator: ", ")).")
        let skills = m.skills.map { "\($0.name) (\(m.skillCost($0)) SP): \($0.desc)" }
        if !skills.isEmpty { out.append("Skills: " + skills.prefix(6).joined(separator: " | ")) }
        if let d = r.darkness, d > 0 { out.append("The player's Darkness (corruption) is \(d) of 100.") }
        if let e = r.enemy, m.phase == .fighting {
            var line = "Fighting \(e.name)\(e.isBoss ? " (the boss)" : e.isElite ? " (an elite)" : ""), \(e.hp) of \(e.maxHp) HP, hits for \(e.atk.lowerBound) to \(e.atk.upperBound)."
            if let desc = e.desc { line += " \(desc)" }
            if let known = DamageTypes.bestiaryLine(e.name, store: m.game.store) { line += " What the player has learned: \(known)." }
            else { line += " The player hasn't learned its weaknesses yet; trying different damage types finds them." }
            out.append(line)
        } else {
            out.append("Not in a fight right now.")
        }
        return out.joined(separator: "\n")
    }

    /// 12.4: a controller button, as the matching on-screen button would act.
    private func padPressed(_ b: PadButton) {
        switch b {
        case .menu: openPause(); return
        case .options: toggleInventory(); return
        case .rb:
            Feedback.announce("Floor \(run.floor). \(run.dungeon). HP \(run.hp) of \(run.maxHp). SP \(run.sp). Gold \(run.gold)."
                + (run.enemy.map { e in " Fighting \(e.name), \(e.hp) HP." } ?? ""))
            return
        default: break
        }
        switch model.phase {
        case .fighting:
            guard !model.clockTicking else { Feedback.announce("Wait for the clock."); return }
            switch b {
            case .a: model.act(.attack)
            case .x: model.act(.heavy)
            case .b: model.act(.defend)
            case .y: drinkPotion()
            case .rt:
                if let g = model.gun { model.shoot(g) } else { Feedback.announce("You don't have a gun equipped.") }
            case .lb: examine()
            case .lt:
                if run.enemy?.isBoss == true { Feedback.announce("You can't flee from a boss.") } else { model.act(.flee) }
            case .up, .right, .down, .left:
                let i = [PadButton.up, .right, .down, .left].firstIndex(of: b) ?? 0
                guard model.skills.indices.contains(i) else { Feedback.announce("No skill in slot \(i + 1)."); return }
                let sk = model.skills[i]
                if model.skillCost(sk) > run.sp { Feedback.announce("Not enough SP for \(sk.name).") } else { model.useSkill(sk.effect) }
            default: break
            }
        case .exploring:
            switch b {
            case .up: model.move("north")
            case .down: model.move("south")
            case .left: model.move("west")
            case .right: model.move("east")
            case .a: model.search()
            case .y: model.audioMap()
            case .x: if model.threeD { model.echoLocate() }
            default: break
            }
        case .floorCleared:
            if b == .a { model.descend() }
        default:
            if b == .a { Feedback.announce("Use the screen to choose here.") }
        }
    }

    private func openPause() {
        if fighting { Feedback.announce("Cannot pause during combat. Finish the fight first."); return }
        paused = true
        SpatialAudio.shared.stopHunterSteps()
        Feedback.announce("Game paused. \(run.name). Floor \(run.floor).\(run.hunter.map { AppSettings.hunterEarsOnly ? " The hunter is still out there." : " Hunter is \($0.dist) rooms away." } ?? "") Total playtime: \(Playtime.spoken(ms: PlaytimeClock.shared.totalMs)). Options: Resume, Save, Settings, Quests, Main Menu.")
    }

    private var pauseOverlay: some View {
        WebOverlay {
            OverlayTitle(text: "⏸ Paused")
            VStack(spacing: 2) {
                Text(run.name).font(Theme.cinzel(14)).foregroundStyle(Color(hex: 0xe0c080))
                Text("Floor \(run.floor) · \(run.dungeon) · \(run.hp) HP" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888))
                Text("🕐 Total playtime: \(Playtime.format(ms: PlaytimeClock.shared.totalMs))" as String)
                    .font(Theme.cinzel(9.6)).foregroundStyle(Color(hex: 0x909090))
                    .accessibilityLabel("Total playtime: \(Playtime.spoken(ms: PlaytimeClock.shared.totalMs))" as String)
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 8) {
                Button("▶ Resume") { paused = false; Feedback.announce("Resumed.") }
                    .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
                Button("💾 Save") { model.manualSave() }.buttonStyle(WebButtonStyle(kind: .ghost))
                Button("⚙ Settings") { paused = false; showSettings = true }.buttonStyle(WebButtonStyle(kind: .ghost))
                Button("✨ Spirits") { paused = false; showSpirits = true }.buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Your spirits — switch your spirit companion")
                Button("💬 Guide: \(run.guide == nil ? "OFF" : "ON")" as String) { model.toggleGuide() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Guide, \(model.guideName): \(run.guide == nil ? "off" : "on"). Double tap to turn \(run.guide == nil ? "on" : "off")." as String)
                Button("🏹 Hunter: \(run.hunter == nil ? "OFF" : "ON")" as String) { model.toggleHunter() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Hunter Mode: \(run.hunter == nil ? "off" : "on"). Double tap to turn \(run.hunter == nil ? "on" : "off")." as String)
                Button("👂 Hunter Ears Only: \(hunterEars ? "ON" : "OFF")" as String) { RunModel.toggleHunterEars() }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Hunter Ears Only, hides his distance: \(hunterEars ? "on" : "off")." as String)
                Button("📜 Quests") { paused = false; model.fleeDungeon(); router.goTo(.quests) }.buttonStyle(WebButtonStyle(kind: .ghost))
                Button("🏠 Main Menu") {
                    paused = false
                    model.fleeDungeon()
                    router.goTo(.menu)
                    Feedback.announce("Returned to main menu. Progress saved.")
                }
                .buttonStyle(WebButtonStyle(kind: .ghost))
            }
        }
    }

    private var runLogOverlay: some View {
        ZStack {
            Color.black.opacity(0.9).ignoresSafeArea().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("📜 Run Log").font(Theme.decorative(16)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.log) { line in
                            Text(line.text).font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                Button("← Close") { showRunLog = false }.buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
                    .accessibilityLabel("Close run log")
            }
            .padding(20)
            .frame(maxWidth: 500, maxHeight: 600)
            .background(Color(hex: 0x0a0800)).overlay(Rectangle().stroke(Theme.borderDim))
            .padding(16)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { Feedback.announce("Run log. \(model.log.count) entries, newest first.") }
    }

    private func eventOverlay(_ ev: Encounters.Event) -> some View {
        WebOverlay {
            OverlayTitle(text: ev.title)
            OverlayText(text: ev.text)
            // The choices scroll if they don't all fit (four long relics on a small phone).
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(ev.choices.enumerated()), id: \.offset) { i, label in
                        Button(label) { model.chooseEvent(i) }
                            .buttonStyle(WebButtonStyle(kind: .gold))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxHeight: 420)
        }
    }

    private var ngPlusChoice: some View {
        WebOverlay {
            OverlayTitle(text: "⬆ Your Journey Continues")
            OverlayText(text: "The dungeon has been conquered. What will you do?")
            VStack(spacing: 10) {
                if model.canContinueJourney {
                    Button {
                        choosingPath = false
                        model.continueJourney()
                    } label: {
                        VStack(spacing: 3) {
                            Text("➡ Continue Journey")
                            Text("Descend deeper — face the next dungeon").font(Theme.crimson(11, italic: true)).textCase(nil)
                        }
                    }
                    .buttonStyle(WebButtonStyle(kind: .gold))
                    .accessibilityLabel("Continue Journey — move to the next dungeon with your current character")
                }
                Button {
                    choosingPath = false
                    model.startNewGamePlus()
                } label: {
                    VStack(spacing: 3) {
                        Text("🔄 New Game+")
                        Text("Replay this dungeon — harder enemies await").font(Theme.crimson(11, italic: true)).textCase(nil)
                    }
                }
                .buttonStyle(WebButtonStyle(kind: .gold))
                .accessibilityLabel("New Game Plus — replay this dungeon with harder enemies, keep your character")
                // 12.1: or any dungeon you've unlocked, normal or New Game+.
                Button {
                    choosingPath = false
                    choosingDungeon = true
                } label: {
                    VStack(spacing: 3) {
                        Text("🗺 Choose a Dungeon")
                        Text("Pick any dungeon you've unlocked — normal or New Game+").font(Theme.crimson(11, italic: true)).textCase(nil)
                    }
                }
                .buttonStyle(WebButtonStyle(kind: .gold))
                .accessibilityLabel("Choose a Dungeon — pick any dungeon you've unlocked, normal or New Game Plus")
                Button("Decide Later") { choosingPath = false }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Decide later and return to the end screen")
            }
        }
    }

    private func notYet(_ what: String) {
        Sound.sfx("sfx-select")
        Feedback.announce("\(what) isn't in the Swift version yet. Coming soon.")
    }
}

// MARK: - Pieces

/// A thin rounded progress bar like .dg-hp-bar and .dg-xp-bar.
struct Bar: View {
    let value: Double
    let colors: [Color]
    let track: Color
    let height: CGFloat

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.4), value: value)
        .accessibilityHidden(true)
    }
}

/// .dg-btn, .dg-btn.accent, .dg-act-btn, .dg-act-btn.red, .dg-combat-btn and .dg-skill-btn
struct DungeonButtonStyle: ButtonStyle {
    enum Kind { case compass, compassAccent, action, red, combat, skill }
    let kind: Kind
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        let (fg, bg, border): (Color, Color, Color) = {
            switch kind {
            case .compass: return (down ? Theme.goldBright : Theme.ash, down ? Color(hex: 0x231c12) : Theme.bgStone, down ? Theme.goldDim : Theme.borderDim)
            case .compassAccent: return (down ? Theme.goldBright : Theme.goldDim, down ? Color(hex: 0x231c12) : Theme.bgStone, Theme.borderGlow)
            case .action: return (down ? Theme.gold : Theme.ash, Theme.bgStone, down ? Theme.goldDim : Theme.borderDim)
            case .red: return (down ? Color(hex: 0xe0a0a0) : Color(hex: 0xc08080), down ? Theme.blood.opacity(0.15) : Theme.bgStone, Theme.blood)
            case .combat: return (down ? Color(hex: 0xf0c0c0) : Color(hex: 0xd4a0a0), Theme.blood.opacity(down ? 0.25 : 0.1), down ? Theme.bloodBright : Theme.blood)
            case .skill: return (down ? Color(hex: 0xc0b0f0) : Color(hex: 0xa090e0),
                                 Color(red: 80 / 255, green: 60 / 255, blue: 160 / 255).opacity(down ? 0.3 : 0.15),
                                 down ? Color(hex: 0x7060c0) : Color(hex: 0x4a3890))
            }
        }()
        configuration.label
            .font(Theme.cinzel(10.9))
            .tracking(kind == .combat || kind == .skill ? 1.1 : 0.9)
            .textCase(.uppercase)
            .foregroundStyle(fg)
            .multilineTextAlignment(.center)
            .padding(.vertical, 10)
            .padding(.horizontal, kind == .compass || kind == .compassAccent ? 6 : kind == .skill ? 14 : 16)
            .frame(maxWidth: kind == .compass || kind == .compassAccent ? .infinity : nil, minHeight: 44)
            .background(bg)
            .overlay(Rectangle().stroke(border))
            .opacity(enabled ? 1 : (kind == .skill ? 0.3 : 0.35))
    }
}

struct SmallGhostStyle: ButtonStyle {
    var color: Color = Theme.ash
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.cinzel(10)).tracking(1.5).textCase(.uppercase)
            .foregroundStyle(configuration.isPressed ? Theme.textPrimary : color)
            .padding(.vertical, 3).padding(.horizontal, 8).frame(minHeight: 32)
            .overlay(Rectangle().stroke(configuration.isPressed ? Theme.ash : Theme.borderDim))
    }
}

struct SmallGoldStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.cinzel(10.4, weight: .bold)).tracking(1.5).textCase(.uppercase)
            .foregroundStyle(Theme.bgVoid)
            .padding(.vertical, 3).padding(.horizontal, 10).frame(minHeight: 32)
            .background(configuration.isPressed ? Theme.goldBright : Theme.gold)
    }
}

/// #dg-tut-banner: a first-run tip, with a bar that drains until it goes.
struct TipBanner: View {
    let text: String
    let seconds: Double
    let dismiss: () -> Void
    @State private var left: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(Language.t(text)).font(Theme.cinzel(11)).foregroundStyle(Color(hex: 0xaadd44)).lineSpacing(4)
                Spacer(minLength: 0)
                Button("✕", action: dismiss).font(Theme.cinzel(12)).foregroundStyle(Color(hex: 0x668833))
                    .accessibilityLabel("Dismiss tip")
            }
            GeometryReader { g in
                Rectangle().fill(Color(hex: 0x446600)).frame(width: g.size.width * left, height: 2)
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 8).padding(.horizontal, 14)
        .background(Color(hex: 0x0a0c00)).overlay(Rectangle().stroke(Color(hex: 0x446600)))
        .id(text)
        .onAppear {
            left = 1
            withAnimation(.linear(duration: seconds)) { left = 0 }
        }
    }
}

/// #rhythm-game-overlay: "Answer the Call".
struct RhythmOverlay: View {
    @ObservedObject var model: RunModel
    let stage: RunModel.RhythmStage

    private var status: String {
        switch stage {
        case .listen, .beat: return "Listen to the beats..."
        case .tap: return "Now tap — match the rhythm!"
        case .won: return "✓ You answered. The abyss is not done with you yet."
        case .lost: return "✗ You hesitated. The abyss does not forgive."
        }
    }

    private func pip(_ i: Int) -> Color {
        switch stage {
        case .beat(let b): return b == i ? Color(hex: 0x4488ff) : Color(hex: 0x111111)
        case .tap: return i <= model.rhythmTaps ? Color(hex: 0x44cc44) : Color(hex: 0x111111)
        case .won: return Color(hex: 0xccaa00)
        case .lost: return Color(hex: 0xcc0000)
        case .listen: return Color(hex: 0x111111)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.98).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("THE ABYSS SPEAKS").font(Theme.cinzel(10.4)).tracking(4).foregroundStyle(Color(hex: 0x4444cc))
                Text("Answer the Call").font(Theme.decorative(25)).foregroundStyle(Color(hex: 0x4488ff))
                    .shadow(color: Color(hex: 0x4488ff).opacity(0.6), radius: 15)
                    .accessibilityAddTraits(.isHeader)
                Text("\"You have come far. Let us see if you deserve to leave.\"")
                    .font(Theme.crimson(15, italic: true)).foregroundStyle(Color(hex: 0x8899bb)).multilineTextAlignment(.center)
                Text(status).font(Theme.cinzel(14.4)).foregroundStyle(Color(hex: 0xaabbdd)).frame(minHeight: 28)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    ForEach(1...3, id: \.self) { i in
                        Circle().fill(pip(i)).frame(width: 28, height: 28).overlay(Circle().stroke(Color(hex: 0x334466), lineWidth: 2))
                    }
                }
                .accessibilityHidden(true)
                Button { model.rhythmTap() } label: {
                    Text("🌊 TAP TO THE BEAT").font(Theme.decorative(16)).tracking(1.6).foregroundStyle(Color(hex: 0x88aaff))
                        .frame(maxWidth: .infinity).padding(22)
                        .background(Color(hex: 0x0a0a1a)).overlay(Rectangle().stroke(Color(hex: 0x4488ff), lineWidth: 2))
                }
                .accessibilityLabel("Tap to the beat")
                .accessibilityHint("Double tap three times, matching the three beats.")
                Text("VoiceOver: double tap to the beat").font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x334466))
            }
            .frame(maxWidth: 380).padding(28)
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// 12.5: the Echo Chamber. Four note buttons, low on the left to high on
/// the right, like the notes themselves; listen, then play them back.
struct EchoChamberOverlay: View {
    @ObservedObject var model: RunModel
    let game: EchoChamber.Game
    @AccessibilityFocusState private var playFocused: Bool

    private static let colors: [UInt32] = [0x4466cc, 0x44aa88, 0xccaa44, 0xcc5566]

    private var status: String {
        if model.echoPlaying { return "Listen…" }
        if game.entered > 0 { return "\(game.entered) of \(game.length) notes" }
        return game.listens == 0 ? "Press Play the notes" : "Your turn: \(game.length) notes"
    }

    private var playLabel: String {
        switch game.listens {
        case 0: return "Play the notes"
        case 1: return "Hear them once more"
        default: return "No more listening this round"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.98).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("ROUND \(game.round + 1) OF \(EchoChamber.rounds)").font(Theme.cinzel(10.4)).tracking(4)
                    .foregroundStyle(Color(hex: 0x8877cc))
                Text("The Echo Chamber").font(Theme.decorative(25)).foregroundStyle(Color(hex: 0xaa99ff))
                    .shadow(color: Color(hex: 0xaa99ff).opacity(0.5), radius: 14)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel("The Echo Chamber. Round \(game.round + 1) of \(EchoChamber.rounds), \(game.length) notes. \(game.missesLeft) wrong note\(game.missesLeft == 1 ? "" : "s") left.")
                Text(status).font(Theme.cinzel(14.4)).foregroundStyle(Color(hex: 0xccc0ee)).frame(minHeight: 28)
                    .accessibilityHidden(true)
                HStack(spacing: 10) {
                    ForEach(0..<EchoChamber.notes, id: \.self) { n in
                        Button { model.echoPress(n) } label: {
                            VStack(spacing: 6) {
                                Text("♪").font(.system(size: 26))
                                Text(EchoChamber.noteNames[n]).font(Theme.cinzel(10)).multilineTextAlignment(.center)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .background(Color(hex: Self.colors[n]).opacity(model.echoLit == n ? 1 : 0.28))
                            .overlay(Rectangle().stroke(Color(hex: Self.colors[n]), lineWidth: 2))
                            .scaleEffect(model.echoLit == n ? 1.08 : 1)
                            .animation(.easeOut(duration: 0.12), value: model.echoLit)
                        }
                        .disabled(model.echoPlaying)
                        .accessibilityLabel(EchoChamber.noteNames[n])
                        .accessibilityHint(["From the far left.", "From the left.", "From the right.", "From the far right."][n])
                    }
                }
                Button { model.echoListen() } label: {
                    Text("▶ " + playLabel).font(Theme.decorative(15)).tracking(1.2).foregroundStyle(Color(hex: 0xccbbff))
                        .frame(maxWidth: .infinity).padding(18)
                        .background(Color(hex: 0x120c22)).overlay(Rectangle().stroke(Color(hex: 0x8877cc), lineWidth: 2))
                }
                .disabled(model.echoPlaying || !game.canListen)
                .accessibilityLabel(playLabel)
                .accessibilityFocused($playFocused)
                Text("Wrong notes left: \(String(repeating: "● ", count: game.missesLeft))\(String(repeating: "○ ", count: EchoChamber.maxMisses - game.missesLeft))")
                    .font(Theme.cinzel(11)).foregroundStyle(Color(hex: 0xaa6677))
                    .accessibilityLabel("\(game.missesLeft) wrong note\(game.missesLeft == 1 ? "" : "s") left")
            }
            .frame(maxWidth: 440).padding(24)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { playFocused = true } }
        // A new round or a wrong note: back to Play the notes.
        .onChange(of: "\(game.round)-\(game.misses)") { _ in playFocused = true }
    }
}

/// #true-ending-overlay: the lines fade in one by one, then the title.
private struct TrueEndingOverlay: View {
    @ObservedObject var model: RunModel
    @EnvironmentObject var router: Router
    @State private var shown = 0
    @State private var titled = false
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(0..<shown, id: \.self) { i in
                        Text(TrueEnding.lines[i].0).font(Theme.crimson(17, italic: true))
                            .foregroundStyle(Color(hex: 0xb0a080)).multilineTextAlignment(.center)
                            .transition(.opacity)
                    }
                    if titled {
                        Text(TrueEnding.title).font(Theme.decorative(30)).tracking(4).foregroundStyle(Theme.gold)
                            .padding(.top, 20).accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($focus)
                        Text(TrueEnding.subtitle).font(Theme.cinzel(14)).foregroundStyle(Color(hex: 0xe0c080))
                            .multilineTextAlignment(.center)
                        VStack(spacing: 10) {
                            Button("📜 View Credits") { close(.credits) }.buttonStyle(WebButtonStyle(kind: .gold))
                                .accessibilityLabel("View credits")
                            Button("🏠 Return Home") { close(.menu) }.buttonStyle(WebButtonStyle(kind: .ghost))
                                .accessibilityLabel("Return home")
                        }
                        .padding(.top, 20)
                    }
                }
                .padding(30)
                .frame(maxWidth: .infinity)
                .animation(.easeIn(duration: 1), value: shown)
                .animation(.easeIn(duration: 1.5), value: titled)
            }
        }
        .onAppear(perform: play)
    }

    private func play() {
        for (i, line) in TrueEnding.lines.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + line.1) {
                shown = max(shown, i + 1)
                Feedback.announce(line.0)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + TrueEnding.titleAt) {
            titled = true
            Feedback.announce("Dungeon Master. \(TrueEnding.subtitle)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { focus = true }
        }
    }

    private func close(_ s: Router.Screen) {
        model.trueEnding = false
        router.goTo(s)
    }
}

/// The run start quote and the dungeon intro: a dark card that fades on its own.
/// VoiceOver hears it as an announcement, so the card itself stays out of the way.
private struct StartCardOverlay: View {
    let card: RunModel.Card
    let skip: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            // 12.1: long text at large sizes scrolls instead of being cut off.
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
        }
        .transition(.opacity)
        .onTapGesture(perform: skip)
        .accessibilityHidden(true)
    }

    private var content: some View {
            VStack(spacing: 16) {
                Text(card.eyebrow).font(Theme.cinzel(9.6)).tracking(5).foregroundStyle(Theme.goldDim)
                if !card.title.isEmpty {
                    Text(card.title).font(Theme.decorative(24)).foregroundStyle(Theme.gold).multilineTextAlignment(.center)
                }
                Text(card.text).font(Theme.cinzel(16).italic()).foregroundStyle(Theme.ashLight)
                    .multilineTextAlignment(.center).lineSpacing(6).frame(maxWidth: 400)
                if let b = card.byline {
                    Text(b).font(Theme.decorative(12)).foregroundStyle(Theme.goldDim).padding(.top, 4)
                }
            }
            .padding(30)
            .frame(maxWidth: .infinity)
    }
}

/// #boss-preview-overlay: who the boss is, then ⚔ Face It.
private struct BossPreviewOverlay: View {
    let card: RunModel.Card
    let dismiss: () -> Void
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.94).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(card.eyebrow).font(Theme.cinzel(9.6)).tracking(4).foregroundStyle(Color(hex: 0xcc4444))
                Text(card.title).font(Theme.decorative(24)).foregroundStyle(Color(hex: 0xff6644))
                    .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(card.text).font(Theme.crimson(16, italic: true)).foregroundStyle(Theme.ashLight)
                    .multilineTextAlignment(.center).frame(maxWidth: 420)
                if let b = card.byline {
                    Text(b).font(Theme.cinzel(11)).foregroundStyle(Color(hex: 0xcc4444)).padding(.top, 6)
                }
                Button("⚔ Face It", action: dismiss).buttonStyle(WebButtonStyle(kind: .red))
                    .accessibilityLabel("Face the boss")
                    .accessibilityFocused($focus)
                    .padding(.top, 8)
            }
            .padding(30)
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focus = true } }
    }
}

/// The boss timer, the only part of the dungeon screen that redraws every second.
private struct BossClockText: View {
    @ObservedObject var clock: BossClock

    var body: some View {
        if let t = clock.left {
            Text("⏱ \(t / 60):\(String(format: "%02d", t % 60))" as String).font(Theme.cinzel(11.5, weight: .bold))
                .foregroundStyle(Color(hex: t <= 30 ? 0xff4444 : t <= 60 ? 0xffaa00 : 0xa0e0ff))
        }
    }
}

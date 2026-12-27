import SwiftUI
import UIKit
import DungeonCore

/// The web version's #settings-screen: a list of categories, each opening
/// its own panel.
@MainActor
struct WebSettingsView: View {
    @EnvironmentObject var game: GameModel
    @StateObject private var webImport = WebImportFlow()
    /// Signing in or out shows or hides Developer Tools right away.
    @ObservedObject private var account = CloudAccount.shared
    /// The run in progress, when opened from the dungeon (for Developer Tools).
    var run: RunModel? = nil
    let close: () -> Void
    @State private var panel: String?
    @State private var confirmingReset = false

    @AppStorage("swift_haptics") private var haptics = true
    @AppStorage("swift_class_traits") private var classTraits = true
    @AppStorage("swift_shake") private var shakeAttack = false
    /// 12.8: listen for a move after every turn in fights (off unless chosen).
    @AppStorage("swift_auto_voice") private var autoVoice = false
    @AppStorage("swift_music_on") private var musicOn = true
    @AppStorage("swift_sfx_on") private var sfxOn = true
    @AppStorage("swift_ambient_on") private var ambientOn = true
    @AppStorage("swift_music_volume") private var musicVolume = 0.7
    @AppStorage("swift_sfx_volume") private var sfxVolume = 0.8
    @AppStorage("swift_narrator_volume") private var narratorVolume = 1.0
    @AppStorage("swift_ambient_volume") private var ambientVolume = 0.35
    @AppStorage("swift_verbose_rooms") private var verboseRooms = true
    @AppStorage("swift_combat_announcements") private var combatAnnouncements = true
    @AppStorage("swift_brief_combat") private var briefCombat = false
    @AppStorage("swift_classic_menu") private var classicMenu = false
    @AppStorage("swift_earcons") private var earcons = true
    @State private var refreshCommandCenter = false
    @State private var threeD = false
    @State private var runModifiers = true
    @State private var td = ThreeDMode.Settings()

    struct Category {
        let id: String
        let icon: String
        let name: String
        let desc: String
        let label: String
        var tag: String? = nil
    }

    static let categories: [Category] = [
        Category(id: "audio", icon: "🔊", name: "Audio", desc: "Music, sound effects, ambient sounds", label: "Audio settings"),
        Category(id: "accessibility", icon: "♿", name: "Accessibility", desc: "Screen reader, motion, announcements", label: "Accessibility settings"),
        Category(id: "language", icon: "🌍", name: "Language", desc: "Game language and translation", label: "Language settings"),
        Category(id: "gameplay", icon: "🎮", name: "Gameplay", desc: "Run modifiers, menu items, game features",
                 label: "Gameplay settings — run modifiers and menu customization"),
        Category(id: "account", icon: "☁", name: "Account", desc: "iCloud backup, cloud saves · Alpha", label: "Account and iCloud backup settings, alpha feature", tag: "ALPHA"),
        Category(id: "general", icon: "⚙️", name: "General", desc: "Game info, save data, export and import",
                 label: "General settings, game info, save data, export and import"),
        Category(id: "dev", icon: "🔧", name: "Developer Tools", desc: "Testing and debug options", label: "Developer Tools, password protected"),
        Category(id: "chat", icon: "💬", name: "Chat", desc: "Global chat, username, notifications", label: "Chat settings — global chat username and preferences"),
        Category(id: "notifications", icon: "🔔", name: "Notifications", desc: "Choose what the game notifies you about",
                 label: "Notification settings — choose what the game notifies you about"),
        Category(id: "beta", icon: "🧪", name: "Beta Features", desc: "Experimental features — test before they go live",
                 label: "Beta Features — experimental features you can test", tag: "BETA"),
        Category(id: "3dmode", icon: "🧊", name: "3D Settings", desc: "Graphics and performance options for 3D Mode",
                 label: "3D Settings — adjust graphics and performance for 3D Mode"),
        Category(id: "support", icon: "🆘", name: "Support", desc: "Get help, report a bug, or contact us",
                 label: "Support — get help, report a bug, or contact us"),
        Category(id: "feedback", icon: "💬", name: "Send Feedback", desc: "Report a bug or suggest a feature",
                 label: "Send Feedback — report a bug or suggest a feature without leaving the app"),
    ]

    static let panelNames = ["audio": "Audio", "language": "Language", "accessibility": "Accessibility", "gameplay": "Gameplay",
                             "account": "Account", "chat": "Chat", "dev": "Developer Tools", "general": "General",
                             "beta": "Beta Features", "3dmode": "3D", "notifications": "Notification",
                             "feedback": "Send Feedback", "hidemenu": "Hide Menu Items"]

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            WebBackground().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let p = panel { panelView(p) } else { main }
                }
                .padding(.horizontal, 20).padding(.top, 40).padding(.bottom, 60)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            if confirmingReset { resetOverlay }
        }
        .foregroundStyle(Theme.textPrimary)
        .accessibilityAddTraits(.isModal)
        .webImportAlerts(webImport, game: game)
        .onAppear {
            threeD = ThreeDMode.isOn(game.store)
            td = ThreeDMode.settings(game.store)
        }
    }

    private func back(_ label: String, action: @escaping () -> Void) -> some View {
        Button("← Back", action: action)
            .buttonStyle(BackButtonStyle())
            .padding(.bottom, 20)
            .accessibilityLabel(label)
    }

    // MARK: Categories

    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            back("Close settings and return") { close() }
            Text("⚙ Settings").font(Theme.decorative(19.2)).foregroundStyle(Theme.gold).padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            Text("Choose a category to customize your experience.").font(Theme.crimson(13.1, italic: true))
                .foregroundStyle(Theme.textSecondary).padding(.bottom, 24)
            VStack(spacing: 10) {
                // 3D Settings only shows while 3D Mode is on.
                ForEach(Self.categories.filter { ($0.id != "3dmode" || threeD) && ($0.id != "dev" || (CloudAccount.shared.isDeveloper && !DevToolsPanel.locked)) }, id: \.id) { c in
                    Button { open(c.id) } label: {
                        HStack(spacing: 16) {
                            Text(c.icon).font(.system(size: 24)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(c.name).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                                        // One long word ("Accessibility") shrinks a little instead of breaking.
                                        .lineLimit(1).minimumScaleFactor(0.6)
                                    if let t = c.tag { Text(t).font(Theme.cinzel(8.8)).foregroundStyle(Theme.goldDim) }
                                }
                                Text(c.desc).font(Theme.crimson(12, italic: true)).foregroundStyle(Theme.textDim)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("›").font(Theme.cinzel(12)).foregroundStyle(Theme.textDim).accessibilityHidden(true)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 16).padding(.horizontal, 20)
                        .background(Theme.bgPanel)
                        .overlay(Rectangle().stroke(Theme.borderDim))
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.borderGlow).frame(width: 3) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.label)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func open(_ id: String) {
        if id == "support", let u = URL(string: "https://dungen-descent.org/support") {
            UIApplication.shared.open(u)
            return
        }
        guard ["audio", "accessibility", "gameplay", "general", "account", "chat", "beta", "3dmode",
               "notifications", "feedback", "hidemenu", "dev", "language"].contains(id) else {
            Sound.sfx("sfx-select")
            let name = Self.categories.first { $0.id == id }?.name ?? id
            Feedback.announce("\(name) settings aren't in the Swift version yet. Coming soon.")
            return
        }
        panel = id
        Feedback.announce("\(Self.panelNames[id] ?? id) settings opened.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    // MARK: Panels

    @ViewBuilder
    private func panelView(_ id: String) -> some View {
        back("Back to settings") {
            panel = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        }
        switch id {
        case "audio": audio
        case "accessibility": accessibility
        case "gameplay": gameplay
        case "account": AccountPanel()
        case "chat": ChatSettingsPanel(store: game.store)
        case "beta": beta
        case "3dmode": settings3D
        case "notifications": NotificationsPanel()
        case "feedback": FeedbackPanel()
        case "hidemenu": HideMenuPanel()
        case "dev":
            // Only signed in as the developer; the password is the second lock.
            if CloudAccount.shared.isDeveloper { DevToolsPanel(run: run) { panel = nil } } else { general }
        case "language": LanguagePanel()
        default: general
        }
    }

    private func title(_ t: String) -> some View {
        Text(t).font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).padding(.bottom, 20)
            .accessibilityAddTraits(.isHeader)
    }

    private var audio: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("🔊 Audio")
            volumeRow("Music", on: $musicOn, volume: $musicVolume, toggleLabel: "Music toggle", volumeLabel: "Music volume")
            Text("📱 On iPhone, use your device volume buttons to control audio levels.")
                .font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x909090)).padding(.bottom, 14)
            divider
            volumeRow("Sound Effects", on: $sfxOn, volume: $sfxVolume, toggleLabel: "Sound effects toggle", volumeLabel: "Sound effects volume")
            divider
            volumeRow("Ambient Sound", on: $ambientOn, volume: $ambientVolume, toggleLabel: "Ambient sound toggle", volumeLabel: "Ambient volume")
            divider
            VStack(alignment: .leading, spacing: 8) {
                Text("Narrator").font(Theme.cinzel(11.2)).tracking(3.4).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                    .accessibilityHidden(true)
                HStack(spacing: 12) {
                    Text("VOL").font(Theme.cinzel(10.4)).foregroundStyle(Theme.textDim).accessibilityHidden(true)
                    VolumeSlider(label: "Narrator volume, for Lewis and the Hunting Grounds narrator", value: $narratorVolume)
                        .tint(Theme.gold)
                    Text("\(Int((narratorVolume * 100).rounded()))" as String).font(Theme.cinzel(11.2)).foregroundStyle(Theme.ash)
                        .frame(width: 30, alignment: .trailing).accessibilityHidden(true)
                }
            }
            .padding(.bottom, 4)
            divider
            toggleRow("Vibration", isOn: $haptics, label: "Vibration toggle")
            divider
            toggleRow("Shake to Attack", isOn: $shakeAttack, label: "Shake to attack toggle. In a fight, shake to attack; shake hard to use a skill.")
                .padding(.bottom, 18)
            // The same My Tracks as the music player: files, links, YouTube, Apple Music.
            MyTracksSection()
                .padding(14).background(Color(hex: 0x0a0814)).overlay(Rectangle().stroke(Color(hex: 0x332255)))
        }
        .onChange(of: musicOn) { _ in Sound.settingsChanged() }
        .onChange(of: ambientOn) { _ in Sound.settingsChanged() }
        .onChange(of: musicVolume) { _ in Sound.settingsChanged() }
        .onChange(of: ambientVolume) { _ in Sound.settingsChanged() }
        .onChange(of: sfxVolume) { _ in Sound.sfx("sfx-select") }
    }

    private var divider: some View {
        Rectangle().fill(Theme.borderDim).frame(height: 1).padding(.vertical, 14).accessibilityHidden(true)
    }

    private func volumeRow(_ name: String, on: Binding<Bool>, volume: Binding<Double>, toggleLabel: String, volumeLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(Theme.cinzel(11.2)).tracking(3.4).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                    .accessibilityHidden(true)
                Spacer()
                Button(on.wrappedValue ? "On" : "Off") {
                    on.wrappedValue.toggle()
                    Feedback.announce("\(name) \(on.wrappedValue ? "on" : "off").")
                }
                .buttonStyle(ToggleButtonStyle(on: on.wrappedValue))
                .accessibilityLabel("\(toggleLabel) currently \(on.wrappedValue ? "on" : "off")" as String)
            }
            HStack(spacing: 12) {
                Text("VOL").font(Theme.cinzel(10.4)).foregroundStyle(Theme.textDim).accessibilityHidden(true)
                VolumeSlider(label: volumeLabel, value: volume)
                    .tint(Theme.gold)
                Text("\(Int((volume.wrappedValue * 100).rounded()))" as String).font(Theme.cinzel(11.2)).foregroundStyle(Theme.ash)
                    .frame(width: 30, alignment: .trailing).accessibilityHidden(true)
            }
        }
        .padding(.bottom, 4)
    }

    private func toggleRow(_ name: String, isOn: Binding<Bool>, label: String) -> some View {
        HStack {
            Text(name).font(Theme.cinzel(11.2)).tracking(3.4).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                .accessibilityHidden(true)
            Spacer()
            Button(isOn.wrappedValue ? "On" : "Off") {
                isOn.wrappedValue.toggle()
                Feedback.announce("\(name) \(isOn.wrappedValue ? "on" : "off").")
            }
            .buttonStyle(ToggleButtonStyle(on: isOn.wrappedValue))
            .accessibilityLabel("\(label) currently \(isOn.wrappedValue ? "on" : "off")" as String)
        }
    }

    private func option(_ name: String, _ desc: String, isOn: Binding<Bool>, label: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
                Text(desc).font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            Button(isOn.wrappedValue ? "On" : "Off") {
                isOn.wrappedValue.toggle()
                Feedback.announce("\(name) \(isOn.wrappedValue ? "on" : "off").")
            }
            .buttonStyle(ToggleButtonStyle(on: isOn.wrappedValue))
            .accessibilityLabel("\(label) currently \(isOn.wrappedValue ? "on" : "off")" as String)
            .accessibilityHint(desc)
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.borderDim).frame(height: 1) }
    }

    private var accessibility: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("♿ Accessibility")
            option("Verbose Room Descriptions", "Auto-announce full room text when entering.", isOn: $verboseRooms,
                   label: "Verbose descriptions")
            option("Combat Announcements", "Announce every hit and miss in combat.", isOn: $combatAnnouncements,
                   label: "Combat announcements")
            option("Automatic Voice Commands", "In fights, listen for your move after every turn, so you don't have to press Speak. A soft tick means it's listening. Say attack, heavy, defend, potion, or a skill's name.",
                   isOn: Binding(get: { autoVoice }, set: { autoVoice = $0; UserDefaults.standard.set(true, forKey: "swift_auto_voice_asked") }),
                   label: "Automatic voice commands in fights")
            option("Short Combat Lines", "Read each exchange in a few words: Hit 12. Took 5. HP 40 of 90. Skeleton 22.", isOn: $briefCombat,
                   label: "Short combat lines")
            option("High Contrast", "Brighter box outlines and text, and bold letters, for low vision. Also on when Bold Text or Increase Contrast is on in the iPhone's settings.",
                   isOn: Binding(get: { HighContrast.setting }, set: { HighContrast.setting = $0; refreshCommandCenter.toggle() }),
                   label: "High contrast")
            option("Earcons", "A short sound before VoiceOver speaks: a warning when your HP drops to a quarter, a chime when an elite appears.", isOn: $earcons,
                   label: "Earcons")
            if VoicePack.available { voicePack }
            // 12.1: the welcome tutorial, again.
            Button("🎓 Replay the Tutorial") { Tutorial.shared.showing = true }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            Text("Tip: in the dungeon, a two-finger double tap (or the Actions rotor on the room's title, What just happened) reads the last 5 things that happened.")
                .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
                .padding(.vertical, 10)
            option("Command Center", "Show the Command Center button on the main menu. Lets you type or speak commands to control the game, schedule AFK runs, and create characters.",
                   isOn: Binding(get: { game.store.getItem("dd_command_center") != "off" },
                                 set: { game.store.setItem("dd_command_center", $0 ? "on" : "off"); refreshCommandCenter.toggle() }),
                   label: "Command Center toggle")
            let _ = refreshCommandCenter
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Repair Dungeon Unlocks").font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
                    Text("If dungeons are not unlocking after completion, press this to repair.")
                        .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                Button("Repair") {
                    _ = game.unlockedDungeons()
                    Sound.sfx("sfx-confirm")
                    Feedback.announce("Dungeon unlocks repaired. If you completed a dungeon your next dungeon should now be available.")
                }
                .buttonStyle(ToggleButtonStyle(on: true))
                .accessibilityLabel("Repair dungeon unlocks now")
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: 12.0: the Lewis Voice Pack

    @ObservedObject private var pack = VoicePack.shared

    @ViewBuilder private var voicePack: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("🎙 Lewis Voice Pack").font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
                .accessibilityAddTraits(.isHeader)
            Text("Lewis, the Hunting Grounds narrator, reads the whole game to you: every fight, find and event, with the real numbers and names. The voice is made on your iPhone, so it works offline. English only; a one-time download of 327 MB.")
                .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
            switch pack.state {
            case .unsupported:
                Text("The Voice Pack needs an iPhone or iPad. On the Mac and Apple Vision Pro, VoiceOver reads the game.")
                    .font(Theme.crimson(12)).foregroundStyle(Theme.textSecondary)
            case .notDownloaded, .failed:
                if case .failed(let why) = pack.state {
                    Text(why).font(Theme.crimson(12)).foregroundStyle(Theme.bloodBright)
                }
                Button("⬇ Download the Voice Pack (327 MB)") { pack.download() }
                    .buttonStyle(ToggleButtonStyle(on: true))
                    .accessibilityHint("Best on Wi-Fi. You can keep playing while it downloads.")
            case .downloading(let p):
                Text("Downloading… \(Int(p * 100))%" as String).font(Theme.cinzel(11)).foregroundStyle(Theme.gold)
                    .accessibilityLabel("Downloading the Voice Pack, \(Int(p * 100)) percent" as String)
                Button("Cancel Download") { pack.cancel() }.buttonStyle(ToggleButtonStyle(on: false))
            case .checking:
                Text("Checking the download…").font(Theme.cinzel(11)).foregroundStyle(Theme.gold)
            case .ready:
                if let n = pack.notice {
                    Text(n).font(Theme.crimson(12)).foregroundStyle(Theme.bloodBright)
                }
                option("Lewis Reads the Game", "Lewis speaks every announcement in place of VoiceOver's voice. VoiceOver still reads buttons as you move around the screen. In Portuguese, VoiceOver reads the game.",
                       isOn: $pack.narrate, label: "Lewis reads the game")
                // 12.1: how fast he talks, and Keep Up.
                Text("Lewis's Speed").font(Theme.cinzel(11.2)).tracking(3.4).textCase(.uppercase).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader)
                AdaptiveRow(spacing: 6) {
                    ForEach(LiveVoice.speeds, id: \.0) { s in
                        let on = abs(LiveVoice.speed - s.0) < 0.01
                        Button(s.1) {
                            LiveVoice.setSpeed(s.0)
                            refreshCommandCenter.toggle()
                            LiveVoice.shared.speak("This is how fast I'll talk.", latest: true, test: true)
                        }
                        .buttonStyle(ToggleButtonStyle(on: on))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                let _ = refreshCommandCenter
                option("Keep Up", "When something new happens, Lewis skips what he hasn't said yet and talks about now. Best for fights.",
                       isOn: Binding(get: { LiveVoice.keepUp }, set: { LiveVoice.keepUp = $0; refreshCommandCenter.toggle() }),
                       label: "Lewis keeps up")
                Button("▶ Hear Lewis") { LiveVoice.shared.speak("Hello. I'm Lewis. Every fight, every find, every step in the dark, I'll tell you about it.", latest: true, test: true) }
                    .buttonStyle(ToggleButtonStyle(on: true))
                    .accessibilityHint("Plays a sample of his voice.")
                if let r = pack.report {
                    Text(verbatim: r).font(Theme.crimson(11.5)).foregroundStyle(Theme.textSecondary)
                }
                Button("🗑 Delete the Voice Pack") { pack.delete() }
                    .buttonStyle(ToggleButtonStyle(on: false))
                    .accessibilityHint("Frees 327 MB. You can download it again any time.")
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.borderDim).frame(height: 1) }
    }

    private var gameplay: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("🎮 Gameplay")
            option("📜 Classic Menu", "One long main menu instead of the tabs at the bottom of the screen (Play, Modes, Multiplayer, More, Settings).",
                   isOn: $classicMenu, label: "Classic menu")
            option("⚔️ Class Traits", "Unique passive abilities per class. Toggle off for a classic experience.",
                   isOn: $classTraits, label: "Class traits")
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("🎲 Run Modifiers").font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
                    Text("Each run gets a random modifier like Burning Dungeon or Death March. High risk, high reward. Turn off for a classic experience.")
                        .font(Theme.crimson(12, italic: true)).foregroundStyle(Theme.textDim)
                }
                .accessibilityHidden(true)
                Spacer()
                Button(runModifiers ? "On" : "Off") {
                    runModifiers.toggle()
                    RunModifiers.setEnabled(runModifiers, store: game.store)
                    Feedback.announce("Run modifiers \(runModifiers ? "enabled" : "disabled").")
                }
                .buttonStyle(ToggleButtonStyle(on: runModifiers))
                .accessibilityLabel("Run modifiers currently \(runModifiers ? "on" : "off"). Each run gets a random modifier." as String)
            }
            .padding(.vertical, 12)
            .onAppear { runModifiers = RunModifiers.enabled(game.store) }
            Button { open("hidemenu") } label: {
                HStack {
                    Text("🙈 Hide Menu Items").font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
                    Spacer()
                    Text("›").foregroundStyle(Theme.textDim)
                }
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide menu items — choose which main menu buttons to show or hide")
            AchievementSoundPicker()
        }
    }

    // MARK: Beta Features and 3D Settings

    private var beta: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("🧪 Beta Features")
            Text("These features are experimental and still being tested. Turn them on to try them out. They may change or be removed in future updates.")
                .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("🧊 3D Mode").font(Theme.cinzel(13)).foregroundStyle(Theme.ashLight)
                        Text("Explore the dungeon in a real 3D rendered view with full spatial audio — walls and doors are real, every door calls to you from where it is, and Echo-Location sounds out the room. Use headphones. Available in every dungeon, each with its own look and lighting.")
                            .font(Theme.crimson(12, italic: true)).foregroundStyle(Theme.textDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                    Button(threeD ? "ON" : "OFF") {
                        threeD.toggle()
                        ThreeDMode.setOn(threeD, store: game.store)
                        Sound.sfx("sfx-confirm")
                        Feedback.announce("3D Mode \(threeD ? "enabled. Every dungeon will load in 3D next time you enter it, and the run you're on switches over on your next step. Moving north, south, east or west now walks through real doors. Bump a wall and you'll hear it. Use the Echo-Location button, or a two-finger double tap, to hear the room." : "disabled. Normal dungeon navigation.")")
                    }
                    .buttonStyle(ToggleButtonStyle(on: threeD))
                    .accessibilityLabel("3D Mode, currently \(threeD ? "on" : "off")" as String)
                    .accessibilityHint("Real walls and doors with 3D sound. Use headphones.")
                }
                Text(threeD ? "3D Mode active — every dungeon will load in 3D next time you enter it." : "Disabled — normal dungeon navigation.")
                    .font(Theme.cinzel(9.6)).italic().foregroundStyle(threeD ? Color(hex: 0x44aa44) : Color(hex: 0x555555))
                    .accessibilityHidden(true)
            }
            .padding(14).background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
            VStack(alignment: .leading, spacing: 4) {
                Text("🔮 More beta features coming soon").font(Theme.cinzel(11)).foregroundStyle(Theme.textDim)
                Text("New experimental features will appear here as they are developed.")
                    .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var settings3D: some View {
        VStack(alignment: .leading, spacing: 0) {
            title("🧊 3D Settings")
            Text("Graphics and performance options for 3D Mode. Lower settings run smoother on older phones; higher settings look better on newer ones.")
                .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim).padding(.bottom, 8)
            option("Shadows", "Real-time shadows. Looks better, costs more performance — off by default.", isOn: $td.shadows, label: "Shadows")
            option("Torch Flicker", "Animated flickering torchlight. A small, mostly-free effect.", isOn: $td.torchFlicker, label: "Torch flicker")
            option("FPS Counter", "Shows live rendering statistics, useful for judging whether other settings here are helping.",
                   isOn: $td.fpsCounter, label: "FPS counter")
            option("Minimap", "A small top-down map of rooms you've explored. Only shown for sighted play — never while VoiceOver is on.",
                   isOn: $td.minimap, label: "Minimap")
        }
        .onChange(of: td) { ThreeDMode.save($0, store: game.store) }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("⚙️ General")
            // 12.8: privacy. Big moments (a conquered dungeon, Endless and
            // Spire milestones) go to DD Chat's #hall-of-legends unless off.
            option("Share My Big Moments in DD Chat", "When you conquer a dungeon or reach an Endless Descent or Spire milestone, #hall-of-legends in DD Chat posts it. Turn this off to keep them to yourself.",
                   isOn: Binding(get: { CloudAccount.shareLegends }, set: { CloudAccount.shareLegends = $0; refreshCommandCenter.toggle() }),
                   label: "Share my big moments in DD Chat")
            VStack(alignment: .leading, spacing: 4) {
                Text("Game Version").font(Theme.cinzel(11.2)).tracking(2).foregroundStyle(Theme.goldDim)
                Text("Dungeon Descent v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")" as String)
                    .font(Theme.cinzel(12)).foregroundStyle(Theme.ashLight)
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 8) {
                Text("Web Version Save").font(Theme.cinzel(11.2)).tracking(2).foregroundStyle(Theme.goldDim)
                Text("Copies your characters, gold, items and progress from the web version of Dungeon Descent on this iPhone. It replaces what's in the Swift version.")
                    .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
                Button(webImport.checking ? "Looking for a web version save…" : "📥 Import Web Save") {
                    webImport.check(game, quietIfEmpty: false)
                }
                .buttonStyle(WebButtonStyle(kind: .ghost))
                .disabled(webImport.checking)
            }
            SaveCodeBox()
            // Not from the dungeon: the run in progress would outlive its character.
            if run == nil {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reset Game").font(Theme.cinzel(11.2)).tracking(2).foregroundStyle(Theme.goldDim)
                Button("Reset Everything") {
                    confirmingReset = true
                    Feedback.announce("Reset all progress. Warning — this will delete everything permanently. Press Delete Everything to confirm or Cancel to go back.")
                }
                .buttonStyle(WebButtonStyle(kind: .red))
                .accessibilityLabel("Reset game, delete all progress permanently")
            }
            }
            HStack(spacing: 16) {
                Link("Privacy Policy", destination: URL(string: "https://dungen-descent.org/privacy")!)
                Link("Terms of Service", destination: URL(string: "https://dungen-descent.org/terms")!)
            }
            .font(Theme.cinzel(11)).tint(Theme.gold)
        }
    }

    /// #ov-reset-game
    private var resetOverlay: some View {
        WebOverlay(danger: true) {
            OverlayTitle(text: "⚠ Reset All Progress", red: true)
            OverlayText(text: "This will permanently delete everything: all characters and their histories, all achievements and stats, all bestiary entries, all Hall of Legends records, all Library story progress, all dungeon unlocks, all Mystery Coins and upgrades, Julio fragments and questline, and all settings and preferences.")
            OverlayText(text: "This cannot be undone. The dungeon will not remember your name.")
            HStack(spacing: 10) {
                Button("Cancel") { confirmingReset = false }
                    .buttonStyle(WebButtonStyle(kind: .ghost)).accessibilityLabel("Cancel, keep all progress")
                Button("Delete Everything") {
                    confirmingReset = false
                    game.resetEverything()
                    Feedback.announce("All progress deleted. The dungeon does not remember your name.")
                    close()
                }
                .buttonStyle(WebButtonStyle(kind: .red)).accessibilityLabel("Confirm reset, delete everything permanently")
            }
        }
    }

    private func notYet(_ what: String) {
        Sound.sfx("sfx-select")
        Feedback.announce("\(what) isn't in the Swift version yet. Coming soon.")
    }
}

/// .toggle-btn and .toggle-btn.on
struct ToggleButtonStyle: ButtonStyle {
    let on: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.cinzel(10.4)).textCase(.uppercase)
            .foregroundStyle(on ? Theme.gold : Theme.ash)
            .padding(.vertical, 4).padding(.horizontal, 12)
            .frame(minWidth: 52, minHeight: 36)
            .overlay(Rectangle().stroke(on ? Theme.goldDim : Theme.borderDim))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

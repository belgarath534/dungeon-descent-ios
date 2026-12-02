import SwiftUI
import WidgetKit
import AppIntents

/// 12.4.1: Control Center, Lock Screen and Action button controls. Each one
/// opens the game at a place (dungeondescent:// links, DungeonDescentApp.onOpenURL).
/// One button that opens a dungeondescent:// link (shared by the controls below).
struct DDControl {
    let kind: String
    let title: LocalizedStringResource
    let symbol: String
    let link: String

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dungeon.descent.control.\(kind)") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "dungeondescent://\(link)")!)) {
                Label(title, systemImage: symbol)
            }
        }
        .displayName(title)
    }
}

struct DDPlayControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        DDControl(kind: "play", title: "Play Dungeon Descent", symbol: "shield.lefthalf.filled", link: "play").body
            .description("Opens your characters, ready to descend.")
    }
}

struct DDDailyControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        DDControl(kind: "daily", title: "Daily Reward", symbol: "gift", link: "daily").body
            .description("Opens today's Daily Descent reward.")
    }
}

struct DDEndlessControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        DDControl(kind: "afk", title: "Endless Descent", symbol: "infinity", link: "afk").body
            .description("Opens Endless Descent, the run that plays itself.")
    }
}

struct DDReaperControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        DDControl(kind: "voidreaper", title: "The Void Reaper", symbol: "moon.fill", link: "voidreaper").body
            .description("Checks on the Void Reaper, and fights it when it's awake.")
    }
}

import SwiftUI

/// 1.1: posts from the game open the game. A Void Reaper post opens its
/// fight, a co-op room post opens Co-op with the code filled in. Without the
/// game installed, its App Store page opens instead.
enum GameLink {
    static let appStore = URL(string: "https://apps.apple.com/app/id6821362160")!

    /// The button's title and the dungeondescent:// link, if the message has one.
    static func of(_ m: ChatMessage) -> (title: String, url: URL)? {
        guard m.uid == "hall-of-legends" else { return nil }
        let t = m.text
        if let r = t.range(of: #"Room code: ([A-Z0-9]( [A-Z0-9]){3})"#, options: .regularExpression) {
            let code = t[r].dropFirst("Room code: ".count).replacingOccurrences(of: " ", with: "")
            return ("🤝 Join room \(code) in Dungeon Descent", URL(string: "dungeondescent://coop/\(code)")!)
        }
        if t.contains("VOID REAPER HAS AWAKENED") || t.contains("Phase 2") || t.contains("FINAL PHASE") {
            return ("🌑 Fight the Void Reaper in Dungeon Descent", URL(string: "dungeondescent://voidreaper")!)
        }
        return nil
    }

    @MainActor
    static func open(_ url: URL, with openURL: OpenURLAction) {
        openURL(url) { accepted in
            if !accepted {
                Speech.say("Dungeon Descent isn't installed. Opening it on the App Store.")
                openURL(appStore)
            }
        }
    }
}

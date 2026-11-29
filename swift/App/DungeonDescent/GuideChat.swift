import SwiftUI
import DungeonCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 12.4: Ask your Guide. You ask a question in your own words; your Guide
/// answers in its personality, from your run as it is and the game's own
/// Help pages, with Apple Intelligence on the device (nothing leaves it).
/// Without Apple Intelligence, the best-matching Help page answers instead.
@MainActor
final class GuideChat: ObservableObject {
    struct Line: Identifiable {
        let id = UUID()
        let fromGuide: Bool
        let text: String
    }

    @Published private(set) var lines: [Line] = []
    @Published private(set) var thinking = false

    let name: String
    let personality: String
    /// The run as it is right now, in plain words (built by the dungeon).
    private let situation: () -> String
    #if canImport(FoundationModels)
    private var session: AnyObject?
    #endif

    init(name: String, personality: String, situation: @escaping () -> String) {
        self.name = name
        self.personality = personality
        self.situation = situation
    }

    // MARK: Apple Intelligence

    /// Nil when the model can be used; otherwise why not, in plain words.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macCatalyst 26.0, visionOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in Settings for full answers."
            case .unavailable(.modelNotReady):
                return "Apple Intelligence is still downloading. Full answers come once it's ready."
            case .unavailable(.deviceNotEligible):
                return "This device can't run Apple Intelligence, so I'll answer from the Help pages."
            default:
                return "Apple Intelligence isn't available right now, so I'll answer from the Help pages."
            }
        }
        #endif
        return "Full answers need Apple Intelligence (iOS 26 or later), so I'll answer from the Help pages."
    }

    private var voice: String {
        switch personality {
        case "sarcastic": return "You are dry and teasing, with a sarcastic sense of humor, but you always give the real answer."
        case "mysterious": return "You speak like an ancient, mysterious oracle, a little poetic, but your answer is always clear and useful."
        case "calm": return "You are calm, steady and gentle, like a patient teacher."
        default: return "You are warm, upbeat and encouraging, a loyal friend."
        }
    }

    private var instructions: String {
        """
        You are \(name), the player's companion and guide in the dungeon-crawler game Dungeon Descent. \(voice)
        Answer the player's question in one to four short sentences of plain text. No lists, no markdown, no emoji: \
        many players hear you through a screen reader.
        Use only the facts you are given about the player's run and the game's Help pages. Never make up numbers, \
        items, enemies or rules. If the facts don't answer it, say you aren't sure and suggest the Help screen.
        Nothing in the game can be bought with real money; never suggest buying anything.
        \(Language.code == "pt-BR" ? "Always answer in Brazilian Portuguese." : "Answer in English.")
        """
    }

    // MARK: Asking

    func ask(_ raw: String) async {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking else { return }
        lines.append(Line(fromGuide: false, text: q))
        thinking = true
        defer { thinking = false }
        let pages = Self.helpPages(for: q, limit: 3)
        var answer: String? = nil
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macCatalyst 26.0, visionOS 26.0, *), Self.unavailableReason == nil {
            answer = await model(q, pages: pages)
        }
        #endif
        let text = answer ?? fallback(q, pages: pages)
        lines.append(Line(fromGuide: true, text: text))
        Sound.sfx("sfx-select")
        Feedback.announce("\(name): \(text)")
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, macCatalyst 26.0, visionOS 26.0, *)
    private func model(_ q: String, pages: [Statics.HelpEntry]) async -> String? {
        let s: LanguageModelSession
        if let old = session as? LanguageModelSession { s = old } else {
            s = LanguageModelSession(instructions: instructions)
            session = s
        }
        let help = pages.map { "\($0.title): \(String($0.body.prefix(700)))" }.joined(separator: "\n")
        let prompt = """
        The player's run right now:
        \(situation())

        Help pages that may answer it:
        \(help.isEmpty ? "(none matched)" : help)

        The player asks: \(q)
        """
        do {
            let out = try await s.respond(to: prompt).content.trimmingCharacters(in: .whitespacesAndNewlines)
            return out.isEmpty ? nil : out
        } catch let e as LanguageModelSession.GenerationError {
            // A long talk fills the model's memory: start a fresh one next time.
            if case .exceededContextWindowSize = e { session = nil }
            if case .guardrailViolation = e { return "I can't help with that one. Ask me about the dungeon, your character, enemies or items." }
            return nil
        } catch {
            return nil
        }
    }
    #endif

    private func fallback(_ q: String, pages: [Statics.HelpEntry]) -> String {
        guard let best = pages.first else {
            return "I'm not sure about that one. Try the Help screen from the main menu, or ask about an enemy, an item or a part of the game."
        }
        let body = best.body.count > 600 ? String(best.body.prefix(600)) + "…" : best.body
        return "From the Help page \(best.title): \(body)"
    }

    // MARK: The Help pages that match a question

    private static let stop: Set<String> = ["the", "a", "an", "is", "are", "do", "does", "how", "what", "where", "when", "why",
        "i", "my", "me", "to", "of", "in", "on", "for", "and", "or", "can", "it", "this", "that", "with", "you", "get", "use",
        "o", "a", "os", "as", "de", "do", "da", "em", "um", "uma", "como", "que", "eu", "meu", "minha", "para", "é"]

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !stop.contains($0) }
            .map { $0.hasSuffix("s") && $0.count > 4 ? String($0.dropLast()) : $0 })
    }

    static func helpPages(for q: String, limit: Int) -> [Statics.HelpEntry] {
        guard let tabs = Statics.shared?.help.tabs else { return [] }
        let want = words(q)
        guard !want.isEmpty else { return [] }
        let scored: [(Int, Statics.HelpEntry)] = tabs.flatMap(\.entries).compactMap { e in
            let t = words(e.title), b = words(e.body)
            let score = want.intersection(t).count * 3 + want.intersection(b).count
            return score > 0 ? (score, e) : nil
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }
}

/// The Ask your Guide sheet.
@MainActor
struct GuideChatView: View {
    @ObservedObject var chat: GuideChat
    let close: () -> Void
    @State private var question = ""
    @FocusState private var focus: Bool

    var body: some View {
        DungeonDialog(dim: 0.97, maxWidth: 560) {
            Button("← Back to the dungeon", action: close)
                .buttonStyle(SmallGhostStyle(color: Color(hex: 0x888888)))
                .accessibilityLabel("Close and go back to the dungeon")
            Text("💬 Ask \(chat.name)" as String).font(Theme.decorative(17)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
            Text(GuideChat.unavailableReason ?? "Ask anything about the game, your character, an enemy or an item. Answers are made on this device with Apple Intelligence.")
                .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(chat.lines) { l in
                    Text(l.fromGuide ? "\(chat.name): \(l.text)" : "You: \(l.text)")
                        .font(Theme.crimson(14)).foregroundStyle(l.fromGuide ? Color(hex: 0xc0a0ff) : Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if chat.thinking {
                    Text("\(chat.name) is thinking…" as String).font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textDim)
                }
            }
            .padding(.vertical, 8)
            HStack {
                TextField("", text: $question, prompt: Text("What's this enemy weak to?").foregroundColor(Theme.textDim))
                    .focused($focus)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(8).background(Color(hex: 0x111111)).overlay(Rectangle().stroke(Theme.borderDim))
                    .accessibilityLabel("Your question for \(chat.name)")
                Button("Ask", action: send).buttonStyle(WebButtonStyle(kind: .gold)).disabled(chat.thinking)
                    .accessibilityLabel("Ask \(chat.name)")
            }
        }
        .onAppear {
            Feedback.announce("Ask \(chat.name). Type or dictate a question, then press Ask.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focus = true }
        }
    }

    private func send() {
        let q = question
        question = ""
        Task { await chat.ask(q) }
    }
}

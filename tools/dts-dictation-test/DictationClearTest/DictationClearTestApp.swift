import SwiftUI

/// Focused test project for Apple Developer Technical Support.
///
/// Our game (Dungeon Descent, SwiftUI) got a SIGABRT on iOS 27.2.1 (24B156) with no app frames
/// (UIKitCore, then an abort). Many of our players use VoiceOver and dictation, and other developers
/// report SIGABRT on the same iOS build when a text field is cleared while dictation is still
/// committing its text. This app does exactly what our chat does: a TextField whose text is set
/// to "" the moment Send (or Return) is pressed.
///
/// To try it: tap the field, start dictation from the keyboard's microphone, speak, and press Send
/// or Return while dictation is still active (before stopping it). Repeat a few times, also with
/// VoiceOver on. The "Safe clear" switch uses our workaround (end editing first, clear 0.15 s later)
/// for comparison.
@main
struct DictationClearTestApp: App {
    var body: some Scene {
        WindowGroup { ChatView() }
    }
}

struct ChatView: View {
    @State private var draft = ""
    @State private var sent: [String] = []
    @State private var safeClear = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section("Settings") {
                    Toggle("Safe clear (end editing first)", isOn: $safeClear)
                }
                Section("Sent messages") {
                    if sent.isEmpty { Text("None yet") }
                    ForEach(Array(sent.enumerated()), id: \.offset) { Text($0.element) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Type or dictate a message", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit(send)
                    Button("Send", action: send)
                        .buttonStyle(.borderedProminent)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Dictation clear test")
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sent.append(text)
        if safeClear {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { draft = "" }
        } else {
            // What the game did in build 147: clear immediately, while the field is still editing.
            draft = ""
        }
    }
}

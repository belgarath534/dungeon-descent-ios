import SwiftUI

/// 12.1: a screen's own tab bar at the bottom. When a screen with sections
/// opens (Quests & Achievements, Challenges, the Chronicles), the bottom bar
/// changes from the main menu's tabs to that screen's, so players find the
/// sections in the same place every time and hear "Achievements, tab, 2 of 4".
/// The last tab, Back, returns to the menu.
struct ScreenTabs<Content: View>: View {
    struct Item {
        let id: String
        let title: String
        let icon: String
    }

    let items: [Item]
    @Binding var selection: String
    var backTitle = "Back"
    let onBack: () -> Void
    /// Called when another section is chosen (to read what's in it).
    var onSelect: (String) -> Void = { _ in }
    @ViewBuilder let content: () -> Content

    private static var backTag: String { "__back" }
    @State private var last = ""
    /// Back was chosen and the screen is about to close (one Back per tap).
    @State private var leaving = false

    var body: some View {
        TabView(selection: $selection) {
            ForEach(items, id: \.id) { t in
                content()
                    .tabItem { Label(LocalizedStringKey(t.title), systemImage: t.icon) }
                    .tag(t.id)
            }
            Color.clear
                .tabItem { Label(LocalizedStringKey(backTitle), systemImage: "chevron.backward.circle.fill") }
                .tag(Self.backTag)
        }
        .tint(Theme.gold)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarBackground(Color(hex: 0x0b0906), for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .onAppear { last = selection; leaving = false }
        .onChange(of: selection) { new in
            if new == Self.backTag {
                // 12.6 crash fix: tapping Back used to switch the tab back and
                // tear the whole tab bar down in the same moment. VoiceOver was
                // still reading the Back tab it had just selected, asked the
                // vanished tab bar about it, and iOS 27.2 crashed inside Apple's
                // code. Let the tab bar settle first, then leave the screen.
                selection = last
                guard !leaving else { return }
                leaving = true
                Sound.sfx("sfx-select")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { leaving = false; onBack() }
                return
            }
            guard new != last else { return }
            last = new
            Sound.sfx("sfx-select")
            onSelect(new)
        }
    }
}

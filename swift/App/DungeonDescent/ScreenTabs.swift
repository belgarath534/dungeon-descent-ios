import SwiftUI

/// 12.1: a screen's own tab bar at the bottom. When a screen with sections
/// opens (Quests & Achievements, Challenges, the Chronicles), the bottom bar
/// changes from the main menu's tabs to that screen's, so players find the
/// sections in the same place every time and hear "Achievements, tab, 2 of 4".
/// 12.6: a Home button at the top returns to the menu (Back is no longer a tab).
struct ScreenTabs<Content: View>: View {
    struct Item {
        let id: String
        let title: String
        let icon: String
    }

    let items: [Item]
    @Binding var selection: String
    var backTitle = "Home"
    let onBack: () -> Void
    /// Called when another section is chosen (to read what's in it).
    var onSelect: (String) -> Void = { _ in }
    @ViewBuilder let content: () -> Content

    @State private var last = ""
    /// The screen is closing (one Home per tap).
    @State private var leaving = false
    @AccessibilityFocusState private var homeFocused: Bool
    @EnvironmentObject private var router: Router
    @State private var holdID = UUID()

    var body: some View {
        TabView(selection: $selection) {
            ForEach(items, id: \.id) { t in
                content()
                    .environment(\.hasHomeButton, true)
                    .safeAreaInset(edge: .top, spacing: 0) { homeButton }
                    .tabItem { Label(LocalizedStringKey(t.title), systemImage: t.icon) }
                    .tag(t.id)
            }
        }
        .tint(Theme.gold)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarBackground(Color(hex: 0x0b0906), for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        // VoiceOver's two-finger scrub: if it's on a tab, move it to Home
        // first, so it isn't holding one of Apple's tabs when the screen closes.
        .accessibilityAction(.escape) { leave(moveFocusFirst: true) }
        .onAppear {
            last = selection
            leaving = false
            // 12.7: however the screen is left, VoiceOver is moved to Home first.
            router.holdOwner = holdID
            router.holdLeaving = { go in
                homeFocused = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { go() }
            }
        }
        .onDisappear { if router.holdOwner == holdID { router.holdLeaving = nil } }
        .onChange(of: selection) { new in
            guard new != last else { return }
            last = new
            Sound.sfx("sfx-select")
            onSelect(new)
        }
    }

    /// 12.6 crash fix: Back used to be the last tab. Choosing it closed the
    /// screen while VoiceOver was still on that tab, VoiceOver asked the closed
    /// tab bar about it, and iOS 27 crashed inside Apple's code. Home is a
    /// normal button at the top, so VoiceOver is never on a tab when we leave.
    private var homeButton: some View {
        HStack {
            Button { leave(moveFocusFirst: false) } label: {
                Label(LocalizedStringKey(backTitle), systemImage: "house.fill")
                    .font(Theme.cinzel(13)).foregroundStyle(Theme.gold)
                    .padding(.vertical, 8).padding(.horizontal, 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey(backTitle)))
            .accessibilityHint("Returns to the main menu.")
            .accessibilityFocused($homeFocused)
            Spacer()
        }
        .background(Color(hex: 0x0b0906))
    }

    private func leave(moveFocusFirst: Bool) {
        guard !leaving else { return }
        leaving = true
        Sound.sfx("sfx-select")
        // Leaving from here does its own focus move; the router mustn't wait again.
        router.holdLeaving = nil
        if moveFocusFirst || (UIAccessibility.isVoiceOverRunning && !homeFocused) {
            homeFocused = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { leaving = false; onBack() }
        } else {
            leaving = false
            onBack()
        }
    }
}

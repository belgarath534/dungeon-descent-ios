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
    /// Back was chosen and the screen is about to close (one Back per tap).
    @State private var leaving = false

    var body: some View {
        VStack(spacing: 0) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            GameTabBar(tabs: items.map { .init(id: $0.id, title: $0.title, icon: $0.icon) }
                            + [.init(id: Self.backTag, title: backTitle, icon: "chevron.backward.circle.fill")],
                       selected: selection) { id in
                if id == Self.backTag {
                    guard !leaving else { return }
                    leaving = true
                    Sound.sfx("sfx-select")
                    onBack()
                    return
                }
                guard id != selection else { return }
                selection = id
                Sound.sfx("sfx-select")
                onSelect(id)
            }
        }
        .onAppear { leaving = false }
    }
}

/// 12.6: the bottom tab bar, drawn by the game instead of Apple's TabView.
/// On iOS 27, VoiceOver kept reading Apple's tab buttons after their tab bar
/// had closed (Back on Quests, or leaving the menu), and iOS crashed inside
/// its own accessibility code. These are plain buttons that VoiceOver still
/// reads as "Quests, tab, 1 of 4", with "selected" on the open one.
struct GameTabBar: View {
    struct Tab {
        let id: String
        let title: String
        let icon: String
    }

    let tabs: [Tab]
    let selected: String
    let onTap: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.id) { t in
                let on = t.id == selected
                Button { onTap(t.id) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 20))
                        Text(LocalizedStringKey(t.title)).font(.system(size: 10, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .contentShape(Rectangle())
                    .foregroundStyle(on ? Theme.gold : Color(hex: 0x8a8a8a))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(LocalizedStringKey(t.title)))
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.top, 2)
        .background(Color(hex: 0x0b0906).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5) }
        .accessibilityElement(children: .contain)
        .modifier(TabBarTrait())
    }
}

/// VoiceOver reads the buttons inside as tabs ("tab, 2 of 5").
private struct TabBarTrait: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, macCatalyst 17.0, visionOS 1.0, *) {
            content.accessibilityAddTraits(.isTabBar)
        } else {
            content
        }
    }
}

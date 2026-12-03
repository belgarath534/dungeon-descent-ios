import SwiftUI
import DungeonCore

/// The web version's #screen-coinshop. The Watch Ad and Buy Coins boxes
/// (Android ads, in-app purchases) are left out.
@MainActor
struct CoinShopView: View {
    @EnvironmentObject var game: GameModel
    @State private var coins = 0
    @State private var owned: Set<String> = []
    @State private var message = ""
    @State private var ranks: [String: Int] = [:]
    /// 12.4.2: the shop's sections.
    enum ShopSection: String, CaseIterable { case deals = "Daily Deals", dungeon = "Dungeon Runs", endless = "Endless", mastery = "Mastery" }
    @State private var section = ShopSection.deals

    var body: some View {
        WebScreen {
            ScreenHeader(title: "Mystery Coin Shop")
            HStack(spacing: 14) {
                Text("🪙").font(.system(size: 28)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(coins) Mystery Coin\(coins != 1 ? "s" : "")" as String)
                        .font(Theme.cinzel(14)).foregroundStyle(Theme.gold)
                    Text("Earned by completing daily raids. Permanent upgrades apply to all future runs.")
                        .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14).padding(.horizontal, 20)
            .background(Theme.bgPanel)
            .overlay(Rectangle().stroke(Theme.borderDim))
            .overlay(alignment: .leading) { Rectangle().fill(Theme.gold).frame(width: 3) }
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Your Mystery Coins: \(coins)." as String)

            Picker("Shop section", selection: $section) {
                ForEach(ShopSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.vertical, 6)
            .onChange(of: section) { s in Feedback.announce(sectionIntro(s)) }

            switch section {
            case .deals:
                Text("🌅 TODAY'S DEALS — NEW ONES AT MIDNIGHT").font(Theme.cinzel(10.4)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 4)
                DailyDealsList(shop: .coins, currency: "Mystery Coins", balance: { CoinShop.coins(game.store) }) { refresh(); message = $0 }
            case .dungeon:
                Text("⚔️ DUNGEON RUNS — PERMANENT UPGRADES").font(Theme.cinzel(10.4)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 4)
                VStack(spacing: 10) {
                    ForEach(CoinShop.upgrades.filter { !CoinShop.isEndless($0) }) { row($0) }
                }
                .accessibilityElement(children: .contain)
            case .endless:
                Text("⬇ ENDLESS DESCENT — PERMANENT UPGRADES").font(Theme.cinzel(10.4)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 4)
                VStack(spacing: 10) {
                    ForEach(CoinShop.upgrades.filter { CoinShop.isEndless($0) }) { row($0) }
                }
                .accessibilityElement(children: .contain)
            case .mastery:
                Text("MASTERY — RANKS THAT NEVER RUN OUT").font(Theme.cinzel(10.4)).tracking(2).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.top, 4)
                Text("Each rank costs half again as much as the last.")
                    .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textSecondary)
                VStack(spacing: 10) {
                    ForEach(CoinShop.masteries) { masteryRow($0) }
                }
            }

            Text(message)
                .font(Theme.cinzel(12.5)).italic().foregroundStyle(Color(hex: 0xa0d4a0))
                .frame(maxWidth: .infinity, minHeight: 20).multilineTextAlignment(.center)
                .padding(.top, 12)
        }
        .onAppear {
            refresh()
            let available = CoinShop.upgrades.filter { !owned.contains($0.id) }.count
            Feedback.announce("Mystery Coin Shop. You have \(coins) coins. \(available) upgrades available. Sections: Daily Deals, Dungeon Runs, Endless and Mastery. Showing Daily Deals.")
        }
    }

    private func sectionIntro(_ s: ShopSection) -> String {
        switch s {
        case .deals: return "Daily Deals. Three new deals every day at midnight."
        case .dungeon: return "Dungeon Runs. Permanent upgrades for every dungeon run."
        case .endless: return "Endless. Permanent upgrades for Endless Descent."
        case .mastery: return "Mastery. Ranks that never run out."
        }
    }

    private func refresh() {
        coins = CoinShop.coins(game.store)
        owned = CoinShop.owned(game.store)
        ranks = CoinShop.ranks(game.store)
    }

    private func masteryRow(_ m: CoinShop.Mastery) -> some View {
        let r = ranks[m.id] ?? 0, cost = CoinShop.rankCost(r), can = coins >= cost
        return Button {
            guard CoinShop.buyRank(m, store: game.store) else { Feedback.announce("Not enough Mystery Coins."); return }
            Sound.sfx("sfx-unlock")
            refresh()
            message = "\(m.name) rank \(r + 1)! \(m.perRank) more on every run."
            Feedback.announce(message)
        } label: {
            HStack(spacing: 16) {
                Text(m.icon).font(.system(size: 26))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(m.name) — Rank \(r)" as String).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                    Text("\(m.perRank) a rank on every run. Now: \(r) rank\(r == 1 ? "" : "s")." as String)
                        .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Text("\(cost) 🪙" as String).font(Theme.cinzel(13)).foregroundStyle(Theme.gold).fixedSize()
            }
            .padding(.vertical, 18).padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
            .opacity(can ? 1 : 0.5).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!can)
        .accessibilityLabel("\(m.name), rank \(r). \(m.perRank) a rank on every run. Next rank costs \(cost) coins.\(can ? "" : " Not enough coins.")" as String)
    }

    @ViewBuilder
    private func row(_ u: CoinShop.Upgrade) -> some View {
        let isOwned = owned.contains(u.id)
        let canAfford = coins >= u.cost
        let label = u.name + ". " + u.desc + (isOwned ? " Already purchased."
            : " Cost: \(u.cost) coin\(u.cost != 1 ? "s" : "")." + (canAfford ? "" : " Not enough coins."))
        Button { buy(u) } label: {
            HStack(spacing: 16) {
                Text(u.icon).font(.system(size: 26))
                VStack(alignment: .leading, spacing: 3) {
                    Text(u.name).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                    Text(u.desc).font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if isOwned {
                    Text("✦ Owned").font(Theme.cinzel(11.5)).foregroundStyle(Color(hex: 0x7aaa7a))
                } else {
                    Text("\(u.cost) 🪙" as String).font(Theme.cinzel(13)).foregroundStyle(Theme.gold).fixedSize()
                }
            }
            .padding(.vertical, 18).padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bgPanel)
            .overlay(Rectangle().stroke(Theme.borderDim))
            .overlay(alignment: .leading) { if isOwned { Rectangle().fill(Theme.gold).frame(width: 3) } }
            .opacity(!isOwned && !canAfford ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isOwned || !canAfford)
        .accessibilityLabel(label)
    }

    private func buy(_ u: CoinShop.Upgrade) {
        guard CoinShop.buy(u, store: game.store) else {
            Feedback.announce("Not enough Mystery Coins.")
            return
        }
        Sound.sfx("sfx-unlock")
        message = "\(u.name) purchased! \(u.desc)"
        refresh()
        Feedback.announce("\(u.name) purchased! \(u.desc)")
    }
}

/// 12.4.2: a shop's Daily Deals (the Mystery Coin Shop and the Endless shop).
@MainActor
struct DailyDealsList: View {
    @EnvironmentObject var game: GameModel
    let shop: DailyDeals.Shop
    let currency: String
    let balance: () -> Int
    let bought: (String) -> Void
    @State private var tick = 0

    var body: some View {
        let deals = DailyDeals.today(shop)
        let done = DailyDeals.bought(game.store)
        let waiting = DailyDeals.pending(shop, game.store)
        VStack(spacing: 10) {
            ForEach(deals) { d in
                let have = done.contains(d.id), can = balance() >= d.cost
                Button {
                    let r = DailyDeals.buy(d, shop, store: game.store, wallet: game.wallet)
                    Sound.sfx(r.ok ? "sfx-unlock" : "sfx-select")
                    Feedback.announce(r.message)
                    tick += 1
                    bought(r.message)
                } label: {
                    HStack(spacing: 16) {
                        Text(d.icon).font(.system(size: 26))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.name).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                            Text(d.desc).font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Text(have ? "✦ Bought" : "\(d.cost)" + (shop == .coins ? " 🪙" : " pts")).font(Theme.cinzel(12.5))
                            .foregroundStyle(have ? Color(hex: 0x7aaa7a) : Theme.gold).fixedSize()
                    }
                    .padding(.vertical, 16).padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
                    .opacity(have || !can ? 0.55 : 1).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(have || !can)
                .accessibilityLabel("\(d.name). \(d.desc) " + (have ? "Bought today." : "Costs \(d.cost) \(currency)." + (can ? "" : " Not enough.")))
            }
            if !waiting.isEmpty {
                Text("Waiting for your next run: " + waiting.compactMap { id in DailyDeals.pool(shop).first { $0.id == id }?.name }.joined(separator: ", ") + ".")
                    .font(Theme.crimson(12.5, italic: true)).foregroundStyle(Color(hex: 0xa0d4a0))
            }
        }
        .id(tick)
    }
}

import SwiftUI
import DungeonCore

/// 12.4: The Enchanter's Sanctum (docs/12.4-CORRUPTION.md section 6). Morwen
/// puts enchantments on your saved gear: the equipped weapon and armor and
/// the stash, the same items the main-menu Blacksmith works on. Gold,
/// diamonds and Rubies pay; an Enchanted Tome is free.
@MainActor
final class SanctumModel: ObservableObject {
    let game: GameModel
    @Published var selected: Ref? = nil
    @Published var message = ""
    @Published private(set) var weapon: Item?
    @Published private(set) var armor: Item?
    @Published private(set) var bag: [Item] = []

    /// Where an item lives: worn, or a place in the stash.
    enum Ref: Hashable { case weapon, armor, bag(Int) }

    init(game: GameModel) {
        self.game = game
        reload()
    }

    func reload() {
        let stash = game.globalInventory
        weapon = stash.equippedWeapon
        armor = stash.equippedArmor
        bag = stash.items
    }

    /// Weapons and armor, worn ones first.
    var gear: [(Ref, Item)] {
        var out: [(Ref, Item)] = []
        if let weapon { out.append((.weapon, weapon)) }
        if let armor { out.append((.armor, armor)) }
        for (i, it) in bag.enumerated() where it.isWeapon || it.isArmor { out.append((.bag(i), it)) }
        return out
    }

    var tomes: Int { bag.filter { $0.type == "enchanted-tome" }.count }

    func item(_ r: Ref) -> Item? {
        switch r {
        case .weapon: return weapon
        case .armor: return armor
        case .bag(let i): return bag.indices.contains(i) ? bag[i] : nil
        }
    }

    private func save(_ r: Ref, _ it: Item, usedTome: Bool = false) {
        let stash = game.globalInventory
        var b = bag
        switch r {
        case .weapon: stash.saveEquipped(weapon: it, armor: armor)
        case .armor: stash.saveEquipped(weapon: weapon, armor: it)
        case .bag(let i): if b.indices.contains(i) { b[i] = it }
        }
        if usedTome, let t = b.firstIndex(where: { $0.type == "enchanted-tome" }) { b.remove(at: t) }
        stash.save(b)
        reload()
    }

    private func finish(_ out: Enchantments.Outcome) {
        message = out.message
        Sound.sfx(out.ok ? "sfx-enchant" : "sfx-select")
        Feedback.announce(out.message)
    }

    func enchant(_ r: Ref, _ id: String) {
        guard var it = item(r) else { return }
        let out = Enchantments.enchant(&it, id, wallet: game.wallet)
        if out.ok {
            save(r, it)
            game.achievements.increment("enchantmentsApplied")
            if Enchantments.list(it).count >= 3 { game.achievements.setGlobalMax("enchantmentsOnOneItem", 3) }
            _ = game.achievements.check()
        }
        finish(out)
    }

    func remove(_ r: Ref, _ id: String) {
        guard var it = item(r) else { return }
        let out = Enchantments.remove(&it, id, wallet: game.wallet)
        if out.ok { save(r, it) }
        message = out.message
        Sound.sfx(out.ok ? "sfx-select" : "sfx-select")
        Feedback.announce(out.message)
    }

    func useTome(_ r: Ref) {
        guard var it = item(r), tomes > 0 else { return }
        var dice = SystemDice()
        let out = Enchantments.useTome(on: &it, wallet: game.wallet, dice: &dice)
        if out.ok {
            save(r, it, usedTome: true)
            game.achievements.increment("enchantmentsApplied")
            _ = game.achievements.check()
        }
        finish(out)
    }
}

@MainActor
struct SanctumView: View {
    @EnvironmentObject var game: GameModel
    @EnvironmentObject var router: Router
    @StateObject private var holder = Holder()

    /// Keeps the model across redraws (made once the game is available).
    final class Holder: ObservableObject { var model: SanctumModel? }

    static let greetings = [
        "Fire remembers being a star. Be gentle with it.",
        "Every blade wants to be more than metal. Let's see what yours wants.",
        "Corruption is a gift that keeps asking for payment. Choose carefully.",
        "Bring me something worth enchanting, and I'll make it worth fearing.",
    ]

    var body: some View {
        ZStack {
            WebBackground()
            if let m = holder.model { SanctumScreen(model: m) { Sound.track("menu"); router.goTo(.menu) } }
        }
        .onAppear {
            if holder.model == nil { holder.model = SanctumModel(game: game) }
            Sound.track("sanctum")
            let line = Self.greetings.randomElement() ?? Self.greetings[0]
            Feedback.announce("The Enchanter's Sanctum. Morwen looks up from the candles. \"\(line)\" "
                + "You have \(game.gold) gold, \(game.diamonds) diamonds and \(game.wallet.rubies) Rubies.")
        }
    }
}

@MainActor
private struct SanctumScreen: View {
    @ObservedObject var model: SanctumModel
    let close: () -> Void

    var body: some View {
        DungeonDialog(dim: 0.97, maxWidth: 560) {
            Button("← Back to Menu", action: close)
                .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888))
                .padding(.vertical, 6).padding(.horizontal, 10).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                .accessibilityLabel("Leave the Sanctum and return to the main menu")
                .padding(.bottom, 12)
            Text("🔮 The Enchanter's Sanctum").font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).accessibilityAddTraits(.isHeader)
            Text("Morwen, the Enchanter, works by candlelight. She has seen what corruption does to people.")
                .font(Theme.crimson(13, italic: true)).foregroundStyle(Theme.textSecondary)
            Text("💰 \(model.game.gold)   💎 \(model.game.diamonds)   ♦️ \(model.game.wallet.rubies)" + (model.tomes > 0 ? "   📕 \(model.tomes)" : "") as String)
                .font(Theme.cinzel(12)).foregroundStyle(Color(hex: 0xffdd44)).padding(.vertical, 8)
                .accessibilityLabel("Gold \(model.game.gold). Diamonds \(model.game.diamonds). Rubies \(model.game.wallet.rubies)."
                    + (model.tomes > 0 ? " Enchanted Tomes \(model.tomes)." : "") as String)

            if let r = model.selected, let it = model.item(r) {
                detail(r, it)
            } else {
                list
            }
            if !model.message.isEmpty {
                Text(model.message).font(Theme.cinzel(10.9)).foregroundStyle(Color(hex: 0xc0a0ff))
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 12)
            }
        }
    }

    // MARK: Choose an item

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose a weapon or armor").font(Theme.cinzel(12.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            if model.gear.isEmpty {
                Text("You have no weapons or armor saved. Equip or keep gear from a run, or buy some from the Blacksmith, then come back.")
                    .font(Theme.crimson(13)).foregroundStyle(Theme.textDim)
            }
            ForEach(Array(model.gear.enumerated()), id: \.offset) { _, pair in
                let (r, it) = pair
                let worn = r == .weapon ? " (equipped weapon)" : r == .armor ? " (equipped armor)" : ""
                let ench = Enchantments.list(it).count, slots = Enchantments.slots(it)
                Button {
                    model.selected = r
                    model.message = ""
                    Sound.sfx("sfx-select")
                    Feedback.announce("\(it.name). \(ench) of \(slots) enchantment slots used.")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(it.icon) \(it.name)\(it.raritySymbol.map { " " + $0 } ?? "")\(worn)" as String)
                            .font(Theme.cinzel(12)).foregroundStyle(it.rarityColor.flatMap(webColor) ?? Theme.textSecondary)
                        Text(Enchantments.describe(it) ?? "No enchantments")
                            .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textDim)
                        Text("Slots: \(ench) of \(slots)" as String).font(Theme.cinzel(9.9)).foregroundStyle(Theme.goldDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
                }
                .accessibilityLabel("\(it.name)\(worn). \(Enchantments.describe(it) ?? "No enchantments"). \(ench) of \(slots) slots used." as String)
            }
        }
    }

    // MARK: One item

    private func detail(_ r: SanctumModel.Ref, _ it: Item) -> some View {
        let have = Enchantments.list(it)
        let full = have.count >= Enchantments.slots(it)
        return VStack(alignment: .leading, spacing: 10) {
            Button("← All gear") { model.selected = nil; model.message = "" }
                .buttonStyle(SmallGhostStyle(color: Color(hex: 0x888888)))
                .accessibilityLabel("Back to all your gear")
            Text("\(it.icon) \(it.name)" as String).font(Theme.cinzel(14, weight: .semibold)).foregroundStyle(Theme.gold)
                .accessibilityAddTraits(.isHeader)
            Text("Enchantment slots: \(have.count) of \(Enchantments.slots(it)). Rarer items hold more." as String)
                .font(Theme.cinzel(10.4)).foregroundStyle(Theme.goldDim)

            if !have.isEmpty {
                Text("On this item").font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
                ForEach(have, id: \.self) { id in
                    if let k = Enchantments.kind(id) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(k.icon) \(k.name)").font(Theme.cinzel(11.5)).foregroundStyle(Color(hex: 0xc0a0ff))
                                Text(k.desc).font(Theme.crimson(11.5)).foregroundStyle(Theme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Remove") { model.remove(r, id) }
                                .buttonStyle(SmallGhostStyle(color: Color(hex: 0x996666)))
                                .accessibilityLabel("Remove \(k.name) for \(Enchantments.removeCost) gold")
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
            }

            if model.tomes > 0 && !full {
                Button("📕 Use an Enchanted Tome (a free, random enchantment)") { model.useTome(r) }
                    .buttonStyle(SmallGoldStyle())
                    .accessibilityLabel("Use an Enchanted Tome on \(it.name) for a free, random enchantment. You have \(model.tomes).")
            }

            Text(full ? "No free slot. Remove an enchantment to add another." : "Enchantments you can add")
                .font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight).accessibilityAddTraits(.isHeader)
            if !full {
                ForEach(Enchantments.available(for: it), id: \.id) { k in
                    Button { model.enchant(r, k.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("\(k.icon) \(k.name)").font(Theme.cinzel(11.5)).foregroundStyle(Theme.gold)
                                Spacer()
                                Text(k.price).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xffdd44))
                            }
                            Text(k.desc).font(Theme.crimson(11.5)).foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Theme.bgPanel).overlay(Rectangle().stroke(Theme.borderDim))
                    }
                    .accessibilityLabel("\(k.name). \(k.desc) Costs \(k.price). Press to enchant \(it.name).")
                }
            }
        }
    }
}

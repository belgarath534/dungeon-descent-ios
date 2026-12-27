import SwiftUI
import DungeonCore

extension Item {
    /// WEAPON_RARITIES symbol and color for gear that rolled a rarity.
    var raritySymbol: String? {
        if case .string(let s)? = extra["raritySymbol"] { return s }
        return nil
    }

    var rarityColor: String? {
        guard case .string(let id)? = extra["rarity"] else { return nil }
        return ["common": "#888", "uncommon": "#44aa44", "rare": "#4488cc", "epic": "#aa44cc",
                "legendary": "#cc9944", "mythic": "#cc2222"][id]
    }
}

/// A dark full-screen overlay holding one box, read by VoiceOver as a dialog.
struct DungeonDialog<Content: View>: View {
    var dim = 0.92
    var maxWidth: CGFloat = 500
    var background = Color(hex: 0x0a0800)
    var border = Color(hex: 0x3a2a00)
    var top: Color = Theme.gold
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Color.black.opacity(dim).ignoresSafeArea().accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(20)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .background(background)
                    .overlay(Rectangle().stroke(border))
                    .overlay(alignment: .top) { Rectangle().fill(top).frame(height: 2) }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 30)
                    .frame(maxWidth: .infinity)
            }
            .accessibilityAddTraits(.isModal)
        }
    }
}

// MARK: Shop (#ov-shop)

@MainActor
struct ShopOverlay: View {
    @ObservedObject var model: RunModel
    @State private var selling = false

    var body: some View {
        let run = model.run
        let night = model.shopDiscountOn
        DungeonDialog {
            Text("⚗ The Wandering Merchant").font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                .padding(.bottom, 2).accessibilityAddTraits(.isHeader)
            Text("A hooded figure crouches in the stairwell, wares spread on a ragged cloth.")
                .font(Theme.crimson(11.5, italic: true)).foregroundStyle(Color(hex: 0x909090)).padding(.bottom, 10)
            Text("💰 \(run.gold)g\(night ? "  🌙 Night Discount Active" : "")" as String)
                .font(Theme.cinzel(12.8)).tracking(1.3).foregroundStyle(Color(hex: 0xffdd44))
                .padding(.vertical, 8).padding(.horizontal, 14)
                .background(Color(hex: 0x0d0a00)).overlay(Rectangle().stroke(Color(hex: 0x332200)))
                .padding(.bottom, 14)
                .accessibilityLabel("Your gold: \(run.gold).\(night ? " Night discount active." : "")" as String)
            // 12.1.2: buying and selling are two pages, not a sell list
            // unfolding under the merchant's wares.
            if selling {
                Button("← Back to the Merchant's Wares") {
                    Sound.sfx("sfx-select")
                    selling = false
                    Feedback.announce("The merchant's wares.")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
                }
                .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity).padding(.bottom, 10)
                Text("💰 Sell Your Items").font(Theme.cinzel(12)).foregroundStyle(Theme.goldDim)
                    .accessibilityAddTraits(.isHeader).padding(.bottom, 6)
                sellList(model.run)
            } else {
                VStack(spacing: 8) {
                    ForEach(model.shop) { entry in row(entry, gold: run.gold, night: night) }
                }
                .padding(.bottom, 14)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Items for sale")
                Button("💰 Sell Your Items") {
                    Sound.sfx("sfx-select")
                    selling = true
                    Feedback.announce("Sell your items. Swipe through your items to sell them.")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { UIAccessibility.post(notification: .screenChanged, argument: nil) }
                }
                .font(Theme.cinzel(11)).foregroundStyle(Color(hex: 0x888888))
                .padding(.vertical, 8).padding(.horizontal, 12).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                .padding(.bottom, 12)
                .accessibilityLabel("Sell your items")
            }
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    Button("🔄 Refresh Items (\(Inventory.refreshCost)g)" as String) { model.refreshShop() }
                        .buttonStyle(WebButtonStyle(kind: .ghost))
                        .accessibilityLabel("Refresh shop items for \(Inventory.refreshCost) gold — get a new set of items" as String)
                    Button("Continue Descent ↓") { model.leaveShop() }
                        .buttonStyle(WebButtonStyle(kind: .ghost))
                        .accessibilityLabel("Leave the shop and continue descending")
                }
            }
        }
    }

    private func row(_ entry: Inventory.ShopItem, gold: Int, night: Bool) -> some View {
        let item = entry.item
        let price = model.price(entry)
        let full = model.dayPrice(entry)
        let afford = gold >= price
        return HStack(spacing: 12) {
            Text(item.icon).font(.system(size: 24)).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.name).font(Theme.cinzel(12)).foregroundStyle(Color(hex: 0xccaa66))
                    if entry.sold { Text("[SOLD]").font(Theme.cinzel(9.6)).foregroundStyle(Color(hex: 0x909090)) }
                }
                Text(item.desc).font(Theme.crimson(10.4, italic: true)).foregroundStyle(Color(hex: 0x909090)).lineSpacing(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(!entry.sold)
            VStack(alignment: .trailing, spacing: 5) {
                Group {
                    if entry.sold {
                        Text("—")
                    } else if night, full > price {
                        Text("\(full)g" as String).strikethrough().foregroundColor(Color(hex: 0x909090)).font(Theme.cinzel(10.4))
                            + Text(" 🌙\(price)g" as String).foregroundColor(Color(hex: 0x6ab0f0))
                    } else {
                        Text("\(price)g" as String)
                    }
                }
                .font(Theme.cinzel(12.5, weight: .bold))
                .foregroundStyle(afford || entry.sold ? Theme.gold : Color(hex: 0xcc4444))
                .accessibilityHidden(true)
                // Stays after buying (as "Sold"), so VoiceOver stays on it
                // instead of jumping away when the button disappears.
                Button(entry.sold ? "Sold" : afford ? "Buy" : "Too costly") { model.buy(entry.id) }
                    .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0xcc9944))
                    .padding(.vertical, 5).padding(.horizontal, 12)
                    .background(Color(hex: 0x0d0900)).overlay(Rectangle().stroke(Color(hex: 0x886622)))
                    .opacity(afford && !entry.sold ? 1 : 0.3)
                    .disabled(!afford || entry.sold)
                    .accessibilityLabel(entry.sold ? "\(item.name). Sold." as String
                        : "\(item.name). \(item.desc). Cost: \(price) gold\(night && full > price ? ", normally \(full)" : "").\(afford ? " Press to buy." : " Cannot afford.")" as String)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(Color(hex: 0x080600))
        .overlay(Rectangle().stroke(!entry.sold && !afford ? Color(hex: 0x330000) : Color(hex: 0x221800)))
        .opacity(entry.sold ? 0.3 : 1)
    }

    /// Identical items (same name, type and price) as one row: the first
    /// one's index and how many there are, in bag order.
    struct Stack { let index: Int; let item: Item; var count: Int }

    static func stacks(_ items: [Item]) -> [Stack] {
        var out: [Stack] = []
        var at: [String: Int] = [:]
        for (i, item) in items.enumerated() {
            let key = "\(item.name)|\(item.type)|\(Inventory.sellPrice(item))"
            if let k = at[key] { out[k].count += 1 } else { at[key] = out.count; out.append(Stack(index: i, item: item, count: 1)) }
        }
        return out
    }

    /// #shop-sell-list
    @ViewBuilder
    private func sellList(_ run: Run) -> some View {
        VStack(spacing: 0) {
            if run.inventory.isEmpty {
                Text("Nothing in inventory to sell.").font(Theme.cinzel(10.9)).foregroundStyle(Color(hex: 0x909090))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            // 12.0.2: the same item once, with how many you have; selling
            // sells one (ten elixirs were ten rows).
            ForEach(Self.stacks(run.inventory), id: \.index) { stack in
                let item = stack.item
                let price = Inventory.sellPrice(item)
                let count = stack.count > 1 ? " ×\(stack.count)" : ""
                let equipped = item.isWeapon ? run.equippedWeapon : item.isArmor ? run.equippedArmor : nil
                let vs = item.compared(to: equipped).map { ", \($0) your \(item.isWeapon ? "weapon" : "armor")" } ?? ""
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(item.icon) \(item.name)\(count)" as String).font(Theme.cinzel(10.9)).foregroundStyle(Color(hex: 0xcc9944))
                        if let st = item.statText {
                            Text(st + (item.compared(to: equipped).map { " · \($0) equipped" } ?? "")).font(Theme.crimson(11.5, italic: true)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("\(price)g" as String) { model.sell(at: stack.index) }
                        .font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0xcc8844))
                        .padding(.vertical, 4).padding(.horizontal, 10)
                        .background(Color(hex: 0x1a0800)).overlay(Rectangle().stroke(Color(hex: 0xaa6622)))
                        .accessibilityLabel(((stack.count > 1 ? "Sell one \(item.name) for \(price) gold. You have \(stack.count)" : "Sell \(item.name) for \(price) gold") + (item.statSpoken.map { ". \($0.prefix(1).uppercased() + $0.dropFirst())\(vs)" } ?? "")) as String)
                }
                .padding(.vertical, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1a1a00)).frame(height: 1) }
            }
        }
        .padding(.bottom, 12)
    }
}

// MARK: Level up (#ov-levelup) and skill choice (#skill-choice-overlay)

@MainActor
struct LevelUpOverlay: View {
    @ObservedObject var model: RunModel
    let level: Int

    var body: some View {
        let lp = model.run.levelPoints
        DungeonDialog(maxWidth: 420, background: Color(hex: 0x0a0a06), border: Theme.goldDim) {
            Text(model.pointsOnly ? "⬆ Level Points" : "⬆ Level \(level)!" as String).font(Theme.decorative(22)).foregroundStyle(Theme.gold)
                .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Text("\(model.run.name) grows stronger. You have \(lp) Level Point\(lp != 1 ? "s" : "") to spend." as String)
                .font(Theme.crimson(14.4, italic: true)).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 10)
            (Text("ALLOCATE LEVEL POINTS — \(lp) remaining " as String) + Text("(unspent points carry over)").foregroundColor(Color(hex: 0x909090)))
                .font(Theme.cinzel(10.4)).tracking(1).foregroundStyle(Color(hex: 0xffaa44)).padding(.bottom, 8)
            VStack(spacing: 6) {
                ForEach(Progression.Stat.allCases, id: \.self) { stat in
                    Button {
                        if model.run.levelPoints <= 0 { Feedback.announce("No Level Points remaining."); return }
                        model.spend(stat)
                        Sound.sfx("sfx-confirm")
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(Self.icon(stat)) \(stat.label)" as String)
                            Text(stat.summary).font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x888888))
                            Spacer()
                        }
                        .font(Theme.cinzel(12)).foregroundStyle(lp > 0 ? Color(hex: 0xffaa44) : Color(hex: 0x555555))
                        .padding(.vertical, 8).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Color(hex: 0x0a0800)).overlay(Rectangle().stroke(lp > 0 ? Color(hex: 0xffaa44) : Color(hex: 0x333333)))
                    }
                    .disabled(lp <= 0)
                    .accessibilityLabel("\(Self.icon(stat)) \(stat.label). \(stat.summary). Tap to spend 1 Level Point." as String)
                }
            }
            .padding(.bottom, 16)
            Button(model.pointsOnly ? LocalizedStringKey("Done") : LocalizedStringKey("Continue Descent")) { model.continueAfterLevelUp() }
                .buttonStyle(WebButtonStyle(kind: .gold))
                .frame(maxWidth: .infinity)
                .accessibilityLabel(model.pointsOnly ? LocalizedStringKey("Done, back to exploring") : LocalizedStringKey("Continue your descent"))
        }
    }

    static func icon(_ s: Progression.Stat) -> String {
        switch s {
        case .strength: return "⚔️"
        case .stamina: return "❤️"
        case .defense: return "🛡️"
        case .intelligence: return "🧠"
        case .agility: return "🏃"
        case .luck: return "🍀"
        }
    }
}

/// 12.5 multiclass: which class takes the new level.
@MainActor
struct ClassLevelOverlay: View {
    @ObservedObject var model: RunModel

    var body: some View {
        let run = model.run
        DungeonDialog(maxWidth: 460, background: Color(hex: 0x0a0a14), border: Theme.goldDim) {
            Text("⚖️ Which Class Grows?").font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).padding(.bottom, 6)
                .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Text("Level \(run.level - Multiclass.owed(run) + 1). You are \(Multiclass.summary(run)). Choose which class takes this level. Its skills are offered next." as String)
                .font(Theme.crimson(13.6, italic: true)).foregroundStyle(Theme.textSecondary).lineSpacing(3)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.bottom, 16)
            VStack(spacing: 10) {
                ForEach(Multiclass.classes(run), id: \.self) { cls in
                    let now = Multiclass.level(run, cls)
                    Button { model.takeClassLevel(cls) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(Multiclass.name(cls)) \(now) → \(now + 1)" as String).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                            Text(Self.next(run, cls, now + 1)).font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14).padding(.horizontal, 18)
                        .background(Theme.bgStone).overlay(Rectangle().stroke(Theme.borderDim))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Multiclass.name(cls)), level \(now) to \(now + 1). \(Self.next(run, cls, now + 1))" as String)
                }
            }
        }
    }

    /// What the next level of a class brings.
    static func next(_ run: Run, _ cls: String, _ lv: Int) -> String {
        var parts: [String] = []
        if lv == Multiclass.rareAt { parts.append("Unlocks its rare skills.") }
        if lv == Multiclass.legendaryAt { parts.append("Unlocks its legendary skills.") }
        if cls == run.secondClass && lv == Multiclass.traitAt, let t = ClassTraits.trait(cls) { parts.append("Wakes its trait, \(t.name).") }
        if lv == Multiclass.pathAt && !Subclasses.options(for: cls).isEmpty
            && (cls == run.cls ? run.subclass == nil : run.subclass2 == nil) { parts.append("Choose its path.") }
        if parts.isEmpty {
            let tiers = lv >= Multiclass.legendaryAt ? "common, rare and legendary" : lv >= Multiclass.rareAt ? "common and rare" : "common"
            parts.append("Offers its \(tiers) skills.")
        }
        return parts.joined(separator: " ")
    }
}

@MainActor
struct SkillChoiceOverlay: View {
    @ObservedObject var model: RunModel

    var body: some View {
        let run = model.run
        DungeonDialog(maxWidth: 520, background: Color(hex: 0x0a0a14), border: Theme.goldDim) {
            Text("✨ Choose Your Skill").font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            Text((Multiclass.isMulticlass(run)
                  ? "\(Multiclass.name(run.levelClass ?? run.cls)) level \(Multiclass.level(run, run.levelClass ?? run.cls)) reached. Choose one skill to unlock. The others are gone."
                  : "Level \(run.level) reached. Choose one skill to unlock. The others are gone.") as String)
                .font(Theme.crimson(13.6, italic: true)).foregroundStyle(Theme.textSecondary).lineSpacing(3).padding(.bottom, 20)
            VStack(spacing: 10) {
                ForEach(run.skillChoices, id: \.self) { effect in
                    if let s = Skills.skill(effect, cls: run.cls) {
                        Button { model.pickSkill(effect) } label: { card(s) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(s.name). \(s.tier). \(s.desc) Costs \(s.spCost) SP." as String)
                    }
                }
            }
        }
    }

    private func card(_ s: Skill) -> some View {
        let tierColor: Color = s.tier == "legendary" ? Theme.gold : s.tier == "rare" ? Color(hex: 0x4a80d0) : Theme.ash
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("\(s.icon) \(s.name)" as String).font(Theme.cinzel(14)).foregroundStyle(Theme.ashLight)
                Text(s.tier).font(Theme.cinzel(9.3)).tracking(0.8).textCase(.uppercase).foregroundStyle(tierColor)
                    .padding(.vertical, 2).padding(.horizontal, 7)
                    .overlay(Rectangle().stroke(s.tier == "legendary" ? Theme.goldDim : s.tier == "rare" ? Color(hex: 0x2a5090) : Theme.borderDim))
            }
            Text(s.desc).font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
            Text("Cost: \(s.spCost) SP" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x7090c0))
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 14).padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(s.tier == "legendary" ? Theme.gold.opacity(0.04) : Theme.bgStone)
        .overlay(Rectangle().stroke(Theme.borderDim))
        .overlay(alignment: .leading) { Rectangle().fill(tierColor).frame(width: 3) }
    }
}

// MARK: Stats (#stats-overlay, showStats)

/// The character stats panel, from the dungeon or the character list.
struct StatsOverlay: View {
    let run: Run
    let deaths: [PlayerCharacter.Death]
    let close: () -> Void

    var body: some View {
        let skills = Skills.unlocked(run)
        let all = Skills.all(for: run.cls)
        let needed = run.level < run.levelCap ? "\(Progression.xpNeeded(atLevel: run.level))" : "MAX"
        DungeonDialog(maxWidth: 520, background: Color(hex: 0x0a0806), border: Theme.borderDim) {
            Text("📊 \(run.name)" as String).font(Theme.decorative(17.6)).foregroundStyle(Theme.gold).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            section("Character")
            grid(2, [("Class", "\(run.race) \(run.cls)"), ("Profession", run.prof),
                     ("Dungeon", run.dungeon.replacingOccurrences(of: "The ", with: "")), ("Difficulty", run.difficulty.rawValue)])
            section("Combat Stats")
            grid(3, [("Level", "Lv \(run.level)"), ("XP", "\(run.xp) / \(needed)"), ("Floor", "\(run.floor) / 10"),
                     ("HP", "\(run.hp) / \(run.maxHp)"), ("SP", "\(run.sp) / \(run.maxSp)"), ("Lives", "\(run.lives) / \(run.maxLives)"),
                     ("Attack", "\(run.atk.lowerBound + run.totalAtkBonus) — \(run.atk.upperBound + run.totalAtkBonus)"),
                     ("Defense", "\(run.totalDef)"), ("Gold", "\(run.gold)g")])
            section("Run Progress")
            grid(2, [("Enemies Slain", "\(run.kills)"), ("Potions Used", run.usedPotion ? "Yes" : "None yet"),
                     ("NG+", run.ngPlus ? "Active" : "No"), ("Daily Challenge", "None")])
            section("Unlocked Skills (\(skills.count) of \(all.count))")
            if skills.isEmpty {
                Text("No skills unlocked yet — level up to choose skills.").font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
            } else {
                VStack(spacing: 5) {
                    ForEach(skills, id: \.effect) { s in
                        HStack {
                            Text("\(s.icon) \(s.name) " as String) + Text(s.tier).font(Theme.cinzel(9.3)).foregroundColor(Theme.textDim)
                            Spacer()
                            Text("\(s.spCost) SP" as String).foregroundStyle(Color(hex: 0x7090c0))
                        }
                        .font(Theme.cinzel(11.5)).foregroundStyle(Theme.ashLight)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.bottom, 8)
            }
            section("Inventory (\(run.inventory.count) items)")
            if run.inventory.isEmpty {
                Text("Empty satchel.").font(Theme.crimson(12.5, italic: true)).foregroundStyle(Theme.textDim)
            } else {
                FlowRow(spacing: 6) {
                    // 12.8 (FightFireWithFire): the same item once, with how many.
                    ForEach(ShopOverlay.stacks(run.inventory), id: \.index) { st in
                        let i = st.item
                        Text("\(i.icon) \(i.name)\(st.count > 1 ? " ×\(st.count)" : "")" as String).font(Theme.cinzel(10.4)).foregroundStyle(Theme.ash)
                            .accessibilityLabel(st.count > 1 ? "\(i.name), \(st.count) of them" : i.name)
                            .padding(.vertical, 4).padding(.horizontal, 10)
                            .background(Theme.bgStone).overlay(Rectangle().stroke(Theme.borderDim))
                    }
                }
                .padding(.bottom, 8)
            }
            if !deaths.isEmpty {
                section("Death Log")
                ForEach(Array(deaths.enumerated()), id: \.offset) { _, d in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("☠ Floor \(d.floor) · Lv \(d.level > 0 ? "\(d.level)" : "?") · \(d.date)" as String).font(Theme.cinzel(10.4)).foregroundStyle(Theme.bloodBright)
                        Text("Slain by \(d.killedBy) — \(d.kills) kills, \(d.gold)g\(d.bestDmg > 0 ? ", best hit: \(d.bestDmg)" : "")" as String)
                            .font(Theme.crimson(12.5)).foregroundStyle(Theme.textSecondary)
                        Text(d.flavor).font(Theme.crimson(11.2, italic: true)).foregroundStyle(Theme.textDim)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
            }
            Button("← Close") { close(); Feedback.announce("Stats closed.") }
                .buttonStyle(WebButtonStyle(kind: .ghost))
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
                .accessibilityLabel("Close stats")
        }
    }

    private func section(_ t: String) -> some View {
        Text(t).font(Theme.cinzel(10.4)).tracking(2.5).textCase(.uppercase).foregroundStyle(Theme.goldDim)
            .padding(.top, 10).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func grid(_ cols: Int, _ items: [(String, String)]) -> some View {
        EagerGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: cols), spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, kv in
                VStack(spacing: 2) {
                    Text(kv.1).font(Theme.cinzel(12.5)).foregroundStyle(Theme.ashLight).multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    Text(kv.0).font(Theme.cinzel(8.8)).tracking(1).textCase(.uppercase).foregroundStyle(Theme.textDim)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8).padding(.horizontal, 4)
                .background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(kv.0): \(kv.1)" as String)
            }
        }
    }
}

// MARK: Death cinematic (#death-cinematic)

@MainActor
struct DeathCinematic: View {
    @ObservedObject var model: RunModel
    @State private var line = ""

    var body: some View {
        let r = model.run
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("\(r.dungeon.uppercased()) · FLOOR \(r.floor)" as String).font(Theme.cinzel(10.4)).tracking(3.5)
                    .foregroundStyle(Color(hex: 0x664444))
                Text(line).font(Theme.crimson(20, italic: true)).foregroundStyle(Color(hex: 0xd4a0a0))
                    .multilineTextAlignment(.center).lineSpacing(5)
                Text("\(r.name) — \(r.race) \(r.cls)" as String).font(Theme.cinzel(13)).foregroundStyle(Theme.ashLight)
                Text("Slain by \(model.killer) · \(r.kills) enemies defeated" as String).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x909090))
                Text("· TAP TO CONTINUE ·").font(Theme.cinzel(8.8)).tracking(3.5).foregroundStyle(.white.opacity(0.3))
                    .padding(.top, 32)
            }
            .padding(30)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Tap to continue to run summary")
        .accessibilityAction { finish() }
        .onAppear {
            line = model.deathCinematicLine
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) { finish() }
        }
    }

    private func finish() {
        guard model.showingDeathCinematic else { return }
        withAnimation { model.showingDeathCinematic = false }
        model.summaryMusic(victory: false)
        Feedback.announce("Run ended. Return to menu when ready.")
    }
}

// MARK: Run summary (#screen-runsummary)

@MainActor
struct RunSummaryView: View {
    @ObservedObject var model: RunModel
    let victory: Bool
    @Binding var choosingPath: Bool
    @Binding var choosingDungeon: Bool
    @EnvironmentObject var router: Router

    /// 12.6: the end of a raid on a Lair.
    private var heist: Bool { model.run.lairRaid != nil }

    private var closing: String {
        let r = model.run
        if let raid = r.lairRaid {
            return victory ? "You slipped past \(raid.owner)'s defenses and emptied part of their vault. They'll know your name."
                : "\(raid.owner)'s Lair held. Your hero walks away bruised but whole, and the vault keeps your entry fee."
        }
        return victory ? UIText.shared.closingLine(dungeon: r.dungeon, cls: r.cls)
            : "The dungeon claimed you on floor \(r.floor). It will not forget your name. Neither should you."
    }

    var body: some View {
        let r = model.run
        let t = model.elapsed
        let time = "\(t / 60)m \(t % 60 < 10 ? "0" : "")\(t % 60)s"
        let skills = Skills.unlocked(r)
        ZStack {
            WebBackground()
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 6) {
                        Text(victory ? "👑" : "💀").font(.system(size: 52)).accessibilityHidden(true)
                        Text(r.dungeon.uppercased()).font(Theme.cinzel(11.2)).tracking(4).foregroundStyle(Theme.goldDim)
                        Text(heist ? (victory ? "Vault Cracked" : "Caught in the Lair") : victory ? "Dungeon Cleared" : "The Dark Claims You").font(Theme.decorative(26))
                            .foregroundStyle(victory ? Theme.gold : Theme.bloodBright)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(r.name) · \(r.race) \(r.cls) · \(r.difficulty.rawValue)" as String).font(Theme.cinzel(11.5)).foregroundStyle(Theme.ash)
                    }
                    .multilineTextAlignment(.center)
                    Text(closing)
                        .font(Theme.crimson(16, italic: true)).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center).lineSpacing(4)
                        .padding(.horizontal, 10)
                        .accessibilityLabel("Closing line: " + closing)
                    EagerGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        stat("\(r.kills)", "Enemies Slain")
                        stat("Floor \(r.floor)", "Reached")
                        stat("Lv \(r.level)", "Level")
                        stat("\(r.gold)g", "Gold")
                        stat(time, "Time")
                        stat(victory ? "✓" : "✗", "Cleared")
                        if r.bestHit > 0 { stat("\(r.bestHit)", "Best Hit") }
                        if r.potionsUsed > 0 { stat("\(r.potionsUsed)", "Potions Used") }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Run statistics")
                    if !skills.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("SKILLS USED THIS RUN").font(Theme.cinzel(10.4)).tracking(3).foregroundStyle(Theme.goldDim)
                            ForEach(skills, id: \.effect) { s in
                                HStack {
                                    Text("\(s.icon) \(s.name)" as String).foregroundStyle(Theme.ashLight)
                                    Spacer()
                                    Text("\(s.tier) · \(s.spCost) SP" as String).font(Theme.cinzel(11.5)).foregroundStyle(Theme.textDim)
                                }
                                .font(Theme.cinzel(12.5))
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
                    }
                    VStack(spacing: 10) {
                        if heist {
                            Button("🗡 Back to Heists") { router.goTo(.lair) }
                                .buttonStyle(WebButtonStyle(kind: .gold))
                                .accessibilityLabel("Back to Heists")
                        } else if !model.characterGone {
                            Button("⚔ Play Again") { router.goTo(.dungeon(model.characterID, resume: false)) }
                                .buttonStyle(WebButtonStyle(kind: .gold))
                                .accessibilityLabel("Play again with this character")
                        }
                        if victory && !model.isChallenge {
                            Button("⬆ Continue...") { choosingPath = true }
                                .buttonStyle(WebButtonStyle(kind: .gold))
                                .accessibilityLabel("Continue Journey to next dungeon or New Game Plus")
                            Button("🗺 Choose a Dungeon") { choosingDungeon = true }
                                .buttonStyle(WebButtonStyle(kind: .gold))
                                .accessibilityLabel("Choose a Dungeon — pick any dungeon you've unlocked, normal or New Game Plus")
                        }
                        Button("← Character Select") { router.goTo(.charlist) }
                            .buttonStyle(WebButtonStyle(kind: .ghost))
                            .accessibilityLabel("Return to character selection")
                    }
                    .padding(.top, 6)
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(v).font(Theme.cinzel(15, weight: .semibold)).foregroundStyle(Theme.gold).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.cinzel(8.8)).tracking(1).textCase(.uppercase).foregroundStyle(Theme.textDim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.bgDeep).overlay(Rectangle().stroke(Theme.borderDim))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(v)" as String)
    }
}

/// Gambler's Spirit's choice (showChoiceModal).
@MainActor
struct GambleOverlay: View {
    @ObservedObject var model: RunModel

    var body: some View {
        let stake = Gambler.stake(model.run)
        DungeonDialog(maxWidth: 420) {
            Text("🎲 Gambler's Spirit").font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                .padding(.bottom, 8).accessibilityAddTraits(.isHeader)
            Text("Bet the \(stake) gold you earned this floor on a coin flip. Win, it doubles (+\(stake)). Lose, half of it is gone (-\(stake / 2))." as String)
                .font(Theme.crimson(14)).foregroundStyle(Theme.textSecondary).padding(.bottom, 16)
            HStack(spacing: 10) {
                Button("🎲 Flip the Coin") { model.gamble(roll: true) }
                    .buttonStyle(WebButtonStyle(kind: .gold)).disabled(stake == 0)
                    .accessibilityLabel(stake == 0 ? "Flip the coin. You haven't earned gold on this floor yet." : "Flip the coin for \(stake) gold" as String)
                Button("Keep It for Later") { model.gamble(roll: false) }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
            }
        }
        .onAppear {
            Feedback.announce(stake == 0 ? "Gambler's Spirit. You haven't earned gold on this floor yet. Keep it for later."
                              : "Gambler's Spirit. Bet the \(stake) gold you earned this floor. Win, plus \(stake). Lose, minus \(stake / 2).")
        }
    }
}

// MARK: Subclass (#ov-subclass)

@MainActor
struct SubclassOverlay: View {
    @ObservedObject var model: RunModel

    var body: some View {
        let run = model.run
        // 12.5: a multiclass hero's second class chooses at its own level 5.
        let cls = Subclasses.pendingClass(run) ?? run.cls
        let options = Subclasses.options(for: cls)
        let second = cls != run.cls
        DungeonDialog(dim: 0.97, maxWidth: 480) {
            Text(second ? "Choose Your \(Multiclass.name(cls)) Path" : "Choose Your Subclass").font(Theme.decorative(16)).foregroundStyle(Theme.gold)
                .frame(maxWidth: .infinity).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
            Text(second
                 ? "Your \(Multiclass.name(cls)) training reaches level 5. Choose its path. Your \(Multiclass.name(run.cls)) path stays. This choice is permanent for this run."
                 : "You are a \(Multiclass.name(run.cls)). Your training diverges at level 5. This choice is permanent for this run." as String)
                .font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x909090)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.bottom, 20)
            VStack(spacing: 12) {
                ForEach(options) { sub in
                    Button { model.chooseSubclass(sub.id) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text(sub.icon).font(.system(size: 24))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sub.name).font(Theme.cinzel(12.8)).foregroundStyle(Theme.gold)
                                    Text(sub.passive).font(Theme.cinzel(9.6)).foregroundStyle(Color(hex: 0x44aa44))
                                }
                            }
                            Text(sub.desc).font(Theme.cinzel(10.4)).foregroundStyle(Color(hex: 0x888888)).lineSpacing(5)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0x080808)).overlay(Rectangle().stroke(Color(hex: 0x333333)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(sub.name). \(sub.desc). Passive: \(sub.passive). Press to choose this subclass." as String)
                }
            }
        }
        .onAppear {
            if options.count >= 2 {
                Feedback.announce("Level 5 reached. Choose your subclass as a \(run.cls). Option 1: \(options[0].name). \(options[0].desc). Option 2: \(options[1].name). \(options[1].desc)")
            }
        }
    }
}

// MARK: Spirits (openPauseSpirits)

@MainActor
struct SpiritsOverlay: View {
    @ObservedObject var model: RunModel
    let close: () -> Void

    var body: some View {
        let list = Spirits.available(earned: model.earnedSpirits)
        DungeonDialog(maxWidth: 440) {
            Text("✨ Your Spirits").font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                .padding(.bottom, 12).accessibilityAddTraits(.isHeader)
            ForEach(list) { sp in
                let active = model.run.spirit == sp.id
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(sp.icon) \(sp.name)\(active ? " ✓" : "")" as String).font(Theme.cinzel(11.2)).foregroundStyle(Color(hex: 0xe0c080))
                        Text(sp.ability).font(Theme.crimson(12)).foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityHidden(true)
                    Spacer()
                    Button(active ? "Active" : "Activate") { model.switchSpirit(sp.id) }
                        .font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0xffaa44))
                        .padding(.vertical, 4).padding(.horizontal, 10)
                        .background(Color(hex: 0x0a0800)).overlay(Rectangle().stroke(Color(hex: 0xffaa44)))
                        .disabled(active)
                        .accessibilityLabel((active ? "Currently active: " : "Activate ") + "\(sp.name). \(sp.ability)")
                }
                .padding(8).background(Color(hex: 0x050505))
                .overlay(Rectangle().stroke(active ? Color(hex: 0xffaa44) : Color(hex: 0x222222)))
                .padding(.bottom, 6)
            }
            Button("← Close", action: close).buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity).padding(.top, 8)
                .accessibilityLabel("Close spirits")
        }
        .onAppear { Feedback.announce("Your spirits. \(list.count) collected. Swipe through to activate one.") }
    }
}

/// #skillbook-overlay: the learned skills, with Move Up and Move Down to
/// change their order (and the order of the combat buttons).
/// 12.5: Attack, Healing, Defense and Buffs tabs over a list of skills.
struct SkillTabBar: View {
    let effects: [String]
    let cls: String
    @Binding var tab: SkillTabs.Tab?

    var body: some View {
        let tabs = SkillTabs.present(effects, cls: cls)
        if effects.count > 4 && tabs.count > 1 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
                Button("All (\(effects.count))") { choose(nil) }
                    .buttonStyle(ToggleButtonStyle(on: tab == nil))
                    .accessibilityAddTraits(tab == nil ? .isSelected : [])
                    .accessibilityLabel("All skills, \(effects.count)")
                ForEach(tabs, id: \.self) { t in
                    let n = count(t)
                    Button("\(t.icon) \(t.name) (\(n))") { choose(t) }
                        .buttonStyle(ToggleButtonStyle(on: tab == t))
                        .accessibilityAddTraits(tab == t ? .isSelected : [])
                        .accessibilityLabel("\(t.name) skills, \(n)")
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func count(_ t: SkillTabs.Tab) -> Int { effects.filter { SkillTabs.tab($0, cls: cls) == t }.count }

    private func choose(_ t: SkillTabs.Tab?) {
        tab = t
        Sound.sfx("sfx-select")
        Feedback.announce("\(t?.name ?? "All") skills. \(t.map(count) ?? effects.count).")
    }
}

struct SkillBookOverlay: View {
    @ObservedObject var model: RunModel
    let close: () -> Void
    @State private var tab: SkillTabs.Tab?

    var body: some View {
        let all = model.skills
        let cls = model.run.cls
        let list = all.filter { tab == nil || SkillTabs.tab($0.effect, cls: cls) == tab }
        DungeonDialog(maxWidth: 440) {
            Text("📖 Skill Book").font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                .padding(.bottom, 12).accessibilityAddTraits(.isHeader)
            SkillTabBar(effects: all.map(\.effect), cls: cls, tab: $tab)
            if all.isEmpty {
                Text("No skills unlocked yet. Level up to choose your first skill.")
                    .font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
            }
            ForEach(Array(list.enumerated()), id: \.element.effect) { i, sk in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(sk.icon) \(sk.name) · \(sk.tier)" as String).font(Theme.cinzel(11.2)).foregroundStyle(Color(hex: 0xe0c080))
                        Text(sk.desc).font(Theme.crimson(12)).foregroundStyle(Theme.textSecondary)
                        Text("\(model.skillCost(sk)) SP" as String).font(Theme.cinzel(9.9)).foregroundStyle(Color(hex: 0x6080c0))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(i + 1) of \(list.count). \(sk.name). \(sk.tier). \(sk.desc) Costs \(model.skillCost(sk)) SP." as String)
                    Spacer()
                    // Reordering works on the whole list (the All tab).
                    if tab == nil {
                        VStack(spacing: 4) {
                            Button("▲") { model.moveSkill(sk.effect, by: -1) }
                                .disabled(i == 0)
                                .accessibilityLabel("Move \(sk.name) up" as String)
                            Button("▼") { model.moveSkill(sk.effect, by: 1) }
                                .disabled(i == list.count - 1)
                                .accessibilityLabel("Move \(sk.name) down" as String)
                        }
                        .font(Theme.cinzel(12)).foregroundStyle(Color(hex: 0xffaa44))
                        .buttonStyle(.plain)
                    }
                }
                .padding(8).background(Color(hex: 0x050505))
                .overlay(Rectangle().stroke(Color(hex: 0x222222)))
                .padding(.bottom, 6)
            }
            Button("← Close", action: close).buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity).padding(.top, 8)
                .accessibilityLabel("Close skill book")
        }
        .onAppear {
            Feedback.announce(all.isEmpty ? "Skill Book. Level up to unlock skills."
                              : "Skill Book. \(all.count) skills unlocked, in tabs: Attack, Healing, Defense and Buffs. Use Move Up and Move Down on the All tab to reorder.")
        }
    }
}

/// 12.1: after a win, any unlocked dungeon, as a normal run (your level
/// carries over) or New Game+.
struct ChooseDungeonOverlay: View {
    @ObservedObject var model: RunModel
    @EnvironmentObject var game: GameModel
    let close: () -> Void
    @State private var picked: String?

    var body: some View {
        let list = game.unlockedDungeons()
        DungeonDialog(maxWidth: 460) {
            if let d = picked {
                Text("🗺 \(d)" as String).font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                    .padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                Text("How do you want to face it?").font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
                    .padding(.bottom, 10)
                Button("⚔ Normal") { close(); model.travel(to: d, newGamePlus: false) }
                    .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
                    .accessibilityLabel("Normal — enter \(d) with your current level" as String)
                Button("🔄 New Game+") { close(); model.travel(to: d, newGamePlus: true) }
                    .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity).padding(.top, 6)
                    .accessibilityLabel("New Game Plus — enter \(d) with harder enemies" as String)
                Button("← Back") { picked = nil; Feedback.announce("Choose a dungeon.") }
                    .buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity).padding(.top, 8)
                    .accessibilityLabel("Back to the dungeon list")
            } else {
                Text("🗺 Choose a Dungeon").font(Theme.decorative(15.2)).foregroundStyle(Theme.gold)
                    .padding(.bottom, 12).accessibilityAddTraits(.isHeader)
                ForEach(list, id: \.self) { d in
                    let here = d == model.run.dungeon
                    Button((here ? "\(d) · just cleared" : d) as String) {
                        picked = d
                        Sound.sfx("sfx-select")
                        Feedback.announce("\(d). Normal or New Game Plus?")
                    }
                    .buttonStyle(WebButtonStyle(kind: here ? .ghost : .gold)).frame(maxWidth: .infinity).padding(.bottom, 4)
                    .accessibilityLabel((here ? "\(d), the dungeon you just cleared" : d) as String)
                }
                Button("← Cancel", action: close).buttonStyle(WebButtonStyle(kind: .ghost)).frame(maxWidth: .infinity).padding(.top, 8)
                    .accessibilityLabel("Cancel and return to the end screen")
            }
        }
        .onAppear { Feedback.announce("Choose a dungeon. \(list.count) unlocked.") }
    }
}

/// #ov-boss-riddle
struct BossRiddleOverlay: View {
    @ObservedObject var model: RunModel
    let riddle: BossRiddles.Riddle

    var body: some View {
        WebOverlay(danger: true) {
            Text("❓ THE BOSS SPEAKS").font(Theme.cinzel(11)).tracking(3).foregroundStyle(Theme.bloodBright)
            OverlayText(text: riddle.question)
            ForEach(Array(riddle.answers.enumerated()), id: \.offset) { i, a in
                Button(a) { model.answerRiddle(i) }
                    .buttonStyle(WebButtonStyle(kind: .ghost))
                    .accessibilityLabel("Answer \(i + 1): \(a)" as String)
            }
            Text("\(model.riddleSeconds)" as String).font(Theme.decorative(22)).foregroundStyle(Theme.gold)
                .accessibilityLabel("\(model.riddleSeconds) seconds left" as String)
        }
    }
}

// MARK: Music Box tutorial (#musicbox-tutorial)

/// The first time you meet the Music Box: how its melody works.
struct MusicBoxTutorial: View {
    let close: () -> Void

    var body: some View {
        WebOverlay {
            Text("✦ NEW ENEMY ENCOUNTERED ✦").font(Theme.cinzel(10.4)).tracking(4).foregroundStyle(Theme.goldDim)
            OverlayTitle(text: "🎵 The Music Box")
            OverlayText(text: "This enemy fights differently.")
            VStack(alignment: .leading, spacing: 6) {
                Text("HOW IT WORKS:").font(Theme.cinzel(11.2)).foregroundStyle(Theme.goldDim)
                Text("⚔ Your turn: Attack or use skills normally.")
                Text("🎵 After you attack: The melody plays. You cannot act.")
                Text("💀 3 damage ticks: Each note deals damage. Defending reduces this by 50%.")
                Text("✦ Then: Melody ends. Your turn returns. Repeat.")
            }
            .font(Theme.crimson(13)).foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: .combine)
            Text("Tip: Defend before attacking to reduce melody damage.")
                .font(Theme.cinzel(10.4)).foregroundStyle(Theme.textDim)
            Button("I understand — Begin the Fight ⚔", action: close)
                .buttonStyle(WebButtonStyle(kind: .gold)).frame(maxWidth: .infinity)
                .accessibilityLabel("I understand. Start the fight.")
        }
        .onAppear {
            Feedback.announce("New enemy. The Music Box. Listen carefully. After each attack you make, the melody plays and deals damage 3 times before your turn returns. Defending reduces melody damage by 50 percent. Press I understand to begin the fight.", after: 0.8)
        }
    }
}

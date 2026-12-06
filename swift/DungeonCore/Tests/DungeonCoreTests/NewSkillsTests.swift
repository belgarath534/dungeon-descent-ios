import XCTest
@testable import DungeonCore

/// 12.5: ten new skills a class.
final class NewSkillsTests: XCTestCase {
    static let batch1: [String: [String]] = [
        "Cleric": ["mending-touch", "radiant-spark", "candle-ward", "rebuke", "beacon-of-hope", "holy-fire", "sacred-vow", "choir-of-angels", "divine-intervention", "judgment-day"],
        "Wizard": ["arcane-dart", "mirror-image", "fire-bolt", "runic-ward", "lightning-lance", "dispel", "arcane-echo", "disintegrate", "wizards-tower", "prismatic-spray"],
        "Elementalist": ["ember-whip", "granite-skin", "gust", "frostbite", "magma-fist", "tidal-wave", "static-field", "avatar-of-storms", "primal-fusion", "eruption"],
        "VoidWalker": ["void-lash", "blink", "hollow-touch", "unravel", "rift-tear", "event-horizon", "null-spike", "starless-night", "void-embrace", "erase"],
        "ShadowMage": ["gloom-bolt", "whisper-of-fear", "shadow-leech", "veil", "umbral-chains", "dark-harvest", "doppelganger", "eclipse", "shadow-puppet", "abyss-lord"],
        "Shaman": ["sh-chain-lightning", "sh-healing-totem", "sh-wind-shear", "sh-spirit-drum", "sh-spirit-wolf", "sh-rain-call", "sh-magma-totem", "sh-elemental-fury", "sh-spirit-walk", "sh-thunderstorm"],
        "Arcanist": ["arc-mana-lance", "arc-study", "arc-glyph", "arc-missiles", "arc-mana-drain", "arc-null-field", "arc-rune-of-power", "arc-astral-beam", "arc-infinite-loop", "arc-unravel"],
        "PlagueDoctor": ["pd-adrenaline", "pd-scalpel", "pd-poultice", "pd-contagion", "pd-crows-feast", "pd-fumigate", "pd-diagnosis", "pd-purge-by-fire", "pd-patient-zero", "pd-bring-out-dead"],
        "Artificer": ["ar-wrench", "ar-bear-trap", "ar-battery", "ar-rocket", "ar-power-armor", "ar-drones", "ar-magnet", "ar-mech-suit", "ar-gear-grinder", "ar-chain-reaction"],
        "TimeMage": ["quicken", "second-hand", "borrowed-time", "hourglass-shield", "time-bomb", "echo-strike", "freeze-frame", "rewind-the-wound", "accelerate", "aging-curse"],
        "BloodKnight": ["red-edge", "bloodlust", "clotted-guard", "open-vein", "crimson-thorns", "sanguine-feast", "blood-for-blood", "scarlet-tide", "vampire-lord", "heartstopper"],
        "Druid": ["moonbeam", "leaf-shield", "stag-charge", "healing-rain", "panther-form", "strangling-vines", "lunar-blessing", "wyrm-form", "gaias-heart", "tempest"],
        "Warlock": ["hellfire-spark", "minor-pact", "evil-eye", "dread", "imp-swarm", "curse-of-weakness", "soul-siphon", "summon-archfiend", "madness", "abyssal-gate"],
        "DeathKnight": ["frost-strike", "bone-armor", "blood-boil", "ghoul-bite", "howling-blast", "anti-magic-shell", "rune-strike", "frost-wyrm", "crown-of-winter", "undeath"],
        "Ranger": ["twin-arrows", "hawk-strike", "hide-in-brush", "fire-arrow", "animal-companion", "headshot", "snare-trap", "arrow-storm", "spirit-of-the-hunt", "one-shot-one-kill"],
        "Sentinel": ["shield-slam", "hold-the-line", "guardians-resolve", "riposte", "watchtower", "stoneguard", "shieldbreaker", "living-fortress", "vengeful-aegis", "the-last-wall"],
        "Naturalist": ["boar-rush", "spore-cloud", "herbal-poultice", "owl-eyes", "wolf-pack", "thick-barkskin", "hornet-nest", "great-bears-maul", "wild-hunt", "rebirth-of-spring"],
        "Sorcerer": ["magic-missile", "ember-spark", "arcane-ward", "focus", "thunderclap", "ice-prison", "mana-scorch", "falling-meteor", "starfall", "overchannel"],
        "Necromancer": ["bone-spear", "blood-siphon", "grave-chill", "wither", "haunt", "grave-rise", "soul-rot", "bone-colossus", "reapers-toll", "unholy-covenant"],
        "Berserker": ["wild-swing", "seething", "bloodletting", "savage-bite", "skull-crusher", "pain-fuel", "whirlwind", "unchained", "blood-moon-fury", "last-berserk"],
        "Bard": ["sharp-note", "jig", "encore", "drumbeat", "brass-blast", "mocking-verse", "ballad-of-ages", "showstopper", "standing-ovation", "sirens-song"],
        "Alchemist": ["fire-flask", "tonic", "frost-vial", "quick-mix", "shrapnel-bomb", "iron-skin-draught", "caustic-cloud", "magma-grenade", "mutagen", "liquid-gold-elixir"],
        "Warrior": ["shoulder-charge", "second-wind", "pommel-strike", "brace", "cleave", "rallying-shout", "iron-retort",
                    "earthsplitter", "banner-of-the-fallen", "last-light"],
        "Monk": ["palm-strike", "deflecting-hands", "breath-of-stone", "flowing-kicks", "chi-burst", "still-water", "mirror-palm",
                 "hundred-fists", "empty-mind", "phoenix-palm"],
        "Assassin": ["throat-jab", "caltrops", "quick-fingers", "vanish", "kidney-shot", "venom-cocktail", "expose-weakness",
                     "thousand-shadows", "silent-death", "blade-dancer"],
        "Paladin": ["shield-of-faith", "righteous-blow", "blessing", "holy-ward", "hammer-of-light", "oath-of-vengeance", "purify",
                    "avenging-wings", "martyrs-light", "aegis-of-dawn"],
    ]

    func fightRun(_ cls: String, _ effect: String) -> Run {
        var r = Run(character: PlayerCharacter(name: "T", cls: cls, race: "Human", prof: "Thief",
                                               dungeon: "Crypt of Malachar", difficulty: .wanderer))
        r.inCombat = true
        r.enemy = Enemy(name: "Dummy", icon: "🎯", hp: 1000, maxHp: 1000, atk: 1...1, gold: 1...1)
        r.unlockedSkills = [effect]
        // Half-full SP, so skills that give SP back can show it.
        r.maxHp = 200; r.hp = 100; r.sp = 50; r.maxSp = 100
        return r
    }

    func json(_ f: FightEffects) -> Data { (try? JSONEncoder().encode(f)) ?? Data() }

    func testEveryClassGainsFourThreeAndThree() {
        for (cls, effects) in Self.batch1 {
            let skills = Skills.all(for: cls)
            XCTAssertEqual(skills.count, ["Ranger", "Sentinel"].contains(cls) ? 24 : 25, cls)   // those two had 14
            let tiers = effects.compactMap { e in skills.first { $0.effect == e }?.tier }
            XCTAssertEqual(tiers, ["common", "common", "common", "common", "rare", "rare", "rare", "legendary", "legendary", "legendary"], cls)
        }
    }

    func testEveryNewSkillHasItsOwnBehaviourAndWorksInAFight() {
        for (cls, effects) in Self.batch1 {
            for e in effects {
                XCTAssertNotNil(SkillTable.specs["\(cls)/\(e)"], "\(cls)/\(e) has no behaviour")
                var r = fightRun(cls, e)
                var d = SeededDice(seed: 7)
                let enemyHp = r.enemy!.hp, hp = r.hp, sp = r.sp
                let res = Skills.use(&r, e, dice: &d)
                XCTAssertTrue(res.acted, "\(cls)/\(e): \(res.announcement)")
                let changed = r.enemy.map { $0.hp != enemyHp } ?? true
                XCTAssertTrue(changed || r.hp != hp || r.sp != sp || json(r.fight) != json(fightRun(cls, e).fight) || r.freeSkills > 0,
                              "\(cls)/\(e) did nothing")
            }
        }
    }

    func testFocusGivesSPBack() {
        var r = fightRun("Sorcerer", "focus")
        var d = SeededDice(seed: 1)
        _ = Skills.use(&r, "focus", dice: &d)
        XCTAssertEqual(r.sp, 55, "costs 5, gives 10")
    }

    func testAFewNumbers() {
        var r = fightRun("Paladin", "blessing")
        var d = SeededDice(seed: 1)
        _ = Skills.use(&r, "blessing", dice: &d)
        XCTAssertGreaterThanOrEqual(r.hp, 119, "heals 20 (the enemy hits for 1)")
        var s = fightRun("Assassin", "silent-death")
        s.enemy!.hp = 250
        _ = Skills.use(&s, "silent-death", dice: &d)
        XCTAssertTrue(s.enemy == nil || s.enemy!.hp <= 0, "below 30%: dead")
    }
}

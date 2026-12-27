"""Makes the next App Store version (VERSION, default 11.9) for iPhone, Mac
and Apple Vision Pro in App Store Connect, if it isn't there yet, and fills in
"What's New" in English and Portuguese. Run by the "New App Store version"
GitHub workflow with the key the TestFlight workflow finds. Safe to run again.
The build is picked and the version sent to review separately
(store/submit_version.py), once the TestFlight builds are processed.
"""
import os, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "com.dungeon.descent"
def _project_version():
    """MARKETING_VERSION from swift/App/project.yml: the version being built."""
    import re
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "swift", "App", "project.yml")
    m = re.search(r'^\s*MARKETING_VERSION:\s*"?([0-9.]+)"?', open(path, encoding="utf-8").read(), re.M)
    return m.group(1) if m else "12.5"


VERSION = os.environ.get("VERSION") or _project_version()
# Only these platforms (store-submit-ios: "IOS").
PLATFORMS = os.environ.get("PLATFORMS", "IOS MAC_OS VISION_OS").split()

WHATS_NEW_12_0 = {
    "en-US": """New in 12.0, The Legends Update:
• Co-op Dungeon: fight through ten floors with up to three friends, on iPhone, Mac, Apple Vision Pro and the web together. Share a 4-letter room code.
• A new main menu with tabs along the bottom: Play, Modes, Multiplayer, More and Settings. Prefer the old list? Settings, Gameplay, Classic Menu.
• Hunting Grounds, remade: track a beast by sound. Listen for its call, read its tracks, sneak up, then ambush or trap it. Three bounties a day and five legends to hunt, narrated by Lewis, a new recorded narrator.
• Lewis Voice Pack (iPhone and iPad): Lewis can read the whole game to you in place of VoiceOver's voice. A free download in Settings, Voice Pack; he speaks on your device, no internet needed after that. English only for now.
• Battle Pass: 50 tiers a season, earned by playing, never bought, with five new quests every Monday.
• Prestige: start a max-level character over for a permanent star, up to 10.
• Cloud sync: your whole save travels between your devices and the web.
• Twice the character slots: keep up to 10 characters.
• Audio Map: hear the whole floor as sounds around you. Best with headphones.
• Apple Watch: World Boss strikes, the Battle Pass, your daily reward, Quick Fight with the Digital Crown, wrist alerts, Siri and new complications.
• The whole game is now in Portuguese.
• Game Center is in the Multiplayer tab.
• Fixes: the VoiceOver rotor no longer jumps back to Actions in the dungeon, forged spirits show up when creating a character, and the Gauntlet Champion title is now given.""",
    "pt-BR": """Novidades da 12.0, A Atualização das Lendas:
• Masmorra Cooperativa: atravesse dez andares com até três amigos, no iPhone, Mac, Apple Vision Pro e na web juntos. Compartilhe um código de sala de 4 letras.
• Um novo menu principal com abas na parte de baixo: Jogar, Modos, Multijogador, Mais e Ajustes. Prefere a lista antiga? Ajustes, Jogabilidade, Menu Clássico.
• Campo de Caça, refeito: rastreie uma fera pelo som. Escute o chamado, leia as pegadas, chegue em silêncio e embosque ou arme uma armadilha. Três caçadas por dia e cinco lendas, narradas por Alex, um novo narrador gravado.
• Pacote de Voz Lewis (iPhone e iPad): Lewis pode ler o jogo inteiro para você no lugar da voz do VoiceOver. Download grátis em Ajustes, Pacote de Voz; ele fala no próprio aparelho, sem internet depois disso. Por enquanto só em inglês.
• Passe de Batalha: 50 níveis por temporada, ganhos jogando, nunca comprados, com cinco missões novas toda segunda.
• Prestígio: recomece um personagem no nível máximo em troca de uma estrela permanente, até 10.
• Sincronização na nuvem: seu salvamento inteiro viaja entre seus aparelhos e a web.
• O dobro de vagas de personagem: tenha até 10 personagens.
• Mapa Sonoro: ouça o andar inteiro como sons ao seu redor. Melhor com fones de ouvido.
• Apple Watch: golpes no Chefe Mundial, o Passe de Batalha, a recompensa diária, Luta Rápida com a Digital Crown, alertas no pulso, Siri e novas complicações.
• O jogo inteiro agora está em português.
• O Game Center está na aba Multijogador.
• Correções: o rotor do VoiceOver não volta mais para Ações na masmorra, espíritos forjados aparecem ao criar um personagem e o título Campeão do Desafio agora é concedido.""",
}
# 12.0.1: fixes only; What's New lists them.
WHATS_NEW_12_0_1 = {
    "en-US": """12.0.1:
• New in Endless Descent: stat points. Every level gained in a run gives a point to spend on +20 max HP, +2 attack or +1 defense, kept for every Endless run.
Fixes:
• Lewis now says numbers right: "twenty-one", "three thousand eighty-two", "forty percent" (he said "floor one" for floor 21, and "three eighty-two" for 3,082).
• Prestige no longer crashes the game. If it crashed for you, your character is safe: prestige again.
• Legacy characters now keep every level the moment they reach it, even if they die or leave the run.
• Co-op: VoiceOver no longer jumps around during a fight, and your action buttons stay on screen after you choose.
• VoiceOver no longer jumps to the top after pressing buttons at Home, in the Gun Workshop and Gun Shop, the Arcane Shop and the Command Center switch.
• VoiceOver keeps its place on the fight buttons, in the Mine, the Spire, the Siege and other modes' button grids, and on the merchant after you buy.
• Co-op: Play Again now pays your gold and Battle Pass progress for every run, not just the first.
• The merchant's night discount now shows the right "before" price (the daytime price with your run's modifiers).
• A run no longer crashes if a cloud save with fewer characters loads while you play.
• "Choose a save" no longer appears when you only play on one device.
• Easier to read: dim text and gold are brighter, and the Discord link is easier to tap.""",
    "pt-BR": """12.0.1:
• Novo na Descida Infinita: pontos de atributo. Cada nível ganho numa partida dá um ponto para gastar em +20 de HP máximo, +2 de ataque ou +1 de defesa, guardado para todas as partidas da Descida Infinita.
Correções:
• O Lewis agora fala os números certo: "twenty-one", "three thousand eighty-two" (ele dizia "floor one" no andar 21 e "three eighty-two" para 3.082).
• O Prestígio não trava mais o jogo. Se travou para você, seu personagem está a salvo: faça o Prestígio de novo.
• Personagens do Modo Legado agora guardam cada nível assim que o alcançam, mesmo se morrerem ou saírem da partida.
• Cooperativo: o VoiceOver não pula mais pela tela durante a luta, e seus botões de ação continuam na tela depois que você escolhe.
• O VoiceOver não volta mais para o topo depois de tocar em botões na Casa, na Oficina e na Loja de Armas, na Loja Arcana e na opção da Central de Comando.
• O VoiceOver não perde mais o lugar nos botões de luta, nas grades de botões da Mina, da Torre, do Cerco e de outros modos, e no mercador depois de comprar.
• Cooperativo: Jogar de Novo agora paga seu ouro e o progresso do Passe de Batalha em todas as partidas, não só na primeira.
• O desconto noturno do mercador agora mostra o preço "antes" certo (o preço do dia com os modificadores da sua partida).
• Uma partida não trava mais se um salvamento na nuvem com menos personagens carregar enquanto você joga.
• "Escolha um salvamento" não aparece mais quando você joga em um só aparelho.
• Mais fácil de ler: textos apagados e dourados estão mais claros, e o link do Discord é mais fácil de tocar.""",
}
# 12.0.2: what's new after 12.0.1.
WHATS_NEW_12_0_2 = {
    "en-US": """12.0.2:
• Endless Descent now goes up to level 50 (it stopped at 10). Each level asks for more XP, and still gives HP, attack and a stat point.
• 3D Mode: VoiceOver is quick again. The 3D room isn't drawn while VoiceOver is on, which made VoiceOver wait seconds to move and speak; the spatial sound, Echo-Location and directions are all still there.
• Legacy Mode now goes up to level 50 (it stopped at 25). Prestige still needs level 25.
• The Spire gives XP: every kill counts toward your level, and you can level up during a climb (+25 max HP, +2 attack), up to 50.
• Leveling past 10 takes the same XP in the dungeon as in Endless Descent.
• Later dungeons are harder: from Frosthold Abyss on, enemies and bosses have more health and hit harder, more in each dungeon after it.
• Level points stay where you spent them when your level carries over (Legacy, Continue Journey), and the Level Points button lets you spend new ones any time you're exploring.
• Selling to the merchant: the same items are one row with a count (10 elixirs were 10 rows).""",
    "pt-BR": """12.0.2:
• A Descida Infinita agora vai até o nível 50 (parava no 10). Cada nível pede mais XP e continua dando HP, ataque e um ponto de atributo.
• Modo 3D: o VoiceOver está rápido de novo. A sala em 3D não é desenhada com o VoiceOver ligado, o que fazia o VoiceOver esperar segundos para mover e falar; o som espacial, a Ecolocalização e as direções continuam iguais.
• O Modo Legado agora vai até o nível 50 (parava no 25). O Prestígio continua pedindo nível 25.
• A Torre dá XP: cada inimigo derrotado conta para o seu nível, e você pode subir de nível durante a escalada (+25 de HP máximo, +2 de ataque), até o 50.
• Subir depois do nível 10 pede o mesmo XP na masmorra e na Descida Infinita.
• As masmorras mais fundas estão mais difíceis: a partir do Abismo Glacial, inimigos e chefes têm mais vida e batem mais forte, e mais ainda em cada masmorra seguinte.
• Os pontos de nível continuam onde você os gastou quando o seu nível passa para a próxima partida (Legado, Continuar Jornada), e o botão Pontos de Nível deixa você gastar os novos a qualquer momento explorando.
• Vender ao mercador: itens iguais ficam numa linha só com a quantidade (10 elixires eram 10 linhas).""",
}
# 12.0.1 never shipped, so 12.0.2's notes carry its fixes too.
WHATS_NEW_12_0_2 = {k: v + "\n" + WHATS_NEW_12_0_1[k].split("\n", 1)[1] for k, v in WHATS_NEW_12_0_2.items()}
WHATS_NEW_12_1 = {
    "en-US": """New in 12.1:
• Raid Boss: invite up to three friends to fight one giant boss together. Win gold, XP, diamonds and raid gear.
• Co-op with your real character: your gear, level, prestige stars, skills, gun and potions come with you. Revive or protect a friend.
• Community Dungeons: build your own dungeon and play other players' dungeons.
• Friends: your Game Center friends who play, who's online, and an invite to your co-op room.
• Voice commands in fights: say attack, defend, a skill's name and more.
• Choose a Dungeon: after a win, go to any dungeon you've unlocked, normally or as New Game+.
• Four new enemies made for listening: The Liar, The Bell Choir, The Counting Thing and The Silent One.
• Insane Mode has its sanity bar, with The Distorted, The Sanity Drainer and the Insanity Potion.
• The Conductor: a rare hall where you move only while the music plays.
• A low HP heartbeat you can hear and feel.
• Events now cover the screen until you choose, and 3D Mode always tells you the way to a new room.
• Skill Book: reorder your skills. Holiday enemies use their own moves. Endless enemies from floor 20.
• Apple Watch: make your co-op moves from your wrist.
• High Contrast, Lewis's speed and Keep Up, and a two-finger scrub to go back.
• Many more fixes.""",
    "pt-BR": """Novo na 12.1:
• Chefe de Raide: convide até três amigos para enfrentar juntos um chefe gigante. Ganhe ouro, XP, diamantes e equipamento de raide.
• Cooperativo com o seu personagem de verdade: equipamento, nível, estrelas de prestígio, habilidades, arma e poções vão com você. Reviva ou proteja um amigo.
• Masmorras da Comunidade: crie a sua masmorra e jogue as dos outros jogadores.
• Amigos: seus amigos do Game Center que jogam, quem está online e um convite para a sua sala.
• Comandos de voz nas lutas: diga atacar, defender, o nome de uma habilidade e mais.
• Escolher uma Masmorra: depois de vencer, vá para qualquer masmorra desbloqueada, normal ou em Novo Jogo+.
• Quatro inimigos novos feitos para ouvir: O Mentiroso, O Coro de Sinos, A Coisa que Conta e O Silencioso.
• O Modo Insano tem sua barra de sanidade, com O Distorcido, O Drenador de Sanidade e a Poção da Insanidade.
• O Maestro: um salão raro onde você só anda enquanto a música toca.
• Um batimento cardíaco de HP baixo que você ouve e sente.
• Eventos agora cobrem a tela até você escolher, e o Modo 3D sempre indica o caminho para uma sala nova.
• Livro de Habilidades: reorganize suas habilidades. Inimigos de feriados usam seus golpes. Inimigos do Infinito a partir do andar 20.
• Apple Watch: faça suas jogadas do cooperativo pelo pulso.
• Alto Contraste, velocidade do Lewis e Acompanhar, e o gesto de dois dedos para voltar.
• Muitas outras correções.""",
}
WHATS_NEW_12_1_1 = {
    "en-US": """New in 12.1.1:
• The Magic Chamber: a rare, glowing room in any dungeon where a unicorn waits. Approach it and Starlight the Unicorn joins you as a minion. It fights beside you and heals you every round, and every time you find the chamber again it restores your HP and SP. Asked for by a player on our Discord.
""" + WHATS_NEW_12_1["en-US"],
    "pt-BR": """Novo na 12.1.1:
• A Câmara Mágica: uma sala rara e brilhante em qualquer masmorra, onde um unicórnio espera. Aproxime-se e Estrelinha, o Unicórnio, se junta a você como lacaio. Ele luta ao seu lado e te cura a cada rodada, e toda vez que você encontra a câmara de novo ela restaura seu HP e SP. Um pedido de um jogador no nosso Discord.
""" + WHATS_NEW_12_1["pt-BR"],
}
WHATS_NEW_12_2 = {
    "en-US": """New in 12.2:
• Guilds: join or start a guild of up to 20 players, with its own chat and a Guild Boss every week. Bring it down together for gold and Soul Fragments. In the Multiplayer tab.
• Co-op for five: bring up to four friends into a Co-op Dungeon or a Raid.
• The Mine goes deeper: new bosses at depths 75, 150, 200, 300 and 500, and from 600 one every 100 depths, forever.
• The Mountainbreaker: a legendary warhammer forged at the Blacksmith from five Heartstone Shards found deep in the Mine. Every third hit is a quake.
• Four new guns: the Harpoon Gun, the Flare Gun, the Blunderbuss and the Tesla Coil. Every gun now has its own sound.
• Two rare rooms: the Wishing Well and the Forgotten Music Room.
• My Enemies: rename, strengthen or delete the community enemies you made.
• Long lists like the inventory and the shop's selling now open as their own pages, and the Settings button appears only once.
• Balance, thanks to a player's report: bosses grow to match strong characters, prestige stars now add damage to every hit, and the Gambler's Spirit only bets the gold you earned on that floor.
• Weapons upgrade past level 10 at rising prices, and enemies grow with them. The Mystery Coin Shop has 8 new upgrades and Mastery ranks that never run out.
• Losing a normal dungeon run costs half the gold you carry. Keep your gold in your Home safe.
• Fixed: with an Apocalypse weapon, shield skills like Arcane Armor could be cast again and again for an endless shield. Shields now top up instead of stacking.
• Many more fixes.""",
    "pt-BR": """Novo na 12.2:
• Guildas: entre ou crie uma guilda de até 20 jogadores, com chat próprio e um Chefe da Guilda toda semana. Derrubem ele juntos e ganhem ouro e Fragmentos de Alma. Na aba Multijogador.
• Cooperativo para cinco: leve até quatro amigos para uma Masmorra Cooperativa ou um Raide.
• A Mina fica mais funda: novos chefes nas profundidades 75, 150, 200, 300 e 500, e a partir da 600 um a cada 100 de profundidade, para sempre.
• O Quebra-Montanhas: um martelo de guerra lendário forjado no Ferreiro com cinco Fragmentos do Coração da Pedra achados no fundo da Mina. A cada três golpes, um terremoto.
• Quatro armas de fogo novas: o Arpão, a Pistola Sinalizadora, o Bacamarte e a Bobina de Tesla. Cada arma agora tem o seu próprio som.
• Duas salas raras: o Poço dos Desejos e a Sala de Música Esquecida.
• Meus Inimigos: renomeie, fortaleça ou apague os inimigos da comunidade que você criou.
• Listas longas, como o inventário e a venda na loja, agora abrem em páginas próprias, e o botão de Configurações aparece só uma vez.
• Equilíbrio, graças ao relato de um jogador: os chefes crescem conforme a força do personagem, as estrelas de prestígio agora somam dano a cada golpe, e o Espírito do Apostador só aposta o ouro ganho naquele andar.
• As armas melhoram além do nível 10 por preços crescentes, e os inimigos crescem junto. A Loja de Moedas Misteriosas tem 8 melhorias novas e níveis de Maestria que nunca acabam.
• Perder uma partida normal custa metade do ouro que você carrega. Guarde seu ouro no cofre da sua Casa.
• Corrigido: com uma arma Apocalipse, habilidades de escudo como a Armadura Arcana podiam ser usadas sem parar para um escudo sem fim. Agora os escudos se recarregam em vez de se acumular.
• Muitas outras correções.""",
}
WHATS_NEW_12_2_1 = {
    "en-US": """New in 12.2.1:
• Hall of Legends: your big moments post themselves to Dungeon Descent Chat, and co-op rooms you open are posted there with their code so others can join.
• Fixed: a Mountainbreaker forged at the Blacksmith could vanish. If yours is missing, the Blacksmith gives it back.
• Fixed: tapping Speak in a fight or in co-op closed the game after allowing the microphone.
• Fixed 25 skills that could be cast over and over with an Apocalypse weapon to stack endless dodges, attack, defense, free casts or damage. Dodges and free casts now top up, and the other bonuses work once per fight.
• Everything from 12.2: Guilds with a weekly Guild Boss, co-op for five, a deeper Mine with a legendary hammer, four new guns and more.""",
    "pt-BR": """Novo na 12.2.1:
• Salão das Lendas: seus grandes momentos aparecem sozinhos no Dungeon Descent Chat, e as salas cooperativas que você abre aparecem lá com o código para outros entrarem.
• Corrigido: um Mountainbreaker forjado no Ferreiro podia sumir. Se o seu sumiu, o Ferreiro devolve.
• Corrigido: tocar em Falar numa luta ou no cooperativo fechava o jogo depois de permitir o microfone.
• Corrigidas 25 habilidades que podiam ser usadas sem parar com uma arma Apocalipse para acumular esquivas, ataque, defesa, usos grátis ou dano sem fim. Esquivas e usos grátis agora se recarregam, e os outros bônus funcionam uma vez por luta.
• Tudo da 12.2: Guildas com um Chefe semanal, cooperativo para cinco, uma Mina mais funda com um martelo lendário, quatro armas novas e mais.""",
}
WHATS_NEW_12_8 = {
    "en-US": """New in 12.8, The Friends Update:
• Friends: add anyone by their Dungeon Descent username. Your Game Center friends are in the same list.
• Who's Online: see who's playing right now and what they're doing. Open a player for their profile, Add Friend, Send Gift or Report.
• Gifts: send any player gold, Mystery Coins, items, guns or gun parts, 5 a day. Spirits stay yours. Strong gear works near their level at first and grows back as they level up.
• A holiday gift from Leo: open the game before January 8 for Mystery Coins, gold, diamonds and a Frostlight Lantern.
• Every dungeon's boss dies with its own sound.
• Automatic voice commands in fights, if you turn them on.
• Upgrade armor and gun rarity, and sell back guns you don't use.
• The Whispering Forest's corruption grows per room, not per second, so you can take your time and listen.
• Fixes: Endless potions, skills from Endless levels, corruption from Purifying Song, the Hunter now fights you, your journal keeps every entry, real stats on champion cards, familiars say what they do, and a tutorial crash with VoiceOver.""",
    "pt-BR": """Novo na 12.8, A Atualização dos Amigos:
• Amigos: adicione qualquer pessoa pelo nome de usuário do Dungeon Descent. Os seus amigos do Game Center estão na mesma lista.
• Quem Está Online: veja quem está jogando agora e o que está fazendo. Abra um jogador para ver o perfil, Adicionar Amigo, Enviar Presente ou Denunciar.
• Presentes: envie a qualquer jogador ouro, Moedas Misteriosas, itens, armas de fogo ou peças, 5 por dia. Os espíritos continuam seus. Equipamentos fortes funcionam perto do nível da pessoa e voltam a crescer conforme ela sobe de nível.
• Um presente de fim de ano do Leo: abra o jogo antes de 8 de janeiro para ganhar Moedas Misteriosas, ouro, diamantes e uma Lanterna da Geada.
• O chefe de cada masmorra morre com o seu próprio som.
• Comandos de voz automáticos nas lutas, se você ativar.
• Melhore a raridade de armaduras e armas de fogo, e venda de volta as armas que não usa.
• A corrupção da Floresta Sussurrante cresce por sala, não por segundo, então você pode ouvir com calma.
• Correções: poções no Descenso Infinito, habilidades dos níveis do Infinito, corrupção da Canção Purificadora, o Caçador agora luta com você, o diário guarda todas as entradas, status reais nos cartões dos campeões, os familiares dizem o que fazem, e um travamento no tutorial com o VoiceOver.""",
}
WHATS_NEW_12_7 = {
    "en-US": """New in 12.7, The Raid Stories Update:
• Raid Stories: when someone raids your Lair, hear what happened, room by room. Open Heists, then My Lair, and tap a raid.
• Lewis reads each story if you have his Voice Pack; otherwise your device's voice does. Skip between rooms, or tap one to play from there.
• Pick the music under the story: the heist tracks, a track from each dungeon, or the boss music.
• Crash fixes: leaving Quests, Challenges and other screens with tabs while using VoiceOver, sounds ending, Game Center when the game opens in the background, and broken numbers in saves and Lairs.""",
    "pt-BR": """Novo na 12.7, A Atualização das Histórias de Assalto:
• Histórias de Assalto: quando alguém assalta o seu Covil, ouça o que aconteceu, sala por sala. Abra Assaltos, depois Meu Covil, e toque num assalto.
• O Lewis lê cada história se você tiver o Pacote de Voz dele; senão, a voz do seu aparelho lê. Pule entre as salas, ou toque numa para tocar a partir dela.
• Escolha a música por baixo da história: as faixas de assalto, uma faixa de cada masmorra, ou a música de chefe.
• Correções de travamentos: ao sair de Missões, Desafios e outras telas com abas usando o VoiceOver, ao terminar sons, no Game Center quando o jogo abre em segundo plano, e com números quebrados em saves e Covis.""",
}
WHATS_NEW_12_5 = {
    "en-US": """New in 12.5, The Multiclass Update:
• Multiclass, the D&D way: each class has its own level, and every level-up past the first few asks which class grows.
• 10 new skills for every class.
• Stronger bosses: their own moves, and a warning before their big hit so you can defend.
• A new race: the Jinn, made of smokeless fire.
• Skill tabs, Daily Supplies in the Endless shop, and a familiar that helps after each win.
• Player Graves: when a real player falls, their grave can appear in your dungeon. Leave them gold, a Mystery Coin or an item.
• The Echo Chamber: a room that sings notes from left to right. Play them back, or wake what's listening.
• Legacy heroes can reset their level or skills without a prestige.
• Spell Book tabs by type, and spells you can rearrange.
• Your spirit fights beside you in Endless Descent.
• Mastery ranks cost much less, and the Endless shop buys several at once.
• Lewis no longer gets cut off by your familiar.
• Fixes for crashes deep in the Abyssal Deep and music after Siri.""",
    "pt-BR": """Novo na 12.5, A Atualização das Multiclasses:
• Multiclasse no estilo D&D: cada classe tem o seu próprio nível, e a cada nível, depois dos primeiros, você escolhe qual classe cresce.
• 10 habilidades novas para cada classe.
• Chefes mais fortes: golpes próprios, e um aviso antes do golpe grande para você se defender.
• Uma raça nova: os Jinn, feitos de fogo sem fumaça.
• Abas de habilidades, Suprimentos Diários na loja da Descida Infinita, e um familiar que ajuda depois de cada vitória.
• Túmulos de Jogadores: quando um jogador de verdade cai, o túmulo dele pode aparecer na sua masmorra. Deixe ouro, uma Moeda Misteriosa ou um item.
• A Câmara do Eco: uma sala que canta notas da esquerda para a direita. Toque-as de volta, ou acorde o que está ouvindo.
• Heróis do Legado podem reiniciar o nível ou as habilidades sem prestígio.
• Abas no Livro de Feitiços por tipo, e feitiços que você pode reorganizar.
• O seu espírito luta ao seu lado na Descida Infinita.
• Níveis de Maestria custam muito menos, e a loja da Descida Infinita compra vários de uma vez.
• O seu familiar não interrompe mais o Lewis.
• Correções de travamentos no fundo do Abismo e da música depois da Siri.""",
}
WHATS_NEW_12_4_2 = {
    "en-US": """New in 12.4.2, The Daily Deals Update:
• Daily Deals: the Mystery Coin Shop and the Endless shop each offer three new deals every day, new at midnight. Boosts for your next run, or Rubies, Soul Fragments and Enchanted Tomes right away.
• The Mystery Coin Shop has sections: Daily Deals, Dungeon Runs, Endless and Mastery.
• 11 more Mystery Coin upgrades, for dungeon runs and for Endless Descent.
• 4 more Endless shop upgrades.""",
    "pt-BR": """Novo na 12.4.2, A Atualização das Ofertas Diárias:
• Ofertas Diárias: a Loja de Moedas Misteriosas e a loja da Descida Infinita oferecem três ofertas novas todo dia, renovadas à meia-noite. Bônus para a sua próxima partida, ou Rubis, Fragmentos de Alma e Tomos Encantados na hora.
• A Loja de Moedas Misteriosas tem seções: Ofertas Diárias, Masmorras, Infinita e Maestria.
• 11 melhorias novas na Loja de Moedas Misteriosas, para masmorras e para a Descida Infinita.
• 4 melhorias novas na loja da Descida Infinita.""",
}
WHATS_NEW_12_4_1 = {
    "en-US": """New in 12.4.1, fixes from your messages:
• Cooler and smoother: no more warm phones or VoiceOver lag in the dungeon. With VoiceOver on, 3D Mode is sound only.
• Skill upgrades now strengthen healing, SP, shields and buffs too.
• No more one-shots: one hit takes at most 35% of your health on Wanderer, up to 60% on Impossible.
• Gentler weapon growth, so defense matters again. Armor upgrades without end.
• A Narrator volume in Settings.
• MAX LEVEL shown at the top level, with where to Prestige.
• Event and boss times in your own time zone.
• Community enemies can regenerate.
• Control Center and Lock Screen buttons: Play, Daily Reward, Endless Descent and The Void Reaper.
• Usernames can have spaces between words, like Dark Knight.
• The Spire, past the top: Ascension, the Time Eater, Unbound, and the Spire Beyond.
• Endless Descent, better: stances, class skills, enchantments, Rubies and a milestone chest every 50 floors.
• Impossible is now truly the hardest: enemies much stronger, no revives at all, no potions in a fight, no merchant on floors 4 to 6.
• The Relic Altar's choices show their whole text.
• Fixed upgraded weapons coming back at a lower level. Sorry: 50% off at the Blacksmith for 4 days.""",
    "pt-BR": """Novo na 12.4.1, correções a partir das suas mensagens:
• Mais leve e mais fluido: sem celular quente nem VoiceOver lento na masmorra. Com o VoiceOver ligado, o Modo 3D é só som.
• Melhorias de habilidade agora fortalecem cura, SP, escudos e bônus também.
• Sem golpes fatais de uma vez: um golpe tira no máximo 35% da sua vida no Andarilho, até 60% no Impossível.
• Crescimento das armas mais suave, para a defesa voltar a importar. Armaduras melhoram sem limite.
• Volume do Narrador nos Ajustes.
• NÍVEL MÁXIMO mostrado no nível mais alto, com onde fazer o Prestígio.
• Horários de eventos e chefes no seu fuso horário.
• Inimigos da comunidade podem se regenerar.
• Botões na Central de Controle e na Tela Bloqueada: Jogar, Recompensa Diária, Descida Sem Fim e O Ceifador do Vazio.
• Nomes de usuário podem ter espaços entre as palavras, como Dark Knight.
• A Torre além do topo: Ascensão, o Devorador do Tempo Desacorrentado e a Torre Além.
• Descida Sem Fim melhor: posturas, habilidades de classe, encantamentos, Rubis e um baú a cada 50 andares.
• O Impossível agora é de verdade o mais difícil: inimigos muito mais fortes, nada te revive, sem poções na luta, sem mercador nos andares 4 a 6.
• As escolhas do Altar de Relíquias mostram o texto inteiro.
• Corrigido: armas melhoradas voltavam a um nível menor. Desculpa: 50% de desconto no Ferreiro por 4 dias.""",
}
WHATS_NEW_12_4 = {
    "en-US": """New in 12.4, The Corruption Update:
• Damage types: Fire, Ice, Storm, Poison, Holy, Arcane, Corruption and Physical. Enemies are weak or strong against them, so a hit that usually does 300 might do 900. The Bestiary remembers what you learn.
• Corruption as a weapon: fill an enemy's meter until it goes mad and is Consumed. But it darkens you too, and any potion clears it.
• The Enchanter's Sanctum: Morwen enchants your weapons and armor, with Enchanted Tomes dropping from elites and bosses.
• Rubies, a new currency that can't be bought, and six new achievements.
• A Character menu: reset your stats, change your difficulty, add a second class.
• The Fairy's Bargain and the Relic Altar: rare rooms where power costs something.
• The Void Reaper, rebuilt: fight it as your character, with your real gear.
• Game controller support, and custom haptics on the phone and controller.
• Ask your Guide: questions answered on your device with Apple Intelligence.
• The Music Player plays every song.""",
    "pt-BR": """Novo na 12.4, A Atualização da Corrupção:
• Tipos de dano: Fogo, Gelo, Tempestade, Veneno, Sagrado, Arcano, Corrupção e Físico. Inimigos são fracos ou fortes contra eles, então um golpe de 300 pode causar 900. O Bestiário lembra o que você aprende.
• Corrupção como arma: encha o medidor de um inimigo até ele enlouquecer e ser Consumido. Mas ela também escurece você, e qualquer poção limpa isso.
• O Santuário do Encantador: Morwen encanta suas armas e armaduras, com Tomos Encantados caindo de elites e chefes.
• Rubis, uma moeda nova que não pode ser comprada, e seis conquistas novas.
• Um menu de Personagem: redefina seus atributos, mude a dificuldade, adicione uma segunda classe.
• A Barganha da Fada e o Altar de Relíquias: salas raras onde o poder tem um preço.
• O Ceifador do Vazio, refeito: enfrente-o como seu personagem, com seu equipamento de verdade.
• Suporte a controles de jogo e hápticos personalizados no celular e no controle.
• Pergunte ao seu Guia: respostas no seu aparelho com Apple Intelligence.
• O Player de Música toca todas as músicas.""",
}
WHATS_NEW_12_3 = {
    "en-US": """New in 12.3, The Sky Ruins Update:
• The Sky Ruins: dungeon 10, unlocked by clearing The Shadow World. 19 new enemies and Queen Verdana, the Undying Bloom.
• Deadly poison that stacks, killer plants, wind that can throw you off the edge, and a garden that grows stronger the longer you stay.
• Two new races, the Aarakocra and the Goliath, and two new classes, the Plague Doctor and the Artificer.
• Impossible mode: one life, everything stronger, double gold and XP, with its own Game Center leaderboard.
• Advent Calendar: a door to open every day in December, with a prize behind each.
• Unlimited character slots.
• New boss music everywhere.""",
    "pt-BR": """Novo na 12.3, A Atualização das Ruínas do Céu:
• As Ruínas do Céu: masmorra 10, desbloqueada ao vencer o Mundo das Sombras. 19 inimigos novos e a Rainha Verdana, a Flor Imortal.
• Veneno mortal que acumula, plantas assassinas, vento que pode te jogar da beirada e um jardim que fica mais forte quanto mais você fica.
• Duas raças novas, os Aarakocra e os Golias, e duas classes novas, o Médico da Peste e o Artífice.
• Modo Impossível: uma vida, tudo mais forte, ouro e XP em dobro, com seu próprio placar no Game Center.
• Calendário do Advento: uma porta para abrir todo dia de dezembro, com um prêmio atrás de cada uma.
• Vagas de personagem ilimitadas.
• Música de chefe nova em todo lugar.""",
}
WHATS_NEW = {"12.8": WHATS_NEW_12_8, "12.7": WHATS_NEW_12_7, "12.5": WHATS_NEW_12_5, "12.4.2": WHATS_NEW_12_4_2, "12.4.1": WHATS_NEW_12_4_1, "12.4": WHATS_NEW_12_4, "12.3": WHATS_NEW_12_3, "12.2.1": WHATS_NEW_12_2_1, "12.2": WHATS_NEW_12_2, "12.1.1": WHATS_NEW_12_1_1, "12.1": WHATS_NEW_12_1, "12.0.2": WHATS_NEW_12_0_2, "12.0.1": WHATS_NEW_12_0_1}.get(VERSION, WHATS_NEW_12_0)

PROMO = {
    "en-US": "New in 12.8: Friends and gifts. Add friends by username, see who's online, and send gifts to any player. Plus a holiday gift from Leo.",
    "pt-BR": "Novo na 12.8: Amigos e presentes. Adicione amigos pelo nome, veja quem está online e envie presentes. E um presente de fim de ano do Leo.",
} if VERSION == "12.8" else {
    "en-US": "New in 12.7: Raid Stories. Hear every raid on your Lair as a story, read by Lewis over the music you pick.",
    "pt-BR": "Novo na 12.7: Histórias de Assalto. Ouça cada assalto ao seu Covil como uma história, lida pelo Lewis com a música que você escolher.",
} if VERSION == "12.7" else {
    "en-US": "New in 12.5: multiclass like D&D, 10 new skills for every class, the graves of real fallen players, and the Echo Chamber.",
    "pt-BR": "Novo na 12.5: multiclasse como em D&D, 10 habilidades novas por classe, os túmulos de jogadores reais e a Câmara do Eco.",
}
# 12.5: the App Store description (English), from store/en-US: the iPhone's,
# and the Mac and Vision Pro's (no Watch, Lock Screen or Google sign-in).
_HERE = os.path.dirname(os.path.abspath(__file__))
DESCRIPTION = {p: open(os.path.join(_HERE, "..", "store", "en-US",
               "description.txt" if p == "IOS" else "description.other.txt"), encoding="utf-8").read().strip()
               for p in ("IOS", "MAC_OS", "VISION_OS")}
# The Mac and Vision Pro have no watch, Lock Screen or Apple Music picker.
SKIP = {
    "MAC_OS": ("Apple Watch",),
    "VISION_OS": ("Apple Watch",),
}


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 1000,
                       "aud": "appstoreconnect-v1"}, open(os.environ["ASC_KEY_PATH"]).read(), algorithm="ES256",
                      headers={"kid": os.environ["GOOD_KEY_ID"].strip(), "typ": "JWT"})


S = requests.Session()
S.headers["Authorization"] = "Bearer " + token()
problems = []


def call(method, path, body=None, params=None):
    r = S.request(method, API + path, json=body, params=params, timeout=60)
    if r.status_code >= 400:
        msg = f"{method} {path} -> {r.status_code}: {r.text[:900]}"
        print("⚠️ " + msg)
        problems.append(msg)
        return None
    return r.json() if r.content else {}


def notes(platform, locale):
    lines = WHATS_NEW[locale].split("\n")
    skip = SKIP.get(platform, ())
    lines = [l for l in lines if not any(s in l for s in skip)]
    return "\n".join(lines)


# Exact match: the filter also matches com.dungeon.descent.chat (Dungeon Descent Chat).
app = next(a["id"] for a in call("GET", "/apps", params={"filter[bundleId]": BUNDLE})["data"] if a["attributes"]["bundleId"] == BUNDLE)
for platform in PLATFORMS:
    found = call("GET", f"/apps/{app}/appStoreVersions",
                 params={"filter[platform]": platform, "filter[versionString]": VERSION})
    if found is None:
        continue
    # A version that was never released (taken out of review, or never sent)
    # is renamed instead: App Store Connect allows one at a time.
    unsent = None
    if not found["data"]:
        for o in (call("GET", f"/apps/{app}/appStoreVersions", params={"filter[platform]": platform, "limit": 5}) or {"data": []})["data"]:
            if (o["attributes"].get("appStoreState") or "") in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
                unsent = o
                break
    if found["data"]:
        v = found["data"][0]
        print(f"• {platform} {VERSION} is already there ({v['attributes'].get('appStoreState')})")
    elif unsent:
        old = unsent["attributes"].get("versionString")
        if call("PATCH", f"/appStoreVersions/{unsent['id']}", {"data": {"type": "appStoreVersions", "id": unsent["id"],
                "attributes": {"versionString": VERSION}}}) is None:
            continue
        v = unsent
        print(f"✅ {platform} {old} renamed to {VERSION}")
    else:
        made = call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
                    "attributes": {"platform": platform, "versionString": VERSION},
                    "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
        if not made:
            continue
        v = made["data"]
        print(f"✅ Made {platform} {VERSION}")
    locs = call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations") or {"data": []}
    for loc in locs["data"]:
        locale = loc["attributes"]["locale"]
        key = "pt-BR" if locale.startswith("pt") else "en-US"
        attrs = {"whatsNew": notes(platform, key), "promotionalText": PROMO[key]}
        if key == "en-US":
            attrs["description"] = DESCRIPTION[platform]
        if call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", {"data": {
                "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}}) is not None:
            print(f"   What's New, promotional text{' and description' if 'description' in attrs else ''} set ({locale})")

if problems:
    print(f"\n{len(problems)} step(s) didn't go through; see the ⚠️ lines above.")
    sys.exit(1)
print(f"\nVersion {VERSION} is ready on {', '.join(PLATFORMS)}.")

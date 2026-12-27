"""Reads the Dungeon Descent Discord server's public text channels (never DMs)
with the "Dungeon descent" bot, oldest first, emails and phone numbers blanked.
The bot token is a network secret on the cloud environment (the proxy adds it
for discord.com), so this works only there. Usage: python3 tools/discord-read.py out.txt"""
import json, re, sys, time, urllib.request
G = "1539609252153262131"
H = {"Authorization": "Bot proxy-injected", "User-Agent": "DiscordBot (reader, 1.0)"}
def get(path):
    for _ in range(5):
        req = urllib.request.Request("https://discord.com/api/v10" + path, headers=H)
        try:
            with urllib.request.urlopen(req) as r: return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code == 429: time.sleep(float(json.load(e).get("retry_after", 1)) + 0.2); continue
            return {"error": e.code}
EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+"); PHONE = re.compile(r"\+?\d[\d\s().-]{7,}\d")
chans = [c for c in get(f"/guilds/{G}/channels") if c.get("type") in (0, 5)]
chans.sort(key=lambda c: c.get("position", 0))
out = []
for c in chans:
    msgs, before = [], None
    while len(msgs) < 1500:
        q = f"/channels/{c['id']}/messages?limit=100" + (f"&before={before}" if before else "")
        page = get(q)
        if not isinstance(page, list) or not page: 
            if isinstance(page, dict): out.append(f"\n#### #{c['name']}: {page}")
            break
        msgs += page; before = page[-1]["id"]
        if len(page) < 100: break
    if not msgs: continue
    out.append(f"\n######## #{c['name']}: {len(msgs)} messages")
    for m in reversed(msgs):
        t = (m.get("content") or "").replace("\n", " ")
        if m.get("message_snapshots"):
            t += " [forwarded: " + " ".join((s.get("message", {}).get("content") or "") for s in m["message_snapshots"]).replace("\n", " ") + "]"
        if m.get("attachments"): t += f" [{len(m['attachments'])} attachment(s)]"
        t = PHONE.sub("[number]", EMAIL.sub("[email]", t))
        out.append(f"{m['timestamp'][:16]} {m['author'].get('global_name') or m['author']['username']}: {t}")
open(sys.argv[1], "w").write("\n".join(out))
print("\n".join(l for l in out if l.startswith("\n####")))

"""Reads Dungeon Descent Chat's public channels (never DMs or groups), oldest
first, to look for bug reports. Read only. Email addresses and phone numbers
in messages are blanked before printing. Hall of Legends (posted by the game)
and Co-op Rooms (room codes) are skipped."""
import json, os, re, sys
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession

PROJECT = "dungeon-descent-fbaf2"
DATABASE = "dungeon-descent"
SKIP = {"hall-of-legends", "co-op-rooms"}
creds = service_account.Credentials.from_service_account_info(json.loads(os.environ["SA"]), scopes=["https://www.googleapis.com/auth/datastore"])
s = AuthorizedSession(creds)
root = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/{DATABASE}/documents"
EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")
PHONE = re.compile(r"\+?\d[\d\s().-]{7,}\d")

def val(f):
    if not f: return ""
    for k in ("stringValue", "integerValue", "timestampValue", "booleanValue"):
        if k in f: return f[k]
    return ""

chans = s.get(f"{root}/chat_channels", params={"pageSize": 100}).json().get("documents", [])
total = 0
for c in chans:
    cid = c["name"].rsplit("/", 1)[1]
    if cid in SKIP: continue
    q = {"structuredQuery": {"from": [{"collectionId": "messages"}], "orderBy": [{"field": {"fieldPath": "ts"}, "direction": "ASCENDING"}], "limit": 3000}}
    r = s.post(f"{root}/chat_channels/{cid}:runQuery", json=q)
    if not r.ok:
        print(f"#{cid}: {r.status_code} {r.text[:200]}"); continue
    rows = [x["document"] for x in r.json() if "document" in x]
    print(f"\n######## #{cid}: {len(rows)} messages")
    for d in rows:
        f = d.get("fields", {})
        text = val(f.get("text")).replace("\n", " ")
        text = PHONE.sub("[number]", EMAIL.sub("[email]", text))
        print(f"{val(f.get('ts'))[:16]} {val(f.get('username')) or '?'}: {text}")
    total += len(rows)
print(f"\n{total} messages in {len(chans) - len(SKIP)} channels.")

# The ban list (chat_bans), read only: who, when, by whom and why.
bans = s.get(f"{root}/chat_bans", params={"pageSize": 300}).json().get("documents", [])
print(f"\n######## BANS: {len(bans)}")
for b in bans:
    uid = b["name"].rsplit("/", 1)[1]
    f = b.get("fields", {})
    m = s.get(f"{root}/chat_members/{uid}").json().get("fields", {})
    by = s.get(f"{root}/chat_members/{val(f.get('by'))}").json().get("fields", {}) if val(f.get("by")) else {}
    print(f"{val(m.get('username')) or '(no chat name)'} | banned {val(f.get('at'))[:16]} by {val(by.get('username')) or '?'} | reason: {val(f.get('reason')) or '(none)'}")

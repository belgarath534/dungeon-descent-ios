"""DD Chat's weekly round-up for Leo: the last 7 days of messages in the
public channels (not announcements, Hall of Legends or co-op rooms), sent to
him as a private message in DD Chat from DD Assistant, with a notification.
Read only apart from that one message; nothing is posted publicly. Runs every
Friday from .github/workflows/chat-weekly.yml, with the Firebase service
account (FIREBASE_SERVICE_ACCOUNT)."""
import json, os, re, sys, time, datetime
import requests
from google.oauth2 import service_account
from google.auth import crypt, jwt
from google.auth.transport.requests import AuthorizedSession

PROJECT = "dungeon-descent-fbaf2"
DATABASE = "dungeon-descent"
BOT_UID, BOT_NAME = "dd-assistant", "DD Assistant"
LEO_UID = "WgqZGmnPKeYIymlMkx0aAg8G2T52"
SKIP = {"announcements", "hall-of-legends", "co-op-rooms"}
BOTS = {"dd-assistant", "hall-of-legends"}
PUSH_URL = "https://us-central1-dungeon-descent-fbaf2.cloudfunctions.net/chatPush"
WEB_KEY = "AIzaSyCIpFiko8V1-LzW1MBKmN9ZQto46BZoDDo"
EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")
PHONE = re.compile(r"\+?\d[\d\s().-]{7,}\d")

info = json.loads(os.environ.get("SA") or sys.exit("FIREBASE_SERVICE_ACCOUNT isn't set."))
s = AuthorizedSession(service_account.Credentials.from_service_account_info(info, scopes=["https://www.googleapis.com/auth/datastore"]))
root = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/{DATABASE}/documents"
now = datetime.datetime.now(datetime.timezone.utc)
since = now - datetime.timedelta(days=7)
iso = lambda d: d.strftime("%Y-%m-%dT%H:%M:%S.%fZ")

def val(f):
    for k in ("stringValue", "timestampValue", "integerValue", "booleanValue"):
        if f and k in f: return f[k]
    return ""

# This week's messages, channel by channel.
chans = s.get(f"{root}/chat_channels", params={"pageSize": 100}).json().get("documents", [])
chans.sort(key=lambda c: int(val(c.get("fields", {}).get("order")) or 99))
parts, total = [], 0
for c in chans:
    cid = c["name"].rsplit("/", 1)[1]
    if cid in SKIP: continue
    q = {"structuredQuery": {"from": [{"collectionId": "messages"}],
         "where": {"fieldFilter": {"field": {"fieldPath": "ts"}, "op": "GREATER_THAN_OR_EQUAL", "value": {"timestampValue": iso(since)}}},
         "orderBy": [{"field": {"fieldPath": "ts"}, "direction": "ASCENDING"}], "limit": 300}}
    rows = [x["document"]["fields"] for x in s.post(f"{root}/chat_channels/{cid}:runQuery", json=q).json() if "document" in x]
    rows = [r for r in rows if val(r.get("uid")) not in BOTS]
    if not rows: continue
    total += len(rows)
    name = val(c.get("fields", {}).get("name")) or cid
    lines = [f"\n#{name}, {len(rows)} message{'s' if len(rows) != 1 else ''}:"]
    for r in rows:
        t = PHONE.sub("[number]", EMAIL.sub("[email]", val(r.get("text")).replace("\n", " ")))
        if val(r.get("voice")): t = "(voice message) " + t
        lines.append(f"• {val(r.get('username')) or 'Someone'}: {t[:400]}")
    parts.append("\n".join(lines))

head = f"📋 DD Chat this week ({since:%b %d} to {now:%b %d}): "
text = (head + f"{total} message{'s' if total != 1 else ''} in the public channels." + "".join(parts)) if total else head + "nothing new in the public channels."
if len(text) > 19000: text = text[:18900] + "\n…and more. Open the channels for the rest."
print(text[:3000])

# Signed in as DD Assistant (for the notification).
t0 = int(time.time())
custom = jwt.encode(crypt.RSASigner.from_service_account_info(info), {"iss": info["client_email"], "sub": info["client_email"], "uid": BOT_UID,
    "iat": t0, "exp": t0 + 3600, "aud": "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit"})
token = requests.post(f"https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key={WEB_KEY}",
                      json={"token": custom.decode(), "returnSecureToken": True}, timeout=20).json()["idToken"]

# The private conversation with Leo, made once.
pid = "_".join(sorted([BOT_UID, LEO_UID]))
leo = val(s.get(f"{root}/chat_members/{LEO_UID}").json().get("fields", {}).get("username")) or "Leo"
s.patch(f"{root}/chat_dms/{pid}", params={"currentDocument.exists": "false"}, json={"fields": {
    "members": {"arrayValue": {"values": [{"stringValue": u} for u in sorted([BOT_UID, LEO_UID])]}},
    "names": {"mapValue": {"fields": {BOT_UID: {"stringValue": BOT_NAME}, LEO_UID: {"stringValue": leo}}}},
    "lastAt": {"timestampValue": iso(now)}}})
r = s.post(f"{root}/chat_dms/{pid}/messages", json={"fields": {"uid": {"stringValue": BOT_UID}, "username": {"stringValue": BOT_NAME},
    "text": {"stringValue": text}, "ts": {"timestampValue": iso(datetime.datetime.now(datetime.timezone.utc))}}})
if not r.ok: sys.exit(f"Sending failed: {r.status_code} {r.text[:300]}")
s.patch(f"{root}/chat_dms/{pid}", params={"updateMask.fieldPaths": "lastAt"}, json={"fields": {"lastAt": {"timestampValue": iso(now)}}})
p = requests.post(PUSH_URL, headers={"Authorization": "Bearer " + token}, json={"kind": "dm", "room": pid}, timeout=60)
print(f"Sent to {leo} in DD Chat ({total} messages). Notification: {p.status_code} {p.text[:120]}")

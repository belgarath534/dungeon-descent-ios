"""Monster Echo's Firebase project: turns on the APIs, makes the Firestore
database (locked until its rules are published) and turns on Sign in with
Apple. See .github/workflows/monster-echo-setup.yml."""
import json, os, sys, time
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession

P = "monster-echo"                     # never Dungeon Descent's project
BUNDLE = "com.leoproductions.monsterecho"
s = AuthorizedSession(service_account.Credentials.from_service_account_info(
    json.loads(os.environ.get("SA") or sys.exit("FIREBASE_SERVICE_ACCOUNT isn't set.")),
    scopes=["https://www.googleapis.com/auth/cloud-platform"]))
failed = []

def call(what, method, url, ok=(200,), **kw):
    r = s.request(method, url, timeout=60, **kw)
    good = r.status_code in ok
    print(("✅" if good else "❌"), what, r.status_code, "" if good else r.text[:700].replace("\n", " "))
    if not good: failed.append(what)
    return r

def wait(url, op):
    for _ in range(60):
        if op.get("done"): break
        time.sleep(3)
        op = s.get(url + op["name"], timeout=60).json()
    print("   finished" if op.get("done") and "error" not in op else f"   {json.dumps(op)[:500]}")

# The database. Its location can't be changed later.
db = f"https://firestore.googleapis.com/v1/projects/{P}/databases"
r = s.get(f"{db}/(default)", timeout=60)
if r.status_code == 200:
    print("✅ The database is already there:", r.json().get("locationId"), r.json().get("type"))
else:
    r = call("Make the database", "POST", f"{db}?databaseId=(default)", json={"type": "FIRESTORE_NATIVE", "locationId": "us-central1"})
    if r.ok: wait("https://firestore.googleapis.com/v1/", r.json())

# The rules, from Monster Echo's own repo (tested there: firebase/test).
rules = "https://firebaserules.googleapis.com/v1/projects/" + P
src = open("monster-echo/firebase/firestore.rules").read()
r = call("Check the rules", "POST", rules + "/rulesets", json={"source": {"files": [{"name": "firestore.rules", "content": src}]}})
if r.ok:
    name = f"projects/{P}/releases/cloud.firestore"
    call("Publish the rules", "PATCH", f"{rules}/releases/cloud.firestore", json={"release": {"name": name, "rulesetName": r.json()["name"]}})

# Sign-in.
idt = "https://identitytoolkit.googleapis.com"
if s.get(f"{idt}/admin/v2/projects/{P}/config", timeout=60).status_code == 200:
    print("✅ Authentication is already on")
else:
    call("Turn on Authentication", "POST", f"{idt}/v2/projects/{P}/identityPlatform:initializeAuth", json={})
    time.sleep(5)
apple = f"{idt}/admin/v2/projects/{P}/defaultSupportedIdpConfigs"
r = s.get(f"{apple}/apple.com", timeout=60)
if r.status_code == 200 and r.json().get("enabled"):
    print("✅ Apple sign-in is already on")
else:
    body = {"enabled": True, "clientId": BUNDLE, "appleSignInConfig": {"bundleIds": [BUNDLE]}}
    if r.status_code == 200:
        call("Turn on Apple sign-in", "PATCH", f"{apple}/apple.com?updateMask=enabled,clientId,appleSignInConfig", json=body)
    else:
        call("Turn on Apple sign-in", "POST", f"{apple}?idpId=apple.com", json=body)

# Echo Assistant: a real account, marked as a bot in the app. Made once, with its first post.
docs = f"{db}/(default)/documents"
now = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
def once(path, fields):
    r = s.patch(f"{docs}/{path}", params={"currentDocument.exists": "false"}, json={"fields": fields}, timeout=60)
    if r.ok: print("✅ Made", path)
    elif r.status_code in (400, 409, 412) and s.get(f"{docs}/{path}", timeout=60).ok: print("✅ Already there:", path)
    else:
        print("❌", path, r.status_code, r.text[:500]); failed.append(path)
BOT, NAME = {"stringValue": "echo-assistant"}, {"stringValue": "Echo Assistant"}
ts = {"timestampValue": now}
once("names/echo assistant", {"uid": BOT, "name": NAME})
once("members/echo-assistant", {"name": NAME, "createdAt": ts, "lastPostAt": ts, "agreedAt": ts})
once("channels/announcements/messages/welcome", {"uid": BOT, "name": NAME, "ts": ts, "text": {"stringValue":
    "Welcome to Monster Echo chat. I'm Echo Assistant, and I post news about the game here. Ask questions in Help, and tell us what broke in Bug Reports."}})
sys.exit("Not finished: " + ", ".join(failed) if failed else 0)

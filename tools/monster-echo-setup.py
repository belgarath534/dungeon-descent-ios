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

r = call("Turn on the APIs", "POST", f"https://serviceusage.googleapis.com/v1/projects/{P}/services:batchEnable",
         json={"serviceIds": ["firestore.googleapis.com", "identitytoolkit.googleapis.com", "firebaserules.googleapis.com"]})
if r.ok: wait("https://serviceusage.googleapis.com/v1/", r.json())

# The database. Its location can't be changed later.
db = f"https://firestore.googleapis.com/v1/projects/{P}/databases"
r = s.get(f"{db}/(default)", timeout=60)
if r.status_code == 200:
    print("✅ The database is already there:", r.json().get("locationId"), r.json().get("type"))
else:
    r = call("Make the database", "POST", f"{db}?databaseId=(default)", json={"type": "FIRESTORE_NATIVE", "locationId": "us-central1"})
    if r.ok: wait("https://firestore.googleapis.com/v1/", r.json())

# Everything locked until the real rules are ready.
rules = "https://firebaserules.googleapis.com/v1/projects/" + P
if s.get(rules + "/releases/cloud.firestore", timeout=60).status_code == 404:
    src = "rules_version = '2';\nservice cloud.firestore {\n  match /databases/{db}/documents {\n    match /{doc=**} { allow read, write: if false; }\n  }\n}\n"
    r = call("Make locked rules", "POST", rules + "/rulesets", json={"source": {"files": [{"name": "firestore.rules", "content": src}]}})
    if r.ok:
        call("Publish them", "POST", rules + "/releases", json={"name": f"projects/{P}/releases/cloud.firestore", "rulesetName": r.json()["name"]})
else:
    print("✅ Rules are already published")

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
sys.exit("Not finished: " + ", ".join(failed) if failed else 0)

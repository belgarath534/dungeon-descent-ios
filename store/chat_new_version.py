"""Makes DD Chat's next App Store version (VERSION, e.g. 1.1) if it isn't there
yet, with its What's New from store-chat/en-US/whats_new.txt. App Store
Connect copies the description, keywords and review details from the version
before. Run by the "Chat app update" workflow, then store/submit_version.py."""
import os, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "com.dungeon.descent.chat"
VERSION = os.environ["VERSION"]

key = os.environ["APP_STORE_CONNECT_PRIVATE_KEY"]
key = open(os.path.expanduser(key[6:])).read() if key.startswith("@file:") else key
now = int(time.time())
tok = jwt.encode({"iss": os.environ["APP_STORE_CONNECT_ISSUER_ID"], "iat": now, "exp": now + 1000, "aud": "appstoreconnect-v1"},
                 key, algorithm="ES256", headers={"kid": os.environ["APP_STORE_CONNECT_KEY_IDENTIFIER"], "typ": "JWT"})
S = requests.Session()
S.headers["Authorization"] = "Bearer " + tok


def call(method, path, **kw):
    r = S.request(method, API + path, timeout=60, **kw)
    if r.status_code >= 400:
        sys.exit(f"{method} {path} -> {r.status_code}: {r.text[:800]}")
    return r.json() if r.content else {}


app = next(a["id"] for a in call("GET", "/apps", params={"filter[bundleId]": BUNDLE})["data"] if a["attributes"]["bundleId"] == BUNDLE)
mine = call("GET", f"/apps/{app}/appStoreVersions", params={"filter[platform]": "IOS", "filter[versionString]": VERSION})["data"]
if mine:
    v = mine[0]
    print(f"IOS {VERSION} is already there ({v['attributes'].get('appStoreState')}).")
else:
    v = call("POST", "/appStoreVersions", json={"data": {"type": "appStoreVersions",
             "attributes": {"platform": "IOS", "versionString": VERSION, "releaseType": "AFTER_APPROVAL"},
             "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]
    print(f"Made IOS {VERSION}.")

notes = open("store-chat/en-US/whats_new.txt").read().strip()
for loc in call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations")["data"]:
    call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", json={"data": {"type": "appStoreVersionLocalizations",
         "id": loc["id"], "attributes": {"whatsNew": notes}}})
    print(f"What's New set for {loc['attributes'].get('locale')}.")

"""Read-only: what App Store Connect really says about DD Chat right now.
Changes nothing."""
import os, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = os.environ.get("BUNDLE", "com.dungeon.descent.chat")
key = open(os.path.expanduser(os.environ["APP_STORE_CONNECT_PRIVATE_KEY"][6:])).read()
now = int(time.time())
tok = jwt.encode({"iss": os.environ["APP_STORE_CONNECT_ISSUER_ID"], "iat": now, "exp": now + 1000, "aud": "appstoreconnect-v1"},
                 key, algorithm="ES256", headers={"kid": os.environ["APP_STORE_CONNECT_KEY_IDENTIFIER"], "typ": "JWT"})
S = requests.Session()
S.headers["Authorization"] = "Bearer " + tok

def get(path, **params):
    r = S.get(path if path.startswith("http") else API + path, params=params, timeout=60)
    if r.status_code >= 400:
        print(f"GET {path} -> {r.status_code}: {r.text[:300]}")
        return None
    return r.json()

apps = get("/apps", **{"filter[bundleId]": BUNDLE})["data"]
app = next(a for a in apps if a["attributes"]["bundleId"] == BUNDLE)
print("App:", app["attributes"]["name"], app["id"])
vs = get(f"/apps/{app['id']}/appStoreVersions", limit=40)["data"]
vs.sort(key=lambda v: v["attributes"].get("createdDate") or "", reverse=True)
for v in vs[:9]:
    a = v["attributes"]
    print(f"Version {a.get('platform')} {a.get('versionString')}: appStoreState={a.get('appStoreState')} "
          f"appVersionState={a.get('appVersionState')} releaseType={a.get('releaseType')} "
          f"earliestReleaseDate={a.get('earliestReleaseDate')} created={a.get('createdDate')}")
subs = get(f"/apps/{app['id']}/reviewSubmissions", limit=10)
for s in (subs or {}).get("data", []):
    a = s["attributes"]
    print(f"Review submission {s['id']}: state={a.get('state')} platform={a.get('platform')} submitted={a.get('submittedDate')}")
print("Price schedule:", (get(f"/apps/{app['id']}/appPriceSchedule") or {}).get("data", {}).get("id"))
print("Old availability (v1):", (get(f"/apps/{app['id']}/availableTerritories", limit=5) or {}).get("meta"))
av = get(f"/apps/{app['id']}/appAvailabilityV2")
if av:
    print("Availability:", av["data"]["attributes"])
    terr = get(f"/appAvailabilities/{av['data']['id']}/territoryAvailabilities", limit=200)
    if terr:
        states = {}
        for t in terr["data"]:
            st = t["attributes"].get("contentStatuses") or [t["attributes"].get("available")]
            states[str(st)] = states.get(str(st), 0) + 1
        print("Territories by status:", states)

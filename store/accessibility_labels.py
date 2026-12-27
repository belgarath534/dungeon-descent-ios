"""Accessibility Nutrition Labels for every app on the account.

MODE=audit (default): lists each app, where it's on sale, and its labels
(accessibility declarations) per device: none, draft or published, and what
each says. Changes nothing.
MODE=publish: for each app in store/accessibility-labels.json, makes (or
updates) the declaration for each device listed and publishes it.
Uses the same App Store Connect key as the store workflows."""
import json, os, time, sys
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
FEATURES = ["supportsVoiceover", "supportsVoiceControl", "supportsLargerText", "supportsDarkInterface",
            "supportsDifferentiateWithoutColorAlone", "supportsSufficientContrast", "supportsReducedMotion",
            "supportsCaptions", "supportsAudioDescriptions"]


def private_key():
    key = os.environ["APP_STORE_CONNECT_PRIVATE_KEY"].strip()
    if key.startswith("@file:"):
        key = open(os.path.expanduser(key[6:])).read()
    return key.strip()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["APP_STORE_CONNECT_ISSUER_ID"], "iat": now, "exp": now + 1000,
                       "aud": "appstoreconnect-v1"}, private_key(), algorithm="ES256",
                      headers={"kid": os.environ["APP_STORE_CONNECT_KEY_IDENTIFIER"], "typ": "JWT"})


S = requests.Session()
S.headers["Authorization"] = "Bearer " + token()


def get(path, **params):
    r = S.get(API + path, params=params)
    if r.status_code >= 300:
        return {"error": r.status_code, "detail": r.text[:300]}
    return r.json()


def apps():
    out, url = [], API + "/apps?limit=200"
    while url:
        d = S.get(url).json()
        out += d.get("data", [])
        url = d.get("links", {}).get("next")
    return out


def audit():
    for a in sorted(apps(), key=lambda a: a["attributes"]["name"].lower()):
        aid, name, bundle = a["id"], a["attributes"]["name"], a["attributes"]["bundleId"]
        vers = get(f"/apps/{aid}/appStoreVersions", limit=20).get("data", [])
        live = sorted({f"{v['attributes']['platform']} {v['attributes']['versionString']}" for v in vers
                       if v["attributes"].get("appStoreState") == "READY_FOR_SALE"})
        platforms = sorted({v["attributes"]["platform"] for v in vers})
        decl = get(f"/apps/{aid}/accessibilityDeclarations", limit=20)
        print(f"\n== {name} ({bundle}) id {aid}")
        print(f"   on sale: {', '.join(live) or 'not on sale'}; platforms: {', '.join(platforms) or '?'}")
        if "error" in decl:
            print(f"   labels: couldn't read ({decl['error']}) {decl['detail'][:150]}")
            continue
        if not decl.get("data"):
            print("   labels: NONE")
        for d in decl.get("data", []):
            at = d["attributes"]
            yes = [f.replace("supports", "") for f in FEATURES if at.get(f)]
            print(f"   label {at.get('deviceFamily')}: {at.get('state')} — {', '.join(yes) or 'nothing supported'}")


def publish():
    plan = json.load(open(os.path.join(os.path.dirname(__file__), "accessibility-labels.json")))
    by_bundle = {a["attributes"]["bundleId"]: a for a in apps()}
    for bundle, entry in plan.items():
        a = by_bundle.get(bundle)
        if not a:
            print(f"!! {bundle}: not on this account"); continue
        existing = {d["attributes"]["deviceFamily"]: d for d in get(f"/apps/{a['id']}/accessibilityDeclarations", limit=20).get("data", [])}
        feats = {f: f in entry["features"] for f in FEATURES}
        for fam in entry["devices"]:
            d = existing.get(fam)
            if d is None:
                r = S.post(API + "/accessibilityDeclarations", json={"data": {"type": "accessibilityDeclarations",
                    "attributes": {"deviceFamily": fam, **feats},
                    "relationships": {"app": {"data": {"type": "apps", "id": a["id"]}}}}})
                if r.status_code >= 300:
                    print(f"!! {a['attributes']['name']} {fam}: create {r.status_code} {r.text[:300]}"); continue
                d = r.json()["data"]
            r = S.patch(API + f"/accessibilityDeclarations/{d['id']}", json={"data": {"type": "accessibilityDeclarations",
                "id": d["id"], "attributes": {**feats, "publish": True}}})
            print(f"{a['attributes']['name']} {fam}: " + ("published" if r.status_code < 300 else f"{r.status_code} {r.text[:300]}"))


if __name__ == "__main__":
    (publish if os.environ.get("MODE") == "publish" else audit)()

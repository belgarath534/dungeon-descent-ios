"""App Store reviews for Dungeon Descent: lists them with any reply already
posted (MODE=list), or posts the replies in store/review-replies.json
(MODE=reply: {"review id": "reply text"}). Posting a reply to a review that
already has one replaces it. Run by the "App Store reviews" workflow
(push to store-reviews to list, store-reviews-reply to post).
"""
import json, os, sys, time
import jwt, requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = os.environ.get("BUNDLE", "com.dungeon.descent")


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


def call(method, path, **kw):
    r = S.request(method, path if path.startswith("http") else API + path, timeout=60, **kw)
    if r.status_code >= 400:
        sys.exit(f"{method} {path} -> {r.status_code}: {r.text[:800]}")
    return r.json() if r.content else {}


app = next(a["id"] for a in call("GET", "/apps", params={"filter[bundleId]": BUNDLE})["data"]
           if a["attributes"]["bundleId"] == BUNDLE)
mode = os.environ.get("MODE", "list")

if mode == "list":
    url = f"/apps/{app}/customerReviews"
    params = {"sort": "-createdDate", "limit": 200, "include": "response"}
    n = 0
    while url and n < 600:
        d = call("GET", url, params=params)
        params = None
        replies = {i["id"]: i["attributes"] for i in d.get("included", []) if i["type"] == "customerReviewResponses"}
        for rv in d["data"]:
            a = rv["attributes"]
            rel = ((rv.get("relationships") or {}).get("response") or {}).get("data")
            rep = replies.get(rel["id"]) if rel else None
            n += 1
            print("=" * 70)
            print(f"id: {rv['id']}")
            print(f"{'★' * a.get('rating', 0)}{'☆' * (5 - a.get('rating', 0))}  {a.get('createdDate', '')[:10]}  {a.get('territory', '')}  by {a.get('reviewerNickname', '')}")
            print(f"title: {a.get('title', '')}")
            print(f"review: {a.get('body', '')}")
            if rep:
                print(f"REPLY ({rep.get('state')}, {str(rep.get('lastModifiedDate', ''))[:10]}): {rep.get('responseBody', '')}")
            else:
                print("REPLY: none yet")
        url = (d.get("links") or {}).get("next")
    print(f"\n{n} reviews.")
elif mode == "reply":
    todo = json.load(open("store/review-replies.json", encoding="utf-8"))
    for rid, text in todo.items():
        text = text.strip()
        if not text:
            continue
        if len(text) > 5970:
            sys.exit(f"{rid}: the reply is too long for Apple ({len(text)} characters).")
        out = call("POST", "/customerReviewResponses", json={"data": {
            "type": "customerReviewResponses", "attributes": {"responseBody": text},
            "relationships": {"review": {"data": {"type": "customerReviews", "id": rid}}}}})
        st = out.get("data", {}).get("attributes", {}).get("state")
        print(f"{rid}: reply sent ({st}).")
else:
    sys.exit(f"Unknown MODE {mode}")

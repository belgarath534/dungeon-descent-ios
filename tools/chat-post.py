"""Posts a message in a Dungeon Descent Chat channel as DD Assistant, the
game's helper account, with the Firebase service account
(FIREBASE_SERVICE_ACCOUNT). The first run makes the account: the username
"DD Assistant" in "usernames" and its chat_members entry (bot: true, rules
agreed). The text is tools/chat-post.txt; the channel is $CHANNEL
(announcements unless set). It writes to the live chat, so it runs only when
pushed to the chat-post branch (or by hand)."""
import json, os, sys, datetime, time
import requests
from google.oauth2 import service_account
from google.auth import crypt, jwt
from google.auth.transport.requests import AuthorizedSession

PROJECT = "dungeon-descent-fbaf2"
DATABASE = "dungeon-descent"
BOT_UID = "dd-assistant"
BOT_NAME = "DD Assistant"
CHANNEL = os.environ.get("CHANNEL") or "announcements"
# The chat server notifies people after a post, like the app asks it to.
PUSH_URL = "https://us-central1-dungeon-descent-fbaf2.cloudfunctions.net/chatPush"
# The app's public Firebase web key (it's in the app too), for signing in.
WEB_KEY = "AIzaSyCIpFiko8V1-LzW1MBKmN9ZQto46BZoDDo"
# REPLACE=1: take down DD Assistant's newest post in the channel first (a
# post that went out without its notification, sent again).
REPLACE = os.environ.get("REPLACE") == "1"

sa = os.environ.get("SA")
if not sa:
    sys.exit("FIREBASE_SERVICE_ACCOUNT isn't set.")
info = json.loads(sa)
s = AuthorizedSession(service_account.Credentials.from_service_account_info(
    info, scopes=["https://www.googleapis.com/auth/datastore"]))

def sign_in():
    """DD Assistant's sign-in token: a custom token from the service account,
    traded for an ID token, so the chat server knows who posted."""
    now = int(time.time())
    custom = jwt.encode(crypt.RSASigner.from_service_account_info(info), {
        "iss": info["client_email"], "sub": info["client_email"], "uid": BOT_UID, "iat": now, "exp": now + 3600,
        "aud": "https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit"})
    r = requests.post(f"https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key={WEB_KEY}",
                      json={"token": custom.decode(), "returnSecureToken": True}, timeout=20)
    if not r.ok:
        sys.exit(f"Signing in as {BOT_NAME} failed: {r.status_code} {r.text[:300]}")
    return r.json()["idToken"]
root = f"https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/{DATABASE}/documents"
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")

def make(path, fields):
    """Creates the document only if it isn't there yet."""
    r = s.patch(f"{root}/{path}", params={"currentDocument.exists": "false"}, json={"fields": fields})
    if r.ok:
        print("made", path)
    elif r.status_code in (400, 409, 412):
        print(path, "is already there")
    else:
        sys.exit(f"{path} -> {r.status_code} {r.text[:400]}")

# The account, once.
make(f"usernames/{BOT_NAME.lower()}", {"uid": {"stringValue": BOT_UID}, "username": {"stringValue": BOT_NAME}})
make(f"chat_members/{BOT_UID}", {
    "username": {"stringValue": BOT_NAME}, "bot": {"booleanValue": True},
    "createdAt": {"timestampValue": now}, "lastPostAt": {"timestampValue": now}, "agreedAt": {"timestampValue": now},
    "dmOff": {"booleanValue": True},
    "bio": {"stringValue": "The Dungeon Descent helper. I post update news for Leo. Report bugs in bug-reports."},
})

text = open(os.path.join(os.path.dirname(__file__), "chat-post.txt")).read().strip()
if not text:
    sys.exit("tools/chat-post.txt is empty.")
if s.get(f"{root}/chat_channels/{CHANNEL}").status_code != 200:
    sys.exit(f"There's no #{CHANNEL} channel.")
token = sign_in()
if REPLACE:
    q = {"structuredQuery": {"from": [{"collectionId": "messages"}],
         "where": {"fieldFilter": {"field": {"fieldPath": "uid"}, "op": "EQUAL", "value": {"stringValue": BOT_UID}}}}}
    mine = [x["document"] for x in s.post(f"{root}/chat_channels/{CHANNEL}:runQuery", json=q).json() if "document" in x]
    mine.sort(key=lambda d: d["fields"]["ts"]["timestampValue"])
    if mine:
        s.delete("https://firestore.googleapis.com/v1/" + mine[-1]["name"])
        print("took down the earlier post")
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
r = s.post(f"{root}/chat_channels/{CHANNEL}/messages", json={"fields": {
    "uid": {"stringValue": BOT_UID}, "username": {"stringValue": BOT_NAME},
    "text": {"stringValue": text}, "ts": {"timestampValue": now}}})
if not r.ok:
    sys.exit(f"Posting failed: {r.status_code} {r.text[:400]}")
print(f"Posted in #{CHANNEL} as {BOT_NAME}: {len(text)} characters.")
p = requests.post(PUSH_URL, headers={"Authorization": "Bearer " + token}, json={"kind": "channel", "room": CHANNEL}, timeout=60)
print("Notifications:", p.status_code, p.text[:200])

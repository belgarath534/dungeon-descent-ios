"""Posts a message in a Dungeon Descent Chat channel as DD Assistant, the
game's helper account, with the Firebase service account
(FIREBASE_SERVICE_ACCOUNT). The first run makes the account: the username
"DD Assistant" in "usernames" and its chat_members entry (bot: true, rules
agreed). The text is tools/chat-post.txt; the channel is $CHANNEL
(announcements unless set). It writes to the live chat, so it runs only when
pushed to the chat-post branch (or by hand)."""
import json, os, sys, datetime
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession

PROJECT = "dungeon-descent-fbaf2"
DATABASE = "dungeon-descent"
BOT_UID = "dd-assistant"
BOT_NAME = "DD Assistant"
CHANNEL = os.environ.get("CHANNEL") or "announcements"

sa = os.environ.get("SA")
if not sa:
    sys.exit("FIREBASE_SERVICE_ACCOUNT isn't set.")
s = AuthorizedSession(service_account.Credentials.from_service_account_info(
    json.loads(sa), scopes=["https://www.googleapis.com/auth/datastore"]))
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
r = s.post(f"{root}/chat_channels/{CHANNEL}/messages", json={"fields": {
    "uid": {"stringValue": BOT_UID}, "username": {"stringValue": BOT_NAME},
    "text": {"stringValue": text}, "ts": {"timestampValue": now}}})
if not r.ok:
    sys.exit(f"Posting failed: {r.status_code} {r.text[:400]}")
print(f"Posted in #{CHANNEL} as {BOT_NAME}: {len(text)} characters.")

"""Monster Echo: is Google sign-in on, and what's in the app's Firebase settings file?
Only reads, except that it tries to turn Google sign-in on when it's off."""
import base64, json, os, plistlib
from google.oauth2 import service_account
from google.auth.transport.requests import AuthorizedSession
P = "monster-echo"
s = AuthorizedSession(service_account.Credentials.from_service_account_info(json.loads(os.environ["SA"]),
    scopes=["https://www.googleapis.com/auth/cloud-platform", "https://www.googleapis.com/auth/firebase"]))
idp = f"https://identitytoolkit.googleapis.com/admin/v2/projects/{P}/defaultSupportedIdpConfigs"
r = s.get(f"{idp}/google.com")
print("GOOGLE", r.status_code, {k: v for k, v in r.json().items() if k in ("enabled", "clientId")})
if r.status_code == 404:
    r = s.post(f"{idp}?idpId=google.com", json={"enabled": True})
    print("TURN ON", r.status_code, r.text[:300].replace("\n", " "))
base = f"https://firebase.googleapis.com/v1beta1/projects/{P}"
r = s.get(base + "/iosApps")
print("APPS", r.status_code, "" if r.ok else r.text[:300])
for app in r.json().get("apps", []):
    d = plistlib.loads(base64.b64decode(s.get(f"{base}/iosApps/{app['appId']}/config").json()["configFileContents"]))
    # These two aren't secret: they're inside every copy of the app.
    print("PLIST", d["BUNDLE_ID"], "CLIENT_ID", d.get("CLIENT_ID"), "REVERSED", d.get("REVERSED_CLIENT_ID"))

import datetime
import hashlib
import os
from pathlib import Path
import plistlib
import re
import sys
import uuid

work = Path(sys.argv[1])
profile = plistlib.loads((work / "profile.plist").read_bytes())
team, bundle = os.environ["TEAM_ID"], os.environ["BUNDLE_ID"]
entitlements = profile["Entitlements"]
identifier = str(uuid.UUID(profile["UUID"])).upper()
if (team not in profile["TeamIdentifier"] or
        entitlements["application-identifier"] != profile["ApplicationIdentifierPrefix"][0] + "." + bundle or
        entitlements.get("get-task-allow") or not profile.get("ProvisionedDevices") or
        profile.get("ProvisionsAllDevices") or "iOS" not in profile["Platform"] or
        profile["ExpirationDate"].replace(tzinfo=datetime.timezone.utc) <= datetime.datetime.now(datetime.timezone.utc)):
    raise SystemExit("Invalid or expired Ad Hoc profile")
if "--match" in sys.argv:
    identities = (work / "identities").read_text().splitlines()
    fingerprints = [hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]]
    if not any(fp in line and "Apple Distribution" in line for fp in fingerprints for line in identities):
        raise SystemExit("No matching valid distribution certificate and private key")
    print("Valid Ad Hoc distribution identity matched")
else:
    options = dict(method="release-testing", teamID=team, signingStyle="manual",
                   signingCertificate="Apple Distribution", provisioningProfiles={bundle: identifier},
                   manageAppVersionAndBuildNumber=False)
    (work / "export.plist").write_bytes(plistlib.dumps(options))
    print(identifier)

"""Is each private app's build installable by the owner's own tester account? Resends the invitation of the
two apps the owner asked for (2026-12-24) when it is not accepted yet; changes nothing else.

This repository's logs are public. Testers are printed as T1, T2, ... (same label = same Apple account): never an
email, name or tester id.
"""
import runpy
from pathlib import Path
from urllib.parse import quote

call = runpy.run_path(str(Path(__file__).with_name("api_signing.py")))["call"]
APPS = {"reference": "6780110141", "app A": "6851796549", "app B": "6851796859"}
labels = {}


def rows(path, **params):
    status, body = call("GET", path, params=params if path.endswith("buildBetaDetail") else {"limit": "200", **params})
    if status != 200:
        print(f"    {path.split('/')[2]}: HTTP {status} {[e.get('code') for e in body.get('errors', [])]}")
        return []
    data = body.get("data")
    return data if isinstance(data, list) else [data] if data else []


def label(email):
    return labels.setdefault((email or "").strip().lower(), f"T{len(labels) + 1}") if email else "no-email"


holders = [u for u in rows("/v1/users", **{"fields[users]": "username,roles"})
           if "ACCOUNT_HOLDER" in (u["attributes"].get("roles") or [])]
print("account holder:", [label(u["attributes"].get("username")) for u in holders])
for name, app in APPS.items():
    print(f"== {name} ({app})")
    builds = {}
    for b in rows("/v1/builds", **{"filter[app]": app, "sort": "-uploadedDate", "limit": "4",
                                   "fields[builds]": "version,processingState,expired,buildAudienceType,expirationDate"}):
        a = b["attributes"]
        builds[b["id"]] = a["version"]
        detail = rows(f"/v1/builds/{quote(b['id'], safe='')}/buildBetaDetail")
        d = detail[0]["attributes"] if detail else {}
        print(f"  build {a['version']}: {a['processingState']} {a.get('buildAudienceType')} expired={a['expired']} "
              f"until={str(a.get('expirationDate'))[:10]} internal={d.get('internalBuildState')} autoNotify={d.get('autoNotifyEnabled')}")
    for g in rows("/v1/betaGroups", **{"filter[app]": app}):
        a, gid = g["attributes"], quote(g["id"], safe="")
        linked = [builds.get(b["id"], "older") for b in rows(f"/v1/betaGroups/{gid}/relationships/builds")]
        who = [label(t["attributes"].get("email")) for t in rows(f"/v1/betaGroups/{gid}/betaTesters", **{"fields[betaTesters]": "email"})]
        print(f"  group '{a.get('name')}' internal={a.get('isInternalGroup')} allBuilds={a.get('hasAccessToAllBuilds')} "
              f"builds={sorted(set(linked))} testers={who}")
    for t in rows("/v1/betaTesters", **{"filter[apps]": app, "fields[betaTesters]": "email,state,inviteType"}):
        a = t["attributes"]
        print(f"  tester {label(a.get('email'))}: state={a.get('state')} invite={a.get('inviteType')}")
        if name == "reference" or a.get("state") not in ("INVITED", "NOT_INVITED") or label(a.get("email")) != "T1":
            continue
        status, body = call("POST", "/v1/betaTesterInvitations", body={"data": {"type": "betaTesterInvitations", "relationships": {
            "app": {"data": {"type": "apps", "id": app}}, "betaTester": {"data": {"type": "betaTesters", "id": t["id"]}}}}})
        print(f"  invitation resent to {label(a.get('email'))}: HTTP {status} "
              f"{[(e.get('code'), e.get('title')) for e in body.get('errors', [])]}")

"""Owner order 2026-12-24: the App Store name and tagline of this app are exactly the approved ones. Changes nothing else."""
import runpy
from pathlib import Path

call = runpy.run_path(str(Path(__file__).with_name("api_signing.py")))["call"]
APP, WANT = "6846869195", {"name": "AI Universal Smart Remote", "subtitle": "Your phone. Your remote."}


def texts():
    infos = [i for i in call("GET", f"/v1/apps/{APP}/appInfos")[1]["data"] if i["attributes"].get("state") == "PREPARE_FOR_SUBMISSION"]
    assert len(infos) == 1
    return call("GET", f"/v1/appInfos/{infos[0]['id']}/appInfoLocalizations")[1]["data"]


for row in texts():
    a = row["attributes"]
    print(f"{a['locale']} before: name approved={a.get('name') == WANT['name']} tagline approved={a.get('subtitle') == WANT['subtitle']}")
    for key, value in WANT.items():
        if a["locale"] == "en-US" and a.get(key) != value:
            status, body = call("PATCH", f"/v1/appInfoLocalizations/{row['id']}", body={"data": {"type": "appInfoLocalizations", "id": row["id"], "attributes": {key: value}}})
            print(f"  set {key}: HTTP {status} {[(e.get('code'), e.get('detail')) for e in body.get('errors', [])]}")
for row in texts():
    a = row["attributes"]
    print(f"{a['locale']} after: name approved={a.get('name') == WANT['name']} tagline approved={a.get('subtitle') == WANT['subtitle']}")
print("done")

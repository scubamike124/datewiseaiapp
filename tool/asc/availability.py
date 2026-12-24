"""Give the TV remote app the same countries as the owner's approved DateWise listing. Releases nothing (release stays manual)."""
import runpy
from pathlib import Path

call = runpy.run_path(str(Path(__file__).with_name("api_signing.py")))["call"]
APP, REF, TRIAL = "6846869195", "6780110141", "remoteone_trial_24h"


def countries(app):
    status, body = call("GET", f"/v1/apps/{app}/appAvailabilityV2")
    if status != 200:
        return None, None
    status, rows = call("GET", f"/v2/appAvailabilities/{body['data']['id']}/territoryAvailabilities", params={"include": "territory", "limit": "200"})
    on = sorted(r["relationships"]["territory"]["data"]["id"] for r in rows["data"] if r["attributes"].get("available"))
    return on, body["data"]["attributes"].get("availableInNewTerritories")


ref, new = countries(REF)
have, _ = countries(APP)
print(f"reference countries: {len(ref)} new={new}; this app: {None if have is None else len(have)}")
if have is None and ref:
    status, body = call("GET", "/v1/territories", params={"limit": "200"})
    every = [t["id"] for t in body["data"]]
    inc = [{"type": "territoryAvailabilities", "id": "${%s}" % t, "attributes": {"available": t in ref}, "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in every]
    status, body = call("POST", "/v2/appAvailabilities", body={"data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": bool(new)}, "relationships": {
        "app": {"data": {"type": "apps", "id": APP}}, "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": i["id"]} for i in inc]}}}, "included": inc})
    print("app availability:", status, [(e.get("code"), e.get("detail")) for e in body.get("errors", [])][:3])
status, body = call("GET", f"/v1/apps/{APP}/inAppPurchasesV2", params={"limit": "50"})
for i in body["data"]:
    if i["attributes"]["productId"] == TRIAL:
        status, _ = call("GET", f"/v2/inAppPurchases/{i['id']}/inAppPurchaseAvailability")
        if status == 404:
            status, body = call("POST", "/v1/inAppPurchaseAvailabilities", body={"data": {"type": "inAppPurchaseAvailabilities", "attributes": {"availableInNewTerritories": bool(new)}, "relationships": {
                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": i["id"]}}, "availableTerritories": {"data": [{"type": "territories", "id": t} for t in ref]}}}})
            print("trial availability:", status, [(e.get("code"), e.get("detail")) for e in body.get("errors", [])][:3])
        else:
            print("trial availability already set:", status)

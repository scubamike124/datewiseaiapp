"""Fill one app's DRAFT App Store listing (owner order 2026-12-24). Never submits, releases or sets a paid price.

The unreleased app's text arrives as a dispatch input and only field names and HTTP status are printed: this log is public.
"""
import base64
import json
import os
import runpy
from pathlib import Path

call = runpy.run_path(str(Path(__file__).with_name("api_signing.py")))["call"]
P = json.loads(base64.b64decode(json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())["inputs"]["payload"]))
APP, REF = P["app"], "6780110141"  # REF: the owner's approved DateWise listing, for the owner's own review contact and copyright line


def get(path, **params):
    status, body = call("GET", path, params=params or None)
    if status != 200:
        print(f"  read {path.split('/')[2]}: HTTP {status}")
        return None
    return body.get("data")


def send(what, method, path, kind, attributes=None, rel=None, rid=None, included=None):
    data = {"type": kind}
    if rid: data["id"] = rid
    if attributes: data["attributes"] = attributes
    if rel: data["relationships"] = {k: {"data": v if isinstance(v, list) else {"type": v[0], "id": v[1]}} for k, v in rel.items()}
    status, body = call(method, path, body={"data": data, **({"included": included} if included else {})})
    errs = [(e.get("code"), (e.get("source") or {}).get("pointer")) for e in body.get("errors", [])]
    print(f"{what}: {'ok' if status in (200, 201, 204) else 'FAILED'} HTTP {status} {errs or ''}")
    return (body.get("data") or {}).get("id") if status in (200, 201) else None


ver = [v for v in get(f"/v1/apps/{APP}/appStoreVersions", limit="5") or [] if v["attributes"].get("appVersionState") == "PREPARE_FOR_SUBMISSION"]
info = [i for i in get(f"/v1/apps/{APP}/appInfos") or [] if i["attributes"].get("state") == "PREPARE_FOR_SUBMISSION"]
if len(ver) != 1 or len(info) != 1:
    raise SystemExit("Expected exactly one draft version")
vid, iid = ver[0]["id"], info[0]["id"]

t = P["trial"]
found = [i for i in get(f"/v1/apps/{APP}/inAppPurchasesV2", limit="50") or [] if i["attributes"]["productId"] == t["productId"]]
tid = found[0]["id"] if found else send("trial product", "POST", "/v2/inAppPurchases", "inAppPurchases",
    {"name": t["name"], "productId": t["productId"], "inAppPurchaseType": "NON_CONSUMABLE", "familySharable": False, "reviewNote": t["reviewNote"]}, rel={"app": ("apps", APP)})
if tid:
    if not get(f"/v2/inAppPurchases/{tid}/inAppPurchaseLocalizations"):
        for loc, (n, d) in t["text"].items():
            send(f"trial text {loc}", "POST", "/v1/inAppPurchaseLocalizations", "inAppPurchaseLocalizations", {"locale": loc, "name": n, "description": d}, rel={"inAppPurchaseV2": ("inAppPurchases", tid)})
    pts = get(f"/v2/inAppPurchases/{tid}/pricePoints", **{"filter[territory]": "USA", "limit": "200"}) or []
    free = [x["id"] for x in pts if float(x["attributes"]["customerPrice"]) == 0]
    print(f"trial: {len(pts)} price points, zero price offered: {'yes' if free else 'NO'}")
    if free:
        send("trial price zero", "POST", "/v1/inAppPurchasePriceSchedules", "inAppPurchasePriceSchedules",
             rel={"inAppPurchase": ("inAppPurchases", tid), "baseTerritory": ("territories", "USA"), "manualPrices": [{"type": "inAppPurchasePrices", "id": "${p}"}]},
             included=[{"type": "inAppPurchasePrices", "id": "${p}", "attributes": {"startDate": None}, "relationships": {
                 "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": tid}}, "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": free[0]}}}}])
for g in get(f"/v1/apps/{APP}/subscriptionGroups", limit="10") or []:
    if not get(f"/v1/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations"):
        for loc, n in P["group"].items():
            send(f"subscription group name {loc}", "POST", "/v1/subscriptionGroupLocalizations", "subscriptionGroupLocalizations", {"locale": loc, "name": n}, rel={"subscriptionGroup": ("subscriptionGroups", g["id"])})
    for s in get(f"/v1/subscriptionGroups/{g['id']}/subscriptions", limit="10") or []:
        text = P["subscriptions"].get(s["attributes"]["productId"])
        if text and not get(f"/v1/subscriptions/{s['id']}/subscriptionLocalizations"):
            for loc, (n, d) in text.items():
                send(f"{s['attributes']['productId']} text {loc}", "POST", "/v1/subscriptionLocalizations", "subscriptionLocalizations", {"locale": loc, "name": n, "description": d}, rel={"subscription": ("subscriptions", s["id"])})

rv = get(f"/v1/apps/{REF}/appStoreVersions", limit="1")[0]
send("version number and MANUAL release", "PATCH", f"/v1/appStoreVersions/{vid}", "appStoreVersions", {"versionString": P["version"], "releaseType": "MANUAL"}, rid=vid)
if rv["attributes"].get("copyright"):
    send("copyright (same owner)", "PATCH", f"/v1/appStoreVersions/{vid}", "appStoreVersions", {"copyright": rv["attributes"]["copyright"]}, rid=vid)
for l in get(f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations") or []:
    if l["attributes"]["locale"] == "en-US":
        for k, v in P["versionText"].items():
            send(f"listing {k}", "PATCH", f"/v1/appStoreVersionLocalizations/{l['id']}", "appStoreVersionLocalizations", {k: v}, rid=l["id"])
for l in get(f"/v1/appInfos/{iid}/appInfoLocalizations") or []:
    if l["attributes"]["locale"] == "en-US":
        send("privacy policy link", "PATCH", f"/v1/appInfoLocalizations/{l['id']}", "appInfoLocalizations", {"privacyPolicyUrl": P["privacyUrl"]}, rid=l["id"])
send("categories", "PATCH", f"/v1/appInfos/{iid}", "appInfos", rid=iid, rel={"primaryCategory": ("appCategories", P["category"][0]), "secondaryCategory": ("appCategories", P["category"][1])})
contact = (get(f"/v1/appStoreVersions/{rv['id']}/appStoreReviewDetail") or {}).get("attributes", {})
review = {k: contact.get(k) for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")}
print("owner's review contact on file:", "yes" if all(review.values()) else "NO")
review.update(demoAccountRequired=False, notes=P["notes"])
have = get(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")
if have:
    send("review contact and notes", "PATCH", f"/v1/appStoreReviewDetails/{have['id']}", "appStoreReviewDetails", review, rid=have["id"])
else:
    send("review contact and notes", "POST", "/v1/appStoreReviewDetails", "appStoreReviewDetails", review, rel={"appStoreVersion": ("appStoreVersions", vid)})

age = get(f"/v1/appInfos/{iid}/ageRatingDeclaration")
kinds = get(f"/v1/appInfos/{get(f'/v1/apps/{REF}/appInfos')[0]['id']}/ageRatingDeclaration")["attributes"]
skip = {"kidsAgeBand", "developerAgeRatingInfoUrl", "gracRatingClassificationNumber", "socialMediaAgeRestricted"}
known = {k: (False if isinstance(kinds.get(k), bool) else "NONE") for k, v in age["attributes"].items()
         if v is None and k not in skip and "verride" not in k and isinstance(kinds.get(k), (bool, str))}
if known and not send(f"age rating, {len(known)} answers", "PATCH", f"/v1/ageRatingDeclarations/{age['id']}", "ageRatingDeclarations", known, rid=age["id"]):
    for k, v in known.items():
        send(f"  age rating {k}", "PATCH", f"/v1/ageRatingDeclarations/{age['id']}", "ageRatingDeclarations", {k: v}, rid=age["id"])
print("age rating still unanswered:", sorted(k for k in age["attributes"] if age["attributes"][k] is None and k not in known))
print("done")

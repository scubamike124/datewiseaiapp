"""Read-only: what App Store Connect still needs before one of the owner's apps can be submitted for review.

This repository's logs are public: only states, counts and yes/no are printed, never listing text, contacts or prices.
"""
import runpy
from pathlib import Path
from urllib.parse import quote

call = runpy.run_path(str(Path(__file__).with_name("api_signing.py")))["call"]
APP = "6846869195"


def get(path, **params):
    status, body = call("GET", path, params=params or None)
    if status != 200:
        print(f"    [{path.split(APP)[-1][:70]}] HTTP {status} {[(e.get('code'), str(e.get('detail'))[:140]) for e in body.get('errors', [])]}")
        return None
    return body.get("data")


def yes(v):
    return "yes" if v else "NO"


app = get(f"/v1/apps/{APP}")
a = app["attributes"]
print(f"app: contentRights={a.get('contentRightsDeclaration')} primaryLocale={a.get('primaryLocale')}")
print("== builds")
for b in get("/v1/builds", **{"filter[app]": APP, "sort": "-uploadedDate", "limit": "8"}) or []:
    x = b["attributes"]
    v = get(f"/v1/builds/{b['id']}/preReleaseVersion")
    print(f"  {(v or {}).get('attributes', {}).get('version')} ({x['version']}): {x['processingState']} audience={x.get('buildAudienceType')} "
          f"expired={x['expired']} encryptionAnswer={x.get('usesNonExemptEncryption')}")
print("== App Store versions")
for v in get(f"/v1/apps/{APP}/appStoreVersions", limit="5") or []:
    x, vid = v["attributes"], v["id"]
    print(f"  {x.get('versionString')} {x.get('platform')} state={x.get('appStoreState')}/{x.get('appVersionState')} release={x.get('releaseType')} copyright={yes(x.get('copyright'))}")
    b = get(f"/v1/appStoreVersions/{vid}/build")
    print(f"    attached build: {b['attributes']['version'] if b else 'none'}")
    for l in get(f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations") or []:
        y = l["attributes"]
        sets = get(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets") or []
        shots = {s["attributes"]["screenshotDisplayType"]: len(get(f"/v1/appScreenshotSets/{s['id']}/appScreenshots") or []) for s in sets}
        print(f"    {y['locale']}: description={yes(y.get('description'))} keywords={yes(y.get('keywords'))} supportUrl={yes(y.get('supportUrl'))} screenshots={shots}")
    r = get(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")
    y = (r or {}).get("attributes", {})
    print(f"    review contact: name={yes(y.get('contactFirstName') and y.get('contactLastName'))} phone={yes(y.get('contactPhone'))} email={yes(y.get('contactEmail'))} notes={yes(y.get('notes'))}")
print("== app info")
for i in get(f"/v1/apps/{APP}/appInfos") or []:
    print(f"  state={i['attributes'].get('state') or i['attributes'].get('appStoreState')} ageRating={i['attributes'].get('appStoreAgeRating')}")
    c = get(f"/v1/appInfos/{i['id']}/primaryCategory")
    print(f"    category={c['id'] if c else 'NO'}")
    g = get(f"/v1/appInfos/{i['id']}/ageRatingDeclaration")
    if g:
        blank = sorted(k for k, val in g["attributes"].items() if val is None)
        print(f"    age rating answers missing: {blank}")
    for l in get(f"/v1/appInfos/{i['id']}/appInfoLocalizations") or []:
        y = l["attributes"]
        print(f"    {y['locale']}: name={yes(y.get('name'))} subtitle={yes(y.get('subtitle'))} privacyPolicyUrl={yes(y.get('privacyPolicyUrl'))}")
print("== price and availability")
p = get(f"/v1/apps/{APP}/appPriceSchedule")
print(f"  price schedule: {yes(p)}")
av = get(f"/v1/apps/{APP}/appAvailabilityV2")
print(f"  availability: {yes(av)}")
print("== in-app purchases")
for i in get(f"/v1/apps/{APP}/inAppPurchasesV2", limit="20") or []:
    x = i["attributes"]
    locs = get(f"/v2/inAppPurchases/{i['id']}/inAppPurchaseLocalizations") or []
    shot = get(f"/v2/inAppPurchases/{i['id']}/appStoreReviewScreenshot")
    print(f"  {x.get('productId')} {x.get('inAppPurchaseType')} state={x.get('state')} locales={[l['attributes']['locale'] for l in locs]} reviewScreenshot={yes(shot)}")
for g in get(f"/v1/apps/{APP}/subscriptionGroups", limit="10") or []:
    gl = get(f"/v1/subscriptionGroups/{g['id']}/subscriptionGroupLocalizations") or []
    print(f"  group locales={[l['attributes']['locale'] for l in gl]}")
    for s in get(f"/v1/subscriptionGroups/{g['id']}/subscriptions", limit="10") or []:
        x, sid = s["attributes"], s["id"]
        locs = get(f"/v1/subscriptions/{sid}/subscriptionLocalizations") or []
        shot = get(f"/v1/subscriptions/{sid}/appStoreReviewScreenshot")
        prices = get(f"/v1/subscriptions/{sid}/prices", limit="1")
        print(f"    {x.get('productId')} {x.get('subscriptionPeriod')} state={x.get('state')} locales={[l['attributes']['locale'] for l in locs]} price={yes(prices)} reviewScreenshot={yes(shot)}")
print("== review submissions")
for s in get("/v1/reviewSubmissions", **{"filter[app]": APP, "limit": "10"}) or []:
    print(f"  state={s['attributes'].get('state')} submitted={s['attributes'].get('submittedDate')}")
print("done")

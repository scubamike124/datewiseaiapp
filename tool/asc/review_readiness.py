"""Read-only App Store Connect release status for DateWise 2.0.1."""
from api_signing import call

APP = "6780110141"


def read(path, **params):
    code, body = call("GET", path, params=params)
    if code != 200:
        print(path, "HTTP", code, [r.get("code") for r in body.get("errors", [])])
        return None
    return body.get("data")


def attributes(row, *keys):
    attrs = (row or {}).get("attributes", {})
    return {k: attrs.get(k) for k in keys}


versions = read(f"/v1/apps/{APP}/appStoreVersions", **{
    "filter[versionString]": "2.0.1", "filter[platform]": "IOS",
}) or []
print("Matching versions", len(versions))
builds = read("/v1/builds", **{"filter[app]": APP, "filter[version]": "55411"}) or []
for build in builds:
    print("Candidate", attributes(build, "version", "processingState", "expired", "buildAudienceType"))
for version in versions:
    root = f"/v1/appStoreVersions/{version['id']}"
    print("Version", version["id"], attributes(version, "appStoreState", "appVersionState", "releaseType"))
    print("Attached build", attributes(read(root + "/build"), "version", "processingState"))
    review = read(root + "/appStoreReviewDetail")
    if review:
        values = review["attributes"]
        print("Review details", {k: bool(values.get(k)) for k in
              ("contactFirstName", "contactLastName", "contactEmail", "contactPhone", "notes")},
              "demo required", values.get("demoAccountRequired"))
    for loc in read(root + "/appStoreVersionLocalizations", limit="50") or []:
        attr = loc["attributes"]
        print("Version locale", attr.get("locale"), "support", attr.get("supportUrl"),
              "description/keywords/whatsNew", [bool(attr.get(k)) for k in ("description", "keywords", "whatsNew")])
        sets = read(f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets", limit="50") or []
        for item in sets:
            shots = read(f"/v1/appScreenshotSets/{item['id']}/appScreenshots", limit="50") or []
            print("Screenshots", attr.get("locale"), item["attributes"].get("screenshotDisplayType"),
                  len(shots), [(s["attributes"].get("assetDeliveryState") or {}).get("state") for s in shots])
for info in read(f"/v1/apps/{APP}/appInfos") or []:
    print("App info state",attributes(info,'appStoreState','state','appStoreAgeRating','ageRatingForBrazil'))
    for loc in read(f"/v1/appInfos/{info['id']}/appInfoLocalizations", limit="50") or []:
        print("App info", attributes(loc, "locale", "privacyPolicyUrl"))
for sub in read("/v1/reviewSubmissions", **{"filter[app]": APP, "filter[platform]": "IOS", "limit": "30"}) or []:
    print("Review submission", sub["id"], attributes(sub, "state", "submittedDate"))
for group in read(f"/v1/apps/{APP}/subscriptionGroups", limit="50") or []:
    group_versions = read(f"/v1/subscriptionGroups/{group['id']}/versions", limit="50")
    if group_versions is not None:
        print("Subscription group versions",group['id'],[(r['id'],attributes(r,'state','version')) for r in group_versions])
    for sub in read(f"/v1/subscriptionGroups/{group['id']}/subscriptions", limit="50") or []:
        print("Subscription", attributes(sub, "productId", "state", "subscriptionPeriod"))
        if sub["attributes"].get("productId") == "datewise_premium_monthly":
            root = f"/v1/subscriptions/{sub['id']}"
            product_versions = read(root+'/versions',limit="50")
            if product_versions is not None:
                print("Product versions",sub['id'],[(r['id'],attributes(r,'state','version')) for r in product_versions])
            shot = read(root + "/appStoreReviewScreenshot")
            print("Subscription review screenshot", attributes(shot, "fileName", "assetDeliveryState"))
            print("Subscription localizations", [attributes(loc, "locale", "state") for loc in
                  read(root + "/subscriptionLocalizations", limit="50") or []])
            availability = read(root + "/subscriptionAvailability")
            print("Subscription availability configured", bool(availability))
            status, price = call("GET", root + "/prices", params={
                "filter[territory]": "USA", "include": "subscriptionPricePoint", "limit": "25",
            })
            print("Subscription US prices HTTP", status, "customer prices",
                  [attributes(item, "customerPrice") for item in price.get("included", [])
                   if item.get("type") == "subscriptionPricePoints"])

# Aggregate feedback only. An empty result does not rule out crashes.
for candidate in builds:
    status, payload = call("GET", f"/v1/apps/{APP}/betaFeedbackCrashSubmissions",
        params={"filter[build]": candidate["id"], "limit": "1"})
    count = payload.get("meta", {}).get("paging", {}).get("total") if status == 200 else None
    print("TestFlight submitted crash reports for candidate", candidate["id"], "HTTP", status, "count", count)

import beta_facts
for candidate in builds:
    print('TestFlight live build evidence', beta_facts.fetch(call,candidate))

for candidate in builds:
    code, result = call('GET',f'/v1/apps/{APP}/betaFeedbackScreenshotSubmissions',
        params={'filter[build]':candidate['id'],'limit':'1'})
    print('TestFlight screenshot count', candidate['id'], 'HTTP',code,
        result.get('meta',{}).get('paging',{}).get('total') if code==200 else None)

import bundle_facts
print('Processed Apple evidence',bundle_facts.inspect(call,'0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad',
    'com.datewise.datewiseAi','23987624dc87169f8231035a02248e97d8a0b74ea76150bc83919905fb819ce5'))

# Aggregate access only. Do not log identities, device identifiers or invitation URLs.
from collections import Counter
bid='0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad'
groups=read('/v1/betaGroups',**{'filter[app]':APP,'fields[betaGroups]':'name,isInternalGroup,publicLinkEnabled,hasAccessToAllBuilds','limit':'100'})
if groups is not None:
    print('Group counts',len(groups),'public link enabled',sum(bool(g['attributes'].get('publicLinkEnabled')) for g in groups))
    for group in groups:
        if group['attributes'].get('name')=='Owner' and group['attributes'].get('isInternalGroup'):
            people=read('/v1/betaGroups/'+group['id']+'/betaTesters',**{'fields[betaTesters]':'state','limit':'100'})
            if people is not None:
                print('Owner enrollment states',dict(Counter(p['attributes'].get('state') for p in people)))
for title,filters in [('specific build',{'filter[builds]':bid}),('DateWise',{'filter[apps]':APP})]:
    people=read('/v1/betaTesters',**filters,**{'fields[betaTesters]':'state,appDevices','limit':'200'})
    if people is None:continue
    print(title,'enrollment states',dict(Counter(p['attributes'].get('state') for p in people)),
          'iPad records',sum(1 for p in people for d in p['attributes'].get('appDevices') or []
                             if (d.get('model') or '').lower().startswith('ipad')))

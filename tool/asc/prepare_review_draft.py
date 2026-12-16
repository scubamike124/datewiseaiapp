"""Prepare only DateWise's manual-release draft. This command cannot submit."""
from api_signing import call, codes

APP = "6780110141"
VERSION = "2.0.1"
BUILD = "55411"
LOCALIZATIONS = {
    "en-US": {
        "description": "Practice dating conversations with four AI coaches: Ava and Ethan in English, Sofía and Diego in Spanish. Get help with your profile, messages and first dates. Talk hands-free or type, and follow a weekly plan at your own pace.\n\nDateWise Premium is a monthly auto-renewing subscription for AI coaching. The U.S. price is $19.99 per month. Local prices vary. Manage or cancel in Apple Account subscriptions. DateWise is for adults 18 and older.\n\nTerms: https://datewise-legal.lovable.app/terms-of-service\nPrivacy: https://datewise-legal.lovable.app/privacy-policy",
        "keywords": "advice,openers,profile,bio,first date,texting,flirting,conversation,relationship,match,tips,chat",
        "whatsNew": "Meet four AI dating coaches in English and Spanish, practice hands-free and get more natural pauses between spoken sentences.",
        "supportUrl": "https://datewise-site.pages.dev/support",
    },
    "es-MX": {
        "description": "Practica conversaciones de citas con cuatro coaches con IA: Ava y Ethan en inglés, Sofía y Diego en español. Recibe ayuda con tu perfil, tus mensajes y tu primera cita. Habla sin usar las manos o escribe, y sigue un plan semanal a tu ritmo.\n\nDateWise Premium es una suscripción mensual con renovación automática para el coaching con IA. En EE. UU. cuesta US$19.99 al mes. El precio local puede variar. Administra o cancela la suscripción en tu Cuenta de Apple. DateWise es para mayores de 18 años.\n\nTérminos: https://datewise-legal.lovable.app/terms-es.html\nPrivacidad: https://datewise-legal.lovable.app/privacy-es.html",
        "keywords": "consejos,ligar,primer mensaje,perfil,biografía,primera cita,conversación,pareja,amor,match,chat",
        "whatsNew": "Conoce a cuatro coaches con IA en inglés y español, practica sin usar las manos y escucha pausas más naturales entre frases.",
        "supportUrl": "https://datewise-site.pages.dev/support-es",
    },
}


def api(method, path, params=None, data=None):
    code, response = call(method, path, params=params, body={"data": data} if data is not None else None)
    if code not in (200, 201, 204):
        raise SystemExit(f"{method} {path}: HTTP {code} {codes(response)}")
    return response.get("data")


app = api("GET", f"/v1/apps/{APP}")
if app["attributes"].get("bundleId") != "com.datewise.datewiseAi":
    raise SystemExit("App bundle mismatch")
versions = api("GET", f"/v1/apps/{APP}/appStoreVersions", {
    "filter[versionString]": VERSION, "filter[platform]": "IOS",
})
if len(versions) > 1:
    raise SystemExit("Ambiguous version")
if versions:
    version = versions[0]
else:
    version = api("POST", "/v1/appStoreVersions", data={
        "type": "appStoreVersions", "attributes": {
            "versionString": VERSION, "platform": "IOS", "releaseType": "MANUAL",
        }, "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
    })
vid = version["id"]
root = f"/v1/appStoreVersions/{vid}"
state = version["attributes"].get("appVersionState") or version["attributes"].get("appStoreState")
if state != "PREPARE_FOR_SUBMISSION":
    raise SystemExit(f"Existing version is not an editable new draft: {state}")
if version["attributes"].get("releaseType") != "MANUAL":
    api("PATCH", root, data={"type": "appStoreVersions", "id": vid, "attributes": {"releaseType": "MANUAL"}})
if api("GET", root)["attributes"].get("releaseType") != "MANUAL":
    raise SystemExit("Could not confirm manual release")
print(f"Manual-release draft {vid}")
rows = api("GET", root + "/appStoreVersionLocalizations", {"limit": "50"})
for locale, attrs in LOCALIZATIONS.items():
    existing = [r for r in rows if r["attributes"].get("locale") == locale]
    if len(existing) > 1:
        raise SystemExit("Ambiguous locale")
    record = {"type": "appStoreVersionLocalizations"}
    if existing:
        loc = existing[0]
        missing = {k: v for k, v in attrs.items() if not loc["attributes"].get(k)}
        if missing:
            api("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", data={
                **record, "id": loc["id"], "attributes": missing,
            })
    else:
        api("POST", "/v1/appStoreVersionLocalizations", data={
            **record, "attributes": {"locale": locale, **attrs},
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}},
        })
    print(f"Draft metadata present for {locale}")
rows = api("GET", "/v1/builds", {
    "filter[app]": APP, "filter[version]": BUILD, "filter[preReleaseVersion.version]": VERSION,
    "filter[preReleaseVersion.platform]": "IOS",
})
ready = [b for b in rows if (b["attributes"].get("processingState"), b["attributes"].get("expired"),
                             b["attributes"].get("buildAudienceType")) == ("VALID", False, "APP_STORE_ELIGIBLE")]
if len(ready) != 1:
    print("Candidate attachment pending Apple confirmation")
else:
    bid = ready[0]["id"]
    attached = api("GET", root + "/relationships/build")
    if attached and attached["id"] != bid:
        raise SystemExit("A different build is attached")
    if not attached:
        api("PATCH", root + "/relationships/build", data={"type": "builds", "id": bid})
    if (api("GET", root + "/relationships/build") or {}).get("id") != bid:
        raise SystemExit("Build attachment could not be verified")
    print(f"Verified exact build {BUILD} attached to manual-release draft")

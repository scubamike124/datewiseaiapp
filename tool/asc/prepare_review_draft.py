"""Prepare only DateWise's manual-release draft. This command cannot submit."""
from api_signing import call, codes

APP = "6780110141"
VERSION = "2.0.1"
BUILD = "55411"
def api(method, path, params=None, data=None):
    code, response = call(method, path, params=params, body={"data": data} if data is not None else None)
    if code not in (200, 201, 204):
        raise SystemExit(f"{method} {path}: HTTP {code} {codes(response)}")
    return response.get("data")


from draft_links import reconcile

old = 'https://datewise-legal.lovable.app/'
site = 'https://datewise-site.pages.dev/'
reconcile(api,APP,'com.datewise.datewiseAi',VERSION,'0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad',{
    'en-US': {old+'terms-of-service':site+'terms',old+'privacy-policy':site+'privacy'},
    'es-MX': {old+'terms-es.html':site+'terms-es',old+'privacy-es.html':site+'privacy-es'},
})

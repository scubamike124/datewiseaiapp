import os,time,jwt
from wg_reader import AscRead, inspect
def issue(scope):
    now=int(time.time())
    return jwt.encode(dict(iss=os.environ['ASC_ISSUER_ID'].strip(),iat=now,exp=now+120,
        aud='appstoreconnect-v1',scope=[scope]),os.environ['ASC_KEY_P8'].replace('\\n','\n'),
        algorithm='ES256',headers=dict(kid=os.environ['ASC_KEY_ID'].strip(),typ='JWT'))
c=AscRead(os.environ['RUNNER_TEMP']+'/asc-read',issue)
p=dict(
    app='6780110141',bundle='com.datewise.datewiseAi',version='2.0.1',build='55411',
    versionId='e3987f1b-f61e-41d9-a8b1-74b0685d84cc',buildId='0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad',
    subscription='6838585314',sku='datewise_premium_monthly')
import json,urllib.request,urllib.error,urllib.parse,io,contextlib
from api_signing import API,OPENER,token
from wg_reader import check
check(os.getenv('BUILD')=='55411' and os.getenv('GITHUB_RUN_ATTEMPT')=='1' and os.getenv('GITHUB_REF')=='refs/heads/codex/datewise-public-release-55411','unexpected dispatch')
report=io.StringIO()
with contextlib.redirect_stdout(report):
    inspect(c,p)
lines=report.getvalue().splitlines()
for line in lines:
    if not line.startswith('Matching reviews'): print(line,flush=True)
check('Exact gallery True' in lines and 'Subscription ONE_MONTH APPROVED' in lines,'gallery or approval mismatch')
sub='/v1/subscriptions/'+p['subscription']
require=check
import re
def get(path,**params):
    require(re.fullmatch(r'/v[12]/[a-zA-Z0-9_/=-]+',path),'Invalid Apple path')
    query=urllib.parse.urlencode(params,safe="[],")
    route=path+("?"+query if query else "")
    now=int(time.time())
    token=jwt.encode(dict(iss=os.environ['ASC_ISSUER_ID'].strip(),iat=now,exp=now+120,
        aud='appstoreconnect-v1',scope=['GET '+route]),os.environ['ASC_KEY_P8'].replace('\\n','\n'),
        algorithm='ES256',headers=dict(kid=os.environ['ASC_KEY_ID'].strip(),typ='JWT'))
    req=urllib.request.Request(API+route,headers={'Authorization':'Bearer '+token},method='GET')
    try:
        with OPENER.open(req,timeout=30) as response:
            doc=json.load(response)
    except urllib.error.HTTPError as e:
        raise SystemExit('Apple scoped GET failed on '+path.split('/')[-1]+' HTTP '+str(e.code)) from None
    require(not (doc.get('links') or {}).get('next'),'Partial result refused')
    return doc

prices=get(sub+'/prices',**{'filter[territory]':'USA','include':'subscriptionPricePoint','limit':25})
pts=[i for i in prices.get('included',[]) if i['type']=='subscriptionPricePoints']
require(len(pts)==len(prices['data'])==1 and prices['data'][0]['relationships']['subscriptionPricePoint']['data']['id']==pts[0]['id']
        and pts[0]['attributes']['customerPrice']=='19.99','US monthly price relationship not confirmed')

print('US monthly price confirmed 19.99',flush=True)
version='/v1/appStoreVersions/'+p['versionId']
def state():
    v=c.call('GET',version)['data']
    check(v['id']==p['versionId'] and v['attributes']['versionString']=='2.0.1','wrong version')
    return v['attributes']['appVersionState']
check(state()=='PENDING_DEVELOPER_RELEASE','not pending manual release')
path='/v1/appStoreVersionReleaseRequests'
body={'data':{'type':'appStoreVersionReleaseRequests','relationships':{'appStoreVersion':{'data':{'type':'appStoreVersions','id':p['versionId']}}}}}
req=urllib.request.Request(API+path,data=json.dumps(body).encode(),method='POST',headers={'Authorization':'Bearer '+token(),'Content-Type':'application/json'})
print('Sending one release request for 2.0.1 build 55411',flush=True)
try:
    with OPENER.open(req,timeout=45) as r:
        print('Apple release response HTTP',r.status,flush=True)
        check(r.status in (200,201,202,204),'unexpected response')
except urllib.error.HTTPError as e:
    print('Apple release refused HTTP',e.code,flush=True)
    try:
        for err in json.load(e).get('errors',[]):
            if re.fullmatch('[A-Z0-9_.-]+',err.get('code','')):print('Apple error code',err['code'])
    finally:
        raise SystemExit(1) from None
print('Apple version state after release request',state(),flush=True)

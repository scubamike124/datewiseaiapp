"""Pinned ASC read adapter. Host supplies trusted app policy and a scoped issuer."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

VERSION='7.19.2'
SHA='d0b6819e246b67f16fc1e4e15fe888711657c4d1536c0892b9258c50a69764c1'
ID=r'[a-zA-Z0-9_-]+'
ROUTES=re.compile(r'/v1/(?:apps/ID(?:/appInfos|/reviewSubmissions)?|appInfos/ID/(?:ageRatingDeclaration|appInfoLocalizations|primaryCategory)|subscriptionGroups/22611877/(?:versions|subscriptionGroupLocalizations)|appStoreVersions/ID(?:/build|/appStoreReviewDetail|/appStoreVersionLocalizations)?|appStoreVersionLocalizations/ID/appScreenshotSets|appScreenshotSets/ID/appScreenshots|subscriptions/ID(?:/subscriptionAvailability|/appStoreReviewScreenshot|/subscriptionLocalizations|/versions)?|reviewSubmissions/ID/items\?include=appStoreVersion)'.replace('ID',ID))

def check(ok, reason):
    if not ok:
        raise ValueError(reason)

class AscRead:
    def __init__(self, binary, issue):
        self.binary=Path(binary).resolve(strict=True)
        check(hashlib.sha256(self.binary.read_bytes()).hexdigest()==SHA,'ASC integrity failure')
        self.issue=issue

    def call(self, method, path, body=None, **kwargs):
        check(method=='GET' and body is None and not kwargs and ROUTES.fullmatch(path),'refused operation')
        with tempfile.TemporaryDirectory() as tmp:
            env=dict(HOME=tmp,PATH='/usr/bin:/bin',CI='true',ASC_TELEMETRY_DISABLED='1',
                     DO_NOT_TRACK='1',ASC_BEARER_TOKEN=self.issue('GET '+path))
            check(env['ASC_BEARER_TOKEN'],'no bearer')
            result=subprocess.run([str(self.binary),'--no-telemetry','api','GET',path],
                cwd=tmp,env=env,stdin=subprocess.DEVNULL,capture_output=True,timeout=45)
        if result.returncode:
            code=re.search(rb'\b(?:400|401|403|404|409|422|429|5[0-9][0-9])\b',result.stderr)
            raise ValueError('ASC refused '+path.split('/')[2]+' '+(code[0].decode() if code else 'exit '+str(result.returncode)))
        doc=json.loads(result.stdout)
        check('data' in doc and not doc.get('errors') and not (doc.get('links') or {}).get('next'),'partial or invalid Apple result')
        return doc

    def all(self,path):
        rows=self.call('GET',path)['data']
        check(isinstance(rows,list),'expected Apple collection')
        return rows

def inspect(c,p):
    app='/v1/apps/'+p['app']
    version='/v1/appStoreVersions/'+p['versionId']
    def one(route):
        return c.call('GET',route)['data']
    check(one(app)['attributes']['bundleId']==p['bundle'],'bundle mismatch')
    v=one(version)
    a=v['attributes']
    check(a['versionString']==p['version'] and a['platform']=='IOS' and a['releaseType']=='MANUAL','version or Manual mismatch')
    b=one(version+'/build')
    check(b['id']==p['buildId'] and b['attributes']['version']==p['build'] and b['attributes']['processingState']=='VALID','build mismatch')
    print('ASC read verified',p['bundle'],a['versionString'],p['build'],'VALID',a['releaseType'],a.get('appVersionState'),flush=True)
    sub=one('/v1/subscriptions/'+p['subscription'])['attributes']
    check(sub['productId']==p['sku'] and sub['subscriptionPeriod']=='ONE_MONTH','product mismatch')
    print('Subscription',sub['subscriptionPeriod'],sub['state'],flush=True)
    expected={'es-MX/APP_IPHONE_67': 'e633912d8cae5947c23643b5b4bb6e5a7edc0290c7cc403c886122059ba5b612', 'en-US/APP_IPHONE_67': 'cb8a56c3732d3fbea0442300f3a25b5ae176909ff6ba83f03b3a78879457766d', 'es-MX/APP_IPAD_PRO_3GEN_129': '7b21a2658acd053dac46478aa0f4b42dd8b050c322c0a48614578d7b45f00112', 'en-US/APP_IPAD_PRO_3GEN_129': 'bd32be411997cbed81c3c060d075ff6f4571177d7e9feaa8ef1200bf2867d741'}
    actual={}
    for loc in c.all(version+'/appStoreVersionLocalizations'):
        for group in c.all('/v1/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets'):
            rows=c.all('/v1/appScreenshotSets/'+group['id']+'/appScreenshots')
            if not rows:continue
            key=loc['attributes']['locale']+'/'+group['attributes']['screenshotDisplayType']
            check(key not in actual,'duplicate display target')
            attrs=[r['attributes'] for r in rows]
            ready=all(i['assetDeliveryState']['state']=='COMPLETE' and not i['assetDeliveryState'].get('errors') for i in attrs)
            pairs=[[i.get('sourceFileChecksum') or '',i['fileSize']] for i in attrs]
            actual[key]=hashlib.sha256(json.dumps(pairs,separators=(',',':')).encode()).hexdigest() if ready else None
            print('Screenshot set',key,len(rows),'complete',ready,'approved order',ready and actual[key]==expected.get(key))
    print('Exact gallery',actual==expected)
    check(actual==expected,"gallery not verified")
    matches=[]
    for rev in c.all(app+'/reviewSubmissions'):
        if rev['attributes'].get('platform')!='IOS':continue
        rows=c.all('/v1/reviewSubmissions/'+rev['id']+'/items?include=appStoreVersion')
        for item in rows:
            if item['attributes'].get('state')=='REMOVED':continue
            link=(item.get('relationships') or {}).get('appStoreVersion',{}).get('data')
            if link and link['id']==p['versionId']:
                matches.append(dict(reviewId=rev['id'],state=rev['attributes']['state'],
                    submittedDate=rev['attributes'].get('submittedDate'),itemState=item['attributes'].get('state'),
                    build=b['id'],version=v['id'],release=a['releaseType']))
    print('Matching reviews',json.dumps(matches))

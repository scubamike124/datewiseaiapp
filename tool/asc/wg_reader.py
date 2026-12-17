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
    for info in c.all(app+'/appInfos'):
        if info['attributes'].get('state')=='PREPARE_FOR_SUBMISSION':
            age=one('/v1/appInfos/'+info['id']+'/ageRatingDeclaration')['attributes']
            print('Draft rating',json.dumps({k:age.get(k) for k in ('datingAndRelationships','sharedLocation','ageAssurance','ageRatingOverrideV2')}),flush=True)
    for loc in c.all(version+'/appStoreVersionLocalizations'):
        attrs=loc['attributes']
        print('Locale',attrs['locale'],'missing', [k for k in ('description','keywords','supportUrl','whatsNew') if not attrs.get(k)],flush=True)
        for group in c.all('/v1/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets'):
            rows=c.all('/v1/appScreenshotSets/'+group['id']+'/appScreenshots')
            sig=[[i['id'],i['attributes'].get('sourceFileChecksum') or '',i['attributes']['fileSize']] for i in rows]
            print('Images',attrs['locale'],group['attributes']['screenshotDisplayType'],len(rows),
                  sum(i['attributes']['assetDeliveryState']['state']=='COMPLETE' for i in rows),
                  hashlib.sha256(json.dumps(sig,separators=(',',':')).encode()).hexdigest(),flush=True)
    matches=[]
    for rev in c.all(app+'/reviewSubmissions'):
        for item in c.all('/v1/reviewSubmissions/'+rev['id']+'/items?include=appStoreVersion'):
            if item['attributes'].get('state')=='REMOVED':continue
            link=item['relationships']['appStoreVersion']['data']
            if link and link['id']==p['versionId']:
                matches.append((rev['id'],rev['attributes']['state'],rev['attributes'].get('submittedDate')))
    print('Review records matching candidate',matches,flush=True)

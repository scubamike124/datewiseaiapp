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
import hashlib,json,re,sys,subprocess,tempfile
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request,build_opener,HTTPRedirectHandler
from urllib.error import HTTPError
from datetime import datetime,timezone
root=Path(os.environ['RUNNER_TEMP'])/'verified-media'
def require(condition,message):
    if not condition:raise SystemExit(message)
def valid():
    require(datetime.now(timezone.utc)<datetime.fromisoformat('2026-12-18T01:58:24+00:00'),'Observation expired')
def pin(file,expected):
    require(hashlib.sha256((root/file).read_bytes()).hexdigest()==expected,'Pinned input mismatch')
pin('wg_images.py','741500cf7513aa108e2f08e3a6cf79a9f0e762bc0834abcc084475e743709332')
pin('manifest.json','05ef19467e7e8967762e75312775d8a6cc49232bb4b37b3760ca4ba6144dcd64')
sys.path.insert(0,str(root))
import wg_images as I
manifest=json.loads((root/'manifest.json').read_bytes())
require(I.package_hash(manifest['items'])==manifest['packageHash']=='c2de8e65a94832c416011893f0404f18c93f8fb7cce02ac8342fa95f9fdad9b6' and manifest['build']==p['build'],'Gallery mismatch')
files=I.approved_files(manifest,root)
require(len(files)==len(manifest['items'])==12,'Incomplete approval')
codes={'en':'en-US','es':'es-MX'}
want={}
for f in files:
    key=(codes[f.item['locale']],f.item['displayType'])
    want.setdefault(key,[]).append((hashlib.md5(f.data).hexdigest(),len(f.data)))
legacy=('en-US','APP_IPHONE_65')
oldhash='a44b26a02cdb3118ee151f3ebf1a8e33b161af2ff29decd2362fb3d041ed39a2'
def identity():
    valid()
    base='/v1/appStoreVersions/'+p['versionId']
    v=c.call('GET',base)['data']['attributes']
    require(v['versionString']=='2.0.1' and v['appVersionState']=='PREPARE_FOR_SUBMISSION' and v['releaseType']=='MANUAL' and v['platform']=='IOS','Draft changed')
    b=c.call('GET',base+'/build')['data']
    require(b['id']==p['buildId'] and b['attributes']['version']=='55411' and b['attributes']['processingState']=='VALID','Build changed')
    rows=c.all(base+'/appStoreVersionLocalizations')
    loc={l['attributes']['locale']:l['id'] for l in rows}
    require(len(loc)==len(rows)==2 and set(loc)==set(codes.values()),'Localizations changed')
    return loc
def inventory():
    require(identity()==locs,'Draft localization changed')
    seen=set()
    old=None
    ready={}
    for lang,lid in locs.items():
        for g in c.all('/v1/appStoreVersionLocalizations/'+lid+'/appScreenshotSets'):
            key=lang,g['attributes']['screenshotDisplayType']
            require(key not in seen,'Duplicate display')
            seen.add(key)
            rows=c.all('/v1/appScreenshotSets/'+g['id']+'/appScreenshots')
            if not rows:continue
            seq=[[r['id'],r['attributes'].get('sourceFileChecksum') or '',r['attributes']['fileSize']] for r in rows]
            states=[r['attributes']['assetDeliveryState'] for r in rows]
            if key==legacy:
                require(len(rows)==5 and all(x['state']=='COMPLETE' for x in states) and hashlib.sha256(json.dumps(seq,separators=(',',':')).encode()).hexdigest()==oldhash,'Legacy set changed')
                old=g['id']
                continue
            require(key in want and [(h,n) for _,h,n in seq]==want[key][:len(rows)],'Unexpected image, order or incomplete reservation')
            require(all(x['state'] in ('COMPLETE','UPLOAD_COMPLETE') and not x.get('errors') for x in states),'Delivery errors')
            ready[key]=sum(x['state']=='COMPLETE' for x in states)
            print('Confirmed',key,ready[key],flush=True)
    return old,ready
def mutate(method,path,body=None):
    valid()
    require(re.fullmatch('/v1/appScreenshot(?:Sets|s)(?:/[a-zA-Z0-9_-]+)?',path),'Non-media route')
    # Reuse the existing authorized DateWise Apple write client in process.
    # Neither credentials nor its JWT enter ASC or the pre-signed PUT.
    from api_signing import call
    require((method=='POST' and path in ('/v1/appScreenshots','/v1/appScreenshotSets')) or
            (method=='PATCH' and path.startswith('/v1/appScreenshots/')) or
            (method=='DELETE' and path.startswith('/v1/appScreenshotSets/') and body is None),'Refused operation')
    status,doc=call(method,path,body=body)
    print('Apple',method,path.split('/')[2],status,flush=True)
    if status not in {'POST':(201,), 'DELETE':(204,), 'PATCH':(200,204)}[method]:
        for err in doc.get('errors',[])[:2]:
            code=str(err.get('code',''))
            if re.fullmatch(r'[A-Za-z_.0-9-]{1,85}',code):print('Apple code',code)
        raise SystemExit('Mutation unconfirmed. Inspect inventory before any further action.')
    return doc
class Media:
    def __init__(self):
        self.sets=set()
        self.pending={}
    def all(self,path):
        rows=c.all(path.removesuffix('?limit=50'))
        if '/appStoreVersionLocalizations/' in path:
            self.sets.update(s['id'] for s in rows if s['attributes']['screenshotDisplayType'] in {k[1] for k in want})
        return rows
    def call(self,method,path,body,ok=None):
        d=body['data']
        if method=='POST' and path=='/v1/appScreenshotSets':
            require(d['relationships']['appStoreVersionLocalization']['data']['id'] in locs.values() and d['attributes']['screenshotDisplayType'] in {k[1] for k in want},'Wrong set')
            result=mutate(method,path,body)
            self.sets.add(result['data']['id'])
            print('Apple accepted screenshot set',flush=True)
            return result
        if method=='POST' and path=='/v1/appScreenshots':
            require(d['relationships']['appScreenshotSet']['data']['id'] in self.sets,'Unverified target')
            match=[f for f in files if f.item['file']==d['attributes']['fileName'] and len(f.data)==d['attributes']['fileSize']]
            require(len(match)==1,'Wrong reservation')
            result=mutate(method,path,body)
            self.pending[result['data']['id']]=hashlib.md5(match[0].data).hexdigest()
            return result
        require(method=='PATCH' and path=='/v1/appScreenshots/'+d['id'] and self.pending.pop(d['id'])==d['attributes']['sourceFileChecksum'] and d['attributes']['uploaded'] is True,'Wrong commit')
        return mutate(method,path,body)
class Block(HTTPRedirectHandler):
    def redirect_request(self,*a,**kw):return None
def put(url,headers,data):
    u=urlsplit(url)
    require(u.scheme=='https' and u.netloc==u.hostname and u.hostname.endswith('.apple.com') and not u.fragment and data,'Rejected upload destination')
    require(not {x.lower() for x in headers}.intersection({'authorization','cookie','proxy-authorization','host','transfer-encoding'}),'Rejected header')
    try:
        with build_opener(Block()).open(Request(url,method='PUT',headers=headers,data=data),timeout=75) as res:
            require(res.status in (200,201,204),'Upload refused')
    except HTTPError as e:raise SystemExit('Apple transfer HTTP '+str(e.code)) from None
    except Exception:raise SystemExit('Transfer uncertain') from None
def main():
    global locs
    locs=identity()
    inspect(c,p)
    old,ready=inventory()
    client=Media()
    for f in files:
        result=I.upload_app_store(client,put,{key:locs[value] for key,value in codes.items()},[f])
        require(len(result)==1 and result[0][1] in ('DONE','APPLIED'),'Upload blocked')
        print(f.item['file'],result[0][1],flush=True)
    expected={k:len(v) for k,v in want.items()}
    for delay in (0,5,10,20,40):
        time.sleep(delay)
        current,ready=inventory()
        require(current==old,'Concurrent legacy edit')
        if ready==expected:break
    require(ready==expected,'Await Apple processing')
    if old:
        require(inventory()==(old,expected),'Inventory changed')
        mutate('DELETE','/v1/appScreenshotSets/'+old)
        print('Removed only pinned obsolete set')
    require(inventory()==(None,expected),'Final inventory mismatch')
    inspect(c,p)
    print('Verified complete ordered gallery on Manual draft')
if __name__=='__main__':main()

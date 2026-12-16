"""Read scoped Apple facts without exposing screenshots, URLs, contacts or credentials."""
import json
import hashlib
from api_signing import call

def read(path,**params):
    code,doc=call('GET',path,params=params)
    if code!=200 or (doc.get('links') or {}).get('next'):
        raise SystemExit('Inventory incomplete HTTP '+str(code))
    return doc['data']

def check(ok):
    if not ok:
        raise SystemExit('Draft identity or release state mismatch')

app='/v1/apps/6780110141'
version='/v1/appStoreVersions/e3987f1b-f61e-41d9-a8b1-74b0685d84cc'
attr=read(app)['attributes']
check(attr['bundleId']=='com.datewise.datewiseAi')
check([row['id'] for row in read(app+'/appStoreVersions',**{'filter[platform]':'IOS','filter[versionString]':'2.0.1'})]==[version.rsplit('/',1)[1]])
v=read(version)['attributes']
check((v['platform'],v['versionString'],v['releaseType'],v['appVersionState'])==('IOS','2.0.1','MANUAL','PREPARE_FOR_SUBMISSION'))
b=read(version+'/build')
check(b['id']=='0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad' and b['attributes']['version']=='55411')
print('Distribution',dict(copyrightPresent=bool(v.get('copyright')),idfa=v.get('usesIdfa'),
      rights=attr.get('contentRightsDeclaration'),kids=attr.get('isOrEverWasMadeForKids'),
      exempt=b['attributes'].get('usesNonExemptEncryption') is False))
for loc in read(version+'/appStoreVersionLocalizations',limit='50'):
    lang=loc['attributes']['locale']
    check(lang in ('en-US','es-MX'))
    meta=loc['attributes']
    print('Metadata',lang,{k:bool(meta.get(k)) for k in ('description','keywords','supportUrl','whatsNew')},
          'subscription disclosure', '19.99' in meta['description'] or '19,99' in meta['description'])
    for group in read('/v1/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets',limit='50'):
        dtype=group['attributes']['screenshotDisplayType']
        rows=read('/v1/appScreenshotSets/'+group['id']+'/appScreenshots',limit='50')
        fingerprint=[]
        for row in rows:
            a=row['attributes']
            image=a.get('imageAsset') or {}
            digest=a.get('sourceFileChecksum') or ''
            fingerprint.append([row['id'],digest,a['fileSize']])
            print('Existing asset',lang,dtype,image.get('width'),image.get('height'),a['fileSize'],
                  a['assetDeliveryState']['state'],hashlib.sha256(digest.encode()).hexdigest() if digest else 'NO_CHECKSUM')
        print('Inventory SHA256',lang,dtype,hashlib.sha256(json.dumps(fingerprint,separators=(',',':')).encode()).hexdigest())
for info in read(app+'/appInfos'):
    attrs=info['attributes']
    if 'PREPARE_FOR_SUBMISSION' not in [attrs.get('state'),attrs.get('appStoreState')]:continue
    root='/v1/appInfos/'+info['id']
    rating=read(root+'/ageRatingDeclaration')['attributes']
    print('Rating',attrs.get('appStoreAgeRating'),{k:rating.get(k) for k in
          ('ageRatingOverrideV2','datingAndRelationships','messagingAndChat','ageAssurance','sharedLocation','advertising','unrestrictedWebAccess')})
    for row in read(root+'/appInfoLocalizations',limit='50'):
        a=row['attributes']
        print('App info fields',a['locale'],{k:bool(a.get(k)) for k in ('name','subtitle','privacyPolicyUrl')})
    print('Primary category set',bool(read(root+'/relationships/primaryCategory')))
print('Availability configured',bool(read(app+'/appAvailabilityV2')))

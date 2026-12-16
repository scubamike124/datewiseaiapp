"""Exercise the provisioned DateWise key with one narrowly scoped Apple GET per JWT."""
import json,os,re,time,urllib.parse,urllib.request,urllib.error
import jwt
from api_signing import API,OPENER
APP='6780110141'
VERSION='e3987f1b-f61e-41d9-a8b1-74b0685d84cc'
BUILD='0d4e4eb0-ec69-4702-87bc-fbb99a82e6ad'
SUB='6838585314'

def require(ok,msg):
    if not ok: raise SystemExit(msg)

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

def main():
    app='/v1/apps/'+APP
    require(get(app)['data']['attributes']['bundleId']=='com.datewise.datewiseAi','Wrong app')
    print('Scoped two-minute Apple GET credential accepted for DateWise')
    versions=get(app+'/appStoreVersions',**{'filter[platform]':'IOS','filter[versionString]':'2.0.1'})['data']
    require(len(versions)==1 and versions[0]['id']==VERSION,'Wrong version')
    v=versions[0]['attributes']
    print('Version 2.0.1',v.get('appVersionState'),v['releaseType'])
    require(v['releaseType']=='MANUAL','Wrong release mode')
    b=get('/v1/appStoreVersions/'+VERSION+'/build')['data']
    require(b['id']==BUILD and b['attributes']['version']=='55411','Wrong build')
    print('Attached 55411',b['attributes']['processingState'])
    sub='/v1/subscriptions/'+SUB
    a=get(sub)['data']['attributes']
    require(a['productId']=='datewise_premium_monthly' and a['subscriptionPeriod']=='ONE_MONTH','Wrong subscription')
    prices=get(sub+'/prices',**{'filter[territory]':'USA','include':'subscriptionPricePoint','limit':25})
    pts=[i for i in prices.get('included',[]) if i['type']=='subscriptionPricePoints']
    require(len(pts)==len(prices['data'])==1 and prices['data'][0]['relationships']['subscriptionPricePoint']['data']['id']==pts[0]['id']
            and pts[0]['attributes']['customerPrice']=='19.99','US monthly price relationship not confirmed')
    print('Monthly USA 19.99 direct price relationship confirmed',a['state'])
    sa=get(sub+'/subscriptionAvailability')['data']['id']
    subs={i['id'] for i in get('/v1/subscriptionAvailabilities/'+sa+'/availableTerritories',limit=200)['data']}
    aa=get(app+'/appAvailabilityV2')['data']['id']
    ts=get('/v2/appAvailabilities/'+aa+'/territoryAvailabilities',include='territory',limit=200)['data']
    available={i['relationships']['territory']['data']['id'] for i in ts if i['attributes']['available']}
    print('App territories',len(available),'Subscription territories',len(subs),'Uncovered',sorted(available-subs))
    print('US coverage','USA' in available & subs)
    for info in get(app+'/appInfos')['data']:
        if info['attributes'].get('state')!='PREPARE_FOR_SUBMISSION':continue
        root='/v1/appInfos/'+info['id']
        r=get(root+'/ageRatingDeclaration')['data']['attributes']
        print('Draft rating declarations',{k:r.get(k) for k in ('datingAndRelationships','sharedLocation','ageAssurance','ageRatingOverrideV2','matureOrSuggestiveThemes')})
        rows=get(root+'/territoryAgeRatings',include='territory',limit=200)['data']
        print('Territory ratings',{i['relationships']['territory']['data']['id']:i['attributes']['appStoreAgeRating'] for i in rows if i['relationships']['territory']['data']['id'] in ('USA','ESP','MEX')})
    reviews=get('/v1/reviewSubmissions',**{'filter[app]':APP,'filter[platform]':'IOS','limit':50})['data']
    matches=[]
    for rev in reviews:
        rows=get('/v1/reviewSubmissions/'+rev['id']+'/items',include='appStoreVersion,subscriptionVersion,subscriptionGroupVersion',limit=50)['data']
        if any((((item.get('relationships') or {}).get('appStoreVersion') or {}).get('data') or {}).get('id')==VERSION for item in rows):
            matches.append((rev['id'],rev['attributes']['state'],rev['attributes'].get('submittedDate')))
    print('Matching Apple review records for 2.0.1',matches)
if __name__=='__main__':main()

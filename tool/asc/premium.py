"""DateWise draft Premium coverage only. No build, release, or app availability writes."""
import hashlib,json,os,re
from scoped_access import APP,BUILD,SUB,VERSION,get,require

app='/v1/apps/'+APP
sub='/v1/subscriptions/'+SUB
def link(row,key):
    return row['relationships'][key]['data']['id']
def fingerprint(data):
    return hashlib.sha256(json.dumps(data,sort_keys=True,separators=(',',':')).encode()).hexdigest()
def guard():
    versions=get(app+'/appStoreVersions',**{'filter[platform]':'IOS','filter[versionString]':'2.0.1'})['data']
    require(len(versions)==1 and versions[0]['id']==VERSION and versions[0]['attributes']['releaseType']=='MANUAL'
            and versions[0]['attributes']['appVersionState']=='PREPARE_FOR_SUBMISSION','Unexpected version')
    b=get('/v1/appStoreVersions/'+VERSION+'/build')['data']
    require(b['id']==BUILD and b['attributes']['version']=='55411' and b['attributes']['processingState']=='VALID','Unexpected build')
    groups=get(app+'/subscriptionGroups',limit=50)['data']
    require('22611877' in [r['id'] for r in groups],'Wrong group')
    rows=get('/v1/subscriptionGroups/22611877/subscriptions',limit=50)['data']
    require([r['id'] for r in rows if r['attributes']['productId']=='datewise_premium_monthly' and
             r['attributes']['subscriptionPeriod']=='ONE_MONTH' and r['attributes']['state']=='READY_TO_SUBMIT']==[SUB],'Wrong SKU or subscription is live')
def markets():
    aa=get(app+'/appAvailabilityV2')['data']['id']
    ts=get('/v2/appAvailabilities/'+aa+'/territoryAvailabilities',include='territory',limit=200)['data']
    active=sorted(link(r,'territory') for r in ts if r['attributes']['available'])
    require(len(active)==len(set(active))==175 and 'USA' in active,'App markets changed')
    plans=get(sub+'/planAvailabilities')['data']
    print('Plan types',[r['attributes']['planType'] for r in plans])
    matches=[r for r in plans if r['attributes']['planType']=='UPFRONT']
    require(len(plans)==len(matches)==1,'Ambiguous monthly plan')
    plan=matches[0]
    current=sorted(i['id'] for i in get('/v1/subscriptionPlanAvailabilities/'+plan['id']+'/availableTerritories',limit=200)['data'])
    require(set(current)<=set(active) and 'USA' in current,'Unexpected subscription markets')
    old=get(sub+'/subscriptionAvailability')['data']
    legacy=sorted(i['id'] for i in get('/v1/subscriptionAvailabilities/'+old['id']+'/availableTerritories',limit=200)['data'])
    require(legacy==current,'Legacy and plan availability disagree')
    new=plan['attributes']['availableInNewTerritories']
    print('App',len(active),fingerprint(active),'monthly',len(current),fingerprint(current),'future',new)
    if len(current)<10:print('Existing monthly territories',current)
    return active,current,new
def prices(active):
    prices=get(sub+'/prices',include='territory,subscriptionPricePoint',limit=200)
    points={i['id']:i['attributes']['customerPrice'] for i in prices['included'] if i['type']=='subscriptionPricePoints'}
    by={}
    for r in prices['data']:
        t=link(r,'territory')
        require(t not in by and r['attributes'].get('planType') in (None,'UPFRONT'),'Unexpected price schedule')
        by[t]=link(r,'subscriptionPricePoint')
    require(points[by['USA']]=='19.99','US price changed')
    print('USD 19.99 verified, scheduled territories',len(by))
    equal=get('/v1/subscriptionPricePoints/'+by['USA']+'/equalizations',include='territory',limit=200)['data']
    eq={link(r,'territory'):r['id'] for r in equal}
    require(len(eq)==len(equal),'Ambiguous equivalents')
    eq['USA']=by['USA']
    missing=sorted(set(active)-by.keys())
    changed=sorted(t for t in by if t in active and by[t]!=eq.get(t))
    print('Apple equivalents',len(eq),'unpriced',len(missing),'different',len(changed),'without equivalent',len(set(active)-eq.keys()))
    print('Price map',fingerprint(by),'equivalent map',fingerprint(eq))
    amounts={link(r,'territory'):r['attributes']['customerPrice'] for r in equal}
    amounts['USA']='19.99'
    print('Point differences (storefront, scheduled, equivalent)',[(t,points[by[t]],amounts.get(t)) for t in changed])
    print('Current equivalent amount digest',fingerprint(amounts))
    return by,eq,amounts
# Protected against targeting any other version, bundle, SKU, territory list or price tier.
ACTIVE_HASH='da32fe44ef49e48bf497146474e6cd80b96191e2d94b99b9aec2bd1633fe56d2'
EQ_HASH='e6d163340a66eb68cd86e92fc47ea6ea66069fde9be1a881639578b863e7a8bc'
AMOUNT_HASH='ebc7e0fe1957737e6e06505bcc6d206938561d4bb3e05d33ba7a5ead42958731'
ORIGINAL=['CAN','ESP','MEX','USA']
NEW_EQ={'COL','EGY','RWA','TUR'}
def pin(active,current,new,by,eq,amounts):
    require(fingerprint(active)==ACTIVE_HASH and current in (ORIGINAL,active) and new is False,'Market boundary changed')
    require(fingerprint(eq)==EQ_HASH and fingerprint(amounts)==AMOUNT_HASH and amounts['USA']=='19.99',
            'Apple equivalence table changed')
    require(set(by)==set(eq)==set(active),'Price coverage incomplete')
    diff={k for k in active if by[k]!=eq[k]}
    require(diff<=NEW_EQ and not diff.intersection(current),'Refusing any change to an available price')
    return sorted(diff)

def post(resource,attributes,relationships):
    import time,urllib.request,urllib.error,jwt
    from api_signing import API,OPENER
    require(resource in ('subscriptionPrices','subscriptionPlanAvailabilities'),'Out of scope')
    require(os.environ.get('GITHUB_REPOSITORY')=='scubamike124/datewiseaiapp' and
            os.environ.get('GITHUB_REF')=='refs/heads/codex/datewise-55411-premium' and
            os.environ.get('GITHUB_EVENT_NAME')=='workflow_dispatch' and os.environ.get('GITHUB_RUN_ATTEMPT')=='1' and
            os.environ.get('PREPARE_DRAFT')=='true' and os.environ.get('BUILD')=='55411','Unauthorized execution context')
    guard()
    path='/v1/'+resource
    now=int(time.time())
    token=jwt.encode(dict(iss=os.environ['ASC_ISSUER_ID'].strip(),iat=now,exp=now+90,
        aud='appstoreconnect-v1',scope=['POST '+path]),os.environ['ASC_KEY_P8'].replace('\\n','\n'),
        algorithm='ES256',headers=dict(kid=os.environ['ASC_KEY_ID'].strip(),typ='JWT'))
    body=dict(data=dict(type=resource,attributes=attributes,relationships=relationships))
    req=urllib.request.Request(API+path,headers={'Authorization':'Bearer '+token,'Content-Type':'application/json'},
        data=json.dumps(body).encode(),method='POST')
    try:
        with OPENER.open(req,timeout=30) as r:
            require(r.status==201 and json.load(r)['data']['type']==resource,'Unexpected Apple response')
            print('Accepted by Apple',resource,r.status)
    except urllib.error.HTTPError as e:
        try:
            errors=json.load(e).get('errors',[])
            print('Apple error codes',[str(x.get('code',''))[:80] for x in errors[:4]])
            print('Apple details',[str(x.get('detail',''))[:180] for x in errors[:2]])
        except Exception:pass
        raise SystemExit('Apple refused '+resource+' HTTP '+str(e.code)) from None
    except Exception:raise SystemExit('Unknown result, read back before any retry') from None

def relation(kind,identifier):
    return dict(data=dict(type=kind,id=identifier))

def apply():
    import time
    guard()
    active,current,new=markets()
    by,eq,amounts=prices(active)
    diff=pin(active,current,new,by,eq,amounts)
    if os.environ.get('PREPARE_DRAFT')=='true' and current!=active:
        for t in diff:
            require(markets()==(active,ORIGINAL,False),'Market state changed')
            print('Align inactive territory only',t,amounts[t])
            post('subscriptionPrices',dict(planType='UPFRONT'),dict(subscription=relation('subscriptions',SUB),
                territory=relation('territories',t),subscriptionPricePoint=relation('subscriptionPricePoints',eq[t])))
        for delay in (0,4,12,24):
            time.sleep(delay)
            if not pin(active,current,new,*prices(active)):break
        else:raise SystemExit('Waiting for price confirmation')
        require(markets()==(active,ORIGINAL,False),'Coverage changed before update')
        post('subscriptionPlanAvailabilities',dict(availableInNewTerritories=False,planType='UPFRONT'),
             dict(subscription=relation('subscriptions',SUB),availableTerritories=dict(data=[
                 dict(type='territories',id=t) for t in active])))
    for delay in (0,4,12,24):
        time.sleep(delay)
        if markets()==(active,active,False):break
    else:raise SystemExit('Coverage not confirmed')
    guard()
    require(not pin(active,active,False,*prices(active)),'Price mismatch')
    print('Verified DateWise Premium: unchanged app list, all 175 territories, USD 19.99 and Apple equivalents, Manual, 55411')

if __name__=='__main__':apply()

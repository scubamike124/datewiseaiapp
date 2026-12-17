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
    require(available==subs and len(subs)==175 and 'USA' in subs,'Storefront policy mismatch')
    schedule=get(sub+'/prices',include='territory,subscriptionPricePoint',limit=200)
    amounts={p['id']:p['attributes']['customerPrice'] for p in schedule['included'] if p['type']=='subscriptionPricePoints'}
    by_market={}
    from datetime import datetime,timezone
    from decimal import Decimal
    today=datetime.now(timezone.utc).date().isoformat()
    for row in schedule['data']:
        rel=row['relationships']
        market=rel['territory']['data']['id']
        if market not in subs:continue
        attrs=row['attributes']
        require(not attrs.get('startDate') or attrs['startDate']<=today,'Future schedule needs review')
        require(not attrs.get('preserved') and market not in by_market,'Preserved or duplicate schedule')
        price_id=rel['subscriptionPricePoint']['data']['id']
        require(price_id in amounts and Decimal(amounts[price_id])>0,'Missing price')
        by_market[market]=Decimal(amounts[price_id])
    print('Active storefronts with direct positive monthly price',len(by_market))
    require(set(by_market)==subs and by_market['USA']==Decimal('19.99'),'Price coverage mismatch')
    base=pts[0]['id']
    eq=get('/v1/subscriptionPricePoints/'+base+'/equalizations',include='territory',limit=200)
    reference={'USA':Decimal('19.99')}
    for point in eq['data']:
        market=point['relationships']['territory']['data']['id']
        if market not in subs:continue
        amount=Decimal(point['attributes']['customerPrice'])
        require(market not in reference or amount==reference[market],'Conflicting equalization')
        reference[market]=amount
    unmatched=sorted(m for m in subs if reference.get(m)!=by_market[m])
    print('Regions missing Apple comparison',sorted(subs-set(reference)))
    print('Regions differing from current Apple equalizations',sorted(set(unmatched)&set(reference)))
    print('Matched US base or Apple regional equivalent',len(subs)-len(unmatched),'of',len(subs))
    require(not unmatched,'Price comparison needs review. No changes made.')
if __name__=='__main__':main()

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
from urllib.parse import urlsplit
from wg_reader import check
inspect(c,p)
def one(route):
    return c.call('GET',route)['data']['attributes']
v='/v1/appStoreVersions/'+p['versionId']
s='/v1/subscriptions/'+p['subscription']
g='/v1/subscriptionGroups/22611877'
b=one(v+'/build')
print('Distribution audience',b.get('buildAudienceType'),'non-exempt encryption',b.get('usesNonExemptEncryption'),'copyright present',bool(one(v).get('copyright')))
def review():
    d=one(v+'/appStoreReviewDetail')
    print('Review contact complete',all(d.get(k) for k in ['contactEmail','contactPhone','contactFirstName','contactLastName']),
          'notes present',bool(d.get('notes')),'demo required',d.get('demoAccountRequired'),
          'demo requirement met',not d.get('demoAccountRequired') or bool(d.get('demoAccountName') and d.get('demoAccountPassword')))
def appinfo():
    for i in c.all('/v1/apps/'+p['app']+'/appInfos'):
        if i['attributes'].get('state')!='PREPARE_FOR_SUBMISSION':continue
        root='/v1/appInfos/'+i['id']
        for l in c.all(root+'/appInfoLocalizations'):
            a=l['attributes']
            loc=a['locale']
            expected={'en-US':'/privacy','es-MX':'/privacy-es'}
            print('App info',loc,'name',bool(a.get('name')),'subtitle',bool(a.get('subtitle')),
                  'policy matches',loc in expected and a.get('privacyPolicyUrl','').rstrip('/')=='https://datewise-site.pages.dev'+expected[loc])
        print('Primary category set',bool(c.call('GET',root+'/primaryCategory')['data']))
def localized():
    for loc in c.all(v+'/appStoreVersionLocalizations'):
        a=loc['attributes']
        text=' '.join(a.get(k) or '' for k in ['description','whatsNew'])
        print('Metadata',a['locale'],'support HTTPS',urlsplit(a.get('supportUrl') or '').scheme=='https',
              'monthly language',any(k in text.lower() for k in ['monthly','month','mensual','mes']),
              'stale price',any(k in text for k in ['$9.99','$9,99']),'links',text.count('https://'))
def versions(path,expected):
    print('Review version',path.split('/')[2],[(r['id']==expected,r['attributes'].get('state')) for r in c.all(path+'/versions')])
def localized_product(path):
    for row in c.all(path):
        a=row['attributes']
        print(path.split('/')[-1],a.get('locale'),a.get('state'),'name present',bool(a.get('name')))
def screenshot():
    print('Premium review screenshot',one(s+'/appStoreReviewScreenshot')['assetDeliveryState']['state'])
failed=[]
for name,fn in [('contact',review),('app info',appinfo),('metadata',localized),('premium asset',screenshot),
                ('premium',lambda:localized_product(s+'/subscriptionLocalizations')),
                ('group',lambda:localized_product(g+'/subscriptionGroupLocalizations')),
                ('product version',lambda:versions(s,'337b7129-49ab-4051-bdd6-663f04adee6f')),
                ('group version',lambda:versions(g,'249ff76f-bc67-44f4-9eb5-044b4c9408e1'))]:
    try:fn()
    except Exception as exc:
        print('Unverified',name,type(exc).__name__)
        failed.append(name)
check(not failed,'Incomplete readiness reads')

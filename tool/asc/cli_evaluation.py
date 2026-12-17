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
inspect(c,p)

# DateWise draft only. Apple submission requires a different PATCH, never called here.
from scoped_access import get,require
from api_signing import call,codes
expected={'appStoreVersion':p['versionId'],'subscriptionGroupVersion':'249ff76f-bc67-44f4-9eb5-044b4c9408e1','subscriptionVersion':'337b7129-49ab-4051-bdd6-663f04adee6f'}
def guard():
    v='/v1/appStoreVersions/'+p['versionId']
    a=get(v)['data']['attributes']
    require(a['releaseType']=='MANUAL' and a['platform']=='IOS' and a['versionString']=='2.0.1' and a['appVersionState'] in ('PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW'),'Unexpected version state')
    b=get(v+'/build')['data']
    require(b['id']==p['buildId'] and b['attributes']['processingState']=='VALID' and b['attributes']['version']=='55411','Wrong build')
    return a['appVersionState']
def draft():
    rows=get('/v1/reviewSubmissions',**{'filter[app]':p['app'],'filter[platform]':'IOS','limit':50})['data']
    active=[r for r in rows if r['attributes']['state']!='COMPLETE']
    if not active:return None,{}
    require(len(active)==1 and active[0]['attributes']['state']=='READY_FOR_REVIEW' and not active[0]['attributes'].get('submittedDate'),'Active review or multiple drafts')
    rid=active[0]['id']
    items=get('/v1/reviewSubmissions/'+rid+'/items',include=','.join(expected),limit=50)['data']
    found={}
    for item in items:
        require(item['attributes']['state']=='READY_FOR_REVIEW','Unexpected item state')
        rel=item['relationships']
        pairs=[(key,rel[key]['data']['id']) for key in expected if (rel.get(key) or {}).get('data')]
        require(len(pairs)==1 and pairs[0][0] not in found and expected[pairs[0][0]]==pairs[0][1],'Unrelated item')
        found.update(pairs)
    return rid,found
def post(kind,attrs):
    require(kind in ('reviewSubmissions','reviewSubmissionItems') and 'submitted' not in attrs.get('attributes',{}),'Draft only')
    guard()
    status,doc=call('POST','/v1/'+kind,body={'data':{'type':kind,**attrs}})
    print('Apple draft',kind,status,codes(doc),flush=True)
    if status!=201:
        for err in doc.get('errors',[])[:3]:
            import re
            detail=err.get('detail','')
            if re.fullmatch(r"[a-zA-Z0-9 .,:'()_-]{1,220}",detail):print(detail)
        raise SystemExit('No blind retry')
    return doc['data']
if os.environ.get('PREPARE_DRAFT')=='true':
    for path,kind in [('/v1/subscriptionGroups/22611877','subscriptionGroupVersion'),('/v1/subscriptions/6838585314','subscriptionVersion')]:
        rows=get(path+'/versions',limit=50)['data']
        require([r['id'] for r in rows if r['attributes']['state'] in ('PREPARE_FOR_SUBMISSION','READY_FOR_REVIEW')]==[expected[kind]],'Subscription version mismatch')
    rid,found=draft()
    if not rid:
        require(guard()=='PREPARE_FOR_SUBMISSION','Draft missing')
        row=post('reviewSubmissions',dict(attributes={'platform':'IOS'},relationships={'app':{'data':{'type':'apps','id':p['app']}}}))
        rid=row['id']
    for k,uid in expected.items():
        current,found=draft()
        require(current==rid,'Draft changed')
        if k in found:continue
        print('Staging',k,flush=True)
        post('reviewSubmissionItems',dict(relationships={'reviewSubmission':{'data':{'type':'reviewSubmissions','id':rid}},k:{'data':{'type':k+'s','id':uid}}}))
    require(draft()==(rid,expected),'Draft not verified')
    print('Verified unsubmitted draft',rid,guard(),list(expected),'MANUAL',flush=True)

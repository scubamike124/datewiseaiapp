"""Apply the recorded answers in c922b13 docs/appstore/metadata.md §2 to the draft only."""
from premium import guard,app,get,require
from api_signing import call
import re,os
old=dict(socialMedia=None,datingAndRelationships=None,sharedLocation=None,ageAssurance=True,matureOrSuggestiveThemes='INFREQUENT_OR_MILD')
new=dict(socialMedia=False,datingAndRelationships=True,sharedLocation=False,ageAssurance=False,matureOrSuggestiveThemes='FREQUENT_OR_INTENSE')
def inspect():
    guard()
    require(get(app)['data']['attributes']['bundleId']=='com.datewise.datewiseAi','Wrong bundle')
    drafts=[]
    other={}
    for i in get(app+'/appInfos')['data']:
        root='/v1/appInfos/'+i['id']
        rating=get(root+'/ageRatingDeclaration')['data']
        if i['attributes'].get('state')=='PREPARE_FOR_SUBMISSION':
            drafts.append((root,rating))
        else:
            other[rating['id']]=rating['attributes']
    require(len(drafts)==1,'No unique editable app info')
    root,r=drafts[0]
    require(r['type']=='ageRatingDeclarations' and re.fullmatch('[a-zA-Z0-9_=-]+',r['id']) and r['id'] not in other,'Shared declaration refused')
    a=r['attributes']
    require(a['ageRatingOverrideV2']=='EIGHTEEN_PLUS','Unexpected age override')
    current={k:a.get(k) for k in new}
    require(current in (old,new),'Unexpected answers')
    print('Draft-only rating; other declarations',len(other),'18+ override. Answers',current)
    return root,r['id'],current,other
root,uid,before,other=inspect()
if before==old and os.getenv('PREPARE_DRAFT')=='true':
    code,response=call('PATCH','/v1/ageRatingDeclarations/'+uid,body={'data':dict(type='ageRatingDeclarations',id=uid,attributes=new)})
    print('Draft rating PATCH',code)
    if code!=200:
        for e in response.get('errors',[]):print(e.get('code'),(e.get('source') or {}).get('pointer'))
        raise SystemExit('Apple refused the five-field draft correction')
    require(inspect()==(root,uid,new,other),'Readback mismatch')
rows=get(root+'/territoryAgeRatings',include='territory',limit=200)['data']
print('Territorial ratings',{i['relationships']['territory']['data']['id']:i['attributes']['appStoreAgeRating'] for i in rows if i['relationships']['territory']['data']['id'] in ('USA','ESP','MEX')})

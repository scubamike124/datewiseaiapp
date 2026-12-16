"""Read-only contract checks. No screenshots, upload URLs or Apple credentials in output."""
from scoped_access import get,require,APP,VERSION,BUILD,SUB
def rows(path,**kw):
    return get(path,**kw)['data']
app='/v1/apps/'+APP
vs=rows(app+'/appStoreVersions',**{'filter[platform]':'IOS','filter[versionString]':'2.0.1','limit':2})
require(len(vs)==1 and vs[0]['id']==VERSION and vs[0]['attributes']['releaseType']=='MANUAL','Wrong draft')
root='/v1/appStoreVersions/'+VERSION
require(rows(root+'/relationships/build')['id']==BUILD,'Wrong build')
b=rows(root+'/build')['attributes']
require(b['version']=='55411' and b['processingState']=='VALID' and not b['expired'] and b['buildAudienceType']=='APP_STORE_ELIGIBLE','Build eligibility changed')
print('Scoped encoded filters and build relationship OK, Manual 55411',vs[0]['attributes']['appVersionState'])
aa=rows(app+'/appAvailabilityV2')['id']
require(len([x for x in rows('/v2/appAvailabilities/'+aa+'/territoryAvailabilities',include='territory',limit=200) if x['attributes']['available']])==175,'Availability changed')
print('Scoped v2 territory read OK')
for loc in rows(root+'/appStoreVersionLocalizations',limit=200):
    sets=rows('/v1/appStoreVersionLocalizations/'+loc['id']+'/appScreenshotSets',limit=50)
    print('Localization',loc['attributes']['locale'],'sets',len(sets))
    for s in sets:
        prefix='/v1/appScreenshotSets/'+s['id']
        assets=rows(prefix+'/appScreenshots',limit=50)
        ordered=rows(prefix+'/relationships/appScreenshots',limit=50)
        require([x['id'] for x in assets]==[x['id'] for x in ordered],'Screenshot relationship mismatch')
        print('Screenshot order verified',s['attributes']['screenshotDisplayType'],len(ordered))
for resource,uid in [('subscriptionGroups','22611877'),('subscriptions',SUB)]:
    require(len([v for v in rows('/v1/'+resource+'/'+uid+'/versions',limit=50) if v['attributes']['state']=='PREPARE_FOR_SUBMISSION'])==1,'Version mismatch')
print('Subscription and group version reads OK')
reviews=rows('/v1/reviewSubmissions',**{'filter[app]':APP,'filter[platform]':'IOS','limit':50})
matches=0
for rev in reviews:
    items=rows('/v1/reviewSubmissions/'+rev['id']+'/items',include='appStoreVersion,subscriptionGroupVersion,subscriptionVersion',limit=50)
    for item in items:
        if ((item['relationships'].get('appStoreVersion') or {}).get('data') or {}).get('id')==VERSION:
            print('Review state',rev['attributes']['state'])
            matches+=1
print('Scoped joint review item queries succeeded. Exact version matches',matches)

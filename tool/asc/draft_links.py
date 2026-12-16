"""Reconcile approved link substitutions only on an existing manual iOS draft."""
def reconcile(api, app, bundle, version, build_id, links):
    def one(rows):
        if len(rows)!=1:
            raise ValueError('ambiguous or missing draft record')
        return rows[0]
    if api('GET',f'/v1/apps/{app}')['attributes']['bundleId']!=bundle:
        raise ValueError('wrong bundle')
    candidate=one(api('GET',f'/v1/apps/{app}/appStoreVersions',{'filter[versionString]':version,'filter[platform]':'IOS'}))
    root='/v1/appStoreVersions/'+candidate['id']
    def guard():
        attrs=api('GET',root)['attributes']
        if (attrs.get('appVersionState') or attrs.get('appStoreState'))!='PREPARE_FOR_SUBMISSION' or attrs['releaseType']!='MANUAL' or api('GET',root+'/build')['id']!=build_id:
            raise ValueError('draft or build changed')
    guard()
    info=one([r for r in api('GET',f'/v1/apps/{app}/appInfos') if 'PREPARE_FOR_SUBMISSION' in (r['attributes'].get('appStoreState'),r['attributes'].get('state'))])
    changes=[]
    for parent,kind,field in [(root,'appStoreVersionLocalizations','description'),('/v1/appInfos/'+info['id'],'appInfoLocalizations','privacyPolicyUrl')]:
        rows=api('GET',parent+'/'+kind,{'limit':'50'})
        for locale,substitutions in links.items():
            row=one([r for r in rows if r['attributes']['locale']==locale])
            old=new=row['attributes'][field]
            for source,target in substitutions.items():
                if field=='privacyPolicyUrl' and source!=old and target!=old:
                    continue
                new=new.replace(source,target)
            if (field=='privacyPolicyUrl' and new!=list(substitutions.values())[-1]) or (field=='description' and not all(v in new for v in substitutions.values())):
                raise ValueError('unexpected legal URLs')
            changes.append((kind,row['id'],field,old,new,locale))
    for kind,uid,field,old,new,locale in changes:
        path='/v1/'+kind+'/'+uid
        if old!=new:
            guard()
            if api('GET',path)['attributes'][field]!=old:
                raise ValueError('concurrent changes')
            api('PATCH',path,data=dict(type=kind,id=uid,attributes={field:new}))
        if api('GET',path)['attributes'][field]!=new:
            raise ValueError('readback mismatch')
        print('Verified draft links',locale,field)
    guard()

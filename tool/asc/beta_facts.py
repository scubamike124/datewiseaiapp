"""Read-only TestFlight evidence. Never identify a tester or treat activity as owner acceptance."""
def fetch(call,build):
    root='/v1/builds/'+build['id']
    def get(suffix,params=None):
        code,payload=call('GET',root+suffix,params=params)
        if code!=200:
            return {'http':code,'codes':[e.get('code') for e in payload.get('errors',[])]}
        return {'http':code,'data':payload.get('data'),'total':payload.get('meta',{}).get('paging',{}).get('total')}
    detail=get('/buildBetaDetail')
    states=(detail.get('data') or {}).get('attributes',{})
    usage=get('/metrics/betaBuildUsages')
    points=[]
    for series in usage.get('data') or []:
        for point in series.get('dataPoints',[]):
            fields=('installCount','sessionCount','crashCount','feedbackCount','inviteCount')
            points.append({k:point.get('values',{}).get(k) for k in fields})
    diag=get('/diagnosticSignatures',{'limit':'1','fields[diagnosticSignatures]':'diagnosticType'})
    return dict(build=build['id'],nonExemptEncryption=build['attributes'].get('usesNonExemptEncryption'),
        detailStatus=detail['http'],internal=states.get('internalBuildState'),external=states.get('externalBuildState'),
        metricsStatus=usage['http'],metricsErrors=usage.get('codes'),usage=points,diagnosticStatus=diag['http'],diagnosticCount=diag.get('total'))

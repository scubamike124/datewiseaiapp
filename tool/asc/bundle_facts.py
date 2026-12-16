"""Read only Apple-processed facts. Never log raw entitlements, upload URLs or credentials."""
import base64
import re

def inspect(call,build,bundle,sha):
    def get(path,params):
        code,reply=call('GET',path,params=params)
        if code!=200:
            return {},code
        return reply,code
    root='/v1/builds/'+build
    result={}
    for include in ('buildBundles','buildUpload'):
        doc,status=get(root,{'include':include})
        result[include+'HTTP']=status
        if status!=200 or (doc.get('data') or {}).get('id')!=build:
            continue
        if include=='buildBundles':
            rows=[]
            for obj in doc.get('included',[]):
                if obj.get('type')!='buildBundles': continue
                a=obj['attributes']
                ent=a.get('entitlements') or {}
                entries=[ent]+[v for v in ent.values() if isinstance(v,dict)]
                ids=[x for x in entries if x.get('application-identifier')]
                row=dict(bundleMatch=a.get('bundleId')==bundle,kind=a.get('bundleType'),
                    arch=a.get('supportedArchitectures'),minOS=a.get('minimumOsVersion'),
                    usesLocation=a.get('usesLocationServices'),entitlementCount=len(ids))
                if ids:
                    row['appIdMatches']=all(x['application-identifier']==str(x.get('com.apple.developer.team-identifier'))+'.'+bundle for x in ids)
                    row['debugDisabled']=all(str(x.get('get-task-allow','unknown')).lower() in ('false','0') for x in ids)
                    row['betaReports']=all(str(x.get('beta-reports-active','unknown')).lower() in ('true','1') for x in ids)
                rows.append(row)
            result['bundles']=rows
        else:
            for obj in doc.get('included',[]):
                if obj.get('type')!='buildUploads':continue
                a=obj['attributes']
                result['upload']={k:a.get(k) for k in ('cfBundleVersion','cfBundleShortVersionString','platform')}
                result['uploadState']=(a.get('state') or {}).get('state') if isinstance(a.get('state'),dict) else a.get('state')
                if not re.fullmatch('[A-Za-z0-9-]+',obj['id']):continue
                files,status=get('/v1/buildUploads/'+obj['id']+'/buildUploadFiles',{'limit':'10'})
                result['filesHTTP']=status
                result['files']=[]
                for entry in files.get('data',[]):
                    attrs=entry['attributes']
                    chk=(attrs.get('sourceFileChecksums') or {}).get('file') or {}
                    match=None
                    if chk.get('algorithm') in ('SHA256','SHA_256','SHA-256'):
                        match=chk.get('hash') in (sha,sha.upper(),base64.b64encode(bytes.fromhex(sha)).decode())
                    result['files'].append(dict(asset=attrs.get('assetType'),size=attrs.get('fileSize'),
                                                algorithm=chk.get('algorithm'),sha256Match=match))
    return result

"""Read only. Verify distribution provenance and source, never claim a decrypted inspection."""
import datetime
import hashlib
import json
import os
import plistlib
import subprocess
import sys
import urllib.request
from pathlib import Path

p=json.loads(Path(__file__).with_name('review_pins.json').read_bytes())
o=p['origin']
def check(value,label):
    if not value: raise SystemExit('Verification failed: '+label)
def github(path):
    with urllib.request.urlopen('https://api.github.com/repos/'+p['repository']+'/actions/'+path,timeout=30) as r:
        return json.load(r)
def digest(b):return hashlib.sha256(b).hexdigest()
def source():
    for k,v in p['tree'].items():
        check(subprocess.check_output(['git','rev-parse','HEAD:'+k],text=True).strip()==v,'release source')
    check(digest(Path('.github/workflows/ios-build.yml').read_bytes())==o['workflowSha256'],'reviewed signing workflow')
    run=github('runs/'+str(o['id']))
    check(run['repository']['id']==run['head_repository']['id']==p['repositoryId'] and run['head_sha']==p['commit']
          and run['run_attempt']==1 and run['conclusion']=='success' and run['workflow_id']==o['workflow'],'distribution run')
    job=github('jobs/'+str(o['job']))
    check(job['run_id']==o['id'] and job['head_sha']==p['commit'] and job['run_attempt']==1
          and job['conclusion']=='success' and [s['name'] for s in job['steps'] if s['conclusion']=='success'
          and s['name'] in o['steps']]==o['steps'],'strict distribution job')
    for k in ('signing','apple'):
        meta=github('artifacts/'+str(o[k+'Artifact']))
        check(meta['workflow_run']['id']==o['id'] and meta['workflow_run']['head_sha']==p['commit']
              and not meta['expired'] and meta['digest']=='sha256:'+p[k+'Zip'],'original artifact integrity')
    info=plistlib.loads(Path('ios/Runner/Info.plist').read_bytes())
    priv=plistlib.loads(Path('ios/Runner/PrivacyInfo.xcprivacy').read_bytes())
    check(info['ITSAppUsesNonExemptEncryption'] is False and not info.get('NSAppTransportSecurity',{}).get('NSAllowsArbitraryLoads')
          and all(info.get('NS'+k+'UsageDescription') for k in ['PhotoLibrary','SpeechRecognition','Microphone']),'privacy usage')
    check(priv['NSPrivacyTracking'] is False and priv['NSPrivacyTrackingDomains']==[],'tracking')
    data=priv['NSPrivacyCollectedDataTypes']
    check({d['NSPrivacyCollectedDataType'] for d in data}=={'NSPrivacyCollectedDataType'+k for k in
          ('OtherUserContent','PurchaseHistory','ProductInteraction')} and all(d['NSPrivacyCollectedDataTypeLinked'] is False
          and d['NSPrivacyCollectedDataTypeTracking'] is False and d['NSPrivacyCollectedDataTypePurposes']==[
          'NSPrivacyCollectedDataTypePurposeAppFunctionality'] for d in data),'data purposes')
    print('Distribution workflow, package receipts, source trees and privacy declarations matched')

def provider():
    from api_signing import call
    import beta_facts,bundle_facts
    app=p['appId']
    bid=p['providerBuildId']
    code,doc=call('GET','/v1/builds',params={'filter[app]':app,'filter[version]':p['build']})
    check(code==200 and [b['id'] for b in doc['data']]==[bid],'exact build')
    b=doc['data'][0]
    a=b['attributes']
    check(a['processingState']=='VALID' and a['expired'] is False and a['buildAudienceType']=='APP_STORE_ELIGIBLE'
          and a['usesNonExemptEncryption'] is False,'eligibility')
    code,doc=call('GET','/v1/builds/'+bid,params={'include':'buildBundles'})
    apps=[x['attributes'] for x in doc.get('included',[]) if x['type']=='buildBundles' and x['attributes']['bundleType']=='APP']
    check(code==200 and len(apps)==1 and apps[0]['bundleId']==p['bundleId'],'bundle')
    ent=apps[0]['entitlements']
    ids=[x for x in [ent]+[v for v in ent.values() if isinstance(v,dict)] if x.get('application-identifier')]
    check(len(ids)==1 and ids[0].get('com.apple.developer.team-identifier')==os.environ['ASC_TEAM_ID'].strip()
          and ids[0]['application-identifier']==os.environ['ASC_TEAM_ID'].strip()+'.'+p['bundleId'],'issuer team')
    facts=bundle_facts.inspect(call,bid,p['bundleId'],p['artifactSha256'])
    check(facts['uploadState']=='COMPLETE' and facts['upload']==dict(cfBundleVersion=p['build'],
          cfBundleShortVersionString=p['version'],platform='IOS') and
          [x['size'] for x in facts['files'] if x['asset']=='ASSET' and x['sha256Match'] is not False]==[p['uploadSize']]
          and [x['debugDisabled'] for x in facts['bundles'] if x['kind']=='APP']==[True],'upload or entitlements')
    usage=beta_facts.fetch(call,b)
    code,reports=call('GET','/v1/apps/'+app+'/betaFeedbackCrashSubmissions',params={'filter[build]':bid,'limit':'1'})
    check(code==200 and reports['meta']['paging']['total']==0 and usage['diagnosticStatus']==usage['metricsStatus']==200
          and usage['diagnosticCount']==0 and usage['usage'] and all(x['crashCount']==0 for x in usage['usage']),'diagnostics')
    identity=dict(app=p['app'],platform='IOS',team=os.environ['ASC_TEAM_ID'].strip(),provider_app=app,version=p['version'],
         build=p['build'],provider_build=bid,commit=p['commit'],artifact_sha256=p['artifactSha256'],assets_sha256=p['assetDigest'])
    subject=digest(json.dumps(identity,sort_keys=True,separators=(',',':')).encode())
    for name,level,basis in [('config-signing-bundle','VERIFIED_ARTIFACT','Original distribution job and pinned signed-build receipts corroborated by Apple entitlements. No independent decryption.'),
            ('security-privacy-scan','VERIFIED_ARTIFACT','Exact source trees, ATS and privacy manifest, production entitlement and encryption declarations.'),
            ('build-uploaded-processed','REAL_PROVIDER','App Store Connect processed bundle and upload records.'),
            ('crash-review','REAL_PROVIDER','Reported TestFlight crashes, diagnostics and submissions only. No claim of device coverage.')]:
        out=Path(os.environ['RUNNER_TEMP'])/name
        out.mkdir()
        report=dict(schema='white-glove-check-v1',gate=name,result='pass',subjectSha256=subject,evidenceLevel=level,
            observedAt=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds'),basis=basis,
            build=p['build'],source=p['commit'],signingRun=o['id'],signingArchive=p['signingZip'],appleArchive=p['appleZip'])
        (out/'white-glove-evidence.json').write_text(json.dumps(report,sort_keys=True))
        print('Verified:',name,basis)

if __name__=='__main__':
    {'source':source,'provider':provider}[sys.argv[1]]()

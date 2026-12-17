"""DateWise only. No Apple credentials in this process."""
from pathlib import Path
import os,sys,json,hashlib,zipfile,io,time,urllib.request as u,urllib.error
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey,X25519PublicKey
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from datetime import datetime,timezone
root=Path(os.environ['RUNNER_TEMP'])/'verified-media'
rid=os.environ['GITHUB_RUN_ID']
def require(ok):
    if not ok:raise SystemExit('media authentication refused')
def git(path):
    req=u.Request('https://api.github.com/repos/scubamike124/datewiseaiapp/'+path,headers={'Authorization':'Bearer '+os.environ['GH_READ']})
    with u.urlopen(req,timeout=20) as r:return json.load(r)
def verify():
    path='actions/runs/49954004717'
    run=git(path)
    require(run['repository']['id']==1314484949 and run['head_sha']=='d095f1bd617310108aa9dbec38860af03ec11af7' and run['workflow_id']==452892583 and run['run_attempt']==1 and run['conclusion']=='success')
    approvals=git(path+'/approvals')
    subject='152cf6c37784c2d2e1a063a809ca677ba202e23e05c1d762d265c44c2a765541'
    require(len(approvals)==1 and approvals[0]['state']=='approved' and approvals[0]['user']['id']==289844971
        and approvals[0]['comment']=='WHITE-GLOVE VERIFIED images-approved '+subject and [v['id'] for v in approvals[0]['environments']]==[31085124401])
    a=git('actions/artifacts/17070084369')
    require(not a['expired'] and a['workflow_run']['id']==49954004717 and a['digest']=='sha256:def2fd8c8178927145071cff8744ad70395ae958f5f3cc4401f2869b8058ef52')
    require(datetime.now(timezone.utc)<datetime.fromisoformat('2026-12-18T01:58:24+00:00'))
if sys.argv[1]=='start':
    verify()
    root.mkdir(mode=0o700)
    k=X25519PrivateKey.generate()
    (root/'temporary').write_bytes(k.private_bytes_raw())
    public=k.public_key().public_bytes_raw().hex()
    (root/'receipt.txt').write_text('Transport public material only. No application data.')
    with open(os.environ['GITHUB_OUTPUT'],'a') as f:print('recipient='+public,file=f)
    print('Authenticated prior gallery approval, first run and artifact digest')
else:
    import subprocess
    fn='handoff-'+rid+'.bin'
    for i in range(80):
        url='https://api.github.com/repos/scubamike124/datewiseaiapp/contents/'+fn+'?ref=codex/datewise-media-'+rid
        req=u.Request(url,headers={'Accept':'application/vnd.github.raw+json','Authorization':'Bearer '+os.environ['GH_READ']})
        try:
            with u.urlopen(req,timeout=40) as r:blob=r.read(26000000)
            break
        except urllib.error.HTTPError as err:
            if err.code!=404:raise SystemExit('Transport HTTP '+str(err.code))
        time.sleep(6)
    else:raise SystemExit('No delivery')
    tmp=root/'temporary'
    k=X25519PrivateKey.from_private_bytes(tmp.read_bytes())
    tmp.unlink()
    aad=('datewise-55411:'+rid+':'+os.environ['GITHUB_SHA']).encode()
    key=HKDF(algorithm=hashes.SHA256(),length=32,salt=blob[32:64],info=aad).derive(k.exchange(X25519PublicKey.from_public_bytes(blob[:32])))
    raw=AESGCM(key).decrypt(blob[64:76],blob[76:],aad)
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        require(len(z.infolist())==14 and sum(i.file_size for i in z.infolist())<26000000)
        for name,digest in [('wg_images.py','741500cf7513aa108e2f08e3a6cf79a9f0e762bc0834abcc084475e743709332'),('manifest.json','05ef19467e7e8967762e75312775d8a6cc49232bb4b37b3760ca4ba6144dcd64')]:
            data=z.read(name)
            require(hashlib.sha256(data).hexdigest()==digest)
            (root/name).write_bytes(data)
        m=json.loads((root/'manifest.json').read_bytes())
        for row in m['items']:
            name=row['file']
            require(Path(name).name==name and name.endswith('.png'))
            data=z.read(name)
            require(hashlib.sha256(data).hexdigest()==row['approvedHash']==row['hash'])
            (root/name).write_bytes(data)
    verify()
    print('Pinned White Glove image module and all 12 approved bytes verified')

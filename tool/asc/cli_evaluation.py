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

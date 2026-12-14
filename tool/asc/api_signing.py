"""App Store Connect API signing for .github/workflows/ios-build.yml (signing: api).

Commands with PyJWT and cryptography in a venv
(the same approach as tool/asc/verify_asc.py on claude/asc-verify):

  create   POST a new Apple Distribution certificate for a CSR made on the
           runner, look up the existing bundle id (never creates one), POST an
           IOS_APP_STORE profile for it, and write the certificate (DER) and
           the profile into OUT_DIR. Each created id is saved to STATE_FILE as
           soon as Apple returns it, so cleanup can undo a partial run.
  cleanup  DELETE the profile, and revoke (DELETE) the certificate when
           REVOKE_CERT is "true", using the ids in STATE_FILE.

  status           Read-only: print Apple's real processing state and errors
                   for DateWise builds (uploads, builds, internal groups).
  internal-access  Verify a processed DateWise internal-only build, and link
                   it to the existing iPhone demo internal group if needed.

Only ids, types and HTTP status / Apple error codes are printed. The .p8, the
token, the CSR, the certificate and the profile contents are never printed.
"""

import base64
import calendar
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # PyJWT, with cryptography for ES256

API = "https://api.appstoreconnect.apple.com"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):  # never send the token elsewhere
        return None


OPENER = urllib.request.build_opener(NoRedirect)


def fail(msg):
    print(f"::error::{msg}")
    sys.exit(1)


def token():
    key_id = os.environ.get("ASC_KEY_ID", "").strip()
    issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
    p8 = os.environ.get("ASC_KEY_P8", "").replace("\\n", "\n")
    if not re.fullmatch(r"[A-Z0-9]{10}", key_id):
        fail("APP_STORE_CONNECT_API_KEY_ID must be the 10-character Key ID.")
    if not re.fullmatch(r"[0-9a-fA-F-]{36}", issuer):
        fail("APP_STORE_CONNECT_ISSUER_ID must be the Issuer ID (UUID form).")
    if "BEGIN PRIVATE KEY" not in p8:
        fail("APP_STORE_CONNECT_API_KEY_P8 must be the full .p8 text, including the BEGIN/END lines.")
    now = int(time.time())
    try:
        # Apple accepts at most 20 minutes; a fresh token is made per request.
        return jwt.encode({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                          p8, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})
    except Exception as e:
        fail(f"the .p8 is not a valid ES256 key ({type(e).__name__}).")


def call(method, path, params=None, body=None):
    url = API + path + ("?" + urllib.parse.urlencode(params) if params else "")
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": f"Bearer {token()}"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with OPENER.open(req, timeout=60) as r:
            raw = r.read().decode()
            return r.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode() or "{}")
        except Exception:
            return e.code, {}
    except Exception as e:  # network error: report the type only
        return 0, {"errors": [{"code": type(e).__name__}]}


def codes(body):
    errs = body.get("errors") or []
    return ",".join(str(x.get("code", "?"))[:60] for x in errs[:3]) or "none"


def load_state(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return {}


def save_state(path, state):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(state, f)


def create():
    bundle = os.environ["BUNDLE_ID"]
    csr_file = os.environ["CSR_FILE"]
    out_dir = os.environ["OUT_DIR"]
    state_file = os.environ["STATE_FILE"]
    profile_name = os.environ["PROFILE_NAME"]
    if not re.fullmatch(r"[A-Za-z0-9 _-]{1,50}", profile_name):
        fail("PROFILE_NAME may use only letters, digits, space, _ and -.")
    state = load_state(state_file)

    # 1. The existing bundle id (never created here).
    status, body = call("GET", "/v1/bundleIds", {"filter[identifier]": bundle, "limit": "200",
                                                 "fields[bundleIds]": "identifier,platform"})
    if status != 200:
        fail(f"GET /v1/bundleIds: HTTP {status} {codes(body)}")
    ids = [b for b in body.get("data") or []
           if b.get("attributes", {}).get("identifier") == bundle
           and b.get("attributes", {}).get("platform") in ("IOS", "UNIVERSAL")]
    if len(ids) != 1:
        fail(f"Bundle id {bundle} not found for iOS ({len(ids)} exact matches). Register it in "
             "Certificates, Identifiers & Profiles; this workflow does not create it.")
    bundle_res = ids[0]["id"]
    print(f"bundleId: id={bundle_res} platform={ids[0]['attributes'].get('platform')}")

    # 2. A new Apple Distribution certificate for the runner's CSR.
    with open(csr_file, encoding="ascii") as f:
        csr = f.read()
    status, body = call("POST", "/v1/certificates", body={"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr}}})
    if status != 201:
        hint = " The team may be at Apple's limit of distribution certificates; revoke an unused one." if status == 409 else ""
        hint += " The key's role may not allow creating certificates." if status == 403 else ""
        fail(f"POST /v1/certificates (DISTRIBUTION): HTTP {status} {codes(body)}.{hint}")
    cert = body["data"]
    state["certificate_id"] = cert["id"]
    save_state(state_file, state)
    print(f"certificate: created id={cert['id']} type={cert['attributes'].get('certificateType')} HTTP {status}")
    with open(os.path.join(out_dir, "dist.cer"), "wb") as f:
        f.write(base64.b64decode(cert["attributes"]["certificateContent"]))

    # 3. A new App Store profile for the bundle id and that certificate.
    status, body = call("POST", "/v1/profiles", body={"data": {
        "type": "profiles",
        "attributes": {"name": profile_name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_res}},
            "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]},
        }}})
    if status != 201:
        fail(f"POST /v1/profiles (IOS_APP_STORE): HTTP {status} {codes(body)}")
    prof = body["data"]
    state["profile_id"] = prof["id"]
    save_state(state_file, state)
    print(f"profile: created id={prof['id']} type={prof['attributes'].get('profileType')} "
          f"state={prof['attributes'].get('profileState')} HTTP {status}")
    with open(os.path.join(out_dir, "profile.mobileprovision"), "wb") as f:
        f.write(base64.b64decode(prof["attributes"]["profileContent"]))


def cleanup():
    state_file = os.environ["STATE_FILE"]
    revoke = os.environ.get("REVOKE_CERT", "true") == "true"
    state = load_state(state_file)
    problems = []
    pid = state.get("profile_id")
    if pid:
        status, body = call("DELETE", f"/v1/profiles/{pid}")
        print(f"profile: delete id={pid} HTTP {status}")
        if status not in (204, 404):
            problems.append(f"profile {pid} not deleted (HTTP {status} {codes(body)})")
    cid = state.get("certificate_id")
    if cid and revoke:
        status, body = call("DELETE", f"/v1/certificates/{cid}")
        print(f"certificate: revoke id={cid} HTTP {status}")
        if status not in (204, 404):
            problems.append(f"certificate {cid} not revoked (HTTP {status} {codes(body)})")
    elif cid:
        print(f"::warning::Certificate {cid} was kept (revoke_api_cert=false). It counts toward Apple's "
              "distribution certificate limit until revoked in Certificates, Identifiers & Profiles.")
    if not pid and not cid:
        print("Nothing was created; nothing to clean up.")
    if problems:
        fail("Cleanup incomplete, remove by hand in Certificates, Identifiers & Profiles: " + "; ".join(problems))


APP_ID = "6780110141"
POLL_SECONDS = 30
POLL_ATTEMPTS = 36  # bounded: 36 x 30 s = 18 minutes, then stop with Apple's last state


def msgs(items):
    """Apple error/warning/info items as short text (code + description only)."""
    out = []
    for x in items or []:
        if isinstance(x, dict):
            text = x.get("description") or x.get("message") or x.get("title") or ""
            out.append(f"{x.get('code', '?')}: {str(text)[:300]}")
    return out


def upload_report(number):
    """Print buildUploads (+files) for a build number. Returns the first Apple error text or ''."""
    status, body = call("GET", f"/v1/apps/{APP_ID}/buildUploads", params={"limit": "200"})
    if status != 200:
        print(f"  buildUploads: HTTP {status} {codes(body)}")
        return ""
    problem = ""
    rows = [r for r in body.get("data", []) if str(r.get("attributes", {}).get("cfBundleVersion")) == str(number)]
    if not rows:
        print(f"  buildUploads: no upload record for build {number}")
    for row in rows:
        a = row.get("attributes", {})
        st = a.get("state") or {}
        print(f"  upload {row['id'][:8]}: state={st.get('state')} version={a.get('cfBundleShortVersionString')} "
              f"created={a.get('createdDate')} uploaded={a.get('uploadedDate')}")
        for label in ("errors", "warnings", "infos"):
            for m in msgs(st.get(label)):
                print(f"    upload {label[:-1]}: {m}")
                if label == "errors":
                    problem = problem or m
        fstatus, files = call("GET", f"/v1/buildUploads/{urllib.parse.quote(row['id'], safe='')}/buildUploadFiles")
        if fstatus != 200:
            print(f"    files: HTTP {fstatus} {codes(files)}")
            continue
        for f in files.get("data", []):
            fa = f.get("attributes", {})
            ds = fa.get("assetDeliveryState") or {}
            print(f"    file {fa.get('fileName')} size={fa.get('fileSize')} delivery={ds.get('state')}")
            for label in ("errors", "warnings", "infos"):
                for m in msgs(ds.get(label)):
                    print(f"      file {label[:-1]}: {m}")
                    if label == "errors":
                        problem = problem or m
    return problem


def status():
    """Read-only report: app, builds, uploads, internal groups, one VERDICT line per build."""
    lo, hi = int(os.environ["STATUS_FROM"]), int(os.environ["STATUS_TO"])
    focus = os.environ.get("STATUS_FOCUS", "")
    code, app = call("GET", f"/v1/apps/{APP_ID}", params={"fields[apps]": "bundleId,name"})
    print(f"App {APP_ID} bundle id: {app.get('data', {}).get('attributes', {}).get('bundleId')} (HTTP {code})")
    now = time.time()

    def minutes_since(iso):
        try:
            return int((now - calendar.timegm(time.strptime(iso[:19], "%Y-%m-%dT%H:%M:%S"))) / 60)
        except Exception:
            return None

    print(f"== Builds {lo}..{hi} ==")
    builds = {}
    included = {}
    params = {"filter[app]": APP_ID, "filter[preReleaseVersion.platform]": "IOS", "include": "buildBetaDetail",
              "limit": "200"}
    seen = set()
    while True:
        code, body = call("GET", "/v1/builds", params=params)
        if code != 200:
            print(f"  builds: HTTP {code} {codes(body)}")
            break
        for inc in body.get("included", []):
            included[inc["id"]] = inc.get("attributes", {})
        for row in body.get("data", []):
            v = str(row.get("attributes", {}).get("version", ""))
            if v.isdigit() and lo <= int(v) <= hi:
                builds[int(v)] = row
        nxt = (body.get("links") or {}).get("next")
        if not nxt or nxt in seen:
            break
        cur = urllib.parse.urlsplit(nxt)
        if (cur.scheme, cur.netloc, cur.path) != ("https", "api.appstoreconnect.apple.com", "/v1/builds"):
            break
        seen.add(nxt)
        params = urllib.parse.parse_qsl(cur.query)
    for n in sorted(builds):
        row = builds[n]
        a = row.get("attributes", {})
        bd = included.get((((row.get("relationships") or {}).get("buildBetaDetail") or {}).get("data") or {}).get("id"), {})
        print(f"  build {n}: processingState={a.get('processingState')} expired={a.get('expired')} "
              f"uploaded={a.get('uploadedDate')} minOs={a.get('minOsVersion')} "
              f"nonExemptEncryption={a.get('usesNonExemptEncryption')} audience={a.get('buildAudienceType')} "
              f"internalState={bd.get('internalBuildState')} externalState={bd.get('externalBuildState')}")
        bc, bb = call("GET", f"/v1/builds/{urllib.parse.quote(row['id'], safe='')}/buildBundles")
        for b in (bb.get("data", []) if bc == 200 else []):
            ba = b.get("attributes", {})
            print(f"    bundle {ba.get('bundleId')} type={ba.get('bundleType')} fileName={ba.get('fileName')} "
                  f"includesSymbols={ba.get('includesSymbols')}")
    print("== Uploads (builds not yet VALID, and the focus build) ==")
    upload_problem = {}
    targets = sorted(set(builds) | ({int(focus)} if focus.isdigit() else set()))
    for n in targets:
        row = builds.get(n)
        if str(n) == focus or row is None or row["attributes"].get("processingState") != "VALID":
            print(f" build {n}")
            upload_problem[n] = upload_report(n)
    print("== Internal beta groups ==")
    ids_to_num = {r["id"]: n for n, r in builds.items()}
    group_of = {}
    gc, groups = call("GET", "/v1/betaGroups", params={"filter[app]": APP_ID, "filter[isInternalGroup]": "true",
                                                         "fields[betaGroups]": "name,hasAccessToAllBuilds", "limit": "50"})
    if gc != 200:
        print(f"  groups: HTTP {gc} {codes(groups)}")
    for g in groups.get("data", []) if gc == 200 else []:
        gid = urllib.parse.quote(g["id"], safe="")
        ga = g.get("attributes", {})
        name = ga.get("name")
        tc, testers = call("GET", f"/v1/betaGroups/{gid}/relationships/betaTesters", params={"limit": "200"})
        count = len(testers.get("data", [])) if tc == 200 else "?"
        rc, rel = call("GET", f"/v1/betaGroups/{gid}/relationships/builds", params={"limit": "200"})
        mine = sorted(ids_to_num[r["id"]] for r in rel.get("data", []) if r["id"] in ids_to_num) if rc == 200 else []
        print(f"  group '{name}': hasAccessToAllBuilds={ga.get('hasAccessToAllBuilds')} testers={count} "
              f"builds in range={mine}")
        for n in (builds if ga.get("hasAccessToAllBuilds") is True else mine):
            group_of.setdefault(n, []).append(name)
    print("== VERDICT ==")
    for n in targets:
        if n in builds:
            a = builds[n]["attributes"]
            bd = included.get((((builds[n].get("relationships") or {}).get("buildBetaDetail") or {}).get("data") or {}).get("id"), {})
            ps = a.get("processingState")
            if ps == "VALID":
                names = ", ".join(sorted(set(group_of.get(n, [])))) or "NO internal group"
                print(f"VERDICT build {n}: VALID (internal state {bd.get('internalBuildState')}) and in group {names}"
                      + ("; EXPIRED" if a.get("expired") else ""))
            elif ps == "PROCESSING":
                print(f"VERDICT build {n}: PROCESSING since {a.get('uploadedDate')} ({minutes_since(a.get('uploadedDate') or '')} minutes)")
            else:
                print(f"VERDICT build {n}: FAILED/INVALID ({ps}): {upload_problem.get(n) or 'no Apple error text returned'}")
        else:
            print(f"VERDICT build {n}: NO BUILD RECORD at Apple yet; upload problem: "
                  f"{upload_problem.get(n) or 'none reported (still being ingested or not received)'}")


def next_build_number():
    floor = os.environ.get("DATEWISE_BUILD_FLOOR", "")
    if not re.fullmatch(r"[5-9][0-9]{4}", floor):
        fail("Expected an internal staging build floor from 50000 to 99999.")
    path = "/v1/builds"
    params = {"filter[app]": "6780110141", "filter[preReleaseVersion.platform]": "IOS",
              "fields[builds]": "version", "limit": "200"}
    highest = int(floor) - 1
    seen = set()
    while True:
        status, body = call("GET", path, params=params)
        if status != 200 or not isinstance(body.get("data"), list):
            fail(f"Could not read DateWise iOS build numbers (HTTP {status} {codes(body)}).")
        for row in body["data"]:
            uploaded = row.get("attributes", {}).get("version", "")
            if not isinstance(uploaded, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", uploaded):
                fail("App Store Connect returned an unrecognized DateWise iOS build number.")
            highest = max(highest, int(uploaded.split(".", 1)[0]))
        next_url = (body.get("links") or {}).get("next")
        if not next_url:
            break
        cursor = urllib.parse.urlsplit(next_url)
        if (cursor.scheme, cursor.netloc, cursor.path) != ("https", "api.appstoreconnect.apple.com", path) or next_url in seen:
            fail("App Store Connect returned an unexpected build pagination link.")
        seen.add(next_url)
        params = urllib.parse.parse_qsl(cursor.query)
    if highest >= 99999:
        fail("DateWise has exhausted the five-digit internal build range.")
    print(highest + 1)


def internal_access():
    number = os.environ.get("DATEWISE_INTERNAL_BUILD", "")
    if not re.fullmatch(r"[5-9][0-9]{4}", number):
        fail("Expected a DateWise staging build number from 50000 to 99999.")

    version = os.environ.get("DATEWISE_INTERNAL_VERSION", "")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        fail("Expected the DateWise marketing version from pubspec.yaml.")

    app_id = "6780110141"
    query = {
        "filter[app]": app_id,
        "filter[version]": number,
        "filter[preReleaseVersion.platform]": "IOS",
        "filter[preReleaseVersion.version]": version,
        "fields[builds]": "version,processingState,expired,buildAudienceType",
        "limit": "2",
    }

    def api(method, path, accepted, **kwargs):
        status, body = call(method, path, **kwargs)
        if status not in accepted:
            fail(f"{method} {path}: HTTP {status} {codes(body)}.")
        return body

    print(f"Polling Apple for build {number}: every {POLL_SECONDS}s, at most {POLL_ATTEMPTS} times "
          f"({POLL_ATTEMPTS * POLL_SECONDS // 60} minutes), stopping early if Apple reports FAILED/INVALID.")
    last = "no build record yet"
    for attempt in range(POLL_ATTEMPTS):
        builds = api("GET", "/v1/builds", (200,), params=query).get("data", [])
        if len(builds) > 1:
            fail(f"Ambiguous iOS build {number}.")
        if builds:
            build = builds[0]
            attrs = build.get("attributes", {})
            if attrs.get("version") != number or attrs.get("expired") is True:
                fail(f"iOS build {number} is expired or mismatched.")
            last = f"processingState={attrs.get('processingState')}"
            print(f"[{attempt + 1}/{POLL_ATTEMPTS}] build {number}: {last}")
            if attrs.get("processingState") == "VALID":
                if attrs.get("buildAudienceType") != "INTERNAL_ONLY" or attrs.get("expired") is not False:
                    fail(f"iOS build {number} is not confirmed internal-only and unexpired.")
                build_path = urllib.parse.quote(build["id"], safe="")
                details = api("GET", f"/v1/builds/{build_path}/buildBetaDetail", (200,)).get("data", {})
                beta_state = details.get("attributes", {}).get("internalBuildState")
                if beta_state in ("READY_FOR_BETA_TESTING", "IN_BETA_TESTING"):
                    break
                if beta_state != "PROCESSING":
                    fail(f"iOS build {number} is not ready for internal testing ({beta_state}).")
            elif attrs.get("processingState") != "PROCESSING":
                problem = upload_report(number)
                fail(f"Apple could not process iOS build {number} ({attrs.get('processingState')}): {problem or 'no Apple error text returned'}")
        else:
            print(f"[{attempt + 1}/{POLL_ATTEMPTS}] build {number}: no build record at Apple yet")
        if attempt < POLL_ATTEMPTS - 1:
            time.sleep(POLL_SECONDS)
    else:
        problem = upload_report(number)
        fail(f"Gave up after {POLL_ATTEMPTS * POLL_SECONDS // 60} minutes: Apple has not finished processing iOS build {number} "
             f"(last: {last}). Upload errors: {problem or 'none reported'}. Run the ASC status workflow for details.")

    reference = os.environ.get("DATEWISE_INTERNAL_REFERENCE", "0")
    if reference not in ("", "0"):
        if not re.fullmatch(r"[0-9]{1,5}", reference) or int(reference) >= int(number):
            fail("Expected a reference build older than the internal candidate.")
        previous = api("GET", "/v1/builds", (200,), params={
            **query, "filter[version]": reference,
        }).get("data", [])
        if len(previous) != 1 or previous[0].get("attributes", {}).get("version") != reference:
            fail(f"Could not identify the previous DateWise iOS build {reference}.")

        def group_builds(row_id):
            path = f"/v1/betaGroups/{row_id}/relationships/builds"
            body = api("GET", path, (200,), params={"limit": "200"})
            if (body.get("links") or {}).get("next"):
                fail("Internal group build history could not be verified in one page.")
            return {row["id"] for row in body.get("data", [])}

        groups = api("GET", "/v1/betaGroups", (200,), params={
            "filter[app]": app_id, "filter[isInternalGroup]": "true",
            "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds", "limit": "50",
        })
        if (groups.get("links") or {}).get("next"):
            fail("Internal tester groups could not be verified in one page.")
        prior_id = previous[0]["id"]
        build_id = build["id"]
        previous_access = []
        for row in groups.get("data", []):
            attrs = row.get("attributes", {})
            if attrs.get("isInternalGroup") is not True:
                continue
            row_id = urllib.parse.quote(row["id"], safe="")
            all_builds = attrs.get("hasAccessToAllBuilds") is True
            related = set() if all_builds else group_builds(row_id)
            if not all_builds and prior_id not in related:
                continue
            enrolled = api("GET", f"/v1/betaGroups/{row_id}/relationships/betaTesters", (200,),
                           params={"limit": "1"}).get("data", [])
            if enrolled:
                previous_access.append((row_id, all_builds or build_id in related))

        if previous_access and all(enabled for _, enabled in previous_access):
            print(f"DateWise iOS build {number} is available to every enrolled internal group that has build {reference}.")
            return
        if len(previous_access) != 1:
            fail(f"Could not identify a unique enrolled internal group for the previous build {reference}.")
        row_id, _ = previous_access[0]
        api("POST", f"/v1/betaGroups/{row_id}/relationships/builds", (204,), body={
            "data": [{"type": "builds", "id": build_id}],
        })
        for _ in range(4):
            if build_id in group_builds(row_id):
                print(f"DateWise iOS build {number} is available to the same enrolled internal group as build {reference}.")
                return
            time.sleep(2)
        fail(f"Could not verify access to build {number} for the existing enrolled internal group.")

    groups = api("GET", "/v1/betaGroups", (200,), params={
        "filter[app]": app_id, "filter[name]": "iPhone demo", "filter[isInternalGroup]": "true",
        "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds", "limit": "2",
    }).get("data", [])
    if len(groups) != 1:
        # Report existing access when an internal group already includes the build.
        # Never assign a build to another group by guessing who is enrolled.
        internal_groups = api("GET", "/v1/betaGroups", (200,), params={
            "filter[app]": app_id, "filter[isInternalGroup]": "true",
            "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds", "limit": "50",
        }).get("data", [])
        available = False
        for row in internal_groups:
            flags = row.get("attributes", {})
            if flags.get("isInternalGroup") is not True:
                continue
            row_id = urllib.parse.quote(row["id"], safe="")
            if flags.get("hasAccessToAllBuilds") is not True:
                related = api("GET", f"/v1/betaGroups/{row_id}/relationships/builds", (200,),
                              params={"limit": "200"})
                if not any(item.get("id") == build["id"] for item in related.get("data", [])):
                    continue
            testers = api("GET", f"/v1/betaGroups/{row_id}/relationships/betaTesters", (200,),
                          params={"limit": "1"}).get("data", [])
            available = available or bool(testers)
        if available:
            print(f"DateWise iOS build {number} is processed and already available to enrolled internal testers.")
            return
        fail(f"DateWise iOS build {number} is processed and internal-only. No existing iPhone demo group or enrolled group access could be confirmed.")
    group = groups[0]
    attrs = group.get("attributes", {})
    if attrs.get("isInternalGroup") is not True or attrs.get("name") != "iPhone demo":
        fail("The iPhone demo group is not confirmed internal.")

    group_id = urllib.parse.quote(group["id"], safe="")
    build_id = build["id"]
    testers = api("GET", f"/v1/betaGroups/{group_id}/relationships/betaTesters", (200,),
                  params={"limit": "1"}).get("data", [])
    if not testers:
        fail("The iPhone demo internal group has no enrolled testers.")
    if attrs.get("hasAccessToAllBuilds") is not True:
        linked_query = {**query, "filter[betaGroups]": group["id"]}

        def linked():
            rows = api("GET", "/v1/builds", (200,), params=linked_query).get("data", [])
            return any(row.get("id") == build_id for row in rows)

        if not linked():
            api("POST", f"/v1/betaGroups/{group_id}/relationships/builds", (204,), body={
                "data": [{"type": "builds", "id": build_id}],
            })
            if not linked():
                fail(f"Could not verify iPhone demo group access to build {number}.")
    print(f"DateWise iOS build {number} is processed and available to the existing iPhone demo internal group.")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "create":
        create()
    elif cmd == "cleanup":
        cleanup()
    elif cmd == "internal-access":
        internal_access()
    elif cmd == "status":
        status()
    elif cmd == "next-build":
        next_build_number()
    else:
        fail("usage: api_signing.py create|cleanup|status|internal-access|next-build")

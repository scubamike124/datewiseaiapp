# DateWise website migration to Cloudflare Pages

The mobile build and its App Store listing are outside this migration. The
separate Lovable support URLs in build 55407 still require publishing in the
existing Lovable project.

## Prepare and verify the isolated preview

Use the current approved DateWise website sources and website
asset inventory from this branch. `scripts/stage-pages-preview.sh` copies the
currently served Flutter web assets while retaining the approved landing,
legal and support pages from the checkout. The Flutter shell is available at
`/app.html`. The preview carries `X-Robots-Tag: noindex, nofollow`.

Use the existing LaunchReady runtime's approved Cloudflare Pages credentials.
`deploy-pages-preview.mjs` reads their established environment variable names,
targets only the isolated `datewise-site` Pages project, deploys only the
`datewise-security-preview` branch, and verifies the provider returned a
successful preview deployment. It refuses projects with custom domains or
an attached Git source. The optional `--create-isolated-project` flag creates
the isolated project in that same account if it does not already exist.
Use the already-installed Wrangler executable and run this inside the existing
authorized runtime without copying its credentials.

```sh
scripts/stage-pages-preview.sh /private/datewise-pages-preview
node scripts/deploy-pages-preview.mjs /private/datewise-pages-preview /absolute/wrangler
```

Verify the returned hash-specific Pages URL over TLS. Check the landing and
Flutter app in Safari, all six English and Spanish legal/support pages,
security headers, font/image requests, and app startup. Use an approved test
account if exercising account-specific flows. Verify that both the .html
paths and clean legal aliases finish on the same preview host. Record the
Pages deployment ID and exact revision. No production DNS approval is
required for this preview stage.

## Capture the production baseline

Public DNS currently reports GoDaddy nameservers `ns55.domaincontrol.com`
and `ns56.domaincontrol.com`. The apex resolves to `107.180.115.138`, and
`www` aliases to the apex. The Microsoft 365 MX points to
`datewiseai-com.mail.protection.outlook.com.`. Public DNS checks cannot
enumerate every owner name or private DNS configuration.

Before requesting cutover approval, obtain a complete export from
GoDaddy's authorized DNS interface and compare every name, record type,
value, priority, and TTL against the proposed Cloudflare zone. Preserve all
mail and verification records exactly, including Microsoft 365 MX, TXT,
autodiscover, DKIM, DMARC, and any enrollment or SIP records present.
Leave mail-related records DNS-only. Preserve existing CAA, SRV,
subdelegations, and non-website records. Inventory DS/DNSSEC before any
delegation change. Confirm mail DNS separately against both authoritative
nameserver sets before switch. Retain the complete original export and the
original GoDaddy web service for rollback.

Export the current GoDaddy website, including hidden files and the complete
Flutter web build, before changing hosting. Store the backup privately and
verify that it is readable. Publicly downloadable website assets are not a
substitute for a document-root backup.

Cloudflare Pages supports a subdomain CNAME at an external DNS provider, but
the apex requires the zone on Cloudflare. A GoDaddy apex CNAME would
conflict with apex records. The production change therefore requires a
fully reconciled Cloudflare zone and nameserver cutover. Keep the original
website targets in the staged Cloudflare zone until the delegation working
state and mail records have been verified.

## Single production approval and cutover

Request one explicit approval only after there is a verified isolated
preview, a production website backup, a complete DNS diff, and a pinned
production deployment and rollback target. Present the exact approved
deployment, old and new nameservers, planned website-record changes, and the
preserved mail records.

After approval, deploy the tested artifact as a separate production release
with preview noindex removed, and bind only `datewiseai.com` and
`www.datewiseai.com`. Coordinate existing DNSSEC safely with both providers
if a DS record exists. Apply the approved nameserver change and verify the
delegation and mail records with independent resolvers. Switch only the
approved website targets to Pages. Verify certificates for both names and
HTTP-to-HTTPS redirection, the landing and Flutter shell, security headers,
and both languages' legal and support pages. Compare post-cutover mail DNS
against the original export. Use an approved mail test path if available.
Record the deployment ID, timestamp, and validation results.

## Rollback

If Pages, TLS, routing, or mail verification fails, preserve diagnostic
evidence and revert the website targets to the verified GoDaddy origin
using the original record values. Leave all mail records intact. If the
Cloudflare delegation or authoritative record set is the problem, restore
the original GoDaddy nameservers and coordinate DNSSEC with the registrar.
Verify the restored service from independent resolvers while delegation
caches expire. A Cloudflare Pages deployment rollback does not reverse DNS
delegation or custom-domain changes.

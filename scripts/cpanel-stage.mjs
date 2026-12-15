// Server-side cPanel preflight and private staging for DateWise. The authorized
// runner supplies the existing Vault resolver. No credentials leave this call.
import { createHash } from "node:crypto";

const origin = "https://cpanel.datewiseai.com:2083";
const domain = "datewiseai.com";
const name = "datewise-godaddy-overlay.zip";
const digest = "365560438d347290b585a43ceea9fa18a07a10579e6d96ad0f64a16807dffe52";

export async function stageDateWiseArchive({
  username, vaultKey, resolveSecret, archive, upload = false, fetcher = fetch,
}) {
  if (!/^[a-z][a-z0-9_]{0,31}$/i.test(username ?? "") ||
      !/^[A-Z][A-Z0-9_]{2,100}$/.test(vaultKey ?? "") || typeof resolveSecret !== "function") {
    throw new Error("The deployment account and Vault binding are required.");
  }
  if (!Buffer.isBuffer(archive) || createHash("sha256").update(archive).digest("hex") !== digest) {
    throw new Error("The DateWise deployment archive failed verification.");
  }
  const token = await resolveSecret(vaultKey);
  if (!token || /\s/.test(token)) throw new Error("The configured Vault entry did not provide a cPanel token.");

  async function call(route, query = {}, form) {
    const url = new URL(`/execute/${route}`, origin);
    for (const [key, value] of Object.entries(query)) url.searchParams.set(key, value);
    let result;
    try {
      const response = await fetcher(url, {
        method: form ? "POST" : "GET",
        headers: { Authorization: `cpanel ${username}:${token}`, Accept: "application/json" },
        body: form,
        redirect: "error",
        signal: AbortSignal.timeout(20_000),
      });
      if (!response.ok) return null;
      result = (await response.json()).result;
    } catch {
      return null;
    }
    return result?.status === 1 ? result : null;
  }

  const domainDetails = await call("DomainInfo/single_domain_data", { domain });
  if (!domainDetails) throw new Error("cPanel did not authenticate access to the DateWise domain.");
  const directory = domainDetails.data?.documentroot;
  const home = `/home/${username}`;
  if (typeof directory !== "string" || !directory.startsWith(`${home}/`) ||
      directory.split("/").some((segment) => segment === ".." || segment === ".")) {
    throw new Error("The DateWise document root could not be verified.");
  }
  if (!upload) return { authenticated: true, archiveVerified: true, staged: false };

  // Home-directory staging only. Never overwrite web files or unpack into a
  // public directory. Existing verified backup and extraction controls remain
  // the responsibility of the authorized deployment runner.
  const form = new FormData();
  form.set("dir", home);
  form.set("overwrite", "0");
  form.set("file-1", new Blob([archive], { type: "application/zip" }), name);
  const uploaded = await call("Fileman/upload_files", {}, form);
  if (!uploaded || (uploaded.data?.succeeded ?? 0) !== 1) {
    throw new Error("cPanel did not confirm the private archive upload.");
  }
  return { authenticated: true, archiveVerified: true, staged: true };
}

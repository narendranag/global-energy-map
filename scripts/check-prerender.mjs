// After `cf build`: every page must have prerendered. vinext skips a page whose render throws (or
// that it decides is dynamic) and still exits 0, and a page left to the Worker would render per
// request (the pages are meant to be served read-only from the asset store). So fail the build instead:
// every route but an API route must be `rendered`, the known pages must be among them, and the
// rendered pages must have reached the asset upload.
import { readFileSync, readdirSync } from "node:fs";

const PAGES = ["/", "/methodology", "/data", "/query", "/terms", "/privacy"];
const STATIC_CACHE = ".cloudflare/output/v1/workers/default/assets/_vinext/static-cache";

const { routes } = JSON.parse(readFileSync("dist/server/vinext-prerender.json", "utf8"));
const name = (r) => r.path ?? r.route;
const rendered = new Set(routes.filter((r) => r.status === "rendered").map(name));

const problems = [];
for (const r of routes) {
  if (r.status === "rendered" || (r.status === "skipped" && r.reason === "api")) continue;
  problems.push(`${name(r)}: ${r.status}${r.reason ? ` (${r.reason})` : ""}${r.error ? `: ${r.error}` : ""}`);
}
for (const page of PAGES) if (!rendered.has(page)) problems.push(`${page} was not rendered`);
const html = readdirSync(STATIC_CACHE).filter((f) => f.endsWith(".html")).length;
if (html < rendered.size) problems.push(`${STATIC_CACHE} holds ${html} HTML files for ${rendered.size} rendered pages`);

for (const p of problems) console.error(`prerender failed: ${p}`);
if (problems.length > 0) process.exit(1);
console.log(`prerender ok: ${rendered.size} pages`);

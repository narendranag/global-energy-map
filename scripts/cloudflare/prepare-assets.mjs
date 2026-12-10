#!/usr/bin/env node
// After `cf build`: keep the DuckDB wasm modules out of the asset upload. They are over the 25 MiB
// per-asset limit and are served from R2 instead (cloudflare/worker.mjs). vinext writes the
// .assetsignore; this adds to it. (vinext also writes _headers for the hashed /_next/static/*.)
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const dir = join(process.cwd(), ".cloudflare", "output", "v1", "workers", "default", "assets");
const ignore = join(dir, ".assetsignore");
if (!existsSync(dir)) {
  console.error("prepare-assets: the build output is missing; run `cf build` first");
  process.exit(1);
}
const line = "duckdb/*.wasm";
const current = existsSync(ignore) ? readFileSync(ignore, "utf8") : "";
if (!current.split("\n").includes(line)) {
  appendFileSync(ignore, `${current === "" || current.endsWith("\n") ? "" : "\n"}# Served from R2 (cloudflare/worker.mjs)\n${line}\n`);
}
console.log("prepare-assets: duckdb/*.wasm left out of the asset upload");

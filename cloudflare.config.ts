import { bindings, defineConfig, defineWorker } from "cf/config";

// The Worker that serves energymap.marain.space, built by vinext (`cf build`, `cf deploy`). Replaces
// wrangler.jsonc. cloudflare/worker.mjs wraps vinext's handler for /data/* and /duckdb/* (cache headers,
// byte ranges, the DuckDB wasm from R2). No secrets: the app reads none at runtime. The account comes
// from CLOUDFLARE_ACCOUNT_ID.
export default defineConfig({
  worker: defineWorker({
    name: "global-energy-map",
    entrypoint: "./cloudflare/worker.mjs",
    // Node.js compatibility is on by default from 2026-08-04, so nodejs_compat is not listed.
    compatibilityDate: "2026-12-09",
    // Custom domain since 2026-10-21: Cloudflare owns its DNS record and certificate.
    // workers.dev stays on as the address the deploy smoke can fall back to.
    workersDev: true,
    previewUrls: false,
    domains: ["energymap.marain.space"],
    observability: { enabled: true },
    // crashyard (crashyard.marain.space) is this Worker's Tail Worker: a run that throws or is
    // stopped for CPU/memory becomes an issue there. Successful runs send nothing.
    tailConsumers: [{ worker: "crashyard" }],
    // From `vinext init`: every request but the hashed build output reaches the Worker, which serves
    // the prerendered pages from the asset store. /data/* and /duckdb/* are answered by the wrapper.
    assets: {
      htmlHandling: "none",
      notFoundHandling: "none",
      runWorkerFirst: ["/*", "!/_next/static/*", "!/assets/*"],
    },
    env: {
      ASSETS: bindings.assets(),
      // duckdb-{eh,mvp}.wasm are over the 25 MiB asset limit; scripts/cloudflare/upload-duckdb-wasm.mjs
      // puts them here under duckdb/<package version>/ before each deploy.
      DUCKDB_WASM: bindings.r2({ name: "global-energy-map-assets" }),
      // The @duckdb/duckdb-wasm version in package.json (tests/unit/edge/static.test.ts checks).
      DUCKDB_WASM_VERSION: bindings.text("1.33.1-dev45.0"),
    },
  }),
});

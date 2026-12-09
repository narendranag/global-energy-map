# Global Energy Map

**Who loses supply when a chokepoint closes or a pipeline is cut?** An open, inspectable model of oil and gas dependency: pick a disruption and see which importers, exporters, refineries and LNG terminals are exposed, by how much, and from which source — over a map of the infrastructure and trade it is computed from (reserves, extraction, pipelines, refineries, LNG terminals and voyages, storage and ports). It was built for energy-policy researchers and IR/economics scholars who think in systems, and every number on it traces to a cited public source.

**Live: https://energymap.marain.space**

Built and maintained by [Narendra Nag](https://narendranag.com) as a project of [Marain](https://marain.space). [Terms of use](https://energymap.marain.space/terms) · [Privacy](https://energymap.marain.space/privacy)

## What it answers

- **What exists, and since when?** Pipelines, extraction sites and LNG terminals carry a build year where it is known; every layer shows its latest data, and a pinned `?year=` link shows the numbers as of that year with an "as of" chip.
- **Who depends on a chokepoint?** Close the Strait of Hormuz, Malacca, Suez + SUMED or Bab el-Mandeb (each on the oil or gas/LNG axis), the Turkish Straits, or cut Druzhba, Baku–Tbilisi–Ceyhan, CPC, Keystone, the Enbridge Mainline, the ESPO pipeline's Skovorodino-Mohe spur or Kirkuk–Ceyhan — 12 scenarios, some closable together, at partial severity, and viewable from either side of the cut (who loses supply vs. who loses the outlet). The map shades each importer by the share of its imports routed through it, and ranks the refineries and LNG terminals most exposed.
- **Where does LNG actually go?** 17,592 AIS-derived voyages, 2020–2024. Country-to-country crude and LNG trade flows draw as arcs, and a live EU gas-storage layer and a UN Comtrade "recent imports" layer extend a few of the numbers past BACI's own most recent year.
- **Where did a number come from?** Hover anything for its value, unit, year and source. `/methodology` explains each layer, `/data` lists every file with its licence and checksum, and `/query` is a SQL console over the same files for anyone who wants to ask their own question.

What it deliberately doesn't do: price responses, rerouting, strategic stocks, or daily flows. Scenario results are exposure accounting, not a market model.

## Start here

| You are… | Read |
|---|---|
| **An energy researcher** using the map | [`docs/researchers/`](docs/researchers/README.md): tour, worked examples with links, the scenario method in plain language, coverage and caveats, citing and reuse, FAQ |
| **Building with AI agents**, or pointing an agent or LLM at this data | [`docs/ai/`](docs/ai/README.md): how this was built with coding agents, the reusable playbook, and the machine interface (URL grammar, schemas, recipes) · [`/llms.txt`](https://energymap.marain.space/llms.txt) |
| **Contributing code or data** | [`CLAUDE.md`](CLAUDE.md) (stack, schema, commands, conventions) · [`docs/refresh.md`](docs/refresh.md) (data refresh runbook) · [`docs/superpowers/`](docs/superpowers/) (specs and plans) |

## What's on the map

| Layer | Count | Source (licence) |
|---|---|---|
| Proved reserves, oil and gas, by country | 1990–2020 (frozen after); production through 2025 | Energy Institute Statistical Review (view only) |
| Oil and gas extraction sites | 7,055 | Global Energy Monitor (CC BY 4.0) |
| Oil, NGL and gas pipelines | 3,957 (build year known for 64 % oil, 74 % gas) | Global Energy Monitor (CC BY 4.0) |
| Refineries | 1,164 (capacity known for 350) | NETL GOGI (public domain) + OpenStreetMap (ODbL) |
| LNG terminals | 314 | LNG-T3, Zhou, C. 2026 (CC BY 4.0) + GEM |
| LNG voyages, 2020–2024 | 17,592 | LNG-T3 (CC BY 4.0) |
| Petroleum basins · storage hubs · ports | 1,046 · 7,733 · 3,694 | NETL GOGI (public domain) |
| US shale-region production (Permian, Bakken, Eagle Ford, Haynesville, Appalachia), 2009–2025 | 170 country/region-years | EIA Short-Term Energy Outlook (public domain) |
| EU gas storage + LNG send-out, daily, 2020– | 188,767 rows, 22 countries | GIE AGSI / ALSI (view only) |
| Recent monthly crude + LNG imports, 2025–2026 | 8,839 rows | UN Comtrade (view only) |
| Daily chokepoint transits (Hormuz, Malacca, Suez, Bab el-Mandeb, Bosporus), 2019– | 14,205 rows | IMF PortWatch; vessel data Kpler, UN Global Platform (view only) |
| Bilateral crude (HS 2709) and LNG (HS 271111) trade, 1995–2024 | 53,727 country-pair-years | CEPII BACI (Etalab Open Licence 2.0) |
| Scenario route shares, 12 scenarios (16 oil/gas route-share sets) | 527 rows, each with a citation (plus 54 intra-Gulf Hormuz pairs and 3 Turkish-Straits pairs set to 0) | EIA / IEA and operator reports |

Known limits that matter:
- reserves stop at 2020;
- BACI starts in 1995, records little Iranian crude from 2019 and no Russia→Belarus crude from 2022;
- implausible BACI quantities are re-estimated from values and flagged;
- LNG-T3 covers 22–41 % of global LNG trade;
- capacity data is sparse for refineries, ports and storage.

See [data and coverage](docs/researchers/data-and-coverage.md).

## Data, licences and citation

- **Downloads.** Openly licensed files (CC BY 4.0, public domain, Etalab 2.0) are downloadable from [`/data`](https://energymap.marain.space/data) and from the map's Share menu. The Energy Institute series and the mixed-licence asset table are view-only; `assets_open.parquet` is the downloadable asset table without the OpenStreetMap rows. Per-source terms and the attribution lines to keep are in [`LICENSE-DATA.md`](LICENSE-DATA.md) (plain language, not legal advice).
- **Cite the map:** Nag, N. (2026). *Global Energy Map* (Version 1.1.0) [Computer software]. https://energymap.marain.space. See [`CITATION.cff`](CITATION.cff) or GitHub's "Cite this repository". To cite a specific view with its source dates, use Share → Cite this view.
- **Code licence:** MIT ([`LICENSE`](LICENSE)).
- **Terms and privacy:** [`/terms`](https://energymap.marain.space/terms) (not advice, no warranty, attribution and acceptable use) and [`/privacy`](https://energymap.marain.space/privacy) (no accounts or cookies; cookieless Vercel analytics; OpenFreeMap tiles). Sources: [`docs/legal/`](docs/legal/).

## Run it locally

```bash
pnpm install
pnpm dev                                   # http://localhost:3000 (predev copies the self-hosted DuckDB files)

# Data pipeline (Python via uv; sources pinned in scripts/common/sources.py)
uv sync
uv run python -m scripts.build_all --ingest   # first time: download pinned sources, then build
uv run python -m scripts.build_all            # rebuild public/data/ from data/raw/ — byte-identical reruns

# Tests
pnpm lint && pnpm typecheck && pnpm test      # ESLint, tsc, Vitest
uv run python -m pytest tests/python          # transforms, schemas, data integrity
pnpm build && CI=1 pnpm test:e2e              # Playwright against a production build (~15 min)
```

**Stack:** Next.js 16, React 19, TypeScript strict; deck.gl 9 inside MapLibre (OpenFreeMap basemap); Parquet read in the browser by hyparquet. DuckDB-WASM is self-hosted and loaded only on `/query` (a SQL console over the same catalog), never on the map's load path. There is no backend: data files are served as static assets with immutable, content-versioned caching. The build-time pipeline is Python (pandas, pyarrow, geopandas, duckdb). CI runs lint, typecheck, unit, Python and e2e tests (including an axe accessibility scan), plus a post-deploy smoke test.

## Deploy (Cloudflare Workers)

The site runs on Cloudflare Workers through [vinext](https://www.npmjs.com/package/vinext) (Next.js on Vite) and Cloudflare's `cf` CLI, with no Wrangler; it moved from Vercel in October 2026 and from OpenNext to vinext in December 2026. `cloudflare.config.ts` points at `cloudflare/worker.mjs`, a thin wrapper that handles `/data/*` and `/duckdb/*` itself (year-long caching for `?v=` URLs, byte ranges, and the two DuckDB wasm modules streamed from the R2 bucket `global-energy-map-assets`, because they are over Workers' 25 MiB per-file limit) and passes everything else to vinext. Every page is prerendered at build time (`scripts/check-prerender.mjs` fails the build if one is not) and served from the asset store.

```bash
pnpm dev                         # cf dev (workerd, hot reload)
node scripts/cloudflare/upload-duckdb-wasm.mjs --local   # the wasm into the local R2 bucket, once, for /query
pnpm run preview                 # cf build → wasm into the local R2 → vite preview (workerd)
CI=1 pnpm test:e2e               # the e2e suite against the production build under vite preview
pnpm run deploy                  # cf build → wasm into R2 → cf deploy --prebuilt
scripts/smoke/run.sh <url>       # pages, catalog sizes + sha256, Range reads, one browser check
pnpm exec cf observability tail --worker global-energy-map   # live request log
```

`.github/workflows/deploy.yml` does the same deploy and then runs the smoke workflow. It needs the repo secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`. The app reads no secrets at runtime.

## Project status

Phases 1–10 are complete: layers, scenarios, a correctness pass, consolidation, the product redesign, and launch hardening. Since then: a data-freshness upgrade added live EU gas storage, UN Comtrade recent imports and US shale-region production, and refreshed EI/GOGET/OSM/NETL/BACI to their latest releases; a post-launch UX pass added the `/query` SQL console, country-click profile panel, header search, trade-flow arcs, embed mode, and five more disruption scenarios (Malacca, Suez + SUMED, Bab el-Mandeb, Turkish Straits, Keystone/Enbridge/ESPO), plus partial-severity closures, two scenarios combined at once, and an exporter-side view of any scenario. Since 2026-10-15 every chokepoint scenario also shows observed traffic: IMF PortWatch's AIS-observed tanker transits over the latest 30 days against a year earlier (view-only; a lower bound when ships run with transponders off). Earlier post-launch work (2026-09-11): intra-Gulf Hormuz trade is no longer counted as exposed, LNG attribution uses only terminals in service that year, the map reads Parquet directly in the page (cold load ≈ 1.2 s at 40 Mb/s, down from ≈ 4.9 s), the storage layer drops EPA records that are not bulk storage, and the scenario panel flags BACI gaps for Iran (2019+) and Russia → Belarus (2022+). Most recently (2026-09-21): the year slider is gone from the UI (every layer shows its latest data by default; `?year=` still pins an older view behind an "as of" chip), the copy throughout leads with the scenario question rather than the asset inventory, and every information surface — scenario headline, layer badges, country panel, tooltips — now states the vintage of the data behind it. The history is in [`docs/history.md`](docs/history.md), and the roadmap and review in [`docs/superpowers/specs/`](docs/superpowers/specs/). Candidate next steps (coal, tanker AIS, per-basin production, pipelines as vector tiles) are in [`docs/data-sources.md`](docs/data-sources.md).

Found an error in the data or the method? [Open an issue](https://github.com/narendranag/global-energy-map/issues). The map's error panel pre-fills one.

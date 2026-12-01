// biome-ignore-all format: vendored by ci-sync, formatted for the fleet's template, not for each repo's style
// test-budget.mjs — per-file time budgets over the test runner's own report (docs/TESTING.md, "Speed and reliability" 1).
//
// Usage: node scripts/test-budget.mjs [--vitest FILE]… [--junit FILE]… [--wall SECONDS] [--enforce] [--root DIR]
//   --vitest FILE   a vitest JSON report: `vitest run --reporter=default --reporter=json --outputFile.json=FILE`
//   --junit FILE    a pytest junitxml: `pytest --junitxml=FILE -o junit_family=xunit2 -o junit_duration_report=total`,
//                   so each test's time holds its setup and teardown, where a slow fixture shows up; or vitest's
//                   `--reporter=junit --outputFile.junit=FILE`, whose per-file time also holds beforeAll and afterAll
//   --wall SECONDS  the run's wall clock, timed by the caller (`just test`). It is the only run total vitest's junit
//                   report can give: its <testsuites> time is the sum of every file's, so parallel workers add up.
//                   Without it, a vitest junit run's total is reported as not measured and never fails
//   --enforce       exit 1 when a file or the run is over budget. Without it the report is only printed (CI)
//   --root DIR      what the report's paths are made relative to, and where a file's header comment is read (default: cwd)
//
// A file's time is the larger of its own start-to-end span and the sum of its tests (junit: the sum of its tests, or a
// vitest file's own suite time). vitest's JSON span runs from the file's first test to its last, so it leaves out time spent
// in beforeAll and afterAll: a fixture-heavy file is measured more truly from vitest's junit report.
// Budgets, in seconds: a unit file 1, an integration file 10, the whole run 60 (wall clock: the first file's start to
// the last one's end, so parallel workers don't add up). A file is an integration file when its vitest project is
// named "integration" (when the report says so), or its path matches CI_INTEGRATION_GLOB; otherwise it is a unit file.
// A file whose first lines carry a comment `budget: breadth — <why>` is reported but never fails.
//
// Settings, from .github/ci/config (the nearest one above this script, so an app in a subfolder reads the repo's at the
// root; CI_CONFIG overrides the path; the environment overrides both):
//   TEST_BUDGET_UNIT_S=1  TEST_BUDGET_INTEGRATION_S=10  TEST_BUDGET_RUN_S=60
//   CI_INTEGRATION_GLOB='test/integration/** **/*.int.test.*'   (space separated; `*` stays in a folder, `**` crosses)
//
// Prints the five slowest files, every file over budget, then the run total.
// Exit codes: 0 within budget, or over budget without --enforce · 1 over budget with --enforce · 2 usage or an
// unreadable report

// Vendored by ci-sync into every repo, so the repo's own Biome formatting (quotes, semicolons, line width) is not this file's
// business: the copy would fail `biome check` and the next ci-sync would undo any reformat. Lint still applies. The
// suppression below must be the first line of the file, which is why there is no shebang: run it as `node scripts/test-budget.mjs`.
import { existsSync, readFileSync } from "node:fs";
import { dirname, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const usage =
  "usage: node scripts/test-budget.mjs [--vitest FILE]… [--junit FILE]… [--wall SECONDS] [--enforce] [--root DIR]";
const fail = (msg, code = 2) => {
  console.error(`test-budget: ${msg}`);
  process.exit(code);
};

const args = process.argv.slice(2);
const vitestFiles = [];
const junitFiles = [];
let enforce = false;
let root = process.cwd();
let wallArg;
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--enforce") enforce = true;
  else if (a === "--vitest" || a === "--junit" || a === "--root" || a === "--wall") {
    const v = args[++i];
    if (!v) fail(`${a} needs a value\n${usage}`);
    if (a === "--wall") {
      wallArg = Number(v);
      if (!(wallArg >= 0)) fail(`--wall needs a number of seconds, got ${v}\n${usage}`);
    } else if (a === "--vitest") vitestFiles.push(v);
    else if (a === "--junit") junitFiles.push(v);
    else root = resolve(v);
  } else if (a === "-h" || a === "--help") {
    console.log(usage);
    process.exit(0);
  } else fail(`unknown argument ${a}\n${usage}`);
}
if (vitestFiles.length + junitFiles.length === 0) fail(`no report given\n${usage}`);

// .github/ci/config is shell, assignments only: read the few values wanted, without running it.
function readConfig() {
  // The repo's config: found by walking up from this script, so an app in a subfolder (<dir>/scripts/) reads the one at the root.
  let path = process.env.CI_CONFIG;
  for (let dir = dirname(fileURLToPath(import.meta.url)); path === undefined; dir = dirname(dir)) {
    const up = dirname(dir);
    if (existsSync(join(up, ".github", "ci", "config"))) path = join(up, ".github", "ci", "config");
    else if (up === dir)
      path = join(dirname(fileURLToPath(import.meta.url)), "..", ".github", "ci", "config");
  }
  const out = {};
  if (!existsSync(path)) return out;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    const m = line.match(/^\s*([A-Z_]+)=(?:'([^']*)'|"([^"]*)"|([^\s#]*))/);
    if (m) out[m[1]] = m[2] ?? m[3] ?? m[4] ?? "";
  }
  return out;
}
const config = { ...readConfig(), ...process.env };
function seconds(name, fallback) {
  const raw = config[name];
  if (raw === undefined || raw === "") return fallback;
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) fail(`${name}=${raw} is not a positive number of seconds`);
  return n;
}
const budget = {
  unit: seconds("TEST_BUDGET_UNIT_S", 1),
  integration: seconds("TEST_BUDGET_INTEGRATION_S", 10),
  run: seconds("TEST_BUDGET_RUN_S", 60),
};
const integrationGlobs = (config.CI_INTEGRATION_GLOB || "test/integration/** **/*.int.test.*")
  .split(/\s+/)
  .filter(Boolean);

function globToRegExp(glob) {
  let re = "";
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === "*" && glob[i + 1] === "*") {
      if (glob[i + 2] === "/") {
        re += "(?:.*/)?";
        i += 2;
      } else {
        re += ".*";
        i += 1;
      }
    } else if (c === "*") re += "[^/]*";
    else if (c === "?") re += "[^/]";
    else re += c.replace(/[.+^${}()|[\]\\]/g, "\\$&");
  }
  return new RegExp(`^${re}$`);
}
const integrationRes = integrationGlobs.map(globToRegExp);

function rel(path) {
  const abs = isAbsolute(path) ? path : resolve(root, path);
  const r = relative(root, abs);
  return r.startsWith("..") ? path : r;
}

// files: Map<path, { seconds, project? }>; spans: [seconds] of each report's wall clock.
const files = new Map();
const walls = [];
let unmeasured = false; // a vitest junit report, whose run total is not a wall clock
function add(path, secs, project) {
  const f = files.get(path) ?? { seconds: 0, project: undefined };
  f.seconds += secs;
  f.project ??= project;
  files.set(path, f);
}

for (const file of vitestFiles) {
  let report;
  try {
    report = JSON.parse(readFileSync(file, "utf8"));
  } catch (e) {
    fail(`cannot read the vitest report ${file}: ${e.message}`);
  }
  let first = Number.POSITIVE_INFINITY;
  let last = 0;
  for (const tr of report.testResults ?? []) {
    const span = Math.max(0, (tr.endTime ?? 0) - (tr.startTime ?? 0)) / 1000;
    const sum = (tr.assertionResults ?? []).reduce((s, a) => s + (a.duration ?? 0), 0) / 1000;
    add(rel(tr.name), Math.max(span, sum), tr.projectName ?? tr.project);
    if (tr.startTime != null) first = Math.min(first, tr.startTime);
    if (tr.endTime != null) last = Math.max(last, tr.endTime);
  }
  if (last > first) walls.push((last - first) / 1000);
}

const decode = (s) =>
  s
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&");
const attrs = (tag) =>
  Object.fromEntries([...tag.matchAll(/([\w:.-]+)="([^"]*)"/g)].map((m) => [m[1], decode(m[2])]));
// pytest's classname is the dotted module (and class): with no `file` attribute, take it up to the test_*.py module.
function junitPath(a) {
  if (a.file) return a.file;
  const parts = (a.classname ?? "").split(".");
  const at = parts.findIndex((p) => /^test_|_test$/.test(p));
  return `${(at >= 0 ? parts.slice(0, at + 1) : parts).join("/")}.py`;
}

for (const file of junitFiles) {
  let xml;
  try {
    xml = readFileSync(file, "utf8");
  } catch (e) {
    fail(`cannot read the junit report ${file}: ${e.message}`);
  }
  // vitest's junit reporter has one <testsuite> per file, named by its path, whose time is the whole file, hooks
  // included: that is the file's time. pytest has one suite for the run, and each test's time is summed per file.
  let rest = xml;
  let suiteWall = 0;
  for (const m of xml.matchAll(/<testsuite\b([^>]*)>[\s\S]*?<\/testsuite>/g)) {
    const a = attrs(m[1]);
    if (!/\.(?:[cm]?[jt]sx?|py)$/.test(a.name ?? "")) continue;
    add(rel(a.name), Number(a.time ?? 0));
    suiteWall += Number(a.time ?? 0);
    rest = rest.replace(m[0], "");
  }
  for (const m of rest.matchAll(/<testcase\b[^>]*>/g)) {
    const a = attrs(m[0]);
    add(rel(junitPath(a)), Number(a.time ?? 0));
  }
  // vitest's junit (one suite per file): its <testsuites> time is the sum of the files' times, not a wall clock, so
  // parallel workers add up (78-100 s reported for a 23-31 s run on 4 workers). Only --wall gives this run's total.
  if (suiteWall > 0) {
    unmeasured = true;
    continue;
  }
  // pytest: the <testsuites> time when there is one, else the suites' own.
  const root = rest.match(/<testsuites\b[^>]*>/);
  const rootTime = root ? Number(attrs(root[0]).time ?? 0) : 0;
  const suites = [...rest.matchAll(/<testsuite\b[^>]*>/g)].map((m) => Number(attrs(m[0]).time ?? 0));
  const wall = rootTime > 0 ? rootTime : suites.reduce((sum, t) => sum + t, 0);
  if (wall > 0) walls.push(wall);
}

// A first-lines comment `budget: breadth — <why>`: reported, never failing.
function breadth(path) {
  const abs = resolve(root, path);
  if (!existsSync(abs)) return undefined;
  const head = readFileSync(abs, "utf8").split("\n").slice(0, 12);
  for (const line of head) {
    const m = line.match(/^\s*(?:\/\/|#|\/\*+|\*)\s*budget:\s*breadth\b\s*[—–-]*\s*(.*)$/i);
    if (m) return m[1].replace(/\*\/\s*$/, "").trim() || "no reason given";
  }
  return undefined;
}

const rows = [...files.entries()].map(([path, f]) => {
  const kind =
    f.project === "integration" || integrationRes.some((re) => re.test(path)) ? "integration" : "unit";
  const limit = budget[kind];
  const exempt = f.seconds > limit ? breadth(path) : undefined;
  return { path, kind, seconds: f.seconds, limit, over: f.seconds > limit, exempt };
});
rows.sort((a, b) => b.seconds - a.seconds || (a.path < b.path ? -1 : 1));

const fmt = (s) => `${s.toFixed(s < 10 ? 2 : 1)} s`;
const measured = wallArg !== undefined || walls.length > 0 || !unmeasured;
const total =
  wallArg !== undefined
    ? wallArg
    : walls.length > 0
      ? walls.reduce((s, t) => s + t, 0)
      : rows.reduce((s, r) => s + r.seconds, 0);

console.log(`test-budget: ${rows.length} files`);
console.log("slowest:");
for (const r of rows.slice(0, 5)) {
  console.log(`  ${fmt(r.seconds).padStart(8)}  ${r.kind.padEnd(11)}  ${r.path}`);
}
const over = rows.filter((r) => r.over && r.exempt === undefined);
const exempt = rows.filter((r) => r.over && r.exempt !== undefined);
if (over.length === 0 && exempt.length === 0) console.log("over budget: none");
else console.log("over budget:");
for (const r of over) console.log(`  OVER  ${r.path}: ${fmt(r.seconds)}, ${r.kind} budget ${r.limit} s`);
for (const r of exempt) {
  console.log(`  breadth  ${r.path}: ${fmt(r.seconds)}, ${r.kind} budget ${r.limit} s (${r.exempt})`);
}
const runOver = measured && total > budget.run;
if (measured) console.log(`run total: ${fmt(total)}, budget ${budget.run} s${runOver ? "  OVER" : ""}`);
else
  console.log(
    `run total: not measured (vitest's junit adds up parallel workers; pass --wall SECONDS), budget ${budget.run} s`,
  );

if (enforce && (over.length > 0 || runOver)) {
  console.error(
    "test-budget: over budget (docs/TESTING.md, Speed and reliability 1): fix the slow fixture, or split the file",
  );
  process.exit(1);
}

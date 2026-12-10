# justfile — setup / test / lint / run are the contract every repo keeps (~/claude-computer/docs/DEV-GUIDELINES.md).
# The recipes mirror CI (.github/workflows/ci.yml). Deploys happen on push to main once `ci` is green (deploy.yml),
# not from here.

setup:
    git config core.hooksPath .githooks
    pnpm install
    uv sync

# vinext dev server in workerd (`cf dev`). /query needs the wasm in the local R2 bucket once:
# node scripts/cloudflare/upload-duckdb-wasm.mjs --local
dev:
    pnpm dev

run: dev

# vinext build (`cf build`), the wasm left out of the assets, then the prerender check.
build:
    pnpm build

# The production build served under workerd (vite preview): the local Worker test.
preview:
    pnpm run preview

# Vitest unit tests and the Python pipeline tests. Playwright e2e is separate: `pnpm test:e2e`.
test:
    heavy -- pnpm test
    heavy -- uv run python -m pytest tests/python -q

# ESLint, tsc, ruff (check and format), and the docs in the documentation standard.
lint:
    pnpm lint
    pnpm typecheck
    uv run ruff check scripts tests
    uv run ruff format --check scripts tests
    docs-build --check docs

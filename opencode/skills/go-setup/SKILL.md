---
disable-model-invocation: true
name: go-setup
description: Scaffold a new Go project from the go skill: short interview, then go.mod, mise.toml, .golangci.yml, sqlc.yaml, buf config, the migration and test helpers, and CI.
---

# Go Project Setup

Interview, then write the configuration. Rules come from the `go` skill. Read `go/references/packages.md` and `go/references/linting.md` before writing anything, and copy their current content rather than the examples in this file, which may be older.

## 1. Interview

Ask only what changes the output. Skip a question whose answer is already visible in the repo or was given in the request. Prefer `AskUserQuestion`: one call, all open questions at once.

| Question | Changes |
| --- | --- |
| Shape: web app with bundled UI, HTTP service, CLI, or library? | whether `web/`, Connect and `buf` are written. Web app with bundled UI applies every section below |
| Module path? | `go.mod`, the import prefix in `goimports` `local-prefixes`, `sqlc` and `buf` `go_package` |
| Postgres? | `db/`, `sqlc.yaml`, `internal/store`, `internal/testdb`, Docker in the test job |
| Auth: session cookie, or none yet? | whether an auth interceptor and a login service are scaffolded (`web-app/SKILL.md`, Security rules) |
| CI: GitHub Actions, or none? | whether to write `.github/workflows/ci.yml` |
| Deploy: container, or a bare binary? | the multi-stage `Dockerfile` from `web-app/SKILL.md`, Build order |

Defaults when the user says "just pick": web app with bundled UI, Postgres, session cookie, GitHub Actions, container, latest stable Go.

A web app with bundled UI is the default shape (`web-app/SKILL.md`). Scaffold `web/` with `svelte-setup` afterwards, never by hand.

## 2. Write

State the file list before writing, then write it. Write everything the shape needs, and nothing "for later".

### `go.mod`

`go mod init <module path>`, then `go 1.27` or the latest stable release. Add only the modules the shape needs from `go/references/packages.md`, then pin the generator plugins:

```
go get -tool google.golang.org/protobuf/cmd/protoc-gen-go
go get -tool connectrpc.com/connect/v2/cmd/protoc-gen-connect-go
go get -tool golang.org/x/vuln/cmd/govulncheck
```

`go mod tidy` after the first compile. Commit `go.sum`.

### `mise.toml`

Pins the toolchain and holds the tasks. Read `~/.claude/rule-files/mise-backends.md` first: use registry short names, no `asset_pattern`. `buf`, `sqlc` and `golangci-lint` are registry short names; `govulncheck` is not, so it stays a Go tool dependency. `goose` is a library only.

```toml
[tools]
go = "1.27.0"
node = "24"
buf = "1.76.0"
sqlc = "1.32.0"
golangci-lint = "2.16.0"

[tasks.generate]
description = "Generate protobuf/Connect code and sqlc queries"
run = [
  "buf generate",
  "sqlc generate",
]

[tasks.build]
description = "Build the SPA, then the Go binary that embeds it"
run = [
  "npm --prefix web ci",
  "npm --prefix web run build",
  "go build -o bin/app .",
]

[tasks."dev:web"]
description = "Vite dev server"
run = "npm --prefix web run dev"

[tasks."dev:api"]
description = "Go API with the embedded SPA"
run = "go run ."

[tasks.dev]
description = "Run the SPA dev server and the API together"
run = [{ tasks = ["dev:web", "dev:api"] }]

[tasks.test]
description = "Go tests with the race detector"
run = "go test -race -count=1 ./..."

[tasks.lint]
description = "Lint and format check"
run = [
  "golangci-lint run ./...",
  "golangci-lint fmt --diff",
]
```

`mise.toml` also pins `node`. The `build` and `dev:api` tasks were not run in the proof: the Go binary, `web/` and the embed file were checked separately (`web-app/references/go.md`). Run both once the first `main.go` exists.

### `.golangci.yml`

The file in `go/references/linting.md`, written whole, with `example.com/app` replaced by the module path. Add one `deny` row to `depguard` for every importable package in `go/references/packages.md`, Never allowed. Run `golangci-lint config verify`, then `golangci-lint run ./...`, and fix the findings before the first commit.

### `buf.yaml`, `buf.gen.yaml`, `proto/`

From `web-app/references/connect.md`, Source and generation. Add `proto/<name>/v1/<name>.proto` with one service and one unary method so the first `buf generate` has input. Set `option go_package` to `<module path>/gen/<name>/v1;<name>v1`.

### `sqlc.yaml` and `db/`

From `go/references/database.md`: `sqlc.yaml`, `db/migrations/00001_init.sql` (goose annotations), `db/query.sql`, and `db/db.go` with `Migrate`. Run `sqlc generate`.

### `internal/store` and `internal/testdb`

The wrapper pattern in `go/references/database.md` and the helper in `references/testdb.md`. Add one store test through `testdb.New(t)` so the CI test job exercises a real database from the first commit.

### `main.go`, `internal/api`, `web/embed.go`

`main.go` from `go/references/architecture.md`, Wiring and shutdown, with the handler from `web-app/references/go.md` and the Connect mount from `web-app/references/connect.md`. `web/embed.go` with `//go:embed all:build`, and a placeholder file in `web/build` until the first UI build so `go vet` compiles (`web-app/SKILL.md`, Build order).

### `.github/workflows/ci.yml`

Five jobs: generated code is fresh, UI and Go build, lint, test with the race detector, `govulncheck`. Action versions were checked with `gh api repos/<owner>/<repo>/releases/latest` on 2026-12-25: re-check each before writing, and pin the major tag.

```yaml
name: ci

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  generate-check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: bufbuild/buf-action@v1
        with:
          setup_only: true
      - uses: sqlc-dev/setup-sqlc@v5
        with:
          sqlc-version: "1.32.0"
      - run: buf lint
      - run: buf generate
      - run: sqlc generate
      - run: git diff --exit-code

  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-node@v7
        with:
          node-version: "24"
          cache: npm
          cache-dependency-path: web/package-lock.json
      - uses: actions/setup-go@v7
        with:
          go-version-file: go.mod
      - run: npm ci
        working-directory: web
      - run: npm run build
        working-directory: web
      - run: go build ./...

  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-go@v7
        with:
          go-version-file: go.mod
      - uses: golangci/golangci-lint-action@v10
        with:
          version: v2.16.0

  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-go@v7
        with:
          go-version-file: go.mod
      - run: docker version
      - run: go test -race -count=1 ./...

  govulncheck:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: golang/govulncheck-action@v1
        with:
          go-version-file: go.mod
          go-package: ./...
```

The `test` job needs Docker, which hosted `ubuntu-latest` runners provide. Pin `golangci-lint` to the same version as `mise.toml`. The workflow was parsed with `yq` but never run on GitHub.

## 3. Report

List what was written, then state explicitly:

- the shape and the packages it allows (`go/references/packages.md`);
- that the ban list is enforced by `depguard` in `.golangci.yml` and that `testify` and `go-cmp` imports fail the lint job;
- that `go test -race` and `golangci-lint` gate CI;
- anything the interview deferred (no Postgres yet, no auth, CI skipped);
- what was not run: `mise run build`, the first `buf generate`, the CI workflow.

## Existing projects

Same files, but do not overwrite silently. Read what is there, show a diff of the intended change, and get approval before touching a config the project already has. Banned packages already in `go.mod` are reported as findings, not deleted.

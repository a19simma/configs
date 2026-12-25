# Prescribed packages: allowlist

## The rule

**No module may be added to `go.mod` unless it appears below, or the user has given express permission for that specific module.** If a job is not covered: write it with the standard library, or stop and ask. "It is only one small dependency" is not a reason: every dependency is build time, upgrade risk, audit surface and supply-chain surface.

**Monoculture.** One package per job, organisation-wide. Where two packages do the same work, this file names one and bans the rest, even when the loser fits one project better.

Adding an allowed module still requires:

- `go mod tidy` leaves `go.mod` and `go.sum` committed, and `govulncheck ./...` passes in CI.
- A direct `require` for each module whose packages our code imports. Packages that arrive indirectly (`testify` through testcontainers) stay indirect: `depguard` fails the build if our code imports them.
- A Go generator plugin is pinned with `go get -tool` and run as `go tool <name>`, so `go.mod` records the version. A standalone binary (`buf`, `sqlc`, `golangci-lint`) is pinned in `mise.toml` by its registry short name.

Versions named in this skill were current on 2026-12-25. Check the module page before pinning.

## Standard library jobs

| Job | Use |
| --- | --- |
| HTTP server, routing | `net/http` with `http.ServeMux` (method and wildcard patterns) |
| CSRF for cookie sessions | `http.CrossOriginProtection` |
| JSON | `encoding/json` |
| Logging | `log/slog` |
| Errors | `errors`, `fmt.Errorf` with `%w`, `errors.Join` |
| CLI flags | `flag`. A project with subcommands asks first |
| Config | `os.Getenv` read once in `main` |
| Testing | `testing`, `net/http/httptest`, `testing/synctest` for time |
| Embedding the UI | `embed` |
| Hashing, random, constant-time compare | `crypto/sha256`, `crypto/rand`, `crypto/subtle` |
| Templates for email or text | `text/template` |

## Allowed modules

### `connectrpc.com/connect/v2` and `google.golang.org/protobuf`

The RPC layer and the message runtime. Contract, mounting, errors and generation: `web-app/references/connect.md`. The generators `protoc-gen-go` and `protoc-gen-connect-go` are tools. `buf` is a CI and `mise` tool, not a `go.mod` entry.

### `github.com/jackc/pgx/v5`

The Postgres driver and pool (`pgxpool`). `sqlc` generates against it with `sql_package: pgx/v5`. `database/sql` with `lib/pq` is banned.

### `sqlc` (tool)

The only query layer: SQL files in, typed Go out (`references/database.md`). A tool, pinned in `mise.toml`, not a `go.mod` entry.

### `github.com/pressly/goose/v3`

Schema migrations as numbered SQL files in `db/migrations`, applied from the embedded filesystem at deploy or in tests (`references/database.md`).

### `golang.org/x/sync`

`errgroup` for owned goroutines (`references/architecture.md`). Nothing else from the package without asking.

### `golang.org/x/crypto`

Password hashing (`argon2` or `bcrypt`), and nothing else a standard library package covers. Never write a hash scheme by hand.

### `github.com/prometheus/client_golang`

The metrics library, for the critical-journey counters (`web-app/references/cuj.md`) and request metrics. Labels follow the fixed-label rules there.

### Tests only: `github.com/testcontainers/testcontainers-go` and its `modules/postgres`

A real Postgres per test package (`references/testing.md`). It brings `testify` into `go.sum` as an indirect dependency. Our code never imports it.

## Never allowed

| Banned | Use instead |
| --- | --- |
| `gin`, `echo`, `chi`, `gorilla/mux`, `fiber`, `httprouter`, `goji` | `net/http` `ServeMux` |
| `gorm`, `ent`, `bun`, `xorm`, `sqlx`, `squirrel`, `goqu` | `sqlc` with `pgx` |
| `lib/pq`, `database/sql` drivers for Postgres | `pgx/v5` |
| `zap`, `zerolog`, `logrus`, `glog` | `log/slog` |
| `pkg/errors`, `go-multierror`, `eris`, `xerrors` | `fmt.Errorf` with `%w`, `errors.Join` |
| `testify`, `gocheck`, `ginkgo`, `gomega`, `goconvey` | `testing` |
| `go-cmp`, `go-spew`, `deep` | field comparisons, `slices.Equal`, `maps.Equal`, `proto.Equal` |
| `gomock`, `mockery`, `counterfeiter`, `go-sqlmock` | a hand-written fake; real Postgres for the store |
| `viper`, `envconfig`, `godotenv`, `koanf` | `os.Getenv` in `main` |
| `cobra`, `urfave/cli`, `kingpin` | `flag` (ask for subcommands) |
| `golang-migrate` | `goose` |
| `uuid` modules | Postgres `gen_random_uuid()` and `pgtype.UUID`; ask if the application needs UUIDs in Go |
| `samber/lo`, `golang-collections`, `lodash`-style helpers | the `slices`, `maps` and `cmp` packages |
| `grpc-go` for browser-facing APIs | Connect |

`depguard` in `.golangci.yml` denies the testing and error packages in our code (`references/linting.md`). `go mod graph` and review catch the rest. A transitive appearance in `go.sum` is not a violation; an import line in our code is.

## Ask first

Validation of messages (`protovalidate`), an HTTP client library (use `net/http` first), OpenTelemetry tracing, a job queue, a cache, a UUID package, a CLI framework. Name the job and why the standard library falls short.

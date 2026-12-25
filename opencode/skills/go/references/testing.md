# Testing

Sources: [`testing`](https://pkg.go.dev/testing), [Go blog: subtests](https://go.dev/blog/subtests), [`testing/synctest`](https://pkg.go.dev/testing/synctest), [testcontainers-go](https://golang.testcontainers.org/). The budget per feature is in `~/.claude/rule-files/testing.md`; this file covers how to write the tests.

## Rules

1. **The standard `testing` package only.** `testify`, `go-cmp`, `gomock` and the other packages in `packages.md` are banned, and `depguard` fails the build on an import. Report a failure with `t.Fatalf("got %v, want %v", got, want)`.
2. **Compare by field or with the standard library.** `==` for comparable structs, `slices.Equal`, `maps.Equal`, `errors.Is`, `errors.As`, and `proto.Equal` for messages. `reflect.DeepEqual` is the last resort and never for messages.
3. **Table-driven with subtests**, one `t.Run(name, ...)` per case, each case a struct with `name`, inputs, `want` and `wantErr error`.
4. **`t.Parallel()` in every test and subtest that does not share mutable state.** The `-race` run catches a mistake. Go 1.22 and later give each loop iteration its own variable, so no `tt := tt`.
5. **Use `t.Helper()`, `t.Cleanup`, `t.TempDir()`, `t.Setenv` and `t.Context()`.** Never `time.Sleep` to wait: poll with a deadline, or use `testing/synctest` for code that uses timers.
6. **Fake at the consumer interface** with a hand-written struct. The store is never faked: it runs against real Postgres.
7. **Black-box by default.** Tests live in `package foo_test` and use the exported API. An internal test file (`package foo`) is for a private function whose logic is worth pinning and is named `internal_test.go`.
8. **Tests inject seams as parameters.** `run(ctx, getenv)` takes configuration as an argument (`architecture.md`), a clock is an interface or a `func() time.Time`. No environment variable read by the shipped binary exists only for tests.
9. **A test that creates an external resource uses a unique name and removes it with `t.Cleanup`**, so it can run twice and in parallel.

## Real Postgres

One container per test package, one database per test, cloned from a template. A container per test is slow. A shared database with `TRUNCATE` forbids `t.Parallel`. A template clone is fast and isolates fully.

`internal/testdb` holds the helper; its code is in `go-setup/references/testdb.md`. Its `Main` is called from every `TestMain`:

```go
func TestMain(m *testing.M) {
	os.Exit(testdb.Main(m))
}
```

How it works, in short: `TEST_DATABASE_URL` selects an existing server, otherwise one `postgres:17-alpine` container starts per package. `Main` builds a template database with `db.Migrate` and closes its connections, because `CREATE DATABASE ... TEMPLATE` fails while any session is connected to the template. `testdb.New(t)` clones the template into `t_<pid>_<n>`, returns a `*pgxpool.Pool`, and registers a cleanup that closes the pool and runs `DROP DATABASE ... WITH (FORCE)`. Names go through `pgx.Identifier{name}.Sanitize()`, never string concatenation of a raw value.

The module's own `Snapshot` and `Restore` do not replace this. `Restore` drops and recreates the container's main database, which cuts every other test's connections, and `Snapshot` refuses the default `postgres` database. A template clone has neither limit.

`testcontainers-go` links `testify` into the test binary, so `testify` appears in `go.sum` and in `go list -deps`. Our code never imports it, and `depguard` enforces that.

`go-setup` writes `internal/testdb` once. Packages call it and do not copy it.

## Time

Code that waits uses `testing/synctest`: inside `synctest.Test(t, func(t *testing.T) {...})` the clock is fake and sleeps return at once. Do not use a real `time.Sleep` to wait for a goroutine.

## HTTP

Test handlers through `net/http/httptest` with the real mux from the constructor (`newHandler`), not a hand-picked handler, so routing, the JSON 404 and the origin check run too. Assert status, `Content-Type` and body, not only the status. For the SPA handler's cases see `web-app/references/go.md`.

## Browser

Playwright drives the built binary against a disposable database, from `web/`. Rules, config and the critical-journey tests: `web-app/references/cuj.md` and `verify-harness/SKILL.md`.

## What not to test

The generated code, `sqlc` output, `protoc-gen-go` output, and the standard library. Test your SQL through the store methods that use it.

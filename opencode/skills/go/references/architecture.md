# Architecture

Sources: [Organizing a Go module](https://go.dev/doc/modules/layout), [Effective Go, Concurrency](https://go.dev/doc/effective_go#concurrency), [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments). The web layout of the whole repo is in `web-app/SKILL.md`.

## Layout

One module, one binary by default.

```
go.mod
main.go                 thin: config, wiring, run
internal/
  domain/               types, invariants, no I/O imports
  store/                sqlc output in store/sqlc, hand-written wrapper in store/
  api/                  Connect service implementations, interceptors, the SPA handler
  app/                  use cases, when logic outgrows a handler
proto/  gen/  db/  web/
```

| Path | Role |
| --- | --- |
| `main.go` | read config, build dependencies, call `run(ctx)`, exit |
| `internal/domain` | domain types and rules. Imports only the standard library |
| `internal/store` | the only package that imports the generated queries. Outside it, `pgx` appears in `main` (the pool), `db` and `testdb` |
| `internal/api` | translates between protobuf messages and domain types, maps errors to Connect codes, owns auth |
| `internal/app` | use cases that coordinate stores. Skip it until a handler holds logic beyond translation and one store call |

Every hand-written Go package except `db` and `web` lives under `internal/`: nothing in a web app is a public Go API. A second binary goes in `cmd/<name>/main.go`, and then `main.go` moves to `cmd/app/`. Do not create `pkg/`, `utils/` or `models/`.

**Dependencies point inward.** `api` and `store` import `domain`; `domain` imports neither. A cycle means a type sits in the wrong package.

## Interfaces at the consumer

The package that calls declares the interface, with only the methods it calls. The store does not export an interface.

```go
package api

import (
	"context"

	"example.com/app/internal/domain"
)

type userStore interface {
	GetUser(ctx context.Context, id domain.UserID) (domain.User, error)
}

type Users struct {
	store userStore
}

func NewUsers(store userStore) *Users {
	return &Users{store: store}
}
```

A test passes a fake struct with the one method. A concrete type returned from `store.New` satisfies it with no declaration on the store side.

## Wiring and shutdown

`main` is the only place that builds the graph and reads the environment. `main` calls `os.Exit` on the result of a function that holds the `defer`s, because `os.Exit` skips deferred calls (`gocritic` `exitAfterDefer`). `run` takes the context so a test can drive it.

```go
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"golang.org/x/sync/errgroup"
)

func main() {
	os.Exit(exitCode())
}

func exitCode() int {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, os.Getenv); err != nil {
		slog.Error("exit", "err", err)
		return 1
	}
	return 0
}

func run(ctx context.Context, getenv func(string) string) error {
	addr := getenv("ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}
	srv := &http.Server{
		Addr:              addr,
		Handler:           http.NewServeMux(),
		ReadHeaderTimeout: 5 * time.Second,
	}
	g, gctx := errgroup.WithContext(ctx)
	g.Go(func() error {
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			return fmt.Errorf("serve: %w", err)
		}
		return nil
	})
	g.Go(func() error {
		<-gctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
		defer cancel()
		if err := srv.Shutdown(shutdownCtx); err != nil {
			return fmt.Errorf("shutdown: %w", err)
		}
		return nil
	})
	return g.Wait()
}
```

Rules:

1. `getenv` is a parameter, so a test sets configuration without touching the process environment.
2. The shutdown context derives from `context.WithoutCancel(ctx)`: the parent is already cancelled when shutdown starts.
3. Server timeouts: `web-app/references/connect.md`, Server rules.
4. Close the database pool after the servers stop (`database.md`, rule 7).

## Goroutines

1. **Owner and stop path.** `errgroup.WithContext` for goroutines that can fail, `sync.WaitGroup` for fire-and-collect work. The function that starts a goroutine does not return before it finishes.
2. **Channels carry ownership or signals, mutexes guard state.** A struct with shared state gets a `sync.Mutex` field, unexported, with the fields it guards declared under it.
3. **The sender closes a channel**, never the receiver, and only one sender closes.
4. **A background loop selects on `ctx.Done()`** and uses a `time.Ticker` that it stops with `defer ticker.Stop()`.
5. **Bound concurrency** with `g.SetLimit(n)`. An unbounded `go` per request item is a defect.
6. **Request handlers do not start goroutines that outlive the request** with the request context. Work that must outlive it takes a context from the owner, not `r.Context()`.
7. `go test -race` is the check, and a race it reports is fixed, never excluded.

## Configuration

Read the environment once in `main` into a struct and pass the struct. Required values fail at startup with the variable name in the message. No `viper`, no config file formats beyond what the deploy needs.

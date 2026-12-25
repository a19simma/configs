# `internal/testdb`

The Postgres test helper from `go/references/testing.md`: one container per test package, one database per test, cloned from a template that `db.Migrate` built. Write it whole to `internal/testdb/testdb.go`, replacing `example.com/app` with the module path. Compiled, linted and run with `go test -race` against `postgres:17-alpine` on Go 1.27.0, testcontainers-go v0.45.0 and pgx v5.14.0.

The `TEST_DATABASE_URL` branch (no container) is written to the same shape but has not been run: no local Postgres was available when it was checked. Run it once against a local server before relying on it.

```go
// Package testdb gives each test its own PostgreSQL database cloned from a template.
package testdb

import (
	"context"
	"fmt"
	"net/url"
	"os"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/modules/postgres"

	"example.com/app/db"
)

var (
	adminURL string
	tmplName string
	counter  atomic.Int64
)

// Main starts PostgreSQL (or uses TEST_DATABASE_URL), builds the template database and runs the tests.
// Call it from TestMain as os.Exit(testdb.Main(m)).
func Main(m *testing.M) int {
	ctx := context.Background()

	adminURL = os.Getenv("TEST_DATABASE_URL")
	if adminURL == "" {
		ctr, err := postgres.Run(ctx, "postgres:17-alpine", postgres.BasicWaitStrategies())
		if err != nil {
			fmt.Fprintln(os.Stderr, "testdb: start postgres:", err)
			return 1
		}
		defer func() {
			if termErr := testcontainers.TerminateContainer(ctr); termErr != nil {
				fmt.Fprintln(os.Stderr, "testdb: terminate postgres:", termErr)
			}
		}()
		adminURL, err = ctr.ConnectionString(ctx, "sslmode=disable")
		if err != nil {
			fmt.Fprintln(os.Stderr, "testdb: connection string:", err)
			return 1
		}
	}

	tmplName = fmt.Sprintf("tmpl_%d", os.Getpid())
	if err := createTemplate(ctx); err != nil {
		fmt.Fprintln(os.Stderr, "testdb: create template:", err)
		return 1
	}
	defer func() {
		if err := dropDatabase(ctx, tmplName); err != nil {
			fmt.Fprintln(os.Stderr, "testdb: drop template:", err)
		}
	}()

	return m.Run()
}

func createTemplate(ctx context.Context) error {
	admin, err := pgx.Connect(ctx, adminURL)
	if err != nil {
		return fmt.Errorf("connect admin: %w", err)
	}
	defer func() { _ = admin.Close(ctx) }()

	if _, execErr := admin.Exec(ctx, "CREATE DATABASE "+pgx.Identifier{tmplName}.Sanitize()); execErr != nil {
		return fmt.Errorf("create database: %w", execErr)
	}

	pool, err := pgxpool.New(ctx, urlFor(tmplName))
	if err != nil {
		return fmt.Errorf("open template pool: %w", err)
	}
	defer pool.Close()
	if err := db.Migrate(ctx, pool); err != nil {
		return fmt.Errorf("migrate template: %w", err)
	}
	return nil
}

func dropDatabase(ctx context.Context, name string) error {
	admin, err := pgx.Connect(ctx, adminURL)
	if err != nil {
		return fmt.Errorf("connect admin: %w", err)
	}
	defer func() { _ = admin.Close(ctx) }()

	if _, err := admin.Exec(ctx, "DROP DATABASE IF EXISTS "+pgx.Identifier{name}.Sanitize()+" WITH (FORCE)"); err != nil {
		return fmt.Errorf("drop database %s: %w", name, err)
	}
	return nil
}

func urlFor(database string) string {
	u, err := url.Parse(adminURL)
	if err != nil {
		panic(fmt.Sprintf("testdb: parse admin url: %v", err))
	}
	u.Path = "/" + database
	return u.String()
}

// New clones the template into a fresh database and returns a pool connected to it.
// The pool and the database are removed when t finishes.
func New(t *testing.T) *pgxpool.Pool {
	t.Helper()

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	name := fmt.Sprintf("t_%d_%d", os.Getpid(), counter.Add(1))
	admin, err := pgx.Connect(ctx, adminURL)
	if err != nil {
		t.Fatalf("testdb: connect admin: %v", err)
	}
	defer func() { _ = admin.Close(ctx) }()

	create := "CREATE DATABASE " + pgx.Identifier{name}.Sanitize() + " TEMPLATE " + pgx.Identifier{tmplName}.Sanitize()
	if _, execErr := admin.Exec(ctx, create); execErr != nil {
		t.Fatalf("testdb: create database: %v", execErr)
	}
	t.Cleanup(func() {
		cctx, ccancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer ccancel()
		if dropErr := dropDatabase(cctx, name); dropErr != nil {
			t.Errorf("testdb: %v", dropErr)
		}
	})

	pool, err := pgxpool.New(ctx, urlFor(name))
	if err != nil {
		t.Fatalf("testdb: open pool: %v", err)
	}
	t.Cleanup(pool.Close)
	return pool
}
```

Each package that touches the database has one file:

```go
package store_test

import (
	"os"
	"testing"

	"example.com/app/internal/testdb"
)

func TestMain(m *testing.M) {
	os.Exit(testdb.Main(m))
}
```

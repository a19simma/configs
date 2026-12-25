# Postgres, sqlc and migrations

Sources: [sqlc docs](https://docs.sqlc.dev/), [pgx v5](https://pkg.go.dev/github.com/jackc/pgx/v5), [goose](https://pkg.go.dev/github.com/pressly/goose/v3), [PostgreSQL docs](https://www.postgresql.org/docs/). Tested with sqlc 1.32.0, pgx v5.14.0, goose v3.30.2 and `postgres:17-alpine`.

## Layout

```
db/
  migrations/00001_create_users.sql
  query.sql
  db.go               embeds migrations/*.sql, exports Migrate
sqlc.yaml
internal/store/
  sqlc/               generated, committed
  store.go            hand-written wrapper
```

## Rules

1. **SQL lives in `.sql` files, and `sqlc` turns it into Go.** Never build a query with `fmt.Sprintf` or string concatenation. A dynamic `ORDER BY` or filter becomes a fixed set of named queries, or a query with `sqlc.narg` optional parameters.
2. **sqlc reads the migrations as its schema** (`schema: db/migrations` in `sqlc.yaml`). It ignores the Down sections, so one set of files serves both. There is no second `schema.sql` to keep in sync.
3. **Write column lists, not `SELECT *`.** A new column then changes the result of no query until the query changes.
4. **Generated types stay inside `internal/store`.** The store converts to domain types on the way out (`toDomain`), so `sqlc` structs never reach a handler.
5. **Migrations are forward-only in production.** Each file is numbered, immutable once merged, and applies on top of the last. Write a Down section only for local use. A fix is a new migration.
6. **Run migrations as a deploy step, not on every replica's startup.** `main` accepts a `-migrate` flag that runs `db.Migrate` and exits, and the deploy runs it once before the new version starts. Tests call `db.Migrate` on the template database.
7. **One pool per process**, built in `main` with `pgxpool.New` and closed after the servers stop. The connection string comes from the environment.
8. **A transaction is one function in the store** that begins, runs queries through `Queries.WithTx(tx)`, and commits. The deferred `Rollback` is a no-op after a commit, and its other errors join into the result.
9. **Pass `ctx` to every query.** The `noctx` and `contextcheck` linters check the callers.

## `sqlc.yaml`

```yaml
version: "2"
sql:
  - engine: postgresql
    schema: db/migrations
    queries: db/query.sql
    gen:
      go:
        package: sqlc
        out: internal/store/sqlc
        sql_package: pgx/v5
        emit_empty_slices: true
```

`sql_package: pgx/v5` generates against `pgx` types, and `emit_empty_slices` makes a `:many` query return `[]` instead of `nil`. Install `sqlc` through `mise.toml`, run it with `mise run generate`, and let CI fail on `git diff --exit-code` after generation.

## Queries

```sql
-- name: GetUser :one
SELECT id, email, created_at FROM users WHERE id = $1;

-- name: CreateUser :one
INSERT INTO users (email) VALUES ($1) RETURNING id, email, created_at;

-- name: ListUsers :many
SELECT id, email, created_at FROM users ORDER BY id;
```

The `-- name:` lines are sqlc directives, not comments, so the no-comments rule does not apply to them.

## Migrations

```sql
-- +goose Up
CREATE TABLE users (
    id         bigserial PRIMARY KEY,
    email      text NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- +goose Down
DROP TABLE users;
```

`db/db.go` embeds the files and applies them:

```go
package db

import (
	"context"
	"embed"
	"fmt"
	"io/fs"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

//go:embed migrations/*.sql
var Migrations embed.FS

func Migrate(ctx context.Context, pool *pgxpool.Pool) error {
	sub, err := fs.Sub(Migrations, "migrations")
	if err != nil {
		return fmt.Errorf("sub migrations: %w", err)
	}
	sqlDB := stdlib.OpenDBFromPool(pool)
	defer func() { _ = sqlDB.Close() }()
	provider, err := goose.NewProvider(goose.DialectPostgres, sqlDB, sub)
	if err != nil {
		return fmt.Errorf("new provider: %w", err)
	}
	if _, err := provider.Up(ctx); err != nil {
		return fmt.Errorf("goose up: %w", err)
	}
	return nil
}
```

`fs.Sub` is required: the embed pattern keeps the `migrations/` prefix and goose reads files at the root of the filesystem. Closing the `*sql.DB` that `stdlib.OpenDBFromPool` returns does not close the pool. Calling `Migrate` twice is a no-op. Exported identifiers need doc comments (`style-and-smells.md`); they are omitted here for length.

## Store wrapper and transactions

The wrapper holds the generated `*sqlc.Queries` and the pool, maps errors with `mapErr` (`errors.md`) and converts types:

```go
func (s *Store) CreatePair(ctx context.Context, a, b domain.Email) (users [2]domain.User, err error) {
	tx, err := s.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return users, fmt.Errorf("begin: %w", err)
	}
	defer func() {
		if rbErr := tx.Rollback(ctx); rbErr != nil && !errors.Is(rbErr, pgx.ErrTxClosed) {
			err = errors.Join(err, fmt.Errorf("rollback: %w", rbErr))
		}
	}()

	q := s.q.WithTx(tx)
	for i, email := range [2]domain.Email{a, b} {
		u, qErr := q.CreateUser(ctx, string(email))
		if qErr != nil {
			return users, mapErr("create user", qErr)
		}
		users[i] = toDomain(u)
	}
	if err := tx.Commit(ctx); err != nil {
		return users, fmt.Errorf("commit: %w", err)
	}
	return users, nil
}
```

The deferred rollback ignores `pgx.ErrTxClosed`, which is what it returns after a successful commit. A test inserts a duplicate second row and asserts that the first row is gone (`testing.md`).

## Types

Map Postgres types at the store boundary. Use `text`, `bigint`, `boolean` and `timestamptz` (always with a time zone). A nullable column becomes a `*T` or `pgtype` value in sqlc output and a zero value or a pointer in the domain type, decided once per field. IDs are `bigserial` or `bigint generated always as identity`.

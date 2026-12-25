# Documentation and comments

Sources: [Go Doc Comments](https://go.dev/doc/comment), [Effective Go, Commentary](https://go.dev/doc/effective_go#commentary).

No inline comments in code, tests or config. A comment that explains what the code does means the code needs a better name. Godoc is the exception:

- Every exported identifier has a doc comment that starts with its name and is a full sentence: `// Store persists users in Postgres.`
- A package has one `doc.go` or one package comment starting `// Package store ...`.
- `// Deprecated:` has its own paragraph, per the Go convention.
- `//go:generate` and `//go:embed` are directives, not comments. So are the `-- name:` lines in sqlc query files and the `-- +goose` lines in migrations.
- There is no `//nolint`. A lint that is wrong for the project is configured in `.golangci.yml`, and `nolintlint` flags any `//nolint` that slips in (`linting.md`).

No linter enforces the doc comment on an exported identifier in this setup, so review is the gate. Examples in these references omit doc comments and imports for length; real code carries both.

---
name: go
description: Go coding standards: idiomatic style, package layout, error values, context and goroutine rules, Postgres with sqlc, Connect handlers, the closed package list, golangci-lint config, standard-library tests. Load before writing or editing any .go file, go.mod, .golangci.yml or sqlc.yaml, and when asked whether Go code is idiomatic, which package to use, or how to test it.
---

# Go Best Practices

Standards for the default backend of a web app (`web-app/SKILL.md`). Grounded in [Effective Go](https://go.dev/doc/effective_go), [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments), the [Go standard library docs](https://pkg.go.dev/std), and the [golangci-lint docs](https://golangci-lint.run/).

## Load order

| Question | File |
| --- | --- |
| Is this idiomatic? What smells? | `references/style-and-smells.md` |
| How do I lay out packages, wire dependencies, run goroutines? | `references/architecture.md` |
| How do I write, wrap, map or check an error? | `references/errors.md` |
| How do I query Postgres, migrate, run a transaction? | `references/database.md` |
| How do I test this? | `references/testing.md` |
| Which package for X? Is this one allowed? | `references/packages.md` |
| What lints do I turn on? | `references/linting.md` |
| How do I document this? What comments are allowed? | `references/docs.md` |

Read only the file that answers the question. Do not preload them.

**Scaffolding a new Go project:** read `go-setup/SKILL.md` and follow it. It is user-invoked, so it cannot be fired as a skill; reach it by path. Review a Go diff against the rules here, machine pass first.

The HTTP surface (serving the SPA, mounting Connect, `/api/` rules) lives in `web-app/SKILL.md` and its references, not here.

## Non-negotiables

1. **Standard library first, closed package list.** Only packages in `references/packages.md`, or expressly permitted by the user. Everything else: use the standard library or ask. `depguard` in `.golangci.yml` enforces the ban list.
2. **Errors are values, handled once.** Wrap with `%w` and context, compare with `errors.Is` and `errors.As`, never by string. A function either handles an error or returns it, never both (log and return). Never discard one with `_` without a reason in the doc comment.
3. **`context.Context` is the first parameter of every function that blocks, does I/O or calls one that does.** Never store it in a struct. Never pass `nil`.
4. **Every goroutine has an owner and a stop path.** Start it with `errgroup` or a `sync.WaitGroup`, give it a context, and wait for it before the owner returns. `go test -race` gates CI.
5. **Interfaces belong to the consumer.** Define a small interface where it is used, return concrete types, and accept the interface. No interface with one implementation and no consumer boundary.
6. **Make illegal states unrepresentable.** A named type for each domain concept, a typed constant set with an `exhaustive`-checked `switch` for each closed set, usable zero values. No `bool` flags that select a mode, no `string` for an enum.
7. **SQL goes through `sqlc`, nothing builds a query string.** Real Postgres in tests, no database mocks (`references/database.md`, `references/testing.md`).
8. **`golangci-lint run`, `gofumpt` and `go test -race` gate CI.** Obey a lint or configure it in `.golangci.yml` (`linters.exclusions.rules`). There is no in-code escape: `nolintlint` flags any `//nolint`.

Comments: godoc on every exported identifier, and no inline comments in code, tests or config (`references/docs.md`).

## Reviewing

The rules live in `references/` and nowhere else. Order: machine pass (`go vet`, `golangci-lint`, `go test -race`) → package gate (`go.mod` against `references/packages.md`) → style → architecture → tests. Smells a linter finds are not worth human attention.

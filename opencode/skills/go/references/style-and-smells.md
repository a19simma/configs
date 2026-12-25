# Style and smells

Sources: [Effective Go](https://go.dev/doc/effective_go), [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments), [Go Proverbs](https://go-proverbs.github.io/). `gofumpt` formats; this file covers what the formatter and linters cannot.

## Naming

- Package names are short, lowercase, one word, and not `util`, `common`, `helpers` or `types`. The name is part of every call site: `store.New`, not `store.NewStore`.
- No `Get` prefix on a getter: `u.Email()`, not `u.GetEmail()`. Generated protobuf code keeps `GetX`; call it as generated.
- Initialisms keep one case: `ID`, `URL`, `HTTP`, `userID`, `parseURL`.
- A receiver name is one or two letters of the type, the same on every method. Never `this` or `self`.
- A one-method interface is named for the method: `Reader`, `Closer`, `Clock` for `Now`.
- A package-level name does not repeat the package name: `user.Service`, not `user.UserService`.

## Values and types

1. **Accept interfaces, return concrete types.** The consumer package declares the interface it needs (`references/architecture.md`).
2. **Pointer receivers on any type with a mutating method or a `sync` field**; one receiver kind per type. Copying a type that holds a mutex is a bug; `govet` `copylocks` finds it.
3. **Zero value usable.** `var b strings.Builder` works; a constructor is for a type that needs invariants, and it validates and returns an error.
4. **Domain types over primitives.** `type UserID int64` and `type Email string` with a validating constructor. A function taking two `string` arguments of different meaning is a bug waiting.
5. **Closed set: typed constants and `exhaustive`.**

```go
type Role int

const (
	RoleViewer Role = iota + 1
	RoleEditor
	RoleAdmin
)

func (r Role) CanWrite() bool {
	switch r {
	case RoleViewer:
		return false
	case RoleEditor, RoleAdmin:
		return true
	}
	return false
}
```

Start at `iota + 1` so the zero value is not a valid role. Do not add a `default` that hides a new constant: the `exhaustive` linter fails the build on a missing case, which is the point.

6. **`any` only at a real boundary** (JSON, reflection). A generic function earns its type parameter by being used with two types; do not generalise early.
7. **Slices and maps.** Return an empty slice or `nil` consistently and let callers `len`; do not return `nil` where JSON must show `[]` (`emit_empty_slices` in `sqlc.yaml` covers queries). Copy a slice or map you store from a caller. Pre-size with `make([]T, 0, n)` when `n` is known.
8. **`defer` for release, right after the acquire.** In a loop, call a function that defers, never defer inside the loop body.
9. **`time.Time` and `time.Duration`, never `int` seconds.** Inject a clock (`interface{ Now() time.Time }`) where a test needs one.
10. **`log/slog` with key-value attributes**, not formatted messages: `slog.ErrorContext(ctx, "load user", "user_id", id, "err", err)`.

## Smells

| Smell | Fix |
| --- | --- |
| `panic` in a library or handler | return an error; `panic` only for an impossible state in `main` setup |
| `init()` with side effects, package-level mutable state | build in `main`, pass it down |
| `interface{ ... }` with five methods, defined next to its only implementation | delete it, or move a smaller one to the consumer |
| `func New(opts ...Option)` with one option | a plain argument or a config struct |
| Returning `(T, bool, error)` | a sentinel error or a result type |
| `if err != nil { return err }` with no context, five layers deep | wrap once per layer that adds meaning (`errors.md`) |
| `time.Sleep` in a test or a retry loop | poll with a deadline, or inject a clock |
| `select {}` or a bare `for {}` goroutine with no `ctx.Done()` case | add the stop case |
| `reflect.DeepEqual` on protobuf messages | `proto.Equal` (`DeepEqual` is false after an unmarshal round trip) |
| `map` read and written from two goroutines | a mutex in the owning type, or confine it to one goroutine |
| `http.DefaultClient`, `http.Get` | a client with a timeout, built in `main` |
| `fmt.Sprintf` to build SQL, shell commands or paths from input | sqlc, `exec.Command` argument list, `filepath.Join` after validation |

## Comments

No inline comments in code, tests or config. A comment that explains what the code does means the code needs a better name. Godoc is the exception:

- Every exported identifier has a doc comment that starts with its name and is a full sentence: `// Store persists users in Postgres.`
- A package has one `doc.go` or one package comment starting `// Package store ...`.
- `// Deprecated:` has its own paragraph, per the Go convention.
- `//go:generate`, `//go:embed` and `//nolint:linter // reason` are directives, not comments. A `nolint` carries the linter name and a reason, and the `nolintlint` linter fails the build on a bare one.

# Errors

Sources: [Working with errors in Go 1.13](https://go.dev/blog/go1.13-errors), the [`errors` package](https://pkg.go.dev/errors), [Go Code Review Comments, Error Strings](https://go.dev/wiki/CodeReviewComments#error-strings).

## Rules

1. **An error is handled once.** Handle it (recover, retry, map to a response, log at the top of a request) or return it wrapped. Never log and return.
2. **Wrap with `%w` at each layer that adds meaning**, naming the operation: `fmt.Errorf("get user: %w", err)`. A layer that adds nothing returns the error as is.
3. **Compare with `errors.Is` and `errors.As`**, never `==` against a wrapped error and never by string. The `errorlint` linter checks this.
4. **Messages are lowercase, carry no trailing punctuation and no "failed to".** The chain reads left to right: `create user: insert: duplicate key`.
5. **A kind callers branch on is a sentinel**, declared with `errors.New` in the domain package. **A kind that carries data is a pointer type** with an `Error` method. Nothing else is exported.
6. **Translate at the boundary.** The store turns `pgx` errors into domain errors. The API layer turns domain errors into Connect codes. Neither leaks its vocabulary inward: `domain` never imports `pgx` or `connect`.
7. **Do not discard an error with `_`.** A deliberate discard (`defer func() { _ = admin.Close(ctx) }()`) is allowed where the failure cannot change the outcome, and the doc comment of the function says why.
8. **`panic` is for an impossible state at setup.** A handler never panics on input.
9. **Combine with `errors.Join`**, not a collection package. A deferred `Rollback` joins its error into the named return (`database.md`).

## Domain errors

```go
package domain

import (
	"errors"
	"fmt"
)

var (
	ErrNotFound      = errors.New("not found")
	ErrAlreadyExists = errors.New("already exists")
)

type ValidationError struct {
	Field, Reason string
}

func (e *ValidationError) Error() string {
	return fmt.Sprintf("invalid %s: %s", e.Field, e.Reason)
}
```

Exported identifiers also need doc comments (`style-and-smells.md`, Comments); they are omitted here for length.

## Store boundary

The store maps driver errors once, in one function, and wraps with the operation:

```go
func mapErr(op string, err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("%s: %w", op, domain.ErrNotFound)
	}
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return fmt.Errorf("%s: %w", op, domain.ErrAlreadyExists)
	}
	return fmt.Errorf("%s: %w", op, err)
}
```

`23505` is the Postgres unique-violation code. Name it as a constant when it is used twice.

## API boundary

One function maps every domain error to a Connect code. Anything unmapped becomes `CodeInternal` with a fixed message, and the cause is logged once, here. The message of a wrapped internal error never reaches the client (`web-app/references/connect.md`, Server rules).

```go
func toConnect(ctx context.Context, err error) error {
	var ve *domain.ValidationError
	switch {
	case errors.Is(err, domain.ErrNotFound):
		return connect.NewError(connect.CodeNotFound, "not found")
	case errors.Is(err, domain.ErrAlreadyExists):
		return connect.NewError(connect.CodeAlreadyExists, "already exists")
	case errors.As(err, &ve):
		return connect.NewError(connect.CodeInvalidArgument, ve.Error())
	}
	slog.ErrorContext(ctx, "unhandled error", "err", err)
	return connect.NewError(connect.CodeInternal, "internal error")
}
```

A handler ends with `return nil, toConnect(ctx, err)`. A context error (`context.Canceled`, `context.DeadlineExceeded`) is not an internal error: map it to `CodeCanceled` and `CodeDeadlineExceeded` before the fallback when a handler can see one.

## Testing errors

Assert the kind, not the text: `errors.Is(err, domain.ErrNotFound)`, `errors.As(err, &ve)`. A table-driven test holds a `wantErr error` field (`testing.md`).

# Linting

Sources: [golangci-lint configuration](https://golangci-lint.run/usage/configuration/), [linters](https://golangci-lint.run/usage/linters/), [Go vet](https://pkg.go.dev/cmd/vet), [the race detector](https://go.dev/doc/articles/race_detector). Config tested with golangci-lint 2.16.0 on Go 1.27.0.

## Gates

CI runs all of these and a failure blocks the merge:

| Gate | Command |
| --- | --- |
| Lint | `golangci-lint run ./...` |
| Format | `golangci-lint fmt --diff` (gofumpt and goimports) |
| Race | `go test -race -count=1 ./...` |
| Vulnerabilities | `govulncheck ./...` |
| Generated code is fresh | `buf generate`, `sqlc generate`, then `git diff --exit-code` |

`go vet` runs inside `golangci-lint` through `govet`. `nilaway` is not used.

## `.golangci.yml`

Written whole by `go-setup`. `default: none` so every linter is a decision.

```yaml
version: "2"

run:
  go: "1.27"

linters:
  default: none
  enable:
    - errcheck
    - govet
    - staticcheck
    - unused
    - ineffassign
    - errorlint
    - exhaustive
    - gocritic
    - bodyclose
    - noctx
    - contextcheck
    - sqlclosecheck
    - rowserrcheck
    - nilerr
    - nolintlint
    - depguard
    - gosec
    - copyloopvar
    - intrange
    - perfsprint
  settings:
    govet:
      enable-all: true
      disable:
        - fieldalignment
    exhaustive:
      default-signifies-exhaustive: false
    nolintlint:
      require-explanation: true
      require-specific: true
      allow-unused: false
    depguard:
      rules:
        no-test-helpers-libs:
          list-mode: lax
          files:
            - $all
          deny:
            - pkg: github.com/stretchr/testify
              desc: use the standard testing package
            - pkg: github.com/google/go-cmp
              desc: compare fields, or use slices.Equal, maps.Equal or proto.Equal
  exclusions:
    generated: lax
    paths:
      - ^gen/
      - ^internal/store/sqlc/

formatters:
  enable:
    - gofumpt
    - goimports
  settings:
    goimports:
      local-prefixes:
        - example.com/app
  exclusions:
    generated: lax
    paths:
      - ^gen/
      - ^internal/store/sqlc/
```

## Why each group

| Linters | Catch |
| --- | --- |
| `errcheck`, `errorlint`, `nilerr`, `contextcheck` | a dropped error, `==` or a type assertion on a wrapped error, `return nil` after an error check, a lost context |
| `exhaustive` | a `switch` on a typed constant set that misses a case. `default-signifies-exhaustive: false` so a `default` cannot hide a new constant |
| `govet` with `enable-all` | `copylocks`, `lostcancel`, `printf`, and `shadow`. `fieldalignment` is off: it is noise |
| `staticcheck`, `unused`, `ineffassign`, `gocritic` | bugs, dead code, deprecated API, common mistakes |
| `bodyclose`, `noctx`, `sqlclosecheck`, `rowserrcheck` | an unclosed response body, a request without a context, an unclosed `Rows` |
| `gosec` | injection, weak crypto, file permissions |
| `copyloopvar`, `intrange`, `perfsprint` | outdated loop idioms and wasteful formatting |
| `depguard` | an import of a banned package (`packages.md`, Never allowed). Extend `deny` with every row of that table that has an importable path |
| `nolintlint` | any `//nolint` directive that slips in: it must name the linter, carry a reason and suppress something, and review removes it in favour of config |

## Rules

1. **Obey the lint or configure it.** A rule that is wrong for the project goes into `.golangci.yml`, with the change in the commit message. There is no in-code escape. A `//nolint` also hides every other linter on that line.
2. **Generated code is excluded by path and by header**: `exclusions.generated: lax` plus `^gen/` and `^internal/store/sqlc/`. Paths are regular expressions, anchored.
3. **A new linter goes in with the fix for its findings**, in one commit, never as a warning-only job.
4. **v2 config only.** `version: "2"` is required. Options from v1 such as `check-generated` fail `golangci-lint config verify` and the lint job.
5. **Pin the version** in `mise.toml` and in the CI action input: the same version, so a developer and CI lint with the same linters.
6. **Fix a race, never exclude it.** A flaky test under `-race` is a data race until shown otherwise.
7. **`shadow` is on.** Rename the inner variable (`execErr`, `dropErr`) rather than disabling the check.

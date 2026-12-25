---
name: web-app
description: The shape of a web app: one Svelte SPA in web/, built to static files and embedded in a Go or Rust backend that serves the UI and /api/ from one origin. Load before starting a web app, adding a route, API endpoint or auth to one, wiring the UI build into the backend, or when asked how the UI and backend fit together.
---

# Web app shape

A web app is one repo, one binary and one deploy. The UI is a Svelte 5 SPA in `web/`, built to static files and embedded in the backend. The backend serves the UI and `/api/` from one origin and owns auth, validation, data and secrets. No Node process runs in production.

The SvelteKit docs list this shape as an option and recommend a separate `adapter-node` deployment, citing SEO and first-load cost ([Project types](https://svelte.dev/docs/kit/project-types#Separate-backend)). These apps are tools behind a login, so the rule departs from that advice. A standalone SvelteKit server needs the user's approval and an ADR that says why, such as public pages that need SEO or a fast first paint.

## Choices

This skill owns each choice. Other skills point here. Change one row to change it for every skill.

| Choice | Value | Alternative |
| --- | --- | --- |
| Backend | Go (`references/go.md`; standards in `go/SKILL.md`, scaffold with `go-setup/SKILL.md`) | Rust with axum (`references/rust.md`; standards in `rust/SKILL.md`), when performance is critical or the Rust ecosystem has better support for a critical feature. The project records which reason applies |
| UI framework | SvelteKit with `adapter-static`, client-only | Plain Vite for an app with one or two screens |
| UI delivery | Embedded in the binary | Files beside the binary, only with the user's approval |

## Layout

```
go.mod or Cargo.toml
main.go, internal/ or src/
proto/          .proto files, the API source (Go backend)
gen/            generated Go code, committed
web/            Svelte app; builds to web/build; web/src/gen is generated, committed
buf.yaml, buf.gen.yaml
mise.toml       dev, build, test, live
Dockerfile      one image, multi-stage: UI, then backend
```

## Serving rules

The handler in `references/go.md` or `references/rust.md` implements all four.

1. `/api/` belongs to the backend. Register a catch-all under it that returns a JSON 404, or an unknown API path returns the HTML shell with status 200. Register `/api` too: Go's `ServeMux` otherwise redirects it to `/api/` with an HTML body.
2. An existing file is served as is, with its MIME type. An unknown path gets `200.html` with status 200. A missing file under `_app/` gets 404, never HTML.
3. `_app/immutable/*` is cached for a year with `immutable`. Everything else, the shell included, is `no-cache`.
4. The binary embeds the UI. No directory setting, no second container.

The SPA build holds no `index.html`; the `200.html` fallback serves `/` and every route (`svelte/references/sveltekit.md`). With `prerender` on, pages land as `about.html`, and the handlers serve only exact file names, so a prerendering app needs a handler change (`svelte/references/sveltekit.md`).

## Security rules

1. The backend authorises every request. A hidden button or a client route guard protects nothing.
2. Login uses an `HttpOnly`, `Secure`, `SameSite` session cookie. No token goes in `localStorage`.
3. State-changing requests check `Origin` and a custom header.
4. The bundle is public. It holds no secret.
5. No CORS configuration: one origin needs none.

## API contract

With a Go backend the contract is Protobuf and Connect. The `.proto` files in `proto/` are the source. `buf generate` writes the Go server stubs and the TypeScript client types, and generated code is committed or built in CI, never hand-edited. Handlers mount under `/api/`, one pattern per service, so the JSON 404 catch-all keeps every other `/api/` path. `web/src/lib/api/` wraps the generated client: components call it and never call `fetch`, and it handles 401 and errors once. Setup, mounting, errors and the client wrapper: `references/connect.md`.

Endpoints that are not RPC (health, file download, webhook) stay hand-written JSON, parsed in `web/src/lib/api/` through a `valibot` schema (`typescript/references/packages.md`). A generated type is never re-validated with a second schema.

With a Rust backend there is no sanctioned Connect server. The contract is hand-written JSON, every response parsed through a `valibot` schema in `web/src/lib/api/`. Adopting Connect on Rust needs approval and an ADR.

## Development

Vite serves the UI and proxies `/api` to the backend through `server.proxy` in `vite.config.ts`, beside the plugin config in `svelte/references/sveltekit.md`:

```js
server: { proxy: { '/api': 'http://127.0.0.1:8080' } },
```

The backend must check `Origin` on WebSockets itself: Vite does not check it on proxied upgrades.

## Build order

UI first, then the backend. A missing `web/build` fails compilation in both languages, in `cargo check` and `go vet` as well:

```
error: #[derive(RustEmbed)] folder '…/web/build' does not exist
web/embed.go: pattern all:build: no matching files found
```

CI runs the UI build before `cargo` or `go`. The Dockerfile builds `web/` in its own stage and copies `web/build` into the backend stage.

## Verification

API tests drive the backend. Playwright drives the built binary, not the Vite dev server. See `verify-harness/SKILL.md`.

## Critical user journeys

A project lists 1 to 3 critical user journeys; everything else is tested at a lower level. Each journey gets one `@cuj` Playwright test before merge, server-side event counts in production, and, for a read-only smoke test, a run after each deploy. Production runs select tests by the `@prod-safe` tag, never by excluding tags. Rules, event definitions, config and examples: `references/cuj.md`. How checks are documented and driven: `verify-harness/SKILL.md`.

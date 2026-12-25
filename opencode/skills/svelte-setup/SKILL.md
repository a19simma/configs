---
disable-model-invocation: true
name: svelte-setup
description: Scaffold the Svelte SPA in web/ from the svelte skill: short interview, then the adapter-static or plain Vite config, Tailwind, the root layout, the typed API client, the dev proxy and CI. A SvelteKit server needs approval.
---

# Svelte Project Setup

Interview, then write the configuration. Rules come from the `svelte` skill; the app shape (one binary, backend serves the UI) comes from `web-app/SKILL.md`. Read `web-app/SKILL.md`, `svelte/references/sveltekit.md`, `svelte/references/state.md`, and `svelte/references/styling.md` before writing anything.

**Run `typescript-setup` first.** It owns `tsconfig`, ESLint, Prettier, the dependency gate, and CI. This skill adds the Svelte layer on top and assumes those exist. If they do not, stop and do that first.

## 1. Interview

Ask only what changes the output. Skip a question whose answer is already visible in the repo or was given in the request. Prefer `AskUserQuestion`: one call, all open questions at once.

| Question | Changes |
| --- | --- |
| App or component library? | the SPA in `web/` below, or `@sveltejs/package` and an `exports` surface |
| Backend: Go, or Rust? | the dev proxy target and the API client base. Defaults and reasons: `web-app/SKILL.md`, Choices |
| One or two screens, or more? | plain Vite, or SvelteKit with `adapter-static` (`web-app/SKILL.md`, UI framework) |
| Auth: session cookie, or none yet? | whether the API client's 401 handling and a sign-in route are written now |

Scaffold a standalone SvelteKit server only with the approval and ADR that `web-app/SKILL.md` requires.

Defaults when the user says "just pick": app, Go backend, SvelteKit with `adapter-static`, session cookie, Tailwind.

## 2. Write

State the file list before writing, then write them. All paths are under `web/`.

### Config

SvelteKit 3: the `sveltekit({...})` call in `vite.config.ts` carries `@sveltejs/adapter-static` with `fallback: '200.html'` and nothing speculative; there is no `svelte.config.js`. `src/routes/+layout.ts` sets `ssr = false`, and `package.json` `imports` maps `#lib/*` to `./src/lib/*`. The exact options are in `svelte/references/sveltekit.md`. Plain Vite: `@sveltejs/vite-plugin-svelte` and a router chosen with the user. No preprocessor for CSS. Tailwind plus scoped `<style>` is the whole styling story, per `svelte/references/styling.md`.

### `vite.config.ts`

The Svelte plugin (`sveltekit({...})` or `svelte()`), `@tailwindcss/vite`, and `server.proxy` sending `/api` to the backend, per `web-app/SKILL.md`, Development. Vitest config lives here: a `client` project with the `browser`/jsdom environment matching `*.svelte.test.ts`, and a `server` project for plain `.test.ts`. The split exists because component tests need a DOM and logic tests do not.

### `src/lib/api/`

The wrapper around the generated Connect client, per `web-app/SKILL.md`, API contract and `web-app/references/connect.md`: one module that builds the transport, maps `Unauthenticated` once for unary calls and exports the typed client. Non-RPC endpoints get a function that parses the response through a `valibot` schema (`typescript/references/packages.md`). A Rust backend has hand-written JSON functions only.

### `src/app.css`

Tailwind v4: `@import "tailwindcss"` and an `@theme` block for the design tokens. No `tailwind.config.js`; v4 configures in CSS.

### `src/routes/+layout.svelte`

The shell. `{@render children()}`: a snippet, not a slot.

### `src/routes/+error.svelte`

Written at setup. A project that adds its error boundary after the first production error has already paid for it.

### CI

Add to the workflow `typescript-setup` wrote:

```yaml
- run: pnpm exec svelte-check --fail-on-warnings
- run: "! git ls-files 'src/**/+*.server.*' 'src/**/+server.*' 'src/hooks.server.*' | grep ."
```

`--fail-on-warnings` is the point: the a11y warnings are merge blockers, and without the flag they scroll past. The second step fails on a leftover server route; the build does not catch one (`svelte/references/sveltekit.md`).

## 3. Report

List what was written, then state explicitly:
- that the backend owns auth, validation and secrets, and the bundle holds none;
- that state placement follows the ladder in `state.md`;
- that mutations go through the API client, never `fetch` in a component;
- anything the interview deferred.

## Existing projects

Same files, but do not overwrite silently. Read what is there, show a diff of the intended change, and get approval before touching a config the project already has.

A Svelte 4 project is a migration. Report what is on the old API (stores, slots, `on:` directives, `createEventDispatcher`, `use:` actions) with counts, and propose the migration as its own change. Do not start rewriting components inside a setup task.

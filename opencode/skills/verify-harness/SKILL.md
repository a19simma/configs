---
name: verify-harness
description: Document and build a project's live verification harness so an agent can prove every behaviour through HTTP APIs, or Playwright when no API exists, without a human clicking. Use when starting a project, adding a feature that needs a live check, writing a verify checklist, or when a live check keeps getting handed to the user.
---

# Verify harness

Every behaviour a project promises is checkable by an agent running a command. A check that needs the user's hands is a gap in the harness: record it, then close it.

## The harness doc

Each project keeps `docs/verify.md`, linked from its `AGENTS.md`. It holds:

| Section | Content |
|---|---|
| Targets | Environments and base URLs: local, scratch, live. Which one a check may touch. |
| Actors | Every identity a check needs (admin, member, non-member, bot, anonymous), how a test gets a credential for each, and the fnox name that holds it. Never the value. |
| Fixtures | Scratch repos, orgs, accounts or tenants: how a script creates them, how it removes them, what they are named. Idempotent: a rerun reuses or resets. |
| Drivers | The command per check: `mise run -q verify:<name>`. Each prints PASS or FAIL per assertion and exits non-zero on any FAIL. |
| Behaviour table | One row per promised behaviour: the driver, the expected result, the last run date and result. |
| Gaps | Behaviours with no driver yet, and why. |

## Drive order

1. Public API of the system under test, and of the systems it integrates with (a forge's REST API, a cluster's `kubectl`).
2. Its own HTTP surface with a test credential.
3. Playwright, only for a flow with no API (an OAuth consent screen, a rendered page). Script it as a `mise` task through the `playwright-cli` skill, headless, with the expected text asserted. Save a screenshot on FAIL.
4. Ask the user only for the one step no tool can do (registering an external app, a payment), once, written as a checklist.

## Rules

- Secrets follow the `secrets` skill: a driver reads them through `fnox exec`, never prints them, and pipes a secret between commands rather than holding it.
- A driver asserts, not echoes. Compare the observed value with the expected one and fail on a mismatch. A 200 alone is no assertion.
- Cover the negative path of each rule: the refused actor, the blocked merge, the skipped case.
- A driver creates its own fixtures and names them with a run id, so two runs do not collide and cleanup is a literal-path delete.
- Poll for async results with a bounded loop and a clear timeout message. No bare sleeps as the assertion.
- Tick the matching box in `handoffs/<project>-<branch>-verify.md` only from a driver run, and record the run date.
- When a driver cannot be written because the product lacks a hook (no test identity, no API for the state), file that as a product gap: add the hook, absent from the production build (`web-app/references/cuj.md`, rule 7), or an admin endpoint instead of asking the user to click.

## Done when

`docs/verify.md` exists, each behaviour row names a driver, and `mise run -q verify` runs every driver and exits 0 on a healthy deployment.

Critical journeys and their production checks: `web-app/references/cuj.md`.

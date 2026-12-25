# Critical user journeys

A critical user journey (CUJ) is "a sequence of tasks that is a core part of a given user's experience and an essential aspect of the service" ([SRE workbook, Implementing SLOs](https://sre.google/workbook/implementing-slos/)). The journey event definitions below are our own convention. No Google, Prometheus or OpenTelemetry standard defines them.

`verify-harness/SKILL.md` owns how checks are documented and driven: the behaviour table, actors, fixtures and `mise` tasks. This file owns which checks protect production.

## Rules

1. A project lists 1 to 3 journeys in `docs/verify.md`. Everything else is tested at a lower level.
2. Before merge, one Playwright test per journey, tagged `@cuj`, runs against the built binary and a disposable database, with zero retries.
3. In production the backend counts each journey's events (below) and times each server step.
4. After a deploy, one smoke test runs against the public URL. It starts read-only with no login. A logged-in `@prod-safe` journey is a later opt-in.
5. No scheduled browser runs in production by default. With few users, read the individual failures. No error-ratio paging: 10 requests an hour makes one failure a 10% error rate ([SRE workbook, Alerting on SLOs](https://sre.google/workbook/alerting-on-slos/)).
6. Production runs the tests tagged `@prod-safe`, selected with `--grep @prod-safe`. Never select by excluding tags: an untagged test must never reach production.
7. The binary ships no test-only login route. A runtime flag is not enough ([CWE-489](https://cwe.mitre.org/data/definitions/489.html), active debug code).
8. Production runs keep traces, screenshots, video and HTML reports off. A trace stores login cookies ([Playwright issue 19992](https://github.com/microsoft/playwright/issues/19992)), and the Playwright 1.66 release notes list no trace redaction (checked by search, not a full read). Never upload `storageState`.

## Journey events

The backend emits these events per journey. Define each journey's start and end in `docs/verify.md`.

| Event | Definition | Login example |
| --- | --- | --- |
| Start | The server accepts the first request that shows intent | Redirect to the identity provider issued |
| Success | The final state is committed | Callback valid, session stored |
| Failure | The system ends the attempt: 5xx, timeout, dependency error | Token exchange fails |
| Rejected | A valid refusal, such as bad input | The user denies consent |
| Abandoned | No end event before a deadline | The user closes the tab |

- Abandoned is its own count and is not a failure. Logs cannot tell a failed user from a distracted one.
- Time each server step. Whole-journey time includes the user's thinking.
- A 200 response that carries an error body is a failure. Count outcomes in the handler, not from the status code.
- One counter: `journey_events_total{journey,step,outcome,traffic}`, plus a histogram of step duration. Every label has fixed values: no user id, no email ([Prometheus naming](https://prometheus.io/docs/practices/naming/#labels)). Keep metric cardinality below 10 ([Prometheus instrumentation](https://prometheus.io/docs/practices/instrumentation/#do-not-overuse-labels)), so instrument only the 1 to 3 journeys.
- Export every series at 0 on startup ([avoid missing metrics](https://prometheus.io/docs/practices/instrumentation/#avoid-missing-metrics)).
- The server sets `traffic="synthetic"` from the test user's identity, never from a client header, which can be forged. OpenTelemetry's matching attribute is `user_agent.synthetic.type` with value `test` ([registry](https://opentelemetry.io/docs/specs/semconv/registry/attributes/user-agent/)). Keep synthetic requests in the audit log, labelled, because they are real access. Leave them out of success ratios and product analytics.
- Counters cannot see a broken bundle: the browser sends no API calls and zero events looks like zero users. The post-deploy smoke test covers that.

## Pre-merge

Playwright drives the built binary against a disposable database, never the Vite dev server. The project's `webServer` starts the binary. With `--project=local` only the `@cuj` tests run, one worker, no retries, and traces kept on failure.

Playwright 1.66 added `webServer` per project ([release notes](https://playwright.dev/docs/release-notes)). Always pass `--project=local` or `--project=prod`: with no flag Playwright runs every project.

## After a deploy

One test against the public URL, so DNS, TLS and ingress are covered. It needs no login and writes nothing.

```ts
import { expect, test } from '@playwright/test';

test('site is up', { tag: '@prod-safe' }, async ({ page, request }) => {
  const shell = await page.goto('/');
  expect(shell?.ok()).toBe(true);
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();

  const ping = await request.get('/api/ping');
  expect(ping.status()).toBe(200);

  const login = await request.get('/api/login', { maxRedirects: 0 });
  expect(login.status()).toBe(302);
  expect(login.headers().location).toContain('/authorize');
});
```

The `/api/ping` and `/api/login` paths are placeholders.

A failed smoke test notifies, and you revert in Git. An Argo CD PostSync hook runs after the resources are Healthy, so the new version is already serving. The hook is a notification, not a gate. Rollback is not available on an app with automated sync unless rollback-aware sync is on; check the current Argo CD docs before relying on either.

### Logged-in journey (later opt-in)

Tag a journey `@prod-safe` only when every precondition holds:

1. One dedicated user in its own tenant, with no admin role and no real data. On Forgejo, OAuth2 scopes are not implemented, so create the user with `--restricted` and give it no repositories ([Forgejo OAuth2](https://forgejo.org/docs/latest/user/authentication/oauth2-provider/)).
2. The server suppresses email, webhooks and paid calls for that tenant. The test triggers none.
3. The test touches only data it created. Each record carries a run id, and the test sweeps stale records at the start: cleanup at the end does not run after a crash.
4. One real login through the UI per run, then `storageState` reused within the run. No password grant: RFC 9700 says it "MUST NOT be used" ([RFC 9700](https://datatracker.ietf.org/doc/html/rfc9700#section-2.4)).
5. Credentials live in the secret store (`secrets` skill), reach only the test job, and rotate on a schedule and after any leak.
6. A retry is allowed once in production, the read-only smoke test included, and is recorded. Before merge there are none, so flakes stay visible.

## Config

```ts
import { defineConfig, devices } from '@playwright/test';

const local = 'http://localhost:8080';
const prod = process.env.PROD_URL ?? 'https://prod-url-not-set.invalid';

export default defineConfig({
  testDir: './e2e',
  forbidOnly: !!process.env.CI,
  workers: 1,
  timeout: 30_000,
  reporter: process.env.CI ? [['line'], ['junit', { outputFile: 'results/junit.xml' }]] : 'list',
  projects: [
    {
      name: 'local',
      grep: /@cuj/,
      retries: 0,
      webServer: { command: './bin/app', url: `${local}/api/ping`, reuseExistingServer: !process.env.CI },
      use: { ...devices['Desktop Chrome'], baseURL: local, trace: 'retain-on-failure' },
    },
    {
      name: 'prod',
      grep: /@prod-safe/,
      retries: 1,
      use: { ...devices['Desktop Chrome'], baseURL: prod, trace: 'off', screenshot: 'off', video: 'off' },
    },
  ],
});
```

Add `playwright/.auth` to `.gitignore` once a logged-in journey exists. The Playwright image holds browsers but not the Playwright package: build an image from it with a lockfile and keep both versions equal.

## Not default

- Browser RUM: OpenTelemetry calls browser instrumentation "experimental and mostly unspecified". A small endpoint that counts frontend errors covers part of the gap.
- Scheduled browser runs, when an unnoticed outage between deploys would hurt someone: alert after two consecutive failures and when no run has succeeded for two intervals, and make the job idempotent.

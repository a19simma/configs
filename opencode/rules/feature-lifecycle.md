# Feature lifecycle

Each feature carries a **stage**, a product field that says how settled it is and sets its test evidence. Each user journey carries a **critical** flag, an SRE field that says whether production watches it. The two move independently. Promotion and the critical flag are the user's call, never an agent's.

## User journeys

A **user journey** is the sequence of tasks a user must complete for a feature to be worth anything. Example: for "pods run jobs", one journey is create user, create box, submit job, see the job succeed with its output.

- Each journey is a doc at `docs/journeys/<group>/<name>.md`, named for what the user achieves (`boxes/setup-and-run-job.md`), never numbered. Group by product area; a journey that spans areas sits under the area where it starts. The doc holds the user, the steps, what the user sees at each step, the features it spans, its critical flag, and the journey test that drives it. Change the doc in the same commit as any behaviour change to a step.
- The user names one to three journeys when requesting a feature. An agent drafts the doc; the user confirms it before the test is written.

## Journey tests

A **journey test** drives one journey doc end to end in CI, against the real stack or its closest local stand-in, and asserts every step. It is the feature's definition of done.

- One journey test per journey doc. Lower-level tests cover edge cases and refusals, never a fourth journey.
- A journey test that flakes is a defect in the test or the product, fixed before any other work on that feature.

## Stages

| Stage | Means | Evidence required |
|---|---|---|
| **alpha** | Works on its journeys; may change or be removed | Journey docs written, journey tests green. Unit tests only where the test budget in `testing.md` asks |
| **beta** | Users rely on it; shape is settled | Alpha evidence, plus one integration test per promised refusal and error, plus upgrade and restart survival |
| **ga** | Other features build on it; changes stay compatible | Beta evidence, plus edge tests (what the feature deliberately does not do), a `mutant-review` pass with survivors triaged, and journey tests with no flakes for a month |
| **deprecated** | Scheduled for removal | A removal version and the replacement journey, if any, named in `docs/features.md` |

## Critical journeys

A journey marked **critical** is one whose failure stops the product or loses data. It is a critical user journey (CUJ) and production watches it:

- A synthetic probe runs the journey on a schedule against the live system.
- An SLO on the probe's success rate and latency alerts when it breaks.
- A readiness review, written in the journey doc, answers failure modes, capacity, rollback, and which metric or log shows the journey failing.

The journey test proves the build; the probe proves the deployment. They share the journey doc, not code. A journey can be marked critical at any stage, but its probe and SLO run only once the feature is beta or GA; an alpha feature has no probe.

## Tracking

Each repo keeps `docs/features.md`. Create it on the first feature request that lacks it:

```markdown
# Features

Stages: alpha, beta, ga, deprecated. A promotion appends a History row; it never edits one.

| Feature | Stage | Since | Until | Journeys | Tracking |
|---|---|---|---|---|---|
| managed-boxes | alpha | 0.7.0 | | [setup-and-run-job](journeys/boxes/setup-and-run-job.md) | #42 |

## History

| Feature | Stage | From | To |
|---|---|---|---|
| managed-boxes | alpha | 0.7.0 | |
```

`Since` and `Until` are release versions. `Tracking` links the issue or ADR that holds the feature's decisions.

## Promotion

1. The user asks for a promotion, or an agent proposes one when the next stage's evidence already exists.
2. The agent writes a short promotion report: the evidence for each row of the target stage, linked to tests or runs, and every known gap named.
3. The agent adds the missing evidence test-first, then updates the report.
4. The user approves. Then the agent updates the feature row and appends a History row.

Marking a journey critical follows the same steps, with the probe, SLO and readiness review as the evidence. Demotion and unmarking go the same way in reverse; tests and journey docs stay.

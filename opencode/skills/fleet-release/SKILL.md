---
name: fleet-release
description: Release fleet. Use to bump the version, tag, wait for the build-box CI job, pin the box image and roll it out, or to run fleet's verify gate.
---

Fleet is a closed pre-alpha project. Its standing authorization covers merge, push, tag and deploy. No other repo has one: stop and ask there.

Never stage `mise.toml`, `fnox.toml` or `tofu/k3s-node`. Stage files by path. Run `git branch --show-current` first and confirm `main`.

## Verify

Run `mise run verify` as a pueue job (`pueue add "mise run verify"`), polled per `~/.claude/agents/runner.md`. Failure handling:

- `layer_pins::a_box_pin_after_a_first_claim_without_one_is_a_mismatch` is known flaky. Rerun once before treating it as a failure.
- On "No space left", run `docker builder prune -af` once, then rerun.

## Release

Each step is done when its criterion holds. Do not start the next step before.

1. **Bump.** With python, set the workspace version in the root `Cargo.toml` to `X.Y.Z`. Done when `git diff` shows only that line.
2. **Lock and check.** Run `pueue add "mise exec -- cargo update --workspace && mise exec -- cargo check --workspace --locked"` through a runner. Done when the job ends `Success`.
3. **Commit, tag, push.** Inline, not through a runner: `git add Cargo.toml Cargo.lock`, `git commit -m "chore: release X.Y.Z"`, `git tag vX.Y.Z`, `git push origin main vX.Y.Z`. Done when `git ls-remote origin vX.Y.Z` prints the tag.
4. **Wait for CI.** A runner waits for the `build-box` job, with a 60 minute deadline. Expect about 30 minutes: about 16 waiting for the one CI runner, about 16 building. The job appears in `actions jobs` only once it starts, so an empty list during the wait is normal. Done when the job is `success`. On failure or deadline, report the log tail and stop.
5. **Pin.** The same runner reads `box image: <ref>` from the job log, runs `deploy/sandbox/pin-image.sh <ref>` and then `infra/check-kinds.sh`, and does not commit. Done when both exit 0.
6. **Commit the pin.** Inline: `git add` the files `git status` lists under `deploy/` and `infra/`, `git commit -m "chore(infra): pin the box image to X.Y.Z"`, `git push origin main`. Done when `git status` is clean of those paths.
7. **Roll out.** Argo CD, in the cluster operator's repo, tracks `infra/` on main and rolls it. Apply nothing by hand. Poll until the image matches `<ref>`:
   `kubectl -n fleet-server get deploy fleet-server -o jsonpath='{.spec.template.spec.containers[0].image}'`
   A transient quota stall while the old pod terminates is expected: keep polling.
8. **Box ready.** Poll `fleet box list` (tab separated). `awk -F'\t' '$1==<box id>{print $4}'` prints the state. Done when it reads ready.

## Forgejo CI

The host is `git.simonmalm.com`. `fj actions runs` does not exist.

- `fj -H git.simonmalm.com actions tasks -r <owner/repo>` lists tasks.
- `fj -H git.simonmalm.com actions jobs -r <owner/repo> <run>` lists jobs. The run id is the task id plus 16 (verified on run 290).
- `fj -H git.simonmalm.com actions logs -r <owner/repo> --job <id>` prints a job log.

Poll states case-insensitively. Brief a runner with the exact commands above and name the deadline.

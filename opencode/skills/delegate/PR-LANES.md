# PR lanes and tracker items

Add each item to the handoff. The Rules and Task steps apply when the agent may open or edit a PR; the tracker bullets apply when the task carries tracker work items.

## Rules (PR lanes)

- When the agent may open or edit a PR, copy the CLAUDE.md "Pull requests" rule into "Rules" verbatim, since a lane may not load it.
- When the agent may open a PR, it pushes its own branch itself, force-push included with `--force-with-lease`, and pushes `pr-assets-simon` normally; it never pushes or force-pushes main or another default branch.

## Task steps (PR lanes)

- When the agent may open a PR, add a "Verify before push" step to "Task", ahead of the first push: run the build, check and lint, run the tests through the `test` subagent, run a review, and fix what they find test-first. Open the PR only when that loop is clean.
- When the agent may open a PR, also add a "PR watch" step to "Task": after each push, poll `gh run list --branch <branch> --json status,conclusion,name,headSha` and the PR's review comments (`gh api repos/<owner>/<repo>/pulls/<n>/comments` and `gh pr view <n> --json comments,reviews`; never `gh pr checks` or `gh pr view --comments`, see the CI note below) on a bounded loop, as a pueue job or backgrounded watcher, never a blocking `--watch`. Deadline: a ready-for-review PR is watched for 20 minutes after opening for check runs and review comments; a draft PR is watched 15 to 20 minutes for check runs, since review bots skip drafts. Restart the window after each push. On a failed check, read its log (`gh run view <id> --log-failed`), fix the cause test-first, commit and push normally. For each review-bot comment, fix it or reply with the reason it does not apply. Repeat until every check is green and every bot comment is resolved, then report. A check that fails for a reason outside the branch (runner, secrets, flake) is reported, not patched.
- When the task carries tracker work items, add these to "Rules":
  - Commit history: one commit per work item, more only for a large item. Name the item in the commit body.
  - Work item by-line: end each commit body with `Plane: <ID>`, which links the PR in Plane.
  - PR title and body: the title carries no work item IDs. The PR body lists each ID in brackets, e.g. `[SM-164] [SM-135]`, under the heading that names the work item.
  - UI changes: for each general UI component fix, the PR description shows a before shot from `main` and an after shot from the branch, at desktop (1440px) and mobile (390px), under a heading that names the work item with its Plane link. Stack the desktop pair vertically; put the mobile pair side by side in a two-column table. Be conservative: one page per fix, the page that shows it best, and skip fixes with no visible change. Take the shots when the work is final, so no later fix leaves them stale. Commit images under `<branch>/` on the orphan branch `pr-assets-simon`, one per user named `pr-assets-<user>` (fetch it, or create it as an orphan if it does not exist yet, add a commit that touches only `<branch>/`, normal push; never force-push it). Lanes share the branch, so keep contention low: commit all of a PR's shots in one commit, push straight after committing, and on a rejected push fetch, rebase that one commit onto the remote tip and push again, at most 5 tries) and link them by commit SHA with `?raw=true`, so later commits never change an old PR's images. Never create a branch per PR. When a later change alters a page an existing shot shows, retake every affected shot, not only the new one. Update the PR body's image links right after the `pr-assets` push; do not wait for CI.
  - Review fixes: fold them into the work item's commit before the first push. After a push, fold them in only when a `--force-with-lease` push of the PR branch is worth it; otherwise add a fix commit.

## CI note

- The fine-grained token cannot read check runs, so `gh pr checks` and `gh pr view --comments` return 403. Read CI with `gh run list --branch <b>` and comments with `gh pr view <n> --json comments,reviews` or `gh api repos/<owner>/<repo>/pulls/<n>/comments`.

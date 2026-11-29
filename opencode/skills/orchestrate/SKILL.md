---
name: orchestrate
description: List every workmux agent session with a status of running, waiting, stalled, complete, merged, idle or gone.
argument-hint: "[worktree-name ...]"
disable-model-invocation: true
---

Show the state of all workmux agents in one table. With arguments, limit it to those worktrees.

## Standing rules

- **Fan out.** Keep five lanes live while independent work lasts. Independent means different files and no needed output from another piece. A finished or retired lane frees a slot: start the next independent piece in the same turn with the `delegate` skill. A slot stays empty only when no independent piece is left, one overlaps a live lane, or one needs the user; the report names which.
- **Take the recommendation.** Answer a lane's question with its recommended option, or your own when it gave none, and tell the user after. Escalate only when the option conflicts with the user's stated goals or the session's task, or when the stakes in CLAUDE.md (cost, security, data loss, outward-facing action without standing approval) match the project's stage. Read the stage from the home repo's AGENTS.md, the project's docs/features.md or its CLAUDE.md. Closed pre-alpha (fleet today) escalates almost nothing: log the choice under Decided. Beta, GA and real user data keep the full list.
- **Use `workmux`** (`status`, `capture`, `send`, `open`, `remove`, `close`, `path`) for every lane action it covers. Raw `tmux` or `docker` fills a gap only, and the report names the gap.
- **Nudge.** Send every stuck lane its answer or a resume note without asking (step 10). Stuck means idle on a question, `waiting` on a prompt that a standing user decision answers, or `stalled`.

## Steps

1. Read state: `lanes-status.sh` prints one line per agent: pane, project/worktree, status and minutes since change, PR and CI on its head, pueue jobs its subagents wait on (`STALE POLL` when finished), and unsent input text. For detail, `workmux status --all --json --git`. Use `jq`; the Bash tool runs bash. Read the Docker data disk with `colima ssh -- df -h /var/lib/docker`: every sandbox shares it, so a reading above 85% is a fault to fix before anything else, never transient.
2. List live panes: `tmux list-panes -a -F '#{session_id}|#S|#I|#W|#{pane_id}|#{pane_current_command}'`.
3. For each worktree on a branch other than the base, check whether it landed: `gh pr list --repo <owner/repo> --head <branch> --state merged --json number,mergedAt` run from `project_path`. If no PR exists, fall back to `git -C <project_path> merge-base --is-ancestor <branch> origin/main` after `git fetch origin main`, and count it only when the branch has commits of its own.
4. For each agent with status `working`, capture it twice, 15 s apart: `workmux capture <name> -n 20`. Compare the spinner line, token count and elapsed timer. Fall back to `tmux capture-pane -p -t %N | tail -20` only for a pane workmux does not track.
5. Classify each agent:

| Status | Rule |
|---|---|
| running | `working`, and the capture changed between the two reads |
| waiting | a permission, trust or question prompt shows in the pane, or status is `waiting` |
| stalled | `working`, but the capture did not change and `elapsed_secs` exceeds 600 |
| complete | `done`, and the last capture holds a final report or a commit |
| idle | `done` or `-` with an empty prompt and no report: the agent never started or lost its prompt |
| merged | the branch has a merged PR, or its commits are in `origin/main`. Wins over complete and idle |
| gone | a state entry exists but its `pane_id` is not in the live pane list |

6. Diagnose every `stalled` agent before reporting it. Check its sandbox in this order: disk full (step 1), pueue daemon dead (`docker exec <container> pueue status` fails on a missing socket, often with a `core` file in the worktree), usage limit (`limit` and a reset time in the capture), a subagent polling a finished job. Done when each stalled row names its cause.
7. Print one table sorted by status (waiting, stalled, running, idle, complete, merged, gone): worktree, project, session id, pane id, status, last activity (from `elapsed_secs`, human readable), unmerged commits from `--git`, and a one-line summary from the pane's last lines.
8. Retire every `merged` lane from this coordinator session; a lane never retires itself. From the project path run `workmux remove <branch>` without `--force`: it stops the sandbox container, kills the tmux target, removes the worktree and deletes the branch, and it refuses dirty work. Then check `docker ps --format '{{.Names}}'` shows no `wm-<branch>-*`; `docker rm -f` a survivor and report the gap. `workmux merge` leaves containers running, so merge with `git` and retire with `remove`. Report a refusal and leave that lane for the user. A squash or rebase merge can leave the branch behind or make the delete refuse; then run `git branch -D <branch>` only after `git -C <path> status --porcelain` came back empty before the remove. Then run `CronList` and edit the retired lane's name out of the `lanes check` cron, deleting any cron that names only retired lanes. After the last retirement run `docker volume prune -f` to drop the anonymous volumes lane tests leave behind. Done when no `merged` lane keeps a session, container, worktree, branch or cron.
9. Under the table, list what needs the user: waiting prompts to answer, stalled agents with their diagnosis, complete worktrees ready for merge, and every refused retirement with git's reason. Name the environment fix this run points to (the allowlist gap, missing step, leaking resource or check that would have spared a lane its trouble) as a change to a skill, script or config, and offer a `retro` on any lane that went wrong. Merge a complete lane only when its REPORT is clean and the home repo's standing authorizations cover it; kill a non-merged lane only when the user asks.
10. Nudge each stuck lane through `lane-send.sh`. First check the pane still runs the agent (`tmux list-panes -t '$id' -F '#{pane_id} #{pane_current_command}'` shows a bare shell when it exited); a lane whose agent exited gets the Restart procedure. If the input box holds text the coordinator did not write, clear it (`tmux send-keys -t %N C-u`, then `C-c` once) and send again.
11. Fill free slots: list the work no lane covers and start each independent piece as a new lane per Fan out. Report what you started and what you left, with the reason.

## Resurrect

When the user asks to bring back `gone` worktrees (after a crash or reboot), touch only the ones named:

1. `workmux open <name>` from the project path recreates the tmux session.
2. Find the `run` pane (window 5) with `tmux list-panes -a`. It runs nushell. Send `claude --continue` and Enter as two separate `tmux send-keys` calls; this resumes the last conversation in that worktree.
3. Wait for the `❯` input line, then `lane-send.sh %N <file>` with a note that the session was restored, any auth or environment facts the agent needs, and the instruction to re-check git status and continue its handoff.
4. Verify with `workmux status <name> --json` and `workmux capture`.

## Restart

When a sandboxed lane needs a fresh container (an allowlist change, a broken session):

1. Write a resume brief to `.workmux/PROMPT-resume.md`: why it restarted, the original brief's path, the report so far, and the next task.
2. In the agent pane, clear the input with `C-u`, send `/exit` and Enter, and wait for the shell prompt.
3. Start the same `workmux sandbox run <worktree> -- <agent command>` the pane ran before (read it with `ps --ppid <pane_pid>`), with no prompt argument.
4. Wait for the `❯` input line, then `lane-send.sh %N .workmux/PROMPT-resume.md`.
5. Done when `lanes-status.sh` shows the lane `working` and its capture shows work on the resume brief.

## Pitfalls

- A lane without `SendMessage` cannot reach its running subagents. Stop one through the TUI: in the lane pane press `Down`, `Down`, `x`, then `Escape`, and confirm with a capture that the subagent row is gone. A fresh subagent picks up a changed brief; a running one never does.
- `colima stop` or `restart` kills every sandbox at once and drops uncommitted work. Interrupt each lane and have it commit first, then use Restart above on each.
- A full Docker disk can corrupt the data filesystem; the kernel then refuses online resize (`dmesg`: "There are errors in the filesystem"). Repair it offline: stop docker and containerd, unmount `/dev/vdb1`, `e2fsck -fy`, `resize2fs`, restart colima.
- End a turn only when every task is blocked or done and every busy agent, pending job or lane has a waiter (a `pueue wait`, a `test` agent, or a cron heartbeat). Make an announced action in the same turn. You only act when woken.
- To wait on an agent, watch the workmux session (`workmux status <name> --json` for `.agents[0].status`, plus `workmux capture`), never an external service such as the PR or CI. `done` means only that the agent is idle: it shows mid-retry too. Treat a lane as finished only when the capture holds a final report, lacks "Waiting for … background agent", and `git -C <worktree> log` shows its commits. Give every watch a deadline.
- After a usage-limit reset or a re-login, `/login` on the host does not reach sandboxed lanes. Restart each stuck lane (Restart above) instead of re-prompting it.
- Until Claude's hooks register the agent, `workmux status` shows none for the worktree: start `claude` through tmux in a shell pane, then switch to `workmux`.
- An agent stuck on a slow command (e.g. `gh` waiting on a locked keyring) keeps `working`. Probe the command yourself with `timeout`, then interrupt the agent and send it the result.
- Session names carry a leading space. Target panes by `%pane_id`, never by `=session` name.
- `elapsed_secs` counts time since the last status change, not runtime. A long `done` time is normal.
- Squash and rebase merges leave `has_unmerged_commits` true locally. Trust the PR state over `--git` for merged.
- `-` status means workmux has no hook state for that pane. Check the capture before calling it idle.

---
name: delegate
description: Hand the current task to a fresh Claude in a new workmux worktree session, with a handoff doc as its brief.
argument-hint: "[branch-name] [instruction for the new session]"
---

Spin off a task into its own workmux worktree and start a Claude agent there with a handoff brief.

## Arguments

- First word, if it looks like a branch name (kebab-case, no spaces), is the branch. Otherwise derive a short kebab-case branch from the task.
- The rest is the instruction: what the new session should do. If absent, infer it from the conversation and state your reading before creating anything.

## Steps

1. **Write the handoff.** `mattpocock-skills:handoff` has `disable-model-invocation`, so the Skill tool cannot call it. Apply its rules directly:
   - Summarise the conversation so a fresh agent can continue, focused on the instruction.
   - Reference specs, ADRs, issues, commits and file paths (`path:line`) instead of copying them.
   - Add a "Suggested skills" section.
   - Redact secrets and personal data.
   - Add a "Task" section with numbered steps and a "Report back" section listing what the agent must report. The agent writes its full report to `.workmux/REPORT.md` in the worktree, rewrites it at each milestone, and names that path in its final message; the orchestrator reads the file, since pane scrollback truncates.
   - Add a "Rules" section: leave the worktree, branch and tmux session in place when done (the coordinator retires them after merge); commit on its own branch, follow the repo CLAUDE.md. The agent never pushes. When it may open a PR, PR-LANES.md sets its push rules.
   - When the agent may open or edit a PR, or the task carries tracker work items, read `PR-LANES.md` in this skill's folder and add every item it lists.
   - Add to "Rules": read `docs/decisions.md` before choosing, decide routine choices without asking (scratch or throwaway paths, local commits on its branch, read-only commands, the recommended option), and append each one as a log entry (question, why it arose, options, answer, `By: agent`); architecture still goes in an ADR the entry links; ask only on cost, data loss, a weaker security boundary or an outward-facing action. Copy the fleet header (`docs/decisions.md` in fleet) when the repo lacks it.
   - Add to "Rules": follow the test budget in `~/.claude/rule-files/testing.md` (one happy path and one test per promised refusal or security boundary, per feature) and run no mutation testing; `mutant-review` covers that on a schedule.
   - Save it to the session scratchpad as `HANDOFF-<branch>.md`.
2. **Create the worktree.** `workmux add <branch> --base main -b`. If the branch or worktree exists and its commits serve the same task, reuse it: `workmux open <branch>`, and tell the brief about the existing commits. Ask only when that work conflicts with the new task.
3. **Place the brief.** `workmux path <branch>`, then copy the handoff to `<worktree>/.workmux/HANDOFF.md`.
4. **Find the target pane.** Get ids from tmux, never names:
   `tmux list-panes -a -F '#{session_id}|#S|#I|#W|#{pane_id}|#{pane_current_command}' | grep <branch>`
   Use the pane in window 1 (`agent`), the sandbox. Use window 5 (`run`, on the host) only when the task needs something the sandbox cannot do, and say why in the report. Keep its `pane_id` (`%N`).
5. **Wait for Claude.** Workmux starts Claude in window 1 by itself (`workmux sandbox run ... claude-pinned`). Never type `claude` there: the dialog swallows the text and Enter picks the default "No, exit", which kills the sandbox. Poll `tmux capture-pane -p -t %N | tail -15` until the `❯` input line shows. On macOS the folder trust pre-seed is skipped (`network-init: /tmp/.claude.json is read-only`), so a trust prompt is expected: confirm the capture shows the "Yes, I trust this folder" option for this worktree path, then send `Down` and `Enter` as two calls. If the pane fell back to a host shell, re-run the `workmux sandbox run` line from its scrollback. Type `claude` by hand only in a window that does not auto-start it.
6. **Send the prompt once.** Write `Read .workmux/HANDOFF.md and carry out the task in it.` to a scratch file and run `~/repos/configs/scripts/lane-send.sh %N <file>` (not on PATH). It pastes, presses Enter until the input box empties, and exits non-zero if the text stays unsent.
7. **Verify pickup.** After about 20 s, check `workmux status <branch> --json`: status must be `working`, or the capture must show a spinner or a context above 0%. Only if both show idle, send the prompt again.
8. **Report** the branch, worktree path, session id, pane id, and the attach command `tmux attach -t '$N'`.
9. **Register a progress check.** Load `CronCreate` via `ToolSearch select:CronCreate,CronList,CronDelete`. Run `CronList`. When a `lanes check` job exists, edit it to add the new lane's name. Otherwise create one every 20 minutes on off-minutes (`7,27,47 * * * *`) with this prompt, naming every live lane:

   ```
   lanes check for lanes <name>, <name>: follow the Coordinator section of the delegate skill. CronDelete this job when none of them is left.
   ```

## Coordinator

The session that ran the steps above owns the lanes until they retire.

- **On each check**: read `.workmux/REPORT.md` of a finished lane. Send a `STALE POLL` lane `pueue job <id> has finished. Read pueue log <id>, stop the agent polling it, and continue.` through `lane-send.sh`. Answer a lane question that a user decision or a gap in your own brief covers, and tell the user after; pass new product and scope questions on. Press Enter once on a prompt you pasted; report unsent text you did not write. Retire merged lanes per orchestrate step 8. Retiring a lane includes `CronList`: remove its name from the `lanes check` prompt, and `CronDelete` any cron that names it, so no cron fires for a retired lane.
- **Check procedure**: run `~/repos/configs/scripts/lanes-status.sh --changed-only`. If it prints nothing, end silently. Otherwise act on what it lists.
- **Standing rules**: fan out to five lanes, take recommendations by project stage, nudge stuck lanes, use `workmux` commands, end a turn only when every busy lane has a waiter, all as in the `orchestrate` skill. Make an announced action in the same turn: "dispatching X" is followed by the call.
- **Side work**: unrelated work gets its own new lane, never a place in an existing lane's queue.
- Pane ids (`%N`) change when a lane restarts. Resolve them at run time with `workmux status <branch> --json | jq -r '.agents[0].pane_id'`; never write a literal `%N` into a cron prompt.

## Pitfalls

- Once Claude runs, send text with `lane-send.sh %N <file>` and read with `workmux capture <branch> -n N` or `lanes-status.sh`. `workmux status <branch> --json` lists the agent's pane only after Claude starts.
- Starting many sessions at once can exhaust the machine: eleven parallel sessions with their test runs crashed it. Count live lanes before `workmux add`; the cap is five.
- `workmux open -P` and `workmux sandbox run ... -- "$(cat brief)"` deliver only the first word of a multi-word prompt. Start `claude` bare and send the brief with `lane-send.sh`.
- Resume (`claude -c`) finds no conversation inside the sandbox. Relaunch with the brief instead.
- Workmux session names carry a leading space (` jwt-alg-pinning`). `tmux -t '=name'` fails even with the space. Target `%pane_id` or `$session_id`.
- Start bare `claude`, wait for the input line, then send: `claude "prompt"` through send-keys before the shell is ready loses the prompt.
- Do not resend blindly. A pane at 0% context right after launch may already be thinking, and a second send gets queued as a duplicate turn. Check status first.
- Windows 1 (`agent`) and 2 (`agent2`) are the sandboxed agent windows; window 5 (`run`) is on the host. Use window 2 for a second agent on the same worktree. Before starting an agent, check windows 1 and 2 for a live Claude on the same worktree, so two agents never share a branch.
- The Bash tool runs bash, not nushell, despite the user's shell setting. Use bash syntax and `jq` for JSON.

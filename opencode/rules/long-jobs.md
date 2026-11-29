# Long jobs

Mechanics for any command that may take over about 30 seconds. The runner agent carries the full pueue procedure (submit, wait, beat, kill).

- Submit with `pueue add --print-task-id`.
- Poll in short bounded slices: read `pueue status --json` for elapsed time and `pueue log` for the last lines, and compare progress against what the job should take.
- Decide at every poll: wait, or abort with `pueue kill` and try another approach. Bias toward early abort and iteration.
- A job with no new output for a few minutes, or running well past its expected time, gets killed and diagnosed instead of waited on.
- Do not rely on `run_in_background`, the Bash timeout, or hooks to catch a stall. They background the command and never kill it.

## Heartbeat

A wait on outside state that can run for hours (an outage, a long CI queue, a slow deploy) gets a `CronCreate` heartbeat beside its `pueue wait`.

- Load the tools with `ToolSearch select:CronCreate,CronList,CronDelete`.
- Pick an off-minute, about hourly.
- The prompt stands alone: what to check, the end condition, the action on success, and a `CronDelete` of itself.
- Shorter waits ride on `pueue wait` alone.
- If CronCreate is missing, tell the user.

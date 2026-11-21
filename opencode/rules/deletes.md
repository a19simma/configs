# Deletes

Copy this rule verbatim into every subagent brief.

- **Deletes**: never put `rm -rf` or `rmdir` inside a loop, a variable-built path, a `$(...)` substitution or a long script. Claude Code's critical-path check cannot be approved by any allow rule or hook, and it stalls subagents and `-p` runs with nobody to answer. Write each delete as its own plain command with a literal, inspectable path (`rm -rf /abs/scratch/dir`), one per line, or use `git worktree remove --force <literal path>` for worktrees. Resolve any variable first in a separate step and print the path before deleting. Write scratch output to a fresh timestamped directory instead of clearing an old one, since the check reads each command statically and a `cd ...; rm ...` or glob in one line resolves against the session directory.

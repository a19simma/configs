# RTK

Bash commands are auto-rewritten to `rtk <cmd>` by the PreToolUse hook. Zero action needed.

Meta commands, call directly: `rtk gain`, `rtk gain --history`, `rtk discover`, `rtk proxy <cmd>`.

Quote globs in grep, rg and kubectl args (`--include='*.rs'`) or use `git grep -- '*.rs'`: zsh aborts the whole command on an unmatched glob.

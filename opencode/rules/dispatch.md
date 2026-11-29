# Dispatch

How to brief and fan out subagents. The one-line hard rules live in `AGENTS.md`.

## Researchers

- Split the question by vertical, one subject, library or service each. A question spanning React, Postgres and Terraform is three researchers.
- Dispatch one `researcher` per vertical in a single message so they run in parallel.
- Scope each brief to its own subject so the reports stay independent.
- Present the aggregated findings in the researchers' own format (the `researcher` skill defines it): every claim carries its link inline, load-bearing lines stay verbatim as quotes, every source is labelled by kind (source code, maintainer, official docs, blog), and anything a researcher could not verify is repeated as unverified. Carry their links and quotes through intact, since a summary that drops them is the part the user cannot check.
- End the answer with a `Read more` line: the one page to open to keep reading, labelled by kind and linked, one per subject researched.

## Runners

1. Write the high-level steps in sequence.
2. Draw the dependency graph between them: which steps need an earlier step's output, which touch the same files.
3. Dispatch every independent step as its own `runner` in parallel, one message, as many as the graph allows. Run dependent steps in their required order. Steps writing the same file are dependent, never parallel.
4. Read-only inspection (`ls`, `cat`, `grep`, `git status`/`diff`/`log`) stays inline.
5. A runner never reads credential or env files (`~/.config/<tool>`, `.env`, key files, secrets). The brief names what to skip, and the runner reports the need instead.
6. The runner may refuse git writes: run those inline.

## Reviews

- Large or important feature: all five agents in parallel, then aggregate findings: `review` (standards + spec), `review-bugs` (defect hunting), `review-security` (OWASP/CVSS), `review-architecture` (structural simplification), `review-docs` (comments, docs, claims). A small or targeted review takes a single agent.
- Keep each agent's scope small enough to read in full. When a diff or audit spans several verticals, dispatch one instance per vertical per review agent, in one message.
- A vertical is a CONTEXT.md context, else a workspace member or package, else a top-level directory. Split a large one by subdirectory, keeping directories that reference each other by path together.
- Give each instance the fixed point and its vertical's paths. Give `review-docs` the mode too (diff or audit).
- Keep 20 or fewer agents running at once, counting their own subagents. Run further verticals in a later wave.

## Deletes in briefs

Claude Code's critical-path check cannot be approved by any allow rule or hook, and it stalls subagents and `-p` runs with nobody to answer. The check reads each command statically, so a `cd ...; rm ...` or a glob in one line resolves against the session directory. Hence: each delete is its own plain command with a literal, inspectable path (`rm -rf /abs/scratch/dir`), one per line, or `git worktree remove --force <literal path>` for worktrees. Resolve any variable first in a separate step and print the path before deleting. Every subagent brief carries the delete rule verbatim and tells the agent to write scratch output to a fresh timestamped directory instead of clearing an old one.

#!/usr/bin/env bash
set -u

input=$(cat)

read -r -d '' prog <<'JQ'
def seg: "(^|[;&|(`\\s])";
def gitcmd(sub): seg + "git(\\s+-[Cc]\\s+\\S+)*\\s+" + sub + "(\\s|$)";
def args(sub): [match(gitcmd(sub) + "([^;&|\\n]*)"; "g") | .captures[-1].string // ""]
  | map(split(" ") | map(select(length > 0)) | map(gsub("^[\"']|[\"']$"; "")));
def subject_ok:
  (length <= 72)
  and test("^(feat|fix|docs|style|refactor|perf|test|build|ci|chore)(\\([^()\\s]+\\))?!?: [^A-Z\\s]")
  and (test("\\.$") | not);

(.tool_input.command // "") as $c
| (.cwd // "") as $cwd
| [
  ( if ($c | test(gitcmd("commit"))) then
      ( if ($c | test("co-authored-by|signed-off-by|generated with claude code"; "i")) then
          "DENY:Commit message carries attribution (Co-Authored-By, Signed-off-by or Generated with Claude Code). Remove it; the message holds the semantic subject and an optional short body only."
        elif any(($c | args("commit"))[][]; . == "--signoff" or test("^-[a-zA-Z]*s[a-zA-Z]*$")) then
          "DENY:--signoff adds a Signed-off-by trailer. Commit without it."
        elif ($c | test("<<|\\s-F\\s|\\s--file[=\\s]")) then empty
        else
          ([ $c | match("(?:^|\\s)(?:-[a-zA-Z]*m|--message)(?:=|\\s*)(\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*')"; "g") ]
           | if length == 0 then empty
             else (.[0].captures[0].string | .[1:-1] | split("\n")[0]) as $s
             | if ($s | test("^\\$\\(")) then empty
               elif ($s | subject_ok) then empty
               else "DENY:Commit subject \"\($s)\" breaks the semantic format. Write type(scope): subject with type in feat fix docs style refactor perf test build ci chore, scope optional, a lowercase imperative subject, no trailing period, 72 characters or fewer."
               end
             end)
        end )
    else empty end ),
  ( ($c | args("push"))[] as $a
    | ($a | map(select(startswith("-") | not))) as $pos
    | if ($a | index("--tags")) or ($a | index("--follow-tags")) then
        "DENY:Pushing tags is reserved for the user. Push the branch without --tags."
      elif ($a | index("--all")) or ($a | index("--mirror")) then
        "DENY:--all and --mirror push the default branch. Push one named feature branch."
      elif ($pos[1:] | any(test("(^|[:+]|refs/heads/)(main|master)$"))) then
        "DENY:Pushing to main or master is reserved for the user. Push a feature branch."
      elif ($pos | length) <= 1 then "CHECKBRANCH:" + $cwd
      else empty end ),
  ( ($c | args("tag"))[] as $a
    | if ($a | length) == 0 then empty
      elif ($a | any(test("^(-l|--list|-n[0-9]*|--contains|--no-contains|--points-at|--merged|--no-merged|--sort.*|--format.*|-v|--verify|--column.*|-i|--ignore-case)$"))) then empty
      else "DENY:Creating tags is reserved for the user. Leave tagging to them." end ),
  ( if ($c | test(seg + "(sudo\\s+)?(rm\\s+(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)|rmdir)(\\s|$)"))
       and ($c | test("\\$\\(|`|\\$[A-Za-z_{]|(^|[;&|\\s])(for|while|until)\\s|\\beach\\s*\\{"))
    then "DENY:Recursive delete combined with a substitution, variable or loop. Claude Code's critical-path check stalls on it. Resolve the path first, print it, then run one plain delete per line with a literal absolute path (rm -rf /abs/path) or git worktree remove --force <literal path>."
    else empty end ),
  ( if ($c | test(seg + "gh\\s+pr\\s+(create|edit)(\\s|$)")) then
      ( if ($c | test("generated with \\[?claude code|claude\\.ai/(code|chat)"; "i")) then
          "DENY:PR body carries attribution or a Claude session link. Remove the Generated with Claude Code line and any claude.ai link."
        else
          ($c | [match("(?:--body-file[=\\s]\\s*|\\s-F\\s+)(\"[^\"]*\"|'[^']*'|\\S+)"; "g") | .captures[0].string | gsub("^[\"']|[\"']$"; "")] | .[] | "BODYFILE:" + .)
        end )
    else empty end )
  ]
| .[]
JQ

deny() {
  jq -cn --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

while IFS= read -r line; do
  case "$line" in
    DENY:*) deny "${line#DENY:}" ;;
    CHECKBRANCH:*)
      dir=${line#CHECKBRANCH:}
      [ -n "$dir" ] || dir=.
      branch=$(git -C "$dir" branch --show-current 2>/dev/null) || branch=""
      case "$branch" in
        main|master) deny "Bare git push on branch $branch pushes the default branch, which is reserved for the user. Push a feature branch." ;;
      esac ;;
    BODYFILE:*)
      f=${line#BODYFILE:}
      [ "$f" = "-" ] && continue
      case "$f" in "~/"*) f="$HOME/${f#\~/}" ;; esac
      if [ -f "$f" ] && grep -qiE 'generated with \[?claude code|claude\.ai/(code|chat)' "$f"; then
        deny "PR body file $f carries attribution or a Claude session link. Remove the Generated with Claude Code line and any claude.ai link."
      fi ;;
  esac
done < <(printf '%s' "$input" | jq -r "$prog" 2>/dev/null)

exit 0

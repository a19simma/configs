#!/usr/bin/env bash
set -euo pipefail

changed_only=0
reminder_secs=3600
state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/lanes-status
disk_threshold=85

while (($#)); do
  case $1 in
    --changed-only) changed_only=1 ;;
    --reminder-secs) reminder_secs=$2; shift ;;
    --state-dir) state_dir=$2; shift ;;
    -h | --help)
      echo "usage: lanes-status.sh [--changed-only] [--reminder-secs N] [--state-dir DIR]"
      exit 0
      ;;
    *) echo "lanes-status.sh: unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done
[[ $reminder_secs =~ ^[0-9]+$ ]] || { echo "lanes-status.sh: --reminder-secs needs a non-negative integer" >&2; exit 2; }

pueue_json=$(pueue status --json)

job_state() {
  jq -r --arg id "$1" '.tasks[$id].status // {} | keys[0] // "missing"' <<<"$pueue_json"
}

pr_summary() {
  local repo_path=$1 branch=$2 pr runs
  [[ $branch == "(detached)" || -z $branch ]] && { echo "-"; return; }
  pr=$(cd "$repo_path" && timeout 20 gh pr list --head "$branch" --state all --limit 1 --json number,state,isDraft \
    --jq '.[0] | if . == null then "" else "#\(.number) \(.state | ascii_downcase)\(if .isDraft then " draft" else "" end)" end' 2>/dev/null || true)
  [[ -z $pr ]] && { echo "no PR"; return; }
  runs=$(cd "$repo_path" && timeout 20 gh run list --branch "$branch" --limit 40 --json headSha,status,conclusion \
    --jq '[.[] | select(.conclusion != "skipped")] | (.[0].headSha // "") as $head | [.[] | select(.headSha == $head) | (if .conclusion == "" then .status else .conclusion end)] | group_by(.) | map("\(length) \(.[0])") | join(", ")' 2>/dev/null || true)
  echo "$pr ci: ${runs:-none}"
}

collect_lanes() {
{ workmux status --all --json --git 2>/dev/null || workmux status --all --json; } | jq -c '.agents[]' | while read -r agent; do
  pane=$(jq -r '.pane_id' <<<"$agent")
  worktree=$(jq -r '.worktree' <<<"$agent")
  project=$(jq -r '.project' <<<"$agent")
  status=$(jq -r '.status' <<<"$agent")
  elapsed=$(jq -r '.elapsed_secs' <<<"$agent")
  branch=$(jq -r '.branch' <<<"$agent")
  repo_path=$(jq -r '.project_path' <<<"$agent")

  if ! tmux display -p -t "$pane" '#{pane_id}' >/dev/null 2>&1; then
    printf '%s\t%s/%s\tgone\n' "$pane" "$project" "$worktree"
    continue
  fi

  screen=$(tmux capture-pane -p -t "$pane")
  waits=""
  while read -r id; do
    [[ -z $id ]] && continue
    state=$(job_state "$id")
    waits+=" job $id=$state"
    [[ $state == Done ]] && waits+="(STALE POLL)"
  done < <(grep -E '^\s+◯ ' <<<"$screen" | grep -o -i -E '(job|task) [0-9]+' | grep -o -E '[0-9]+' | sort -u)

  box=$(awk '{ line[NR] = $0 } /^─/ { prev = cur; cur = NR } END { for (i = prev + 1; i < cur; i++) print line[i] }' <<<"$screen" \
    | sed -e 's/^❯//' | tr -s '[:space:]' ' ' | sed -e 's/^ //' -e 's/ $//' | cut -c1-60)
  grep -q '[[:alnum:]]' <<<"$box" && waits+=" unsent: \"$box\""

  printf '%s\t%s/%s\t%s %dm\t%s\t%s\n' "$pane" "$project" "$worktree" "$status" $((elapsed / 60)) \
    "$(pr_summary "$repo_path" "$branch")" "${waits# }"
done
}

docker_disk() {
  command -v colima >/dev/null 2>&1 || return 0
  local pct
  pct=$(timeout 20 colima ssh -- df -h /var/lib/docker 2>/dev/null | awk 'NR == 2 { sub(/%/, "", $5); print $5 }' || true)
  [[ $pct =~ ^[0-9]+$ ]] && ((pct > disk_threshold)) && echo "DOCKER DISK ${pct}%"
  return 0
}

normalize() {
  awk -F '\t' 'BEGIN { OFS = "\t" } NF >= 3 { sub(/ [0-9]+m$/, "", $3) } { print }'
}

lines=$(collect_lanes)

if ((changed_only == 0)); then
  [[ -n $lines ]] && printf '%s\n' "$lines"
  docker_disk
  exit 0
fi

mkdir -p "$state_dir"
state_file=$state_dir/state.tsv
[[ -f $state_file ]] || : >"$state_file"
now=$(date +%s)
tmp=$(mktemp "$state_dir/state.XXXXXX")
trap 'rm -f "$tmp"' EXIT

declare -A prev_norm=() prev_time=() prev_line=() seen=()
while IFS= read -r entry; do
  [[ -z $entry ]] && continue
  key=${entry%%$'\t'*}
  entry=${entry#*$'\t'}
  stamp=${entry%%$'\t'*}
  rest=${entry#*$'\t'}
  prev_time[$key]=$stamp
  prev_line[$key]=$rest
  prev_norm[$key]=$(normalize <<<"$rest")
done <"$state_file"

if [[ -n $lines ]]; then
  while IFS= read -r line; do
    key=${line%%$'\t'*}
    seen[$key]=1
    norm=$(normalize <<<"$line")
    stamp=$now
    if [[ -v prev_norm[$key] && ${prev_norm[$key]} == "$norm" ]]; then
      stamp=${prev_time[$key]}
      if [[ $norm == *"STALE POLL"* || $norm == *"unsent: "* ]] && ((now - stamp >= reminder_secs)); then
        printf '%s\n' "$line"
        stamp=$now
      fi
    else
      printf '%s\n' "$line"
    fi
    printf '%s\t%s\t%s\n' "$key" "$stamp" "$line" >>"$tmp"
  done <<<"$lines"
fi

for key in "${!prev_line[@]}"; do
  [[ -v seen[$key] ]] && continue
  label=$(cut -f2 <<<"${prev_line[$key]}")
  printf '%s\t%s\tremoved\n' "$key" "$label"
done

mv -f "$tmp" "$state_file"
trap - EXIT
docker_disk

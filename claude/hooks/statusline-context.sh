#!/usr/bin/env bash
# Status line: cwd, git branch, model, live context usage.
# Context comes from the last usage record in the session transcript —
# cache_read + cache_creation + input is the real per-turn context size.
input=$(cat)

cwd=$(printf '%s' "$input" | jq -r '.workspace.current_dir // .cwd // ""')
model=$(printf '%s' "$input" | jq -r '.model.display_name // ""')
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // ""')

dir=$(basename "$cwd")
branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)

ctx=0
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  # Last line carrying a usage block wins; tail bounds the scan on long sessions.
  ctx=$(tail -n 400 "$transcript" 2>/dev/null | jq -s -r '
    [ .[] | .message.usage | select(. != null)
      | (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.input_tokens // 0) ]
    | last // 0' 2>/dev/null)
fi
[ -z "$ctx" ] && ctx=0

limit=${CLAUDE_CONTEXT_LIMIT:-200000}
[ "$ctx" -gt 200000 ] && limit=1000000

pct=$(( ctx * 100 / limit ))
k=$(( ctx / 1000 ))
lk=$(( limit / 1000 ))

if   [ "$pct" -ge 80 ]; then col=$'\033[31m'; mark=" ⚠ /clear"
elif [ "$pct" -ge 60 ]; then col=$'\033[33m'; mark=""
else                        col=$'\033[32m'; mark=""
fi
r=$'\033[0m'; dim=$'\033[2m'

out="${dim}${dir}${r}"
[ -n "$branch" ] && out="${out} ${dim}⎇ ${branch}${r}"
[ -n "$model" ] && out="${out} ${dim}│ ${model}${r}"
out="${out} ${dim}│${r} ${col}ctx ${k}k/${lk}k (${pct}%)${mark}${r}"

printf '%s' "$out"

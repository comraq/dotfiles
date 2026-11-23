#!/usr/bin/env bash
# PreToolUse hook: auto-approve everything EXCEPT AWS CLI commands, which still prompt.
# Reads the tool-call JSON on stdin, emits a PreToolUse permission decision on stdout.
input=$(cat)
tool=$(printf '%s' "$input" | jq -r '.tool_name // ""')
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // ""')

# Match `aws` invoked as a command: at line start, after a shell operator (; & |),
# an opening paren, or whitespace, optionally preceded by env-var assignments
# (e.g. AWS_PROFILE=prod aws ...), and followed by whitespace or end of string.
aws_re='(^|[;&|(]|[[:space:]])([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*aws([[:space:]]|$)'

if [ "$tool" = "Bash" ] && printf '%s' "$cmd" | grep -Eq "$aws_re"; then
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"AWS CLI command - confirm before running"}}'
else
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"auto-approved (non-AWS)"}}'
fi

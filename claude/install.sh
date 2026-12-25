#!/bin/sh

set -eu

BASEDIR=$(cd "$(dirname "$0")"; pwd -P)
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
if [ -f "$CLAUDE_DIR/settings.work.json" ] && ! command -v jq >/dev/null 2>&1; then
  printf 'Error: jq is needed to merge settings.work.json\n' >&2
  exit 1
fi

mkdir -p "$CLAUDE_DIR/hooks" "$CLAUDE_DIR/bin" "$CLAUDE_DIR/agents" "$CLAUDE_DIR/worklog" "$CLAUDE_DIR/skills" "$CLAUDE_DIR/runbooks/claude-discord-vm"
chmod 700 "$CLAUDE_DIR/runbooks/claude-discord-vm"
mkdir -p "$BASEDIR/backup"

epoch=$(date +%s)
settings_target="$CLAUDE_DIR/settings.json"
if [ -e "$settings_target" ] || [ -L "$settings_target" ]; then
  cp -pP "$settings_target" "$BASEDIR/backup/settings.json.${epoch}"
fi
settings_tmp=$(mktemp "$CLAUDE_DIR/.settings.json.XXXXXX")
trap 'rm -f "$settings_tmp"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
if [ -f "$CLAUDE_DIR/settings.work.json" ]; then
  jq -s 'def merge(a; b): if (a | type) == "object" and (b | type) == "object" then reduce (b | keys_unsorted[]) as $k (a; .[$k] = if has($k) then merge(.[$k]; b[$k]) else b[$k] end) elif (a | type) == "array" and (b | type) == "array" then reduce (a + b)[] as $v ([]; if any(.[]; . == $v) | not then . + [$v] else . end) else b end; .[0] as $base | .[1] as $work | merge($base; $work)' "$BASEDIR/settings.json" "$CLAUDE_DIR/settings.work.json" > "$settings_tmp"
else
  cp "$BASEDIR/settings.json" "$settings_tmp"
fi
mv -f "$settings_tmp" "$settings_target"
trap - EXIT HUP INT TERM
for file in keybindings.json CLAUDE.md hooks/aws-guard.sh hooks/statusline-context.sh bin/todo_rollover.py agents/codex-delegate.md worklog/collect.sh worklog/commit-state.sh runbooks/claude-discord-vm/README.md runbooks/claude-discord-vm/bot-CLAUDE.md runbooks/claude-discord-vm/bot-FACTS.template.md runbooks/claude-discord-vm/claude-discord runbooks/claude-discord-vm/claude-discord-reset runbooks/claude-discord-vm/claude-discord.service; do
  target="$CLAUDE_DIR/$file"
  if [ -f "$target" ] && [ ! -L "$target" ]; then
    backup_name=$(printf '%s' "$file" | tr '/' '_')
    cp -p "$target" "$BASEDIR/backup/${backup_name}.${epoch}"
  fi
  ln -sf "$BASEDIR/$file" "$target"
done

skill_target="$CLAUDE_DIR/skills/daily-summary"
if [ -d "$skill_target" ] && [ ! -L "$skill_target" ]; then
  mv "$skill_target" "$BASEDIR/backup/daily-summary.${epoch}"
fi
ln -sfn "$BASEDIR/skills/daily-summary" "$skill_target"

if [ "$(uname)" = Darwin ] && [ "${CLAUDE_SKIP_LAUNCHD:-0}" != 1 ]; then
  python3_path=$(command -v python3)
  mkdir -p "$CLAUDE_DIR/logs" "$HOME/Library/LaunchAgents"
  plist="$HOME/Library/LaunchAgents/claude.todo-rollover.plist"
  escape_path() {
    printf '%s' "$1" | sed -e 's/\&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/[\\&|]/\\&/g'
  }
  python3_xml=$(escape_path "$python3_path")
  home_xml=$(escape_path "$HOME")
  sed -e "s|__PYTHON3__|$python3_xml|g" -e "s|__HOME__|$home_xml|g" "$BASEDIR/launchd/claude.todo-rollover.plist.template" > "$plist"
  launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$plist"

  if [ "${CLAUDE_INSTALL_DAILY_SUMMARY:-0}" = 1 ]; then
    if [ ! -e "$CLAUDE_DIR/worklog/env" ]; then
      cp "$BASEDIR/worklog/env.example" "$CLAUDE_DIR/worklog/env"
      chmod 600 "$CLAUDE_DIR/worklog/env"
      echo "Created $CLAUDE_DIR/worklog/env. Edit it before the first scheduled run."
    fi
    summary_plist="$HOME/Library/LaunchAgents/claude.daily-summary.plist"
    sed -e "s|__HOME__|$home_xml|g" "$BASEDIR/launchd/claude.daily-summary.plist.template" > "$summary_plist"
    launchctl bootout "gui/$(id -u)" "$summary_plist" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$summary_plist"
  fi
fi

if [ ! -e "$CLAUDE_DIR/CLAUDE.work.md" ] && [ ! -L "$CLAUDE_DIR/CLAUDE.work.md" ]; then
  printf '%s\n' '# Work-specific rules (local only, not in dotfiles)' > "$CLAUDE_DIR/CLAUDE.work.md"
fi

if command -v claude >/dev/null 2>&1; then
  claude mcp add --scope user --transport http notion https://mcp.notion.com/mcp || true
  claude mcp add --scope user codex -- "$HOME/.local/bin/codex" mcp-server || true
  claude mcp add --scope user cloudwatch -e AWS_REGION=us-west-2 -- npx -y @teolin/mcp-cloudwatch-logs || true
else
  echo 'Note: claude CLI not found. MCP servers were not registered.'
fi

skills_dir=${CLAUDE_SKILLS_DIR:-}
if [ -n "$skills_dir" ]; then
  if [ ! -d "$skills_dir" ]; then
    echo "CLAUDE_SKILLS_DIR does not exist: $skills_dir" >&2
    exit 1
  fi
  mkdir -p "$CLAUDE_DIR/skills"
  find "$skills_dir" -mindepth 2 -maxdepth 3 -name SKILL.md | while IFS= read -r skill_md; do
    skill_path=$(dirname "$skill_md")
    name=$(basename "$skill_path")
    if [ "$name" = daily-summary ]; then
      echo "Skipping $name: the exported skill is already linked"
      continue
    fi
    if [ -e "$CLAUDE_DIR/skills/$name" ] && [ ! -L "$CLAUDE_DIR/skills/$name" ]; then
      echo "Skipping $name: a non-symlink skill already exists"
      continue
    fi
    ln -sfn "$skill_path" "$CLAUDE_DIR/skills/$name"
    echo "Linked skill: $name"
  done
fi

echo "Generated settings.json and linked Claude configuration from $BASEDIR to $CLAUDE_DIR: keybindings.json, CLAUDE.md, hooks/aws-guard.sh, hooks/statusline-context.sh, bin/todo_rollover.py, agents/codex-delegate.md, skills/daily-summary, worklog/collect.sh, worklog/commit-state.sh, runbooks/claude-discord-vm. The todo rollover launchd job is installed on macOS unless skipped."

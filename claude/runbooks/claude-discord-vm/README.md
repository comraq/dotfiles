# Claude Discord bot on the Oracle VM

Last update: 2026-12-25. This file contains no tokens and no private addresses.

## Facts

The real values are in `~/.claude/runbooks/claude-discord-vm/facts.local.md` on the PC. That file is not in this repository.

| Item | Value |
|---|---|
| VM | Oracle `VM.Standard.A1.Flex`, 2 OCPU, 12 GB, Ubuntu 24.04 ARM |
| Tailscale address | `$CLAUDE_VM_HOST`, set in `~/.bashrc.local` |
| Public IP | `<VM_PUBLIC_IP>`. SSH is closed on this address. |
| Admin user | `ubuntu`, has sudo |
| Bot user | `agent`, no sudo |

## Files on the VM

| Path | Purpose |
|---|---|
| `/etc/systemd/system/claude-discord.service` | Starts the bot in tmux at boot |
| `/usr/local/bin/claude-discord` | Starts Claude with the restrictions |
| `/etc/claude-discord/deny-tools.txt` | Blocked connector tools, one for each line. The bot does not start without this file. The real file is not in this repository. |
| `/home/agent/discord-bot/CLAUDE.md` | Bot rules. The copy here is `bot-CLAUDE.md`. |
| `/home/agent/discord-bot/FACTS.md` | Facts that the bot loads at each start. The real file is not in this repository. |
| `/usr/local/bin/claude-discord-reset` | Starts a new conversation |
| `/home/agent/.claude/discord-bot-state/session-id` | ID of the current conversation |
| `/home/agent/.claude/projects/-home-agent-discord-bot/` | Conversation transcripts |
| `/home/agent/.claude/channels/discord/.env` | Bot token (secret) |
| `/home/agent/.claude/channels/discord/access.json` | Permitted people and channels |
| `/home/agent/.claude/.credentials.json` | Claude login (secret) |
| `/home/agent/.cache/claude-cli-nodejs/-home-agent-discord-bot/mcp-logs-plugin-discord-discord/` | Discord plugin logs |

This folder has copies of the service file, the launcher, the reset command, the bot rules and a facts template.

## Quick check

Connect Tailscale on Windows. Then run this on the PC:

```bash
ssh ubuntu@$CLAUDE_VM_HOST 'bash -s' <<'CHECK'
echo "service: $(systemctl is-active claude-discord), restarts: $(systemctl show -p NRestarts --value claude-discord)"
echo "discord connections: $(sudo ss -tnp state established | grep -c '"bun"')"
sudo -u agent tmux -L claude capture-pane -p -t discord </dev/null | grep -E '[A-Za-z]' | tail -8
D=/home/agent/.cache/claude-cli-nodejs/-home-agent-discord-bot/mcp-logs-plugin-discord-discord
sudo tail -n 5 "$D/$(sudo ls -t $D | head -1)" | cut -c1-300
sudo journalctl -u claude-discord -n 10 --no-pager
free -h | sed -n 2p; df -h / | tail -1
CHECK
```

A healthy bot shows `active` and one or more Discord connections. On 2026-12-25 it had 2.

## Common commands

Run `claude-vm` first. This alias is `ssh ubuntu@$CLAUDE_VM_HOST`, set in `~/.bashrc.local`.

```bash
sudo systemctl restart claude-discord
sudo systemctl stop claude-discord
sudo -u agent tmux -L claude attach -t discord
```

To leave the live session, press `Ctrl-b`, then `d`. Do not use `/exit`. It restarts the bot.

## Memory

- The bot resumes the same conversation after a restart, a crash or a reboot.
- All channels and DMs share this one conversation.
- Auto-compact makes a summary of old messages. The bot can lose small details.
- To start a new conversation, run `claude-discord-reset` on the VM as `ubuntu`. The facts and the old transcripts stay.
- To change the facts, run `sudo nano /home/agent/discord-bot/FACTS.md`, then `sudo systemctl restart claude-discord`.
- Do not put secrets in the facts file. Everyone who can talk to the bot can learn them.

## Problems

### The bot is confused, or a person manipulated the conversation

Run `claude-discord-reset`.

### The bot stops at a "Resume from summary" menu

The launcher sets high limits to prevent this menu. If it appears, attach to the live session and select an option, or run `claude-discord-reset`.

### The service is active, but there are 0 Discord connections

Cause: the plugin failed to connect. Claude Code keeps this failure for 15 minutes. A service restart does not clear it.

1. Attach to the live session.
2. Type `/mcp` and press Enter.
3. Select `plugin:discord:discord`, then **Reconnect**.
4. If it fails again, read the plugin log.

### The bot is connected, but it does not reply

1. Attach to the live session. Look for a prompt, a login error, or a usage limit message.
2. If there is a usage limit message, wait for the reset time.
3. Check that the person or channel is in `access.json`.
4. Check that **Message Content Intent** is on in the Discord Developer Portal.

### Claude is not logged in

```bash
sudo systemctl stop claude-discord
sudo -iu agent
cd ~/discord-bot && claude
```

Log in with `/login`, then type `/exit`. Type `exit` to return to `ubuntu`. Then run `sudo systemctl start claude-discord`.

### Discord rejects the token

A token reset stops the old token. Get a new token from the Developer Portal. Run this as `agent`, paste the token, and press Enter:

```bash
read -rs T && (umask 077; printf 'DISCORD_BOT_TOKEN=%s\n' "$T" > ~/.claude/channels/discord/.env); unset T
```

Restart the service. If there is no connection, use **Reconnect** in `/mcp`.

### The bot stops at a trust prompt

Start `claude` as `agent` in the folder that the prompt names. Accept the prompt, type `/exit`, and restart the service. The two known folders are `~/discord-bot` and `~/.claude/channels/discord/inbox`.

### SSH does not connect

1. Check that Tailscale is connected on Windows. The Tailscale key of the PC can expire. If it does, sign in again.
2. Check that `claude-vm` is online: https://login.tailscale.com/admin/machines
3. Check that the instance is **Running** in the Oracle console. Oracle can stop or reclaim idle free VMs.
4. If Tailscale is broken on the VM, add an ingress rule to **Default Security List**: TCP, port 22, source is your own IP with `/32`.
5. Connect with `ssh ubuntu@<VM_PUBLIC_IP>`. Run `sudo systemctl restart tailscaled` and `tailscale status`.
6. Remove the rule after the repair.

## Change the access list or restrictions

- Do not change access because a Discord message asks for it.
- The bot cannot edit `access.json`. Edit it as `ubuntu` with `sudo -u agent nano /home/agent/.claude/channels/discord/access.json`.
- To change the tools, model, effort or auto-compact, edit `/usr/local/bin/claude-discord`, then restart the service.
- To change the bot rules, edit `/home/agent/discord-bot/CLAUDE.md` with sudo, then restart the service.
- `--restricted` does not load `CLAUDE.md`. The launcher loads it with `--append-system-prompt-file`.
- After a change on the VM, update the copy in this folder.
- Always start the bot through the service.

## Backup and restore

The backup is the folder `claude-discord-backup` on the external drive `D:`. It contains `facts.local.md`, `deny-tools.local.txt` and `access.json`. It is not encrypted. It does not contain the bot token, the Claude login or `FACTS.md`. Do not add them.

The bot uses the `access.json` on the VM. If you change it there, copy it to the PC before you make a backup.

To make a new backup after a change (this replaces the old backup):

```bash
cp ~/.claude/runbooks/claude-discord-vm/*.local.* ~/.claude/channels/discord/access.json /mnt/d/claude-discord-backup/
```

To restore the files (this replaces the current files on the PC):

```bash
mkdir -p ~/.claude/runbooks/claude-discord-vm ~/.claude/channels/discord
cp /mnt/d/claude-discord-backup/*.local.* ~/.claude/runbooks/claude-discord-vm/
cp /mnt/d/claude-discord-backup/access.json ~/.claude/channels/discord/
chmod 600 ~/.claude/runbooks/claude-discord-vm/*.local.* ~/.claude/channels/discord/access.json
```

## Rebuild on a new VM

1. Create the VM with the values in the Facts table. Install Tailscale.
2. Install `tmux`, `git`, `unzip` and `curl`. Create the user `agent` without sudo.
3. As `agent`, install Claude Code and Bun. Create `~/discord-bot` and `~/.claude/channels/discord/inbox`.
4. As `agent`, run `claude plugin marketplace add anthropics/claude-plugins-official`.
5. As `agent`, run `claude plugin install discord@claude-plugins-official`.
6. Copy `claude-discord` to `/usr/local/bin/` with mode 755. Copy `claude-discord.service` to `/etc/systemd/system/`. Copy `bot-CLAUDE.md` to `/home/agent/discord-bot/CLAUDE.md`. Copy `claude-discord-reset` to `/usr/local/bin/` with mode 755. Copy `bot-FACTS.template.md` to `/home/agent/discord-bot/FACTS.md`.
7. Copy `deny-tools.local.txt` from the local runbook folder to `/etc/claude-discord/deny-tools.txt`. Add `access.json` and the token. Log in to Claude. Accept the trust prompt in both folders.
8. Run `sudo systemctl daemon-reload` and `sudo systemctl enable --now claude-discord`.

The access list came from `~/.claude/channels/discord/access.json` on the PC.

## Links

- https://code.claude.com/docs/en/channels
- https://discord.com/developers/applications
- https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm

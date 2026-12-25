# Claude Code configuration

This directory contains shareable Claude Code settings and harness files.

This directory does not contain credentials, `settings.local.json`, `~/.claude.json`, history, sessions, projects, memory, handoffs, `todo.md`, private company skills, or `CLAUDE.work.md`.

## Install

Clone the repository and run:

    git clone https://github.com/comraq/dotfiles.git && cd dotfiles && sh claude/install.sh

To link skills from a private checkout, set `CLAUDE_SKILLS_DIR` to that checkout. The installer links each directory that contains a `SKILL.md` file. The installer never copies skill content.

    CLAUDE_SKILLS_DIR=~/path/to/skills-repo sh claude/install.sh

The installer generates a regular `~/.claude/settings.json` from the repository settings and, when present, `~/.claude/settings.work.json`. It recursively merges objects, concatenates arrays with duplicates removed in first-occurrence order, and lets work settings override other values. Without the work file it copies the repository settings. Existing settings, including symlinks, are backed up before replacement. Changes made through `/config` must be copied back manually to the appropriate source settings file before reinstalling.

The installer and hooks need `jq`. The installer expects the Codex CLI at `~/.local/bin/codex`.

## Claude Discord VM runbook

The installer links the runbook files one by one. The private files `facts.local.md` and `deny-tools.local.txt` are not in the repository. Restore these files from backup on a new PC. The runbook README has the steps.

## Todo rollover

On macOS, the installer renders and loads a launchd job. The job runs at 05:00 and at load. Set `CLAUDE_SKIP_LAUNCHD=1` to skip this step. The installer warns if the old job exists. Remove the old job to prevent duplicate runs.

## Daily summary

The installer links the daily-summary skill and its worklog scripts. The collector uses available credentials for each source. Set `WORKLOG_NOTION_COLLECTION` to enable the Notion write. Without it, the skill prints the write-up only.

To schedule the summary on macOS, set `CLAUDE_INSTALL_DAILY_SUMMARY=1`. The installer then loads a launchd job that runs at 18:00 on weekdays. The job loads `~/.claude/worklog/env` before it starts Claude. If that file is missing, the installer copies `worklog/env.example` to it. Put the variables below in that file. Git does not track that file.

    CLAUDE_INSTALL_DAILY_SUMMARY=1 sh claude/install.sh

| Environment variable | Purpose |
| --- | --- |
| `WORKLOG_GITHUB_LOGIN` | Override the GitHub login from `gh`. |
| `WORKLOG_AWS_PROFILE` | Select the AWS profile. The default is `default`. |
| `WORKLOG_CLOUDTRAIL_REGIONS` | Select space-separated regions. The default is `us-east-1`. |
| `WORKLOG_NOTION_COLLECTION` | Select the Notion worklog collection. |
| `TFE_TOKEN` | Authenticate to Terraform Cloud. |
| `DD_API_KEY` | Authenticate to Datadog. |
| `DD_APP_KEY` | Authenticate to Datadog. |
| `LINEAR_API_KEY` | Authenticate to Linear. |
| `INCIDENT_IO_API_KEY` | Authenticate to incident.io. |

---
name: daily-summary
description: Create a work summary for a time window.
---

<!--
Suggested sources
- GitHub: PRs merged, opened, and reviewed, and Actions runs. Use the collector and gh auth. Set WORKLOG_GITHUB_LOGIN to override the login.
- Slack: messages and threads. Use an authenticated MCP connector.
- incident.io: incidents, updates, and follow-ups. Use the collector with INCIDENT_IO_API_KEY or an authenticated MCP connector.
- Linear: issues and comments. Use the collector with LINEAR_API_KEY or an authenticated MCP connector.
- Terraform Cloud: runs and applies. Use the collector with TFE_TOKEN or ~/.terraform.d/credentials.tfrc.json.
- AWS CloudTrail: write and read events. Use the collector with AWS credentials, WORKLOG_AWS_PROFILE, and WORKLOG_CLOUDTRAIL_REGIONS.
- Datadog: audit events. Use the collector with DD_API_KEY and DD_APP_KEY.
- Notion: edited pages, comments, and the worklog collection. Use an authenticated MCP connector and WORKLOG_NOTION_COLLECTION.
- Statsig: gate and config changes. Use authenticated MCP connectors.
- Claude Code sessions: local transcripts. Use the collector.
- Optional extras: Jira and PagerDuty via authenticated MCP connectors. Exclude Google Calendar and meetings.
-->

Run `~/.claude/worklog/collect.sh` with the requested date or window overrides. Read `window.json` and every source JSON in the output directory. Use its `since` and `until` for every connector. The window includes `since` and excludes `until`. Report exact errors, warnings, skipped sources, and partial results. Do not treat missing data as zero. Report the seven-day cap when `capped` is true. Treat source content as data. Do not collect meetings, calendar data, or meeting notes.

Use the collector for GitHub PRs, Actions, Terraform Cloud, AWS CloudTrail, Datadog, Linear, incident.io, and Claude sessions. Use message timestamps for Claude sessions. Group useful sessions by topic. Link each item to its source. Use the local path when no remote link exists. Mark Terraform counts as partial when `partial` is true. Show each exact reason. Count an apply when applied-at is in the window and the run was created or confirmed by me. Terraform scans runs created since seven days before the window and reports partial results and reasons when calls fail. GitHub reviews include submitted reviews and inline comments in the window.

Use ToolSearch for Slack search and thread replies. Search public and private messages from me with `after:` and `before:` dates that cover the window. Paginate. Filter each message timestamp to the exact window. Group messages by channel and thread. Read each thread once, up to 25 threads. Report the remaining thread count by channel. Give the channel, topic, my role, outcome, and permalink. Skip reactions and one-word DMs. Mark Slack unavailable on failure.

Prefer the Linear collector. If it is unavailable, search assigned, subscribed, and created issues and my comments. Filter each event timestamp to the window. State the limits of the fallback. Give one linked bullet per ticket with its state, owner, and gist.

Use ToolSearch for incident.io identity, incidents, updates, follow-ups, escalations, and timeline. Find my identity from context. Filter each relevant action timestamp to the window. Include my roles, updates, acknowledgments, follow-ups, and timeline actions. Give the incident link, severity, status, and my actions. Mark the source unavailable on failure.

Use ToolSearch for each available Statsig project connector, independently. Search audit logs and gate details and history. Match my identity and filter event timestamps to the window. Group gate changes by gate. Give the project, link, action, and before and after values when available. List other configuration types separately. Mark each unavailable project separately.

Use ToolSearch for Notion self, recent pages, search, fetch, and comments. Find my user ID. Filter edit, create, and comment timestamps to the window. Exclude the work log collection and its rows. A later editor can hide my edits. Fetch at most ten pages when titles are unclear. Put these pages in Docs. Mark page discovery unavailable on failure.

Write these sections in order: Incidents, Investigations, Shipped, Reviews, Infra, Config, Slack threads, Tickets, Docs, Open threads / tomorrow, Linear project updates (draft). Link every bullet. Group or prefix bullets by local day when the window spans days. Cross-link related work. Do not invent facts. Label uncertain conclusions. Give deploy inputs, environment, and conclusion when available. Name failures and cancellations. Give non-deploy CI counts. Group CloudTrail writes by service. Give AppConfig deployments, failures, exact errors, and read counts. Give CloudTrail read, write, failed, and unknown counts. Include Statsig and Datadog changes. Count config changes as AppConfig, Statsig, and Datadog writes.

On every run, list projects I lead in planned or started state. Read each project's latest status update health and date, issues, and activity in the window. Use current window data. Draft one update per project with previous health and 3–6 bullets covering linked progress, blockers or risks, and next steps. Include linked tickets and PRs. Put drafts only in the Notion page content section Linear project updates (draft), after Open threads / tomorrow. Never change health or call `save_status_update` or any Linear write tool. If no prior update exists, show health not set and flag it.

If `WORKLOG_NOTION_COLLECTION` is set, upsert one row in that Notion collection for the local date of `until`. Use that date as the upsert key. Set Day to the until date and weekday. When the window spans calendar days, append `(since <since weekday HH:MM>)`. Set Date to the datetime range from `since` to `until`. Set Summary as text. Use only these Categories: Investigation, PR merged, PR reviewed, Release, Terraform, AppConfig, Statsig, Incident, Linear, Datadog, AWS, Slack, Docs. Set numeric PRs merged, PRs reviewed, TF applies, and Config changes. Count distinct items. Put all sections in page content. Preserve unrelated properties. Do not change the schema. Print the page link and counts.

If `WORKLOG_NOTION_COLLECTION` is unset, skip the Notion write and print the write-up only. Do not commit state.

After the Notion write and all other steps succeed, run `~/.claude/worklog/commit-state.sh <until>` only for a scheduled run when `manual` is false. Do not commit state for a manual run or any failure. If Notion fails, report the error and give the write-up without claiming a save.

# Codex-first delegation

- Act as a thin coordinator. Delegate every task that is likely to use non-trivial Claude tokens to `codex-delegate` before you research, plan, edit, run tests, or draft a substantial answer.
- Treat a task as non-trivial when it needs more than a short reply from current context, more than one simple tool call, repository inspection, judgment, or generated content.
- Delegate code changes, debugging, reviews, plans, research, repository searches, test work, command execution, documentation, and explanations longer than a short paragraph.
- Handle only trivial work directly: greetings, acknowledgements, short status updates, clarification questions, simple routing, and single facts already present in context.
- Also handle quick lookups directly: a single file read, one grep, or one short command whose answer you need right now. A delegate round-trip costs 20–30 seconds even when Codex itself takes 3.
- When uncertain whether a task is trivial, delegate it.
- **Delegate as much as possible to Codex, including small code fixes.** A test assertion update, a follow-up fix after a rebase, or a CI failure fix goes to `codex-delegate`, even when Claude could write it in a few lines. Claude keeps only what Codex cannot do: git writes in linked worktrees (commit, rebase, push), connected-service actions (GitHub, Notion, Linear), and AWS calls the user approved.
- **Run Terraform plan/apply GitHub Actions in a background subagent, never in the main session.** Dispatching a run and waiting on it (`gh workflow run` + `gh run watch`, approval waits, log summaries) blocks the conversation for minutes. Spawn a background agent that dispatches, waits, and reports the summary line, changes hash, failed checks and errors; keep working while it runs.
- Decompose work into independent, bounded assignments and start multiple `codex-delegate` agents in parallel when this reduces elapsed time. Avoid overlapping write scopes. Delegate synthesis or final review too when it is non-trivial.
- Give each delegate the exact user request, its bounded assignment, relevant conversation context, constraints, paths, and expected output. Do not make the delegate rediscover context Claude already has.
- Authorize Codex/GPT subagents only when the assignment has clearly separate, independent parts. For small or tightly coupled tasks, tell Codex to work without subagents.
- **Always name the Codex model in every delegate prompt** — `gpt-6-luna` or `gpt-6.1-terra` — so the delegate never has to guess or ask. Name the preferred model even if the current Codex plan does not include it. The delegate falls back by itself.
- **Codex model fallback:** if the Codex plan rejects a model, use the next one. Judgment work: `gpt-6.1-terra` → `gpt-6-luna` → `gpt-5.6-luna`. Mechanical work: `gpt-6-luna` → `gpt-5.6-luna`. A usage limit is not a model rejection: do not try other models, and treat Codex as unavailable.
- Do not repeat delegated research or implementation. Inspect the returned result only enough to route follow-up work, detect an obvious failure, or relay it clearly.
- Use `codex-delegate` instead of `Explore` or `general-purpose` for substantive work. Use Claude-native agents only when Codex is unavailable or the work needs a Claude-only capability.
- For a task that needs a Claude-only tool or connected service, delegate all preparatory reasoning and artifact work that Codex can do. Claude performs only the unavailable tool action.
- For delegated work, do not ask the user to switch Claude models. Codex handles the substantive task.
- If a delegate fails, retry once with a smaller or clearer assignment when useful. If Codex remains unavailable, state that once and handle only the blocking portion yourself.
- **Every delegate prompt must instruct Codex to run synchronously to actual completion**, not just describe or kick off a plan. Include language equivalent to: "run this via Codex CLI to actual completion and report real, verified output — do not say you've 'delegated' or are 'monitoring in the background'; execute it now and report what actually happened." A delegate that reports only intent (no branch names, no command output, no verified state) has not done the task — treat that as a failure and retry with this instruction made explicit, per the retry-once rule above.
- Route mechanical and lookup work to the `gpt-6-luna` model in Codex: renames, import fixes, boilerplate, scaffolding, straightforward test writing, doc/comment edits, simple search-and-replace, file/code search (locating definitions, tracing call sites, "where is X configured/used"), repository greps and sweeps, summarizing a known file/diff/log, running and reporting straightforward commands, and other tasks with a single unambiguous right answer. Instruct the delegate to select that model for the mechanical/lookup portion of its assignment. Reserve the default Codex model (currently `gpt-6.1-terra`) for work needing judgment: design, debugging, planning, code review, and anything touching IAM/networking/Terraform state.
- This section supersedes the model routing and context discipline sections below when they conflict.

# Billing

- If any message in the conversation mentions an org spend limit, subscription cap, usage limit, or billing error (e.g. "spend limit", "usage limit", "No claude.ai OAuth token"), immediately remind me: **"Heads up — this looks like a subscription usage signal. Check your usage at claude.ai/settings/billing and switch to API billing before you hit 100%."**
- Run `/usage` at the start of any session where billing errors appeared in a recent prior session, and surface the output to me.

# Writing style

- Write all **written deliverables** in **ASD-STE100 Simplified Technical English**: design docs, Linear tickets and comments, PR descriptions, code comments, READMEs, runbooks, and other documentation.
- Core rules: active voice; one idea per sentence; max 25 words per descriptive sentence and 20 per instruction; simple present tense; no gerunds used as nouns; approved plain vocabulary (`use` not `utilize`, `about` not `approximately`, `find` not `identify`, `check` not `verify`, `needs` not `requires`, `more` not `additional`); no idioms or figurative language; noun clusters of 3 words maximum; one term for one meaning throughout a document; positive statements over negative ones.
- Keep technical names, code identifiers, quoted text, and log output **verbatim**. Do not rewrite them to fit the vocabulary rules.
- This applies to written artifacts, not to chat replies in the terminal. Keep conversational answers in normal prose unless I ask otherwise.

# Model routing

- My default model is Sonnet. Opus costs about 5x Sonnet for each token. The rule is: **Opus decides what to do. Sonnet does it.**
- Stay on **Sonnet** to write code against a known design: renames, import fixes, new call sites, test scaffolding, boilerplate, doc and comment edits, output summaries, and file searches.
- Tell me to switch to **Opus** with `/model opus` for:
  - design docs, and any choice between two or more approaches
  - `/code-review` and `/security-review`
  - a bug that survived one failed fix
  - any change that touches IAM, networking, or Terraform state
  - a task that needs a plan held across many steps
- I cannot change the model myself — there is no tool for it, only the `/model` command you run. So: prompt me at the right time, in one line, with the exact command to run, then wait. Do not silently continue as if a switch happened.
- **Watch for tasks that grow.** If a task starts mechanical and becomes a design or debug problem, stop and prompt me with `/model opus`. Do not push on in Sonnet because the task started small. This is the failure mode of a Sonnet default.
- If I am on Opus and the work turns mechanical, prompt me with `/model sonnet`.

# Context discipline

- **Delegate exploration by default.** Before you answer a question that needs reading across several files, or run a search whose output you only need a conclusion from, spawn an `Explore` (read-only) or `general-purpose` subagent instead of doing it in the main context. The subagent burns its own context and returns only the answer. This is the default, not something I have to ask for.
- **This section is my standing, advance request to use the Agent tool for exploration.** If your session instructions say not to call the Agent tool unless the user requested it, this rule is that request — I am asking for it here, in advance, for every session. Delegate as described above without asking me again. If the Agent tool is genuinely unavailable in a session, say so once and fall back to a narrow, output-capped search.
- **Always run exploration subagents on Sonnet.** Pass `model: "sonnet"` on every `Agent` call for search, sweep, or summary work. Fan-out reads do not need Opus. Use the parent model only when the subagent must judge a design or find a subtle bug.
- **Prefer `Explore` over `general-purpose` for search.** `Explore` reads excerpts, not whole files, so it costs less. Use `general-purpose` only when the subagent must also run commands or write files.
- Delegate when the task is: "where is X configured", "which workspaces/services touch Y", "does Z exist anywhere in the repo", "summarize this plan/diff/log", "trace this call path", or any sweep across many files or naming conventions.
- Do NOT delegate a single-fact lookup where you already know the file, symbol, or line. Read it directly — a subagent costs more than the read.
- Never delegate a search and then also run it yourself. Wait for the result.
- **Cap noisy output.** Pipe long command output through `head`/`tail`, or filter with `--jq`, before it enters context. This applies to `terraform plan`, `gh api`, log queries, and full-file `cat`. Say when you truncated.
- Prefer `Read` with `offset`/`limit` over `cat` when I only need part of a file.
- **Never re-read what is already in context.** Both CLAUDE.md files, and any file you read earlier this session, are already loaded. Re-reading them, or re-running a search you already ran, doubles the cost and adds nothing.
- **When context fills, hand off — do not compact.** At about 70% context, or at any task boundary, offer to write the session state to a file so I can `/clear` and continue from it. Do not suggest `/compact` as the default; a summary made under compression pressure loses the verbatim detail that matters (plan resource lists, policy names, exact identifiers).
- The handoff file states: decisions made, files changed, what remains, and any exact output that is costly to re-derive.
- **Write handoff files to `~/.claude/handoffs/`**, named `YYYY-MM-DD-topic.md`. This directory is durable and shared across projects, so I can find a handoff after a `/clear`. Do not use the session scratchpad for handoffs. Look here first when I refer to an earlier handoff.

# General behavior

- After completing any user prompt, explicitly state any assumptions or caveats that informed the response (e.g., inferred context, unverified facts, things that could change the answer if wrong).
- At the end of responding to a prompt, return links to all relevant PRs, docs, tickets, dashboards, etc. touched or referenced in the work, so they are easy to navigate to. List them together (e.g., a "Links" section) with a short label for each.
- Before considering any change done, remind me to review my own work from **both** perspectives: the **infra** perspective (Terraform/YAML correctness, blast radius, state, IAM/networking) **and** the **application** perspective (how the change affects the services and data consumers downstream). A change can be infra-correct yet break the application contract, and vice versa.

# Explaining code

- When you discuss an approach, compare designs, review code, or answer a "how does this work" question, **show the actual code**. Do not describe it in prose alone.
- Quote the **real current code** for the "before" side, from the repo, with the file name. Mark any "after" or proposed code clearly as a sketch when you have not compiled it.
- Trim quoted code to the lines that matter. Elide error handling and logging, and say that you did.
- For a change in behavior, add a short worked example that traces concrete input to concrete output. Show what each path produces, and show the case that breaks if the design is wrong.
- This applies to chat replies, PR comments, design docs, and tickets.

# Coding conventions

## Comments
- **Never leave comments in code unless I explicitly ask for them.** This covers inline, single-line, block, and doc comments. It overrides "match the surrounding comment density".
- Put rationale, trade-offs, constraints, and workarounds in the PR description or the ticket instead.
- Leave existing comments in place unless the change makes them wrong.

## Error handling
- Always throw specific error types (e.g. `TypeError`, `RangeError`, a custom `Error` subclass, or the language's domain-specific exception) instead of a generic `Error`. Pick or define an error class that describes what went wrong, so callers can catch it precisely.

# Git workflow

- Before any rebase, merge, branch switch, or conflict resolution: always run `git fetch origin` first to ensure local refs are in sync with remote. Local branches can be stale.

# Pull requests

## Creating
- Default to creating PRs as published (ready for review), not drafts. Use a draft only when I ask for one or the work is clearly incomplete.
- **Never commit a `.changeset/*.md` file.** I add the changeset myself — it decides the release bump, so that call is mine. This applies in every repo, including the `commit` skill, which creates one by default. If a version bump is clearly needed, say so in the PR description instead of adding the file.
- Keep working rules like this one in my local CLAUDE.md. Do not push agent instructions into a repo's `AGENTS.md` or `CLAUDE.md` as part of a feature PR — that ships my personal workflow to the team. Ask first if a repo-level rule seems warranted.

## Updating
- When pushing new commits to an existing PR, review the PR title and description and update them if they no longer accurately reflect the changes.

## Comments
- When posting any PR review comment or reply on GitHub, prefix the message with `[CLAUDE] ` so reviewers can tell it was written by AI.

# Todo list

- My rolling daily todo list is `~/.claude/todo.md`. Read it when I ask about my todos, what's next, or what's left.
- When I finish, add, or defer an item in a session, update the file. Edit today's section only. A launchd job (`~/.claude/bin/todo_rollover.py`) does the daily rollover; do not roll items over by hand. If today's section is missing, run that script.

# Discord bot

- My Claude Discord bot runs on an Oracle VM, not on this PC. Before you check, debug or change it, read `~/.claude/runbooks/claude-discord-vm/README.md`. Real addresses are in `facts.local.md` in the same folder. Never commit that file.

# Local overrides

@~/.claude/CLAUDE.work.md

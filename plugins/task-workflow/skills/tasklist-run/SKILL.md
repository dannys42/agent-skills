---
name: tasklist-run
description: Execute the open tasks in a tasklist-format Tasklist.md one reviewable commit at a time. Each batch of tasks goes to a subagent on the cheapest adequate model, a reviewer subagent checks the result, corrections loop back to the implementer, and the passing change is committed before the next batch starts. Use whenever the user says /tasklist-run, or asks to run, work through, execute, or knock out the tasklist, the task list, a phase, a group, or specific task IDs, even if they do not name this skill. Supports user overrides such as one task only, a named task/group/phase, no auto-commit, confirm before commit, and parallel worktrees.
license: GPL-3.0-or-later
---

# Tasklist Run

Work through a `tasklist`-format tasklist one commit at a time. You are the orchestrator: you pick work, dispatch subagents, mark the list, and commit. You do not read or edit source yourself. Your context is the scarce resource for a long run, so everything below keeps heavy reading inside subagents and passes only small, structured messages between them.

The list format, IDs, tiers, markers, and the "Choosing the next task" rule come from the `tasklist` skill. Follow them as written instead of restating them here.

## Invocation

`/tasklist-run [T7 | G3 | P2 | path/to/Tasklist.md] [overrides]`

- Default file: `<DocDir>/Tasklist.md`. If several `Tasklist-*.md` files exist and none was named, ask once, offering the newest rung list first. A legacy `TODO.md` / `TODO-*.md` is read the same way.
- A named task, group, or phase is the whole scope: run exactly that, then stop.
- With no scope, run until nothing qualifies.
- Overrides arrive as flags or plain language and win over every default below:

| Override | Effect |
| --- | --- |
| `--one` / "just the next task" | Run one batch, then stop |
| `--no-commit` | Implement and review, leave changes uncommitted, then stop |
| `--confirm-commit` | Pause before each commit; continue running after the user confirms |
| `--parallel` | See [Parallel mode](#parallel-mode) |
| model or reviewer pinned by the user | Use it instead of the tier default |

Stopping after one batch applies whenever the user scoped the run (named an ID, `--one`) or withheld auto-commit, because running further would exceed what they asked for.

### Orchestrator model

Recommend the model for the session that runs this skill, since you cannot change your own: Sonnet 5.5 by default, because you only dispatch, triage and commit while the subagents do the reading and writing. Your context is re-read on every dispatch, so an Opus session pays Opus rates for all of it. Recommend Opus 5.5 only when more than half of the open tasks are `heavy`, where judgment calls come on most batches. Subagents still take their model from each task's `Model` line, whatever you run on, so `heavy` tasks run on Opus either way.

On Sonnet, hand these judgments to an Opus advisor instead of making them yourself: a `heavy` subagent given only the question, the findings or diff summary and the task's `Done when`, not your history. It returns a decision and you apply it. Escalate when (1) you would drop or downgrade a `required` finding, or the implementer disputes one; (2) a task still fails review after its first correction round, before the second; (3) you are about to raise a tier, add discovered work, or pause to ask the user; (4) the task block names a judgment point ("if X fails, choose between A and B"). These are facts you can check, not a feeling of doubt, so do not skip one because you are confident. Count them in `advisor` on the `batch` line. Other skills that point here (`tasklist`, `plan-milestone`, `code-quality-pass`) quote this rule; a model the user named wins.

## Before the first batch

**Handoff first.** Use the handoff note `/rung` passed in; otherwise read every note in `<DocDir>/Handoff/` whose `List:` is this list, and delete them (plan-milestone's [handoff.md](../../../project-planning/skills/plan-milestone/references/handoff.md), "Consume"). Take the owner's answer to its question before the first batch; a pause note (`Waiting on: a fresh session to continue`) asks nothing, so start the next batch.

1. Read the tasklist once. From then on, work from the `Source`/`Goal` line plus the task blocks you need; do not re-read the whole file each loop. With the `tasklist` tool installed (run the check-and-install step in the `tasklist` skill's "Plan tools" first; it also gives the binary's path), also run `tasklist lint <file>` once and stop on errors, and use `tasklist next <file>` to pick, `tasklist context <file> <ID>` for the start of each implementer prompt, `tasklist show <file> <ID>` to read one block (not `sed -n`), `tasklist set <file> <ID> notes "<text>"` for a Notes line (before `done`: a closed task refuses it), `tasklist done <file> <ID>` to tick, `tasklist needs` for edges, `tasklist add` for discovered work and `tasklist close` for a dropped task. Never edit a task block by script or `sed`; the Plan tools table in `tasklist` has the full list. Without the tool, apply the same rules by hand.
2. Run `git status --short` and remember it. Anything dirty that is not yours stays out of every commit. Stage by explicit path, never `git add -A` or `git commit -a`.
3. Find the project's test/build command and commit style (recent `git log`) once, so subagents and commits do not rediscover them. Note the environment gotchas you already know or the tasklist states (venv or interpreter path, tools that are missing, exact CLI invocations); they go into every implementer prompt. Keep them as one "environment gotchas" block, add any gotcha an agent reports during the run, and paste the block into every later implementer and reviewer prompt. If the project already has a linter config (`.swiftlint.yml`, `.swift-format`, `.swiftformat`, or the project's own lint command), put its command for changed files in the block; never add a linter the project does not have.
   If a task's `Run`/`Verify` mentions `xcodebuild`, `simctl` or UI tests, also run one preflight before its batch (`xcrun simctl list runtimes available`, `xcrun simctl list devices available`, `pgrep -fl 'xcodebuild|Simulator'`) and add to the block: the pinned runtime (oldest installed stable one unless the project says otherwise), the device UDID on it, and any stray processes. See [Simulator work](#simulator-work).
4. Dates: for anything written into a document (freshness headers, `Why:` lines, changelogs), use the environment's stated date or local `date +%F`. UTC is only for the run ID and metrics timestamps, because UTC may already be the next day.
5. Start the metrics log. Pick a run ID with `date -u +%Y%m%dT%H%M%SZ` and remember it literally (shell state does not persist). Append a `start` line (see [Metrics log and retrospective](#metrics-log-and-retrospective)). The log is `${DANNY_SKILLS_STATE_DIR:-$HOME/.local/state/danny-agent-skills}/task-workflow/metrics.jsonl`, outside every repo, so it is never staged or committed.
6. Rung list (`Tasklist-<RungId>-*.md`) whose rung is `planned`: set it `in progress` in the roadmap, write `Base: <git rev-parse --short HEAD>` under its brief's `Status:` line (no brief: at the end of the tasklist's `Source:` line), and commit both by path as `Start rung <RungId>` (under `--no-commit` or `--confirm-commit`, follow the override).

## The loop

For each batch:

1. **Pick** the next task by the `tasklist` rule. Tasks marked `USER` are never dispatched; see [USER tasks](#user-tasks).
2. **Size the batch** (below). Decide whether to run, merge, or split.
3. **Implement** in one subagent (below).
4. **Review** in one subagent (below). Loop corrections up to the limit.
5. **Close and commit:** mark the tasks `[x]` in the tasklist, then commit the code and the tasklist change together and append the `batch` line, all in one Bash call (see [Committing](#committing)).
6. **Check efficiency** at the boundary (see [Token efficiency](#token-efficiency)), including whether to pause for a fresh session, then go to step 1 unless the scope, an override or a pause says stop.

Run subagents one at a time. A serial run means each agent starts from the last committed state, which removes merge conflicts and lets a later task build on an earlier one.

### Sizing the batch

The commit is the unit. A good commit holds one coherent, reviewable change, so choose the batch by what belongs together, not by how the tasklist is grouped.

- Default to one task per commit.
- Merge tasks only when they are siblings in a group, share files or one idea, are each `light` or `standard`, and would be strange to land separately (a rename and its call sites; a function and its only test). A task whose `Needs` points at another task in the same batch is fine only when the batch commits in that order. A reorganisation task (structure only, see `tasklist`) always lands alone.
- Never merge across a phase boundary. A phase exists because it must ship or be verified before the next starts.
- Do not let size rules distort relevance. A one-line commit is right when the change stands alone; a multi-page commit is right when splitting would leave the tree broken or the history unreadable.
- Estimate size from the tasks' `Context` file lists before dispatching. If the change looks too large to review in one sitting (rough guide: many files or several hundred changed lines), look for preparatory work that shrinks the real change, such as a utility to extract first or a refactor pass with no behavior change. Add those as new tasks with the next IDs and a `Found during <ID>` context line, `Needs` wired so they run first, then proceed. If no useful split exists, run it as one commit and say so in the report.
- When the tasklist is a `USER`-free list of very small tasks in one area, batching them is how you avoid a hundred trivial commits. When one task is large, splitting it is how you avoid an unreviewable one.

### Implementer subagent

Pick the model from the task's `Model` line: the named model in parentheses, or the tier's default from the `tasklist` skill when no name is present. A mixed batch uses the highest tier among its tasks. If the user pinned a model, use that.

Prompt the implementer with only:
- the task ID(s) first, as the opening words of the prompt (`T18: ...`; the description starts `Implement T18 ...` or `Review T18 ...`), then the task block(s) verbatim, plus the group or phase `Goal`, plus any `Spec:` path they cite
- the test/build command and commit-style notes you found
- the task's `Run` and `Verify` commands pasted exactly, plus the environment gotchas from setup, so the agent does not look up CLI usage or hunt for an interpreter
- the instruction to make the change, run the task's `Done when` check, and **not** edit the tasklist or commit, even when the task says to write a `Notes:` line or similar: report that text and you apply it with `tasklist set`
- the standing rules below, as written

Standing rules for every implementer prompt:
- **Bounded output.** Read files with `grep -n` or `offset`/`limit`, never a whole-file `cat` of a large file. Pipe `git diff` through `--stat` or a path filter. Send build, render and test output to a log file and show only the tail or the failing lines.
- **Long jobs.** If the task has a `Run` command, or any command may exceed about a minute, start it once in the background with output to a log file, then block on a single `Monitor` or until-loop call that ends when the job finishes. Do not poll, `sleep`, or `echo waiting` across turns, and do not run it in the foreground against the 600 s limit. Each turn re-reads the whole context, so turns, not output size, drive cost.
- **Silence means hung.** A long job whose log has not grown for about 3 minutes is hung, however many calls you have made. Kill it and restart it once; if it hangs again, report `blocked` with the log tail instead of experimenting.
- **Confirm edits applied.** After a scripted or multi-file edit, grep for the old text and check `git diff --stat` before running tests, so a check never runs against unedited files.
- **No new warnings.** Report compiler warnings in the files you changed, from the build you already ran, and any finding of the project's linter on your changed lines; fix them or say why not.
- **Finish what you start.** End or wait for your own background work (and shut down any simulator you booted) before handing back, and say that none remains. Stray work sends repeat notices to the orchestrator.

Ask for a short structured reply: status (`done`, `blocked`, or `invalid`), files changed (exact paths), the trimmed output of the `Done when` check, and concerns or discovered work. A reply that long keeps your context small across many batches.

Keep the agent's ID. Corrections go back to the same agent with `SendMessage` so it keeps its context instead of rereading the code. Once you accept its report and expect no corrections, `TaskStop` it so it cannot linger.

### Simulator work

Only for tasks that run `xcodebuild`, `simctl` or UI tests. Add these to those implementer and reviewer prompts, with the gotchas block:
- Select the simulator by the preflight UDID on the pinned runtime, never by device name (a name can resolve to a newer runtime whose tests hang at "Wait for ... to idle").
- Run `build-for-testing` once, then `test-without-building` for reruns, so a hang is never mistaken for compile time.
- On a hung job (see "Silence means hung"), the restart is: kill it, `simctl shutdown` the device, boot it again.
- A check on rendered output (dark mode, colours, layout) must fail on the wrong state: use an absolute or ratio threshold, not only a comparison between two images. If it fails, reboot the simulator and retry once before reporting.
- Reviewers do not re-run simulator scenarios unless the diff changed test behaviour; they judge from the implementer's output and view the produced images where needed.

### Reviewer subagent

The reviewer checks that the change does what the task *intended*, not only that it passes. It is a fresh agent with no memory of the implementer's reasoning, which is the point: it catches wrong assumptions the implementer cannot see.

- Model: choose by risk in the task, not by the implementer's tier. Use `heavy` (Opus 5.5) when any task is `heavy`, has a security boundary (auth, tokens, file permissions, secrets), concurrency, a data-loss risk (backup or migration of data that cannot be rebuilt), a platform claim (sandbox, entitlements, OS behaviour) the implementer did not or could not verify, or has intent its `Done when` cannot verify. Otherwise use `standard` (Sonnet 5.5): plain schema, DTO, route, CLI and UI work, pure logic or file I/O with a precise spec, docs, mechanical changes. Touching network or persistence alone is not a reason. When a task repeats a pattern already reviewed in this run, say `mirror` in `rev_reason` (the model is unchanged; this only collects data). A user-pinned reviewer wins. Record the choice in `rev` and a few-word reason in `rev_reason` in the metrics log.
- Give it the task block(s), the list of changed files, the implementer's reported concerns, and the trimmed `Done when` output. Tell it to run `git diff --stat` and `git diff` on those paths itself (plus read any untracked files the implementer created). Fetching the diff in the reviewer keeps it out of your context. Do not pass the implementer's transcript. Tell it to read surrounding code only as needed.
- Tell it to trust the implementer's trimmed output for deterministic checks (build, tests, validators, probes), spot-check only claims it doubts, and run anything the implementer could not. Pass the same `Verify` commands and environment gotchas, and the bounded-output rules. The reviewer's value is judging intent and finding stale wording or missed spots, not repeating the implementer's runs.
- Tell it to verify platform or API behaviour it is unsure of by running a scratch script or command outside the repo, rather than reasoning about it. If the implementer's report says a `Done when` claim was not verified, or raises a concern about platform behaviour, name that claim in the prompt as the reviewer's first job: run it live (start the server, hit the path, run the sandboxed app) instead of reading the code.
- Ask it to judge: (1) does the diff satisfy each task's `Done when` and intent, including stated non-goals; (2) correctness and obvious regressions; (3) does it contain only relevant changes (stray edits, unrelated cleanup); (4) fit with the surrounding code's conventions, where a new compiler warning in a changed file, or a finding of the project's existing linter on changed lines, is `required`. Ask for a verdict, `pass` or `fix`, with a numbered list of findings, each marked `required` or `optional` and tagged `speculative` when it rests on a guess rather than something shown. Judge by long-term quality: prefer the durable fix over a workaround that leaves the cause in place, and do not soften a finding because fixing it is more work. No style nitpicks beyond that.

### Corrections

On `fix`, triage the findings yourself: drop those tagged `speculative` or that contradict the task (never because fixing them is more work), counting them in `dropped` and giving the reasons in `note`. Send the rest to the implementer in one `SendMessage`. Then re-review the updated diff only when a fix rewrote logic or a `required` finding was about correctness or platform behaviour. For a mechanical fix (a few lines, no logic change), re-run the build/test command yourself and skip the re-review; it still counts as a round. One narrow exception to "you do not edit source": a finding that is documentation-only (a markdown or docs file: a date, a wording line, stale text) may be applied by you with one `Edit` instead of resuming the implementer, because a resume re-reads the implementer's whole context. Code and comments in code still go back to the implementer. Count these in `orch_fixes` so the log shows whether the exception pays. Allow two correction rounds. If the third review still says `fix`, raise the task's `Model` one tier (per `tasklist`: raise the tier instead of retrying indefinitely), update that line in the tasklist, and run the implementer once more on the higher model with the reviewer's findings. If that still fails, mark the task `BLOCKED(review: <reason>)` with a `Why:` line and today's date, leave the code uncommitted (or stash it and say where), and continue with independent work.

### Optional findings left over

An `optional` finding that is not applied (the review passed, or you did not send it) goes into a `## Review notes` section at the end of the tasklist (add the section if absent, also in a list about to move to `Completed/`), one line each: `- <file>: <finding, under about 120 characters> (<task IDs>)`. Write it in the commit call, as part of the tasklist change, and count the lines in `opt_left`. The code-quality pass reads them at fold-back. Speculative or dropped findings are not noted.

### Tidy lists

A `Tasklist-<MilestoneId>-Tidy.md` (or `Tasklist-<RungId>-Tidy.md`) comes from the `code-quality-pass` skill and must not change behaviour. Tell the reviewer that its first question is whether the diff changes behaviour. Do not raise tiers in a tidy list: a task still failing review after one correction round is reverted (`git checkout` of its files), closed `[-] DEFERRED` with `Why: <date> needs more than a tidy; proposal`, and the run continues. A tidy list adds no discovered work: note it under `## Review notes` instead.

## Handling outcomes

- **`Done when` cannot be run** (no simulator, needs a secret, needs hardware): do not mark `[x]`. Mark `BLOCKED(<reason>)` with `Why:` and move on.
- **Task is `invalid` or already obsolete:** close it with `[-]`, the reason word, and a `Why:`. Then check the tasks that `Need` it, and re-point or close them per `tasklist`. If a replacement task you add keeps the original intent, carry on and run it. If it narrows or changes the intent (dropping a requirement, say), that is the user's call: record the question in the report and stop.
- **Environment failure** (the build or test command fails for a reason unrelated to the task, such as a toolchain mismatch): do not spend correction rounds on it. Stop and ask the user.
- **Discovered work:** add a new task with the next unused ID and `Found during <ID>`. Do not enlarge the current batch.
- **Defect the user reports mid-run:** before adding a task for it, ask the user what they see and where, in the app's own words, or make reproducing it the task's first step. If it does not reproduce, close the task `[-] INVALID`.
- **Heavy, irreversible, or risky work** (migrations, deleting data, security): pause and show the user the plan before dispatching, even in an unattended run.
- **Behavioural decision the tasklist did not make** (error vs. empty result, exit code, usage text): make the call, keep it small, and record it in `note` in the metrics log for the report.
- **Repeat completion notice or re-sent hand-back** for an agent you already closed (for example "stopped with background work of its own still running"): no response and no tool call. It is not new work. If it keeps coming, `TaskStop` the agent.
- **Stop** when no task qualifies, a merge conflict appears, repeated blocks stack up, or the requested scope is complete. Before the `end` line, check the log: `grep '"run":"<id>"' "${DANNY_SKILLS_STATE_DIR:-$HOME/.local/state/danny-agent-skills}/task-workflow/metrics.jsonl" | grep -c '"event":"batch"'` must equal the batches you committed. If it is lower, print one warning line (`metrics: <n> batch lines for <m> commits`) and append the missing `batch` lines from `git log` (`tasks`, `sha`, `outcome`; leave the rest out). Then append the `end` line (when the automatic fold-back runs below, without its `step` fields: the fold-back logs the step), then end with a short report: what was committed (one line per commit), the decisions you made that the tasklist did not, what is blocked and why, what `USER` tasks are waiting. When the run stops with work waiting on the user (`USER` or `BLOCKED` tasks, a question, an environment failure, a run limit, a pause for a fresh session), first write one handoff note per [handoff.md](../../../project-planning/skills/plan-milestone/references/handoff.md), named after the list alone (`<DocDir>/Handoff/Tasklist-<...>.md`, the list's own file name), with `Route: user` when only `USER` or `BLOCKED` tasks are left, else `run`, and `List:` this list; if handoff.md is missing, write the same facts to that file with a `.gitignore` of `*` beside it. If the user answers before the session ends, delete the note and carry on. No note when the automatic fold-back escalates: the fold-back writes its own. If the run left a rung list (`Tasklist-<RungId>-*.md`) with every item closed: a `-Tidy` or milestone (`-Fixes`, `-Follow_ups`) list moves to `<DocDir>/Completed/` in its own commit; any other runs the automatic fold-back once, which moves the list in its commit: follow `plan-milestone`'s [auto-fold-back.md](../../../project-planning/skills/plan-milestone/references/auto-fold-back.md) in this session (if the file is missing, say so in one line). Then add the retrospective below, and end with the next step (see [Next step](#next-step)).

### USER tasks

Never dispatch them and never check them off yourself. Keep running independent tasks. When nothing else qualifies, or a batch's `Needs` is waiting on one, show all pending `USER` tasks together with their steps verbatim, and ask for the `Done when` confirmation. Mark `[x]` only after the user gives it.

## Next step

The last thing in the final report, after the retrospective, is one line the user can act on: the command, then the model to start it on, as `Next: <command> (<Model>: /model <alias>)`.

- Milestone list (`Tasklist-<MilestoneId>-Fixes.md` or `-Follow_ups.md`) with every item closed: no fold-back; say milestone close resumes, then `Next: /rung (Opus: /model opus)`.
- Rung list (`Tasklist-<RungId>-*.md`) with every item closed: the `Next:` line the fold-back gives; an escalation ends with prose saying what differs and why an Opus review is next, then `Next: /rung (Opus: /model opus)`. A `-Tidy` list, or no fold-back file: `Next: /rung`.
- Any list with open, blocked or `USER` tasks, or a run that stopped on a limit or paused for a fresh session: say what must change first (the blocker, the user step, the failed environment), then `/tasklist-run <file>` on the model from [Orchestrator model](#orchestrator-model). For a list `/rung` routes (a rung, milestone or refactor list), name `/rung` instead.
- A closed list that is not a rung list: no line.
- A run the user scoped (`--one`, an ID, `--no-commit`, `--confirm-commit`) that left tasks open: the same `/tasklist-run <file>` line, with the flags the user would need to carry on.

## Run limits

These bound the whole run, on top of the per-task correction limit. Hitting one stops the run; report why and ask the user.

- **Added work:** more than 3 tasks added in one run (efficiency fixes plus discovered work) stops it. Tasks added mid-run may not add further tasks.
- **Blocks:** two `BLOCKED` tasks in a row stop it.
- **Repeat failure:** if a correction round fails the same check with the same output as the one before, skip the remaining round: raise the tier or block at once.
- **Stalled agents:** tell every subagent to report `blocked` instead of continuing after about 15 tool calls without progress (a silent job is not progress; see "Silence means hung"), and to keep scratch experiments to a few commands.

## Metrics log and retrospective

Writing the log needs no installed tool: it is plain shell. Never skip `start`, `batch`, `end` or `step` lines because `metrics` or `tasklist` is missing, or because the run is short or fits one session; only `metrics tokens` and `metrics summary` need the tool, and they run later. A run with no `batch` lines cannot be measured by its retrospective.

The log is one JSON object per line, appended with a single `mkdir -p "${DANNY_SKILLS_STATE_DIR:-$HOME/.local/state/danny-agent-skills}/task-workflow" && printf '%s\n' '<json>' >> "${DANNY_SKILLS_STATE_DIR:-$HOME/.local/state/danny-agent-skills}/task-workflow/metrics.jsonl"` call. It feeds this run's retrospective and, across runs and projects, the long-term tuning of tiers and reviewers. Keep each line compact and write it in the same call as the commit or the step it records, so it adds no turns.

Every line carries `v` (1), `run` (the run ID), `ts` (`$(date -u +%FT%TZ)` in the same command), `skill` (`tasklist-run 0.18.4`: the skill's name and its plugin's version; lines before 0.17.1 carry the version alone, and from 0.16.3 to 0.17.0 that version was stale at `0.16.2`), `repo` (git root path), and `event`:

- `start`: `list` (the tasklist's file name), `open` (open tasks at the start), `heavy` (open `heavy` tasks), `model` (the model ID you run on, so it can be compared with the model the previous step recommended), `scope` (`all`, `one`, an ID, a group, a phase), and `flags` (any overrides).
- `batch`, appended after the commit: `tasks` (IDs), `tiers` (their declared `Model` tiers, same order), `impl` and `rev` (models used: `haiku`, `sonnet`, `opus`), `rev_reason` (a few words), `rounds` (correction rounds, 0 if the first review passed; counted per batch, so a per-task comparison needs single-task batches), `resumed` (corrections sent to a live implementer with `SendMessage`, 0 if none), `impl_runs` (models of every implementer started, in order, only when more than one ran, e.g. after a tier raise), (do not log `lines` or `files`: `metrics summary` reads lines from the commit and nothing reads `files`), `kept` and `dropped` (finding counts), `opt_left` (lines added to `## Review notes`, 0 if none), `rev_required` (how many of the reviewer's findings were `required`, before triage), `agents` (one object per subagent that ran, `{"role":"impl|rev","tokens":<subagent_tokens>,"tools":<tool_uses>}`, copied from the task notifications when they report both; for a resumed implementer use its last notification, which is cumulative, and always include the reviewer; omit it when they do not), `orch_fixes` (doc-only fixes you applied yourself, 0 if none), `advisor` (Opus advisor calls, 0 if none), `raised` (true if a tier was raised), `outcome` (`committed`, `blocked`, or `uncommitted`), `sha` (short, if committed), and `note` (only for events: blocked, tier raised, environment failure, decision made).
- `end`: `stop` (`complete`, `scope`, `blocked`, `limit`, `environment`, `user`, `pause`), `load` (batches committed plus half the correction rounds, at every stop, so the pause threshold can be tuned), `pause_signal` (only when it paused: the signal, e.g. `load:10`, `compaction`, `opus-session`), `interventions` (times the user corrected or redirected you mid-run; a weak orchestrator choice shows here), `reraised` (findings you dropped that a later review raised again), `discovered` (tasks added during the run), and the step fields below.
- `step`: one line at the end of a step that recommends a next one, written in the same Bash call as the `end` line (or the last commit); when the automatic fold-back runs (a non-Tidy rung list with every item closed), it writes the step instead. `skill` (the stamp the logging skill gives where it says to log, its name then its plugin's version, as `plan-milestone` gives it; never a retro number or a guess), `model` (the model ID you ran on), `target` (the tasklist file name or rung ID the step worked on), `began` (UTC time the step started, from `date -u +%FT%TZ` in its first Bash call; planning steps only, so `metrics tokens` can cost them from transcripts), `kind` (optional: `fold-back`, `milestone-plan`, `escalation` or `milestone-close`), `drift` (fold-back and escalation: design-versus-code differences found), `escalated` (fold-back: true when it stopped for review), `proposed`, `accepted`, `edited`, `rejected` (steps that agree proposed items: how many items were proposed, kept unchanged, edited or rejected), `ruling` (milestone-close: `accept`, `accept with follow-ups` or `reject`), `next` (the command named in the `Next:` line, e.g. `/rung`, or `none`), `next_model` (`opus`, `sonnet` or `haiku`), and `basis` (a few words: `heavy:2`, `no heavy`, `fold-back judgment`). Comparing a step's `model` with the previous step's `next_model` for the same `repo`, `target` and `next` skill tells whether the advice was followed, and `metrics summary` then shows what each choice cost. Every skill in `task-workflow` and `project-planning` that ends with a `Next:` line writes this event the same way; when the log directory cannot be written, skip it silently.

Example: `{"v":1,"run":"20261009T201500Z","ts":"2026-10-09T20:31:02Z","skill":"tasklist-run 0.18.4","repo":"/Users/me/proj","event":"batch","tasks":["T4","T5"],"tiers":["standard","standard"],"impl":"sonnet","rev":"opus","rev_reason":"network","rounds":1,"resumed":1,"agents":[{"role":"impl","tokens":61000,"tools":25},{"role":"rev","tokens":38000,"tools":9}],"orch_fixes":0,"kept":3,"dropped":1,"raised":false,"outcome":"committed","sha":"a1b2c3d"}`

Token counts are not logged by you: the orchestrator cannot see exact usage. `metrics tokens` (the `metrics` tool beside `tasklist`, `~/.cache/danny-agent-skills/bin/metrics`) adds a `tokens` event per batch, and a `step_tokens` event per step that carries `began`, to this same file afterwards, from Claude Code's session transcripts, which are exact; without transcripts it adds nothing. Each `tokens` event also carries `cache_breaks` and `max_uncached` (turns with more than 100k uncached input, and the largest). Per-agent `tokens` and `tools` in `agents` are the exception: they cost nothing to copy from the task notification and give per-agent cost and turn proxies without parsing transcripts.

At the end of the run, build the retrospective from this run's lines, not from memory: run `metrics tokens`, then `metrics summary <tasklist>` (without the tool, `grep '"run":"<id>"'` on the log and add up by hand). Apply nothing; the user decides.

- **Rung list** (`Tasklist-<RungId>-*.md`): give only the verdict line and the summary's "Stands out" lines. A per-rung retro ([retrospective.md](../../../project-planning/skills/plan-milestone/references/retrospective.md)) runs only for a failed, re-planned or escalated rung, from the escalation review; otherwise the milestone retro covers the rung.
- **Any other list**: the same short format as the rung retro (`plan-milestone`'s `references/retrospective.md` when installed): a verdict line (batches, rounds against the median, tier fit), the summary table pasted as is, numbered "Worth changing" items tagged `measured`, `observed` or `guess` with `→` and the change (at most 3 that are high impact or rest on a `guess` go first, marked `⚑`, each with one indented line: why, and two or three options with a pro and con, recommended first), a "Tooling" line only for a tool that clears 3% of the run's tokens, and one feedback block, in the shape of `retrospective.md`'s "Feedback block" (items tagged `[task-workflow]`, the skill version, run IDs, a `Diagnosed:` line, the suggested edits). Save it to the feedback inbox as `retrospective.md` describes and print only `retro feedback saved (<n> pending)`; without that file, write it to `${DANNY_SKILLS_STATE_DIR:-$HOME/.local/state/danny-agent-skills}/feedback/inbox/<utc-timestamp>-tasklist-run.md`.

Leave out every line that would say "none" or "nothing found". If nothing stands out, say so in one line and skip the block. An agent with far more `tools` than the others (about 2x the batch median, or over 30), a `TaskStop`, or repeat hand-backs always stands out: name its cause, or say it is unknown.

## Committing

- Do the staging, commit and metrics append in one Bash call. Take `sha` from `git rev-parse --short HEAD` in the same call: the batch's own commit, never the final move to `Completed/`, which gets no `batch` line.
- Stage the paths the implementer reported plus the tasklist file, nothing else. Compare against the starting `git status` so unrelated dirty files stay out.
- The commit message must stand on its own. The tasklist is working state that is regularly cleared out, so task IDs in a message would dangle. Write what changed and why, in the project's style. Leave out `T7`-style IDs, any mention of the tasklist or task list, and any mention of files that are not in the commit (such as unrelated untracked files). The tasklist edit that checks the task off rides along in the commit but is never described in the message. A commit that changes only the tasklist (re-planning a task) may say what the plan changed, but still without task IDs.
- Follow the repo's conventions for attribution lines.
- With `--confirm-commit`, show the commit message and `git diff --stat`, wait, and then continue the run if the user confirms. With `--no-commit`, stop after review passes.

## Token efficiency

A long run multiplies small wastes, so check at each batch boundary with three questions, answered from what you already saw (do not investigate):

1. Did several agents read or search the same files or answer the same question? (Project knowledge is missing.)
2. Did any batch take more than two correction rounds, or fail a check for a reason a script or doc could have prevented? (A guardrail is missing.)
3. Did agents repeat the same deterministic transform or shell sequence by hand? (A script is missing.)

Three or more agents repeating one discovery, more than two correction rounds, or the same hand-run sequence twice are enough to act. When one fires:

- Add the fix as tasks in the active tasklist, in a `G<n> Token efficiency` group, following the style the `audit-token-efficiency` skill uses (document-wide IDs, `Model`, `Context` starting `Found during <ID>`, `Done when`). The audit skill is manual-only, so do this check yourself; if the waste looks deeper than three questions can judge, suggest the user run `/audit-token-efficiency` with this tasklist as the target file.
- Tell the user what you added and why, in a line or two. Never add silently.
- **Small and useful now:** at most three tasks, none heavy or risky, and the savings plausibly exceed the cost of the fix. The fix is itself a batch with an implementer and a reviewer, often costing as much as two or three ordinary batches, so it pays off only when the repeated work is a large share of each remaining batch (agents spending most of their calls on rediscovery) and many batches remain. Weigh that honestly: small, cheap tasks rarely repay a fix, and agents on lighter models tend to explore regardless of a new doc. When in doubt, queue the fix instead. Say you are running them, then run them through the normal loop before the next batch.
- **Wire the fix into what remains.** Agents do not discover new files on their own. After a fix that adds project knowledge (a README, a doc, a script), add a one-line pointer to the `Context` of each open task it applies to, or name it in the implementer prompt, so the saving actually reaches them. Specify fixes that remove the expensive part of the work, not just the boilerplate around it.
- **Not useful for the remaining batches:** leave them queued and mention them in the final report.
- **Large, or heavy/risky:** do not run them. If later batches would benefit, pause and ask the user to confirm; otherwise leave them queued.

### Pause for a fresh session

Your context grows with every batch and is re-read on every turn, so a long run gets dearer per batch: in the log, the orchestrator's context per turn grows from about 66k tokens at the first batch to about 160k at the tenth, and its cost per batch more than doubles. A new session starts back at the first-batch cost. At each boundary, after the commit, count the load: batches committed in this session plus half the correction rounds (a `USER` stop the owner answers in the same session does not reset it, so a resume past the threshold pauses before its next batch). Open tasks here are those `tasklist next` can still pick; `USER`, `BLOCKED` and tasks whose `Needs` are blocked do not count, and when no task qualifies the normal stop wins. Pause when at least 2 open tasks remain and one of these holds:

- the load has reached 10;
- this session was compacted (you see a summary in place of the earlier conversation), since judgment drifts after it;
- you run on Opus and the open tasks no longer call for it (half or fewer are `heavy`; see [Orchestrator model](#orchestrator-model)), with at least 4 of them left.

To pause, write the `end` line (`stop` `pause`) and the `step` line, the handoff note (`Route: run`, `Waiting on: a fresh session to continue (paused: <signal>)`) as in the stop rule above, a one-line reason, then the `Next:` line from [Next step](#next-step). No retrospective: the run that finishes the list gives it, and its summary covers every session of the list. A user-scoped run (an ID, `--one`, `--no-commit`) or a user who said to keep going never pauses, and the Opus signal never fires when the user chose the model. The pause is a count, so it needs no advisor. The threshold of 10 is a first guess from the log; `load` on every `end` line lets it be tuned.

## Parallel mode

Only when the user asks. Parallel runs give each implementer its own git worktree, so changes cannot collide until merge.

- Choose tasks that are independent: no `Needs` between them and no overlap in the files their `Context` names. When overlap is likely, hold the later task back and run it after the earlier one merges.
- Only you edit the tasklist and commit. Collect results, review each in its own reviewer, then merge and commit serially in dependency order. Resolve nothing silently: a conflict stops the merge and goes to the user.
- Mark a running task `IN-PROGRESS` while it is dispatched, and clear that marker when it closes or fails. This is the only mode that uses the marker.
- Remove worktrees after merging.

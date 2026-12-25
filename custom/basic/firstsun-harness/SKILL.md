---
name: firstsun-harness
description: >-
  On-demand guardrails for a repository used by coding agents. Use when asked to initialize, audit,
  or improve a repository's agent setup (AGENTS.md/CLAUDE.md, verification commands, scope and
  worktree rules, production safety boundaries), to create, audit or update an `init.sh` that prepares
  and verifies worktrees, to fix recurring agent failures such as scope drift
  or unproven "done" claims, or to migrate off legacy harness state files (feature_list.json,
  progress.md, session-handoff.md). Not for routine coding tasks in a repository that is already set up.
license: MIT
metadata:
  origin: firstsun-dev/skills
  version: "3.1.0"
---

> Originally forked from [walkinglabs/learn-harness-engineering](https://github.com/walkinglabs/learn-harness-engineering) (2026-07-04); maintained independently.

# firstsun-harness

Guardrails, not a state manager. The repository already has places for tasks, progress, and history;
the harness points agents at them and makes verification and safety explicit. Invoke it to set up,
audit, or improve a repository. Day-to-day work follows the repository's own instructions.

Not for task or board management or deciding when a change needs OpenSpec (`firstsun-pm`), project bootstrap (`firstsun-project-init`),
prompt tuning, or app architecture.

Implements the [Firstsun Harness Standard 1.0](https://github.com/firstsun-dev/.github/blob/d8d40c9e29e72b8b50c571ceae70082840797858/standards/harness/SPEC.md)
(commit `d8d40c9e29e72b8b50c571ceae70082840797858`). This skill is usable without fetching it.

## One source of truth per concern

| Concern | Canonical source |
|---|---|
| Tasks and backlog | GitHub Issues |
| Priority and workflow status | GitHub Projects |
| Implementation progress and handoff | Branch, commits, Draft PR |
| Agent instructions | `AGENTS.md` / `CLAUDE.md` |
| Architecture and durable knowledge | Repository docs / ADRs |
| Complex change proposal, requirements, design, checklist | OpenSpec change and specs |
| Verification evidence | Local test results, CI, PR |
| History | Git log and merged PRs |
| Operational safety | Repository guardrails and executable checks |

Never add a tracking file, database, or sync step that copies one of these into another: an issue
links an OpenSpec change instead of repeating its tasks, and an ADR is written only when the knowledge
outlives the change's design.
If a repository uses a different tool for a concern, keep it; the rule is one source, not this list.

## Minimal baseline

1. A short instruction entrypoint ([template](templates/agents.md)). If both `AGENTS.md` and
   `CLAUDE.md` are needed, make one a symlink to (or `@import` of) the other.
2. The project's existing build and verification commands, or an `init.sh` where it is worth having (below).
3. The safety constraints that actually apply to this project.
4. Existing documentation, linked on demand.

Do not create empty placeholder documents.

## `init.sh`: when and how

Add one when worktrees need dependencies or generated files before work can start, or when the gates
have no single command. Otherwise document the existing commands; having no `init.sh` is not a finding.

| Command | Does |
|---|---|
| `./init.sh` | Prepares the environment if it is not ready. Verifies nothing |
| `./init.sh --check` | Read-only report in under a second: structure and readiness |
| `./init.sh --verify [scope...]` | Cheap checks. Never installs |
| `./init.sh --full` | Every gate, including security |

Exit codes: 0 success, 1 failed, 2 usage error, 3 blocked by a missing or stale prerequisite. 3 is never success.
On 3, run `./init.sh`. An agent never sets `HARNESS_EXTERNAL_ENV` (a CI attestation) or writes a marker to get past it.

- **Create:** `scripts/harness-template.sh render <profile>`, then edit the repository section.
- **Existing script:** never overwrite it. Bare `./init.sh` stops verifying, so move every caller that
  wants the gate to `--full` in the same change ([migration](references/migration.md#existing-initsh)).
- **Audit or update:** `scripts/harness-template.sh status init.sh`, then `update init.sh`.

Profiles, hooks, dependency kinds, offline and CI use: [init.sh template](references/init-template.md).
Read it only when working on an `init.sh`.

## Set up or tighten a repository

1. Read the instruction files, manifests, CI workflows, and test entrypoints that already exist.
2. Reuse their commands and conventions. Ask only what cannot be inferred safely.
3. Write or trim the entrypoint. Keep routing and invariants; move manuals to docs.
4. Run the verification commands you documented. Documented but never executed is `NOT RUN`.
5. Audit (below).

Do not overwrite an instruction file the project has edited; propose the change as a diff.

## Working protocol (what the instructions should lead an agent to do)

**Start.** Read the entrypoint, then only what the task needs. From an issue: read the issue, its
linked PRs, and any OpenSpec change it names. Resuming: read the Draft PR description, its commits,
its checks, and review comments before editing. No full-repository or history scan by default; cap
list and MCP results (`--limit`, field selection, line ranges). When the work needs the environment and
its condition is unknown, run `./init.sh --check`; run `./init.sh` only if it is not ready. Skip both for
work that needs no environment, such as a question or a prose edit.

**Isolate.** One task, one branch, one worktree when sessions run concurrently. Before editing, check
open PRs and worktrees for overlap on the same files. No unrelated refactoring; unrelated findings
become issues. Each worktree gets its own `node_modules` or `.venv` by running `./init.sh` there; never
symlink or copy them. Several tasks may be in flight at once; nothing requires a global "active feature".

**Verify.** Report each check as one of:

| Result | Meaning |
|---|---|
| `PASS` | Ran and succeeded |
| `FAIL` | Ran and failed, or a structural requirement is broken |
| `SKIP` | Deliberately not applicable, with the reason |
| `NOT RUN` | Applies but was not executed, with the reason, such as a missing tool. Scripts exit 3 |

`WARN` marks something that needs attention but does not block. Only `PASS` is evidence. Run the affected
scopes while iterating, and the full gate, or cite its CI run for the same commit, before calling work done. A narrow tier passing does not imply a broader one. Never call a failure
pre-existing without reproducing it on the base branch and saying so. Details:
[verification and safety](references/verification-and-safety.md).

**Hand off.** Push the branch and keep the Draft PR description current: what changed, verification
results, what remains, risks. Unfinished actionable work goes to an issue. Durable decisions and traps
go to docs or an ADR. No end-of-session state file.

**Done** means: behavior implemented, required checks `PASS` (others disclosed), evidence in the PR,
remaining work tracked, and no safety boundary crossed.

Small self-contained changes need a branch and a PR, not an invented issue.

## Safety boundaries

Production resources, credentials, databases, and infrastructure state need explicit rules in the
entrypoint: what is read-only, what needs approval, which preflight a destructive operation requires,
and how to roll back. Existing approval boundaries are never loosened by a harness change. Prefer an
executable guard over prose. See [verification and safety](references/verification-and-safety.md).

## Audit

Read the entrypoint, CI workflows, and verification scripts, then report each line as `PASS`, `FAIL`,
`SKIP`, or `NOT RUN` with evidence. No score.

- An instruction entrypoint exists, is concise, and is not duplicated across files.
- Documented verification commands exist; run them, or mark them `NOT RUN`.
- If there is an `init.sh`: `harness-template.sh status` is `current` or `unmanaged` (a hand-written script
  may conform), `--check` exits 0, a
  second bare run does nothing, and no caller still relies on the bare command to verify.
- CI calls the same commands, and a selected check cannot silently not run.
- Production, credential, and data boundaries match what the repository can actually damage.
- No instruction or gate depends on a state file; no startup step reads history or catalogs by default.

Prefer fixing a gap with an instruction line or a CI check in the repository over new tooling here.
A passing audit shows structure, not better agent behavior; for that, replay
[evals](evals/evals.json) in real sessions.

## Migrate from the legacy harness

If the audit finds legacy state files or references, follow
[migration](references/migration.md). Classify and reconcile their contents **before** removing
anything, and never recreate them afterwards.

# Migration

## Existing `init.sh`

Follow the standard's [MIGRATION.md](https://github.com/firstsun-dev/.github/blob/d8d40c9e29e72b8b50c571ceae70082840797858/standards/harness/MIGRATION.md).
In short, when it cannot be fetched:

1. On the unmodified default branch, list every gate the script runs, with its result.
2. Find every caller: `git grep -nE '(^|[^[:alnum:]_-])init\.sh'`, git hooks, package scripts, and
   workflows in other repositories.
3. Put installs and generators in the default mode, presence checks in `--check`, cheap checks in
   `--verify`, everything else in `--full`. Keep existing flags as added flags.
4. **In the same change**, move every caller that wants the gate to `--full`. Bare `./init.sh` no longer
   verifies, so a forgotten caller stays green without checking anything.
5. A CI job that installs by itself has no marker, so `--full` exits 3. Prefer `./init.sh` before it; otherwise
   set `HARNESS_EXTERNAL_ENV: "1"` on the verification step only ([CI](init-template.md#ci)).
6. Compare the gates before and after in the pull request, and confirm that a broken gate still fails CI. A gate of the old script
   that now reports `SKIP` is lost, not migrated: remove one of its scripts in a throwaway clone and confirm that `--full` fails.

Use [the template](init-template.md), or keep a hand-written script that conforms.

# Migrating from the legacy harness

Legacy artifacts: `feature_list.json`, `progress.md`, `session-handoff.md`, monthly progress
archives, their size gates, and instructions that require reading or updating them.

Do not delete first. Do not mass-migrate several repositories before one pilot is reviewed.

## 1. Inventory

Instruction files; the state files on the default branch **and** uncommitted or ignored copies in
local checkouts; decision docs; OpenSpec changes; open issues and PRs; verification scripts and CI;
every script, test, or doc that references a state file:

```bash
git grep -nE 'feature_list|progress\.md|session-handoff' -- . ':!archive'
```

Check open branches that edit the state files; they will conflict with the removal.

## 2. Classify every entry

| Class | Destination |
|---|---|
| Completed work | Git history; the one-time archive |
| Already in an issue or PR | Nothing, or a comment adding missing facts |
| Complex requirements without a spec | OpenSpec change, only if it meets the `firstsun-pm` criteria |
| Untracked actionable work | Reconcile with open issues, then create few, grouped issues |
| Pending operator action | Issue, with owner action and any deadline |
| Temporary operational restriction | Instruction entrypoint, with lift condition and issue link |
| Permanent invariant | Instruction entrypoint or area doc |
| Durable decision | Decision doc / ADR |
| Obsolete or superseded | Archive only |

A status of "in progress" does not prove work remains, and "done" does not prove it was verified.
Check the evidence. Work specified in OpenSpec keeps its checklist there; the issue links to it
without copying it. Never copy secret values anywhere. In public repositories, do not publish
security details that were only ever private.

## 3. Cut over, in one change

1. Move the state files once to `archive/legacy-harness/`. Leave existing archives as they are.
2. Rewrite the startup, scope, end-of-session, and Definition of Done instructions
   ([template](../templates/agents.md)).
3. Remove only the state-file gates. Keep every build, test, lint, plan, syntax, integration, E2E,
   approval, idempotency, and rollback check.
4. Update scripts, tests, CI path filters, and active docs that referenced the files.
5. Keep ignored scratch files ignored so old local copies are not committed by accident.

## 4. Prove it

- Every classified entry has a destination (record the mapping in the PR description).
- The repository's verification passes; compare the stage list before and after, so that only
  state-file stages disappeared.
- The search in step 1 finds no remaining active reference (historical records may keep theirs).

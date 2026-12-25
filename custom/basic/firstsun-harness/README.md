# firstsun-harness

Lightweight engineering guardrails for coding agents: context, verification, scope isolation,
operational safety, knowledge persistence, and token efficiency. It keeps no state of its own;
tasks live in GitHub Issues, progress in branches and PRs.

## Install

```bash
npx skills add firstsun-dev/skills --skill firstsun-harness
```

## Use

Ask the agent to set up, audit, or migrate a repository.

Where a repository benefits from an `init.sh`, the skill renders one from a versioned template. The
result is a single file with no runtime dependency on this skill:

```bash
scripts/harness-template.sh render node > init.sh
scripts/harness-template.sh status init.sh
scripts/harness-template.sh update init.sh
```

It implements the [Firstsun Harness Standard 1.0](https://github.com/firstsun-dev/.github/blob/b562454eef568f69dcf9edbba9376ec756b2b093/standards/harness/SPEC.md). See
[references/init-template.md](references/init-template.md).

## Files

| Path | Content |
|---|---|
| `SKILL.md` | Guardrails, audit checklist, workflow |
| `templates/agents.md` | Instruction entrypoint template |
| `templates/init/` | `init.sh` template: managed core and profiles |
| `scripts/harness-template.sh` | Render, inspect and update an `init.sh`; offline |
| `references/` | `init.sh` template; verification and safety; migration |
| `evals/evals.json` | Behavioral scenarios |

## Upgrading from 1.x

3.0 also removes the `audit-harness.mjs` script in favor of the checklist in `SKILL.md`.

2.0 removed `feature_list.json`, `progress.md`, `session-handoff.md`, monthly archives, the
state-size gate, the scaffolder (`create-harness.mjs`, including `--upgrade`), the five-subsystem
score, and the benchmark and HTML reports. There is no compatibility mode; see
[references/migration.md](references/migration.md).

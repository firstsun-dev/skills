# The `init.sh` template

For repositories where an `init.sh` is worth having (see `SKILL.md`). Implements
[Harness Standard 1.0](https://github.com/firstsun-dev/.github/blob/b562454eef568f69dcf9edbba9376ec756b2b093/standards/harness/SPEC.md);
IDs such as HS-ENV-3 refer to it. Everything below works offline once the skill is installed.

`<skill>` is the directory of this skill, for example `.agents/skills/firstsun-harness`.

## Create

```bash
<skill>/scripts/harness-template.sh profiles
<skill>/scripts/harness-template.sh render node > init.sh && chmod +x init.sh
```

Only do this when no `init.sh` exists. An existing one is migrated, not overwritten: move its logic into the repository section
and follow [migration](migration.md#existing-initsh).

| Profile | For |
|---|---|
| `node` | pnpm or npm, detected from the lockfile; runs the scripts `package.json` defines |
| `astro-cloudflare` | `node` plus `wrangler types` as a declared generated output |
| `obsidian` | `node` plus manifest, package and `versions.json` consistency |
| `python-uv` | uv; runs ruff, mypy, pyright and pytest where configured |
| `infra` | Terraform (`fmt`, `validate`, no backend) and Ansible syntax checks where playbooks exist |
| `docs` | No environment; you add the checks |

A profile is a starting point. Edit the repository section above the `# >>>` line freely: delete what does not apply and name every
gate the repository already has. Never edit the managed core below it.

## Repository section

| Setting | Meaning |
|---|---|
| `HARNESS_DEPS` | Space-separated dependency kinds. Default `auto`: pnpm, npm and uv from their lockfiles, several at once. `""` for none |
| `HARNESS_REQUIRED` | Array of paths that must exist; absence fails `--check` |
| `HARNESS_LOCAL_FILES` | Array of `"<file>:<example or doc>"`; absence is a warning. Files are never created or read |
| `HARNESS_GENERATED` | Array of files `repo_generate` creates. Declare all of them |
| `HARNESS_INPUTS` | Array of extra files, directories or quoted globs, usually generator inputs; a change makes the environment stale |
| `HARNESS_SCOPES` | Names accepted by `--verify <scope>`. `--full` runs all |
| `HARNESS_DEFAULT_SCOPES` | The cheap ones, run by `--verify` alone. Default: all scopes |
| `HARNESS_FLAGS` | Array of `"--name Description"`, each handled by `repo_flag_name` (dashes become underscores) |

| Hook | Called by |
|---|---|
| `repo_check` | `--check`, `--verify`, `--full`. Read-only and fast; use `require_path` |
| `repo_generate` | default mode, after installing |
| `repo_verify <scope>` | `--verify` and `--full`, once per scope (once without an argument if there are no scopes) |
| `repo_full` | `--full`, after every scope: builds, integration tests, security scans |

Write every check as `run <label> <command> [arg...]`:

```bash
repo_full() {
  run_script build                                   # a package.json script; SKIP when not defined
  run_in api "api tests" .venv/bin/pytest            # from a subdirectory
  if need_history "secret scan"; then run "secret scan" gitleaks git --redact; fi
}
```

- `run` records `PASS`, `FAIL`, or `NOT RUN` when the command does not exist. A later success does not hide an earlier failure.
- A bare command in a hook is not recorded. For a pipeline or several commands, use a script file or `run label sh -c '...'` with `set -e`.
- Do not call `run` or `result` in a subshell or pipe, such as `(cd api && run ...)`; the script stops with `FAIL`. Use `run_in`.
- A hook that reports nothing is `NOT RUN`, and one that returns non-zero without a result is `FAIL`.
- `need_history <label>` and `need_network <label>` report `NOT RUN` on a shallow clone or with `HARNESS_OFFLINE=1`.
- `result <PASS|WARN|FAIL|SKIP|"NOT RUN"> <subject> <action>` reports directly.
- Call tools from the environment (`node_modules/.bin/x`, `.venv/bin/x`), not through `npx` or `uvx`, which may download them.
- An added flag that needs the environment starts with `require_env || return`.
- Tool output is shown when a check fails, and always in CI or with `HARNESS_VERBOSE=1`.

## More dependency kinds

A kind is four functions, plus optional ones. For a second project in a subdirectory:

```bash
HARNESS_DEPS="auto api"
dep_api_dir() { echo api/.venv; }                    # one directory, git-ignored
dep_api_tool() { echo uv; }                          # commands that must exist
dep_api_inputs() { printf '%s\n' api/uv.lock api/pyproject.toml api/.python-version; }
dep_api_install() { cd api && uv sync --locked; }    # must fail when the lockfile is out of date
dep_api_env() { api/.venv/bin/python -V; }           # optional: facts read from the installed environment
```

`dep_<kind>_runtime` prints a runtime version known before installing. `dep_<kind>_prereq` prints a reason and fails when a runtime is
missing. Except for `_install` and `_prereq`, these also run in `--check`: no network, no writes, no package manager.

### Python without uv

Keep the project's convention; do not convert it to uv for the harness. With a fully pinned, hashed requirements file:

```bash
HARNESS_DEPS="auto venv"
dep_venv_dir() { echo .venv; }
dep_venv_tool() { echo python3; }
dep_venv_inputs() { printf '%s\n' requirements.txt pyproject.toml .python-version; }
dep_venv_env() { .venv/bin/python -V; }
dep_venv_install() {
  python3 -m venv --clear .venv || return
  if [ "${HARNESS_OFFLINE:-}" = 1 ]; then set -- --no-index --find-links "${PIP_WHEEL_DIR:-wheels}"; fi
  .venv/bin/python -m pip install --require-hashes -r requirements.txt "$@"
}
```

An unpinned requirements file is not reproducible (HS-INIT-4): pin it first, or record an exemption.

## Behavior to know

- **Force a new initialization:** `rm node_modules/.harness-ready && ./init.sh` (or the marker in `.venv` or `.terraform`). Needed after
  changing `.env` when a generator reads it, because `.env` is never hashed.
- **Offline:** `HARNESS_OFFLINE=1 ./init.sh` installs from the shared caches or fails. Terraform needs `TF_PLUGIN_CACHE_DIR`.
- **Editing a manifest** makes the environment stale, so `--verify` exits 3 until `./init.sh` has run again.
- **Worktrees:** run `./init.sh` in each one. Never symlink or copy `node_modules` or `.venv`; the package manager's cache is already shared.
- **Missing Python:** the script never downloads one. It reports `NOT RUN`; run `uv python install` yourself.

## CI

```yaml
- uses: actions/checkout@v6
  with:
    fetch-depth: 0 # only if a gate scans history
- run: ./init.sh
- run: ./init.sh --full
```

Any non-zero status must fail the job, 3 included. A workflow that installs dependencies itself can skip the first step: verification
then proceeds with a warning.

## Update

```bash
<skill>/scripts/harness-template.sh status init.sh
<skill>/scripts/harness-template.sh update init.sh
```

| Status | Exit | Do |
|---|---|---|
| `current` | 0 | Nothing |
| `outdated` | 10 | `update`, review the diff, run `--full` |
| `modified` | 11 | Move the local change into the repository section, restore the core from a fresh render, then update |
| `unmanaged` | 12 | Hand-written. It may conform as it is |
| `malformed` | 13 | Repair the marker lines, or restore the core from a fresh render |

`update` replaces only the core and refuses everything except `outdated`. It never downgrades.

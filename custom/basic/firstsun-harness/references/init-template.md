# The `init.sh` template

For repositories where an `init.sh` is worth having (see `SKILL.md`). Implements
[Harness Standard 1.0](https://github.com/firstsun-dev/.github/blob/d8d40c9e29e72b8b50c571ceae70082840797858/standards/harness/SPEC.md);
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
| `python-uv` | uv; runs ruff, mypy and pyright where configured, and pytest or unittest tests. Test files that no runner covers are `FAIL` |
| `infra` | Terraform (`fmt`, `validate`, no backend) and Ansible syntax checks where playbooks exist |
| `docs` | No environment; you add the checks |

The core body is the same for every profile; the ID in its opening line, such as `node@1.3.0`, names the profile. A profile is a starting point. Edit the repository section above the `# >>>` line freely: delete what does not apply and name every
gate the repository already has. Never edit the managed core below it.

## Repository section

| Setting | Meaning |
|---|---|
| `HARNESS_DEPS` | Space-separated dependency kinds. Default `auto`: pnpm, npm and uv from their lockfiles, several at once. `""` for none |
| `HARNESS_REQUIRED` | Array of paths that must exist; absence fails `--check` |
| `HARNESS_LOCAL_FILES` | Array of `"<file>:<example or doc>"`; absence is a warning. Files are never created or read |
| `HARNESS_GENERATED` | Array of files `repo_generate` creates. Declare all of them. Without a dependency kind, write them atomically (temporary file, then rename) |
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

Write every check through a runner. It records `PASS`, `FAIL`, or `NOT RUN` when the command does not exist, and a later success does not
hide an earlier failure.

```bash
repo_full() {
  run_script build                                   # a package.json script; FAIL when not defined
  run_shown_in api "api tests" .venv/bin/pytest      # from a subdirectory
  if need_history "secret scan"; then run "secret scan" gitleaks git --redact; fi
}
```

**Whether output may be shown is the hook author's decision** (HS-OUT-5):

| Runner | Output |
|---|---|
| `run`, `run_in <dir>`, `run_script_private` | Sensitive, the default. Never printed, not even in CI or with `HARNESS_VERBOSE=1`. After a local failure it stays in a private file whose path is printed, with a likely cause if the script recognizes one; CI keeps nothing |
| `run_shown`, `run_shown_in <dir>`, `run_script`, `run_script_optional` | Ordinary. Shown on failure, and always in CI or with `HARNESS_VERBOSE=1`. The command line is printed too |

Use a `shown` runner only when the tool cannot print credentials, machine-local configuration or remote data: linters, type checks, unit
tests. Installs, Terraform, secret scanners, and generators that read `.env` stay with `run`. Never pass a secret as an argument. The
profiles use `run_script` for lint, type check, test and build; change that if one of your scripts prints sensitive data.

- `run_script` and `run_script_private` take a script name and its aliases, and are `FAIL` when `package.json` defines none of them.
  Delete the checks the repository does not have. Use `run_script_optional`, which is `SKIP`, only for a script that is not a gate. To
  pass arguments, write `run_shown lint pnpm run lint --max-warnings=0`.
- A bare command in a hook is not recorded and its output is discarded. For a pipeline or several commands, use a script file or
  `run label sh -c '...'` with `set -e`.
- Do not call a runner or `result` in a subshell or pipe, such as `(cd api && run ...)`; the script stops with `FAIL`. Use `run_in`.
- `--verify` ends with a `SKIP other gates` line that names what only `--full` would have run.
- A hook that reports nothing is `NOT RUN`, and one that returns non-zero without a result is `FAIL`.
- `need_history <label>` and `need_network <label>` report `NOT RUN` on a shallow clone or with `HARNESS_OFFLINE=1`. A hook that uses the
  network must call `need_network` first, also in `repo_generate`.
- `result <PASS|WARN|FAIL|SKIP|"NOT RUN"> <subject> <action>` reports directly.
- Call tools from the environment (`node_modules/.bin/x`, `.venv/bin/x`), not through `npx` or `uvx`, which may download them.
- An added flag that needs the environment starts with `require_env || return`.

## More dependency kinds

A kind is four functions, plus optional ones. For a second project in a subdirectory:

```bash
HARNESS_DEPS="auto api"
dep_api_dir() { echo api/.venv; }                    # one directory, git-ignored
dep_api_tool() { echo uv; }                          # commands that must exist
dep_api_inputs() { printf '%s\n' api/uv.lock api/pyproject.toml api/.python-version; }
dep_api_install() { cd api && uv sync --locked; }    # must fail when the lockfile is out of date
dep_api_env() { [ -x api/.venv/bin/python ] && cat api/.venv/pyvenv.cfg; } # optional
```

| Optional function | Purpose |
|---|---|
| `dep_<kind>_runtime` | Print a runtime version known before installing |
| `dep_<kind>_env` | Print facts read from the installed environment |
| `dep_<kind>_version` | Print the package manager's version. Another version makes the environment stale. Not called by `--check` |
| `dep_<kind>_pinned` | Succeed when a tracked file pins that version exactly; then it is not queried |
| `dep_<kind>_prereq` | Before anything changes, print a reason and return 3 (`NOT RUN`) or 1 (`FAIL`) |

All except `_version`, `_prereq` and `_install` also run in `--check`: only standard text and file utilities, no network, no writes, no
package manager, nothing from the dependency directory. `_install` must not delete a directory it cannot prove it owns (HS-ISO-4).

### Python without uv

Keep the project's convention; do not convert it to uv for the harness. With a fully pinned, hashed requirements file:

```bash
HARNESS_DEPS="auto venv"
dep_venv_dir() { echo .venv; }
dep_venv_tool() { echo python3; }
dep_venv_inputs() { printf '%s\n' requirements.txt pyproject.toml .python-version; }
dep_venv_env() { [ -x .venv/bin/python ] && cat .venv/pyvenv.cfg; }
dep_venv_prereq() { # --clear deletes: only replace what python -m venv created for this path (it records the command since 3.11)
  [ ! -e .venv ] || grep '^command = ' .venv/pyvenv.cfg 2>/dev/null | grep -F "$PWD/.venv" >/dev/null ||
    { echo ".venv was not created here by python -m venv; to replace it: mv .venv .venv.old && ./init.sh"; return 1; }
}
dep_venv_install() {
  python3 -m venv --clear .venv || return
  if [ "${HARNESS_OFFLINE:-}" = 1 ]; then set -- --no-index --find-links "${PIP_WHEEL_DIR:-wheels}"; fi
  .venv/bin/python -m pip install --require-hashes -r requirements.txt "$@"
}
```

An unpinned requirements file is not reproducible (HS-INIT-4): pin it first, or record an exemption.

### Terraform

The `infra` profile initializes `.terraform/harness`, not `.terraform`: with an operator's data directory, `terraform init` contacts the
recorded backend in spite of `-backend=false`. `TF_CLI_CONFIG_FILE` and `TF_PLUGIN_CACHE_DIR` apply unchanged.

- For offline use, set `TF_LOCAL_SOURCES=yes` only when providers come from a filesystem mirror (without `direct`) or `-plugin-dir` and all
  modules are local or vendored. Otherwise offline initialization is `NOT RUN`.
- The lock file needs checksums for every platform: a maintainer runs `terraform providers lock -platform=...`.
- A gate that needs state, such as a plan, stays a separate command. Report it in `repo_full` as `SKIP` with that command.
- For several root modules, copy the `dep_terraform_*` functions into one kind per module.

## Behavior to know

- **States:** `--verify` and `--full` run only on an environment that `./init.sh` completed. `missing`, `unconfirmed` (no marker, for example
  after a kill) and `stale` exit 3; run `./init.sh`.
- **`--check` says `unverified`:** the inputs match, but no exact package manager version is pinned and `--check` may not query it.
  Pin it, for example with `packageManager` in `package.json`, or ignore the warning: the other modes do compare the version.
- **Force a new initialization:** `rm node_modules/.harness-ready && ./init.sh` (or the marker in `.venv` or `.terraform/harness`). Needed
  after changing `.env` when a generator reads it, because `.env` is never hashed.
- **Offline:** `HARNESS_OFFLINE=1` asks every tool to work offline. An insufficient cache is `FAIL`; work known to need the network is
  `NOT RUN`. It is cooperative, not isolation: a lifecycle script or test can still connect. Enforce isolation outside the script.
- **Editing a manifest** makes the environment stale, so `--verify` exits 3 until `./init.sh` has run again.
- **Worktrees:** run `./init.sh` in each one. Never symlink or copy `node_modules` or `.venv`; the package manager's cache is already shared.
- **Python:** the script never downloads one, and never touches a `.venv` that uv did not create. It prints what to do instead.

**Updating from core 1.1.0:** a script that was `SKIP` because `package.json` does not define it is now `FAIL`. Delete that line from the
repository section, or use `run_script_optional`. The update does not change that section.

## CI

```yaml
- uses: actions/checkout@v6
  with:
    fetch-depth: 0 # only if a gate scans history
- run: ./init.sh
- run: ./init.sh --full
```

Any non-zero status must fail the job, 3 included. A job that must keep its own install attests it, on the verification step only:

```yaml
- run: pnpm install --frozen-lockfile
- run: ./init.sh --full
  env:
    HARNESS_EXTERNAL_ENV: "1" # the step above completed in this job
```

This accepts only an environment without a marker; stale, missing and absent generated outputs still block. Never set it locally, in a
profile or organization-wide, for a restored dependency cache, or as an agent to get past exit 3 (HS-ENV-7).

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
| `unknown` | 14 | This skill has no template with that ID. Update the skill |

`update` replaces only the core, keeps the ID, and refuses everything except `outdated`. It never downgrades. Moving to another profile is a
manual migration. The status covers the core only; the repository section is expected to differ. Run it on demand or in CI, not at startup.

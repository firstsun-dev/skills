#!/usr/bin/env bash
# Tests for custom/basic/firstsun-harness: the init.sh core, its profiles and harness-template.sh.
# Offline: package managers are stubs that record their calls. Everything happens in a temporary directory.
# HARNESS_TEST_BASH=/path/to/bash runs the scripts under test with another bash, such as 3.2.
# shellcheck disable=SC2016,SC2028,SC2119,SC2120,SC2329 # stub and fixture text; functions are called indirectly
set -u -o pipefail

skill="$(CDPATH='' cd -P "$(dirname "${BASH_SOURCE[0]}")/../custom/basic/firstsun-harness" && pwd -P)" || exit 1
core="$skill/templates/init/core.sh"
SH="${HARNESS_TEST_BASH:-$(command -v bash)}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/harness-test.XXXXXX")" || exit 1
WORK="$(cd -P "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' HUP INT TERM
unset CI GITHUB_ACTIONS TF_BUILD JENKINS_URL HARNESS_EXTERNAL_ENV HARNESS_OFFLINE HARNESS_VERBOSE TF_PLUGIN_CACHE_DIR TF_CLI_ARGS TF_CLI_ARGS_init TF_DATA_DIR GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
REAL_NODE="$(command -v node)" || { echo "NOT RUN harness template tests: node not found"; exit 3; }
export REAL_NODE

# --- tools: a PATH that holds only stubs and the system tools init.sh may use -----------------------------------------------

mkdir -p "$WORK/sys" "$WORK/bin" "$WORK/py" "$WORK/rendered"
for tool in awk bash cat chmod cmp cp cut dirname env find git grep head ln ls mkdir mktemp mv sed sh sha256sum shasum sleep sort tail touch tr uname wc xargs; do
  path="$(command -v "$tool" 2>/dev/null)" && ln -s "$path" "$WORK/sys/$tool"
done
export ORIGINAL_PATH="$PATH" # rm may be a wrapper that looks for the real one on PATH
printf '#!/bin/sh\nPATH="$ORIGINAL_PATH" exec rm "$@"\n' >"$WORK/sys/rm"
chmod +x "$WORK/sys/rm"

cat >"$WORK/bin/node" <<'STUB'
#!/bin/sh
echo "node $*" >>"$STUB_LOG"
[ "$1" = -v ] && { echo "${STUB_NODE:-v22.1.0}"; exit 0; }
exec "$REAL_NODE" "$@"
STUB
cat >"$WORK/bin/pnpm" <<'STUB'
#!/bin/sh
echo "${0##*/} $*" >>"$STUB_LOG"
case "$1" in
  --version) echo "${STUB_PM:-10.0.0}" ;;
  install | ci)
    [ -z "${STUB_SECRET:-}" ] || echo "token $STUB_SECRET"
    [ "$1" = install ] || rm -rf node_modules
    mkdir -p node_modules/.bin
    if [ -n "${STUB_HANG:-}" ]; then : >"$STUB_HANG"; sleep 1; fi
    if [ -n "${STUB_FAIL:-}" ]; then printf "stub: install broke"; exit 1; fi
    if grep -q wrangler package.json; then
      printf '#!/bin/sh\necho "wrangler $*" >>"$STUB_LOG"\n[ -n "${STUB_NO_TYPES:-}" ] || echo types >worker-configuration.d.ts\n' >node_modules/.bin/wrangler
      chmod +x node_modules/.bin/wrangler
    fi ;;
  run) exec sh -c "$("$REAL_NODE" -p 'require(process.cwd() + "/package.json").scripts[process.argv[1]]' "$2")" ;;
esac
STUB
cp "$WORK/bin/pnpm" "$WORK/bin/npm"
cat >"$WORK/bin/uv" <<'STUB'
#!/bin/sh
echo "uv $*" >>"$STUB_LOG"
case "$1" in
  --version) echo "uv ${STUB_PM:-0.1.0}" ;;
  python) [ -z "${STUB_NO_PYTHON:-}" ] ;;
  venv) echo "VIRTUAL_ENV='$PWD/.venv'" >.venv/bin/activate ;;
  sync)
    [ -z "${STUB_UV_FAIL:-}" ] || { echo "stub: sync broke"; exit 2; }
    mkdir -p .venv/bin
    printf 'uv = 0.1.0\nversion_info = 3.12.4\n' >.venv/pyvenv.cfg
    [ -f .venv/bin/activate ] || echo "VIRTUAL_ENV='$PWD/.venv'" >.venv/bin/activate
    rm -f .venv/bin/python; ln -s "$STUB_PY" .venv/bin/python ;;
esac
STUB
cat >"$WORK/bin/terraform" <<'STUB'
#!/bin/sh
echo "terraform $* [data=${TF_DATA_DIR:-} checkpoint=${CHECKPOINT_DISABLE:-} args=${TF_CLI_ARGS:-}${TF_CLI_ARGS_init:-}]" >>"$STUB_LOG"
case " $* " in *" version "*) echo "Terraform v${STUB_PM:-1.9.0}" ;; esac
STUB
printf '#!/bin/sh\necho "Python 3.12.4"\n' >"$WORK/py/python3.12"
chmod +x "$WORK"/bin/* "$WORK/py/python3.12"
export PATH="$WORK/bin:$WORK/sys"

for profile in node astro-cloudflare obsidian python-uv infra docs; do
  "$SH" "$skill/scripts/harness-template.sh" render "$profile" >"$WORK/rendered/$profile.sh" || exit 1
done

# --- helpers ------------------------------------------------------------------------------------------------------------------

group="" failures=0 count=0
ok() { count=$((count + 1)); }
bad() { failures=$((failures + 1)); printf 'FAIL %s: %s\n' "$group" "$1"; [ ! -f "$OUT" ] || sed 's/^/    | /' "$OUT"; }
# try <name> <expected status> <expected text or ""> <command...>
try() {
  local name="$1" want="$2" text="$3" rc
  shift 3
  : >"$STUB_LOG"
  "$@" >"$OUT" 2>&1
  rc=$?
  if [ "$rc" -ne "$want" ]; then bad "$name: status $rc, expected $want"
  elif [ -n "$text" ] && ! grep -qF -- "$text" "$OUT"; then bad "$name: output lacks '$text'"
  else ok; fi
}
init() { "$SH" ./init.sh "$@"; }
lacks() { if grep -qF -- "$2" "$OUT"; then bad "$1: output has '$2'"; else ok; fi; }
called() { if grep -qF -- "$2" "$STUB_LOG"; then ok; else bad "$1: no call '$2' in: $(tr '\n' ';' <"$STUB_LOG")"; fi; }
not_called() { if grep -qE -- "$2" "$STUB_LOG"; then bad "$1: unexpected call in: $(tr '\n' ';' <"$STUB_LOG")"; else ok; fi; }
installers='^(pnpm|npm) (install|ci)|^uv (sync|venv)|^terraform.* init |^wrangler'
managers='^(pnpm|npm|uv|terraform|wrangler)' # --check may not run these at all
absent() { if grep -rqF -- "$2" "$OUT" "${@:3}"; then bad "$1: '$2' leaked"; else ok; fi; }
warm() { try "$1: ready" 0 "ready, nothing to do" init; not_called "$1: no installer" "$installers"; }
stale() { # stale <name>: blocked, then one default run installs, then warm
  try "$1: verify is blocked" 3 "NOT RUN" init --verify
  try "$1: check warns" 0 "WARN" init --check
  try "$1: initializes" 0 "PASS environment: initialized" init
  called "$1: reinstalls" "$2"
  warm "$1"
}
await_install() { # until the stubbed install of STUB_HANG has started, for at most 10 seconds
  local i
  for ((i = 0; i < 200; i++)); do [ ! -f "$G/hang" ] || return 0; sleep 0.05; done
  bad "the install did not start"
}
commit() { git add -A && git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm "${1:-x}"; }
# new <directory> <profile>: a git repository with that init.sh, and cd into it.
new() {
  mkdir -p "$1" && cd "$1" && git init -q . || exit 1
  cp "$WORK/rendered/$2.sh" init.sh
  printf 'node_modules/\n.venv/\n.terraform/\nworker-configuration.d.ts\n' >.gitignore
  echo '# x' >AGENTS.md
}
new_node() { # new_node <directory> [profile] [lockfile]
  new "$1" "${2:-node}"
  echo '{"name":"x","scripts":{"lint":"echo linted","typecheck":"echo typed","test":"echo tested","build":"echo built"},"devDependencies":{"a":"1"}}' >package.json
  echo lock >"${3:-pnpm-lock.yaml}"
  commit
}
new_section() { # new_section <directory>: repository section on stdin
  new "$1" docs
  { cat; cat "$core"; } >init.sh
}
# frozen <name> <command...>: the command must leave the current tree, TMPDIR and HOME untouched.
snapshot() { find "$1" -exec ls -ld {} + | tr -s ' ' | cut -d' ' -f1,5- | sort; }
untouched() { [ -z "$(find . "$TMPDIR" "$HOME" -newer "$G/ref")" ] && [ "$(snapshot .)" = "$before" ]; }
freeze() { find . "$TMPDIR" "$HOME" -exec touch -h -t 202001010000 {} +; touch -t 202001010001 "$G/ref"; before="$(snapshot .)"; }

# --- test groups --------------------------------------------------------------------------------------------------------------

test_cold_warm() {
  new_node "$G/a dir with spaces/repo"
  try "cold" 0 "PASS environment: initialized" init
  called "cold" "pnpm install --frozen-lockfile --prefer-offline"
  lacks "cold runs no checks" "lint"
  warm "warm"
  try "from another directory" 0 "ready" sh -c "cd / && '$SH' '$PWD/init.sh'"
  try "verify" 0 "PASS lint: succeeded" init --verify
  lacks "verify default scopes only" "PASS test"
  if grep -q "SKIP other gates: not run: test, the gates only --full has; run ./init.sh --full" "$OUT"; then ok; else bad "verify names what it did not run"; fi
  try "one scope" 0 "not run: lint, typecheck, the gates only --full has" init --verify test
  try "full" 0 "PASS build" init --full
  if grep -q 'PASS lint' "$OUT" && grep -q 'PASS test' "$OUT"; then ok; else bad "full is a superset"; fi
  lacks "full leaves nothing out" "other gates"
  not_called "full does not install" "$installers (install|ci)"
  rm node_modules/.harness-ready
  try "deleting the marker forces a run" 0 "initialized" init
  called "deleting the marker" "pnpm install"
  rm node_modules/.harness-ready
  try "unconfirmed is blocked" 3 "NOT RUN pnpm environment: unconfirmed" init --verify
  lacks "unconfirmed runs no checks" "lint"
  try "unconfirmed, full" 3 "NOT RUN pnpm environment: unconfirmed" init --full
  try "unconfirmed, check" 0 "WARN pnpm environment: unconfirmed" init --check
}

test_invalidation() {
  new_node "$G/r"
  mkdir -p packages/a && echo '{"name":"a"}' >packages/a/package.json
  init >/dev/null
  warm "baseline"
  echo lock2 >pnpm-lock.yaml; stale "lockfile" "pnpm install"
  echo '{"name":"y","dependencies":{}}' >package.json; stale "manifest" "pnpm install"
  echo '{"name":"a2"}' >packages/a/package.json; stale "workspace manifest" "pnpm install"
  mkdir packages/b && echo '{"name":"b"}' >packages/b/package.json; stale "new workspace manifest" "pnpm install"
  echo 'packages: []' >pnpm-workspace.yaml; stale "workspace configuration" "pnpm install"
  echo 22 >.nvmrc; stale "runtime pin" "pnpm install"
  echo 'token=secret' >.npmrc; warm "an untracked .npmrc is not read"
  git add .npmrc; stale "tracked .npmrc" "pnpm install"
  echo A=1 >.env; warm "an .env is not read"
  export STUB_NODE=v23.0.0; stale "runtime version" "pnpm install"
  export STUB_PM=10.1.0
  try "unpinned manager: check does not claim ready" 0 "WARN pnpm environment: unverified" init --check
  not_called "unpinned manager: check does not query it" "$managers"
  stale "package manager version" "pnpm install"
  echo '{"packageManager":"pnpm@10.1.0","scripts":{"lint":"true","typecheck":"true"},"dependencies":{}}' >package.json; stale "a new pin" "pnpm install"
  marker="$(cat node_modules/.harness-ready)"; printf '%s\n' "${marker%%$'\n'*}" >node_modules/.harness-ready
  stale "truncated marker" "pnpm install"
  STUB_PM=10.2.0 try "pinned manager" 0 "ready, nothing to do" init
  not_called "pinned manager is not queried" "$managers"
  try "pinned manager: check" 0 "PASS pnpm environment: ready" init --check
  try "pin differs" 0 "WARN node: version 23.0.0 differs from 22 in .nvmrc" init --check
  cd "$G" && mv r moved && cd moved || exit 1
  stale "moved tree" "pnpm install"
  echo garbage >node_modules/.harness-ready; stale "unreadable marker" "pnpm install"
  : >node_modules/.harness-ready; stale "empty marker" "pnpm install"
  mv node_modules/.harness-ready node_modules/.harness-ready.tmp
  try "a temporary file is not a marker" 3 "unconfirmed" init --verify
  init >/dev/null
  mkdir -p "$G/.volta/bin"; cp "$WORK/bin/node" "$G/.volta/bin/"
  PATH="$G/.volta/bin:$PATH" try "installing shim: check" 0 "stale: its inputs or runtime version cannot be read" init --check
  not_called "installing shim: not run by check" "^node -v"
  PATH="$G/.volta/bin:$PATH" try "installing shim: verify" 0 "PASS pnpm environment: ready" init --verify
}

test_generated() {
  new_node "$G/r" astro-cloudflare
  sed 's/"a":"1"/"wrangler":"1"/' package.json >p && mv p package.json
  echo '{}' >wrangler.jsonc
  try "cold" 0 "PASS wrangler types" init
  called "generator" "wrangler types"
  warm "baseline"
  echo '{"x":1}' >wrangler.jsonc; stale "declared input" "wrangler types"
  rm worker-configuration.d.ts; stale "missing output" "wrangler types"
  rm worker-configuration.d.ts node_modules/.harness-ready
  try "missing output without a marker is named" 3 "NOT RUN worker-configuration.d.ts: declared generated output is absent" init --verify
  HARNESS_EXTERNAL_ENV=1 try "attestation does not hide it" 3 "NOT RUN worker-configuration.d.ts" init --verify
  lacks "attestation runs no checks" "lint"
  try "check names it" 0 "WARN worker-configuration.d.ts" init --check
  STUB_NO_TYPES=1 try "generator creates nothing" 1 "repo_generate did not create it" init
  try "then verify is blocked" 3 "NOT RUN pnpm environment: stale" init --verify

  new_section "$G/nodeps" <<'SECTION'
HARNESS_DEPS=""
HARNESS_GENERATED=(out/one)
repo_generate() { run generate sh -c 'mkdir -p out && : >out/one'; }
repo_verify() { run check true; }
SECTION
  try "outputs only: verify is blocked" 3 "NOT RUN out/one: declared generated output is absent" init --verify
  try "outputs only: initializes" 0 "PASS generate" init
  warm "outputs only"
  try "outputs only: verifies" 0 "PASS check" init --verify

  new_section "$G/inputs" <<'SECTION'
HARNESS_DEPS="auto"
HARNESS_INPUTS=(schema "sql/*.sql" .env)
HARNESS_SCOPES=none
SECTION
  echo '{"dependencies":{}}' >package.json; echo l >package-lock.json; echo A=1 >.env
  mkdir schema sql; echo 1 >schema/a; echo 1 >"sql/b c.sql"
  init >/dev/null; warm "inputs"
  echo 2 >schema/a; stale "input directory" "npm ci"
  echo 2 >"sql/b c.sql"; stale "input glob" "npm ci"
  echo 1 >schema/new; stale "new file in an input directory" "npm ci"
  echo A=2 >.env; warm "a declared .env is still not read"
}

test_failure() {
  new_node "$G/r"
  STUB_FAIL=1 try "failed install" 1 "FAIL pnpm install" init
  lacks "install output is withheld" "stub: install broke"
  if grep -q "status 1 .*reproduce: ./init.sh" "$OUT"; then ok; else bad "failure names status and command"; fi
  log="$(sed -n 's/.*; see \(.*\)); reproduce.*/\1/p' "$OUT")"
  if grep -q "stub: install broke" "$log"; then ok; else bad "the private log is readable"; fi
  case "$(ls -l "$log")" in -rw-------*) ok ;; *) bad "log mode: $(ls -l "$log")" ;; esac
  rm -f "$log"
  lacks "an unknown failure gets no hint" "likely cause"
  hint() { # hint <text in the log> <expected cause>
    STUB_FAIL=1 STUB_SECRET="$1 hunter2" try "hint: $1" 1 "likely cause: $2" init
    lacks "hint: $1" "hunter2"; rm -f "$TMPDIR"/harness.*
  }
  hint "ERR_PNPM_OUTDATED_LOCKFILE" "the lockfile does not match"
  hint "getaddrinfo ENOTFOUND registry.invalid" "a host could not be reached"
  hint "npm error code E401" "the registry refused"
  hint "ERR_PNPM_NO_OFFLINE_TARBALL" "a package is not in the local cache"
  hint "ENOSPC" "the disk is full"
  mkdir -p src; echo x >src/tracked.ts; echo x >src/other.ts; git add src/tracked.ts
  STUB_FAIL=1 STUB_SECRET="hunter2/src/tracked.ts:3:hunter2 src/other.ts" try "hint: tracked file" 1 "its last lines mention src/tracked.ts; reproduce" init
  lacks "hint: only tracked names" "hunter2"; lacks "hint: only tracked names" "other.ts"
  rm -f "$TMPDIR"/harness.*
  try "after a failure" 3 "NOT RUN pnpm environment: stale" init --verify
  not_called "blocked verify runs nothing" "$installers"
  try "after a failure, full" 3 "run ./init.sh" init --full
  try "after a failure, check" 0 "WARN pnpm environment: stale" init --check
  try "recovery" 0 "initialized" init
  warm "recovery"
  echo lock2 >pnpm-lock.yaml
  CI=1 STUB_FAIL=1 try "failed reinstall" 1 "no log is kept" init
  echo lock >pnpm-lock.yaml
  try "the old marker does not survive" 3 "stale" init --verify

  signals="TERM INT"
  if [ "$("$SH" -c 'kill -s INT $$; echo ignored' 2>/dev/null)" = ignored ]; then
    signals=TERM; echo "SKIP failure: INT, which a background process ignores"
  fi
  for signal in $signals; do
    rm -rf node_modules "$G/hang"
    (set -m; STUB_HANG="$G/hang" "$SH" ./init.sh >"$OUT" 2>&1 & pid=$!
      await_install
      kill -s "$signal" "$pid"; wait "$pid"; echo $? >"$G/rc")
    if [ "$(cat "$G/rc")" = 1 ]; then ok; else bad "$signal: status $(cat "$G/rc")"; fi
    try "$signal: verify is blocked" 3 "NOT RUN pnpm environment: stale" init --verify
  done
  try "after an interruption" 0 "initialized" init

  killed() { # start an install and kill it outright
    rm -f "$G/hang"
    STUB_HANG="$G/hang" "$SH" ./init.sh >"$OUT" 2>&1 & pid=$!
    await_install
    kill -s KILL "$pid"; wait "$pid" 2>/dev/null
    sleep 1.2; rm -f "$TMPDIR"/harness.* # the orphaned stub finishes; nothing could remove its log
  }
  echo lock2 >pnpm-lock.yaml; killed; echo lock >pnpm-lock.yaml
  try "killed outright: the old marker was removed first" 3 "NOT RUN pnpm environment: stale" init --verify
  init >/dev/null; rm -rf node_modules; killed
  try "killed during the first install" 3 "NOT RUN pnpm environment: unconfirmed" init --verify
  try "killed during the first install, full" 3 "NOT RUN" init --full
  try "recovers from a kill" 0 "initialized" init
  warm "after a kill"
  new_node "$G/npm" node package-lock.json
  init >/dev/null; echo lock2 >package-lock.json; killed
  if [ -e node_modules/.harness-ready ]; then bad "fixture: npm ci keeps the marker"; else ok; fi
  try "killed after the directory was recreated" 3 "NOT RUN npm environment: unconfirmed" init --verify
  try "recovers from a recreated directory" 0 "initialized" init
  cd "$G/r" || exit 1

  rm -rf node_modules; mkdir "$G/shared"; ln -s "$G/shared" node_modules
  try "symlink: default" 1 "FAIL pnpm environment: not isolated" init
  not_called "symlink: no install" "$installers"
  if [ -z "$(ls -A "$G/shared")" ]; then ok; else bad "symlink: target changed"; fi
  try "symlink: verify" 3 "NOT RUN pnpm environment: not isolated" init --verify
  HARNESS_EXTERNAL_ENV=1 try "symlink: attested" 3 "not isolated" init --verify
  try "symlink: check" 0 "WARN pnpm environment: not isolated" init --check
}

test_attestation() {
  new_node "$G/r"
  HARNESS_EXTERNAL_ENV=1 try "missing" 3 "NOT RUN pnpm environment: missing" init --verify
  mkdir node_modules
  HARNESS_EXTERNAL_ENV=1 try "unconfirmed" 0 "WARN pnpm environment: unconfirmed, accepted" init --full
  if grep -q 'PASS build' "$OUT"; then ok; else bad "attested checks run"; fi
  HARNESS_EXTERNAL_ENV=true try "only 1 counts" 3 "NOT RUN" init --verify
  HARNESS_EXTERNAL_ENV=1 try "check ignores it" 0 "unconfirmed: node_modules" init --check
  HARNESS_EXTERNAL_ENV=1 try "default mode ignores it" 0 "PASS pnpm install" init
  echo lock2 >pnpm-lock.yaml
  HARNESS_EXTERNAL_ENV=1 try "stale" 3 "NOT RUN pnpm environment: stale" init --verify
  HARNESS_EXTERNAL_ENV=1 STUB_FAIL=1 try "a failed init" 1 "FAIL" init
  HARNESS_EXTERNAL_ENV=1 try "after a failed init" 3 "NOT RUN pnpm environment: stale" init --verify
  rm -f "$TMPDIR"/harness.*
  for profile in "$WORK"/rendered/*.sh; do
    # shellcheck disable=SC2143 # grep -q would race with pipefail
    if [ -n "$(grep -E 'HARNESS_EXTERNAL_ENV=' "$profile" | grep -vE '^ +("HARNESS_EXTERNAL_ENV=1 \(CI|result WARN )')" ]; then bad "$profile sets the attestation"; else ok; fi
  done
}

test_secrets() {
  new_section "$G/r" <<'SECTION'
HARNESS_DEPS=""
HARNESS_SCOPES="private ordinary bare interrupted"
leak() { echo "token hunter2"; echo "token hunter2" >&2; return "$1"; }
repo_verify() {
  case "$1" in
    private) run private leak 4; run argument sh -c 'echo "$0"; exit 1' hunter2 ;;
    ordinary) run_shown ordinary sh -c 'echo "seen here"; exit 5' ;;
    bare) leak 0; run fine true ;;
    interrupted) run private sh -c 'echo "token hunter2"; kill -s TERM "$1"; sleep 0.2' x "$$" ;;
  esac
}
SECTION
  for setting in A=1 CI=1 HARNESS_VERBOSE=1 "CI=1 HARNESS_VERBOSE=1"; do
    # shellcheck disable=SC2086
    try "$setting: private failure" 1 "FAIL private: status 4" env $setting "$SH" ./init.sh --verify private
    absent "$setting: private" hunter2
    case "$setting" in
      CI*) if [ -z "$(ls -A "$TMPDIR")" ]; then ok; else bad "$setting: a log was kept in CI"; fi ;;
      *) if [ "$(find "$TMPDIR" -name 'harness.*' | grep -c .)" -eq 2 ]; then ok; else bad "$setting: no private log"; fi ;;
    esac
    rm -f "$TMPDIR"/harness.*
    # shellcheck disable=SC2086
    try "$setting: interrupted" 1 "stopped before finishing, during private" env $setting "$SH" ./init.sh --verify interrupted
    absent "$setting: interrupted" hunter2
    # shellcheck disable=SC2086
    try "$setting: bare command in a hook" 0 "PASS fine" env $setting "$SH" ./init.sh --verify bare
    absent "$setting: bare" hunter2
    # shellcheck disable=SC2086
    try "$setting: ordinary failure" 1 "seen here" env $setting "$SH" ./init.sh --verify ordinary
    if grep -q "status 5 (output above); reproduce: sh -c" "$OUT"; then ok; else bad "$setting: reproduce command"; fi
  done
  if [ -z "$(ls -A "$TMPDIR")" ]; then ok; else bad "a log outlived an interruption or an ordinary check"; fi
  mkdir tmp; TMPDIR="$PWD/tmp" try "TMPDIR in the worktree" 1 "see /tmp/harness." init --verify private
  sed -n 's/.*; see \(\/tmp\/harness[^)]*\)).*/\1/p' "$OUT" | while IFS= read -r log; do rm -f "$log"; done
  new_node "$G/install"
  STUB_SECRET=hunter2 STUB_FAIL=1 CI=1 try "install in CI" 1 "FAIL pnpm install: status 1" init
  absent "install" hunter2
}

test_check_read_only() {
  new_node "$G/r"
  : >uv.lock; echo '[project]' >pyproject.toml; ln -s AGENTS.md CLAUDE.md; commit
  freeze; try "missing environment" 0 "WARN pnpm environment: missing" init --check
  if untouched; then ok; else bad "check changed a missing environment"; fi
  init >/dev/null
  freeze; try "ready" 0 "WARN uv environment: unverified" init --check
  not_called "check executes no package manager" "$managers"
  if untouched; then ok; else bad "check changed a ready environment"; fi
  if [ "$(wc -l <"$OUT")" -le 4 ]; then ok; else bad "check is concise"; fi
  if [ -z "$(git status --porcelain)" ]; then ok; else bad "check changed git status"; fi
  echo x >pnpm-lock.yaml
  freeze; try "stale" 0 "WARN pnpm environment: stale" init --check
  if untouched; then ok; else bad "check changed a stale environment"; fi
  : >node_modules/new
  if untouched; then bad "the change detector does not work"; else ok; fi
  rm AGENTS.md
  try "broken link and missing file" 1 "FAIL CLAUDE.md: tracked symlink is broken" init --check
  if grep -q "FAIL AGENTS.md: required path is missing" "$OUT"; then ok; else bad "missing file"; fi
}

test_exit_codes() {
  new_section "$G/r" <<'SECTION'
HARNESS_DEPS=""
HARNESS_SCOPES="good fail absent both hidden silent exits subshell last"
HARNESS_FLAGS=("--security Scan" "--needs-env Uses the environment")
HARNESS_LOCAL_FILES=(".env:.env.example")
quiet_failure() { false; true; }
repo_verify() {
  case "$1" in
    good) run good true ;;
    fail) run fail false; run later true ;;
    absent) run absent no-such-tool ;;
    both) run absent no-such-tool; run fail false ;;
    hidden) run absent no-such-tool; false ;;
    exits) exit 0 ;;
    subshell) (run inner false); run outer true ;;
    last) run inner sh -c 'exit 127' ;;
  esac
}
repo_flag_security() { if need_history scan && need_network scan; then run scan true; fi; }
repo_flag_needs_env() { require_env || return; run flag true; }
SECTION
  try "0" 0 "PASS good" init --verify good
  try "1 is not masked by a later success" 1 "FAIL fail" init --verify fail
  try "3" 3 "NOT RUN absent: no-such-tool not found" init --verify absent
  try "failed and blocked is 1" 1 "NOT RUN absent" init --verify both
  try "unexplained hook status" 1 "FAIL repo_verify: returned 1" init --verify hidden
  try "a scope without a check" 3 "NOT RUN repo_verify silent" init --verify silent
  try "exit 0 in a hook" 1 "FAIL init.sh: stopped before finishing" init --verify exits
  try "run in a subshell" 1 "FAIL init.sh" init --verify subshell
  try "status 127" 3 "NOT RUN inner" init --verify last
  try "several scopes" 1 "FAIL fail" init --verify good fail
  try "added flag" 0 "PASS scan" init --security
  HARNESS_OFFLINE=1 try "network gate offline" 3 "NOT RUN scan: needs the network" init --security
  try "added flag with a dash" 0 "PASS flag" init --needs-env
  try "no environment" 0 "SKIP environment: this repository needs none" init
  try "local file" 0 "WARN .env: absent; see .env.example" init --check
  commit; commit2="$(git rev-parse HEAD)"; echo y >>AGENTS.md; commit
  git clone -q --depth 1 "file://$PWD" "$G/shallow"; cp init.sh "$G/shallow/"; cd "$G/shallow" || exit 1
  if [ "$(git rev-parse HEAD)" != "$commit2" ]; then ok; else bad "shallow fixture"; fi
  try "shallow clone" 3 "NOT RUN scan: needs full git history" init --security
  rm -f "$TMPDIR"/harness.*
}

test_arguments() {
  new_node "$G/r"
  for args in "--bogus" "-x" "lint" "--check lint" "--full lint" "--verify nope" "--verify lint nope" "--check --verify" \
    "--full --full" "--verify --bogus" "--help --check" "--verify lint --full"; do
    # shellcheck disable=SC2086
    try "usage: $args" 2 "init.sh:" init $args
    if [ -s "$STUB_LOG" ] || [ -e node_modules ]; then bad "usage: $args executed something"; else ok; fi
  done
  try "empty operand" 2 "invalid scope" init --verify ""
  try "a glob is not a scope" 2 "invalid scope" init --verify '*'
  try "help" 0 "Exit codes: 0 success" init --help
  if grep -q "template node@[0-9]" "$OUT"; then ok; else bad "help shows the identity"; fi
  lacks "help claims no isolation" "never uses the network"
  if grep -q -- '--full' "$OUT" && grep -q 'lint typecheck test' "$OUT"; then ok; else bad "help lists modes and scopes"; fi
  try "-h" 0 "Usage" init -h
  PATH="$WORK/sys" try "missing package manager" 3 "NOT RUN pnpm install: pnpm not found" init
  if [ -e node_modules ]; then bad "a blocked run created node_modules"; else ok; fi
  PATH="$WORK/sys" try "missing package manager, check" 0 "WARN pnpm: not found" init --check
  init >/dev/null
  PATH="$WORK/sys" try "missing package manager, verify" 3 "NOT RUN" init --verify
}

test_kinds() {
  new_node "$G/r" node package-lock.json
  echo '[project]' >pyproject.toml; : >uv.lock; commit
  export HARNESS_OFFLINE=1
  try "npm and uv, offline" 0 "initialized" init
  called "npm offline" "npm ci --offline"
  called "uv offline" "uv sync --locked --offline"
  unset HARNESS_OFFLINE
  warm "npm and uv"
  echo x >uv.lock
  try "one stale kind blocks" 3 "NOT RUN uv environment: stale" init --verify
  rm node_modules/.harness-ready
  HARNESS_EXTERNAL_ENV=1 try "a stale kind blocks although the other is attested" 3 "NOT RUN uv environment: stale" init --verify
  echo x >package-lock.json
  STUB_UV_FAIL=1 try "the second install fails" 1 "FAIL uv install" init
  try "both markers are invalid" 3 "NOT RUN npm environment: stale" init --verify
  try "recovers" 0 "initialized" init
  called "uv online" "uv sync --locked"
  rm .venv/bin/python; ln -s "$G/gone" .venv/bin/python
  stale "broken interpreter" "uv sync"
  echo x2 >uv.lock
  STUB_NO_PYTHON=1 try "no interpreter" 3 "NOT RUN uv install: no Python" init
  rm -f "$TMPDIR"/harness.*
  cd "$G" && mv r r2 && cd r2 && touch .venv/mine || exit 1
  stale "moved .venv" "uv sync --locked --reinstall"
  if [ -e .venv/mine ] && grep -qF "$PWD/.venv" .venv/bin/activate; then ok; else bad "a moved .venv is repaired in place"; fi
  cp .venv/.harness-ready "$G/marker"; printf 'version = 3.12.4\n' >.venv/pyvenv.cfg; rm .venv/.harness-ready; before="$(snapshot .venv)"
  try "a foreign .venv" 1 "mv .venv .venv.old" init
  not_called "a foreign .venv: uv does not run" "$installers"
  if [ "$(snapshot .venv)" = "$before" ]; then ok; else bad "a foreign .venv changed"; fi

  new_node "$G/both"; echo l >package-lock.json
  try "two lockfiles" 1 "both pnpm and npm lockfiles exist" init
  echo '{"packageManager":"pnpm@10.0.0","dependencies":{}}' >package.json
  try "packageManager decides" 0 "PASS pnpm install" init
  new_node "$G/yarn" node yarn.lock
  try "unsupported lockfile" 1 "not built in" init
  try "unsupported lockfile, check" 0 "WARN environment" init --check
}

test_worktrees() {
  new_node "$G/main"
  init >/dev/null
  git worktree add -q "$G/second" -b second
  cd "$G/second" || exit 1
  try "a new worktree is not ready" 3 "missing" init --verify
  cp -R "$G/main/node_modules" .
  try "a copied environment is not ready" 3 "stale" init --verify
  STUB_FAIL=1 try "failure in one worktree" 1 "FAIL" init
  rm -f "$TMPDIR"/harness.*
  cd "$G/main" || exit 1
  warm "does not affect the other"
}

test_profiles() {
  for profile in node astro-cloudflare obsidian python-uv infra docs; do
    try "$profile parses" 0 "" "$SH" -n "$WORK/rendered/$profile.sh"
    try "$profile is current" 0 "current $profile@" "$SH" "$skill/scripts/harness-template.sh" status "$WORK/rendered/$profile.sh"
  done
  # A gate whose script was renamed or removed must fail, not disappear.
  for profile in node astro-cloudflare obsidian; do
    for script in lint typecheck test build; do
      new_node "$G/no-$profile-$script" "$profile"
      : >worker-configuration.d.ts
      echo '{"id":"x","name":"X","version":"1.0.1","minAppVersion":"1.0.0"}' >manifest.json
      echo '{"1.0.1":"1.0.0"}' >versions.json
      echo '{"version":"1.0.1","scripts":{"cf-typegen":"true","lint":"true","typecheck":"true","test":"true","build":"true"},"devDependencies":{}}' |
        sed "s/\"$script\"/\"renamed-$script\"/" >package.json
      init >/dev/null
      if [ "$profile $script" = "obsidian typecheck" ]; then
        try "$profile: without $script" 0 "SKIP $script: package.json defines no such script" init --full
      else try "$profile: without $script" 1 "FAIL $script: package.json defines no such script" init --full; fi
    done
  done
  new_node "$G/alias"
  sed 's/"typecheck"/"check-types"/' package.json >p && mv p package.json; init >/dev/null
  try "an alias satisfies the gate" 0 "PASS check-types" init --full

  new "$G/docs" docs; echo x >README.md
  try "docs: no check yet" 3 "NOT RUN docs" init --verify

  new_node "$G/obsidian" obsidian
  echo '{"id":"x","name":"X","version":"1.0.1","minAppVersion":"1.0.0"}' >manifest.json
  echo '{"1.0.1":"1.0.0"}' >versions.json
  echo '{"version":"1.0.1","scripts":{"lint":"true","test":"true","build":"true"},"devDependencies":{}}' >package.json
  init >/dev/null
  try "obsidian: consistent" 0 "PASS manifest" init --verify
  if grep -q "SKIP typecheck: package.json defines no such script" "$OUT"; then ok; else bad "obsidian: optional type check"; fi
  echo '{"version":"1.0.2","scripts":{"build":"false"},"devDependencies":{}}' >package.json; init >/dev/null
  try "obsidian: version mismatch" 1 "versions differ: manifest.json 1.0.1, package.json 1.0.2" init --verify manifest
  try "obsidian: failing build" 1 "FAIL build" init --full

  new "$G/py" python-uv
  printf '[project]\n[tool.ruff]\n[tool.pytest.ini_options]\n' >pyproject.toml; : >uv.lock
  init >/dev/null
  try "python: configured but not installed" 3 "NOT RUN ruff: .venv/bin/ruff not found" init --verify
  if grep -q "SKIP mypy: not configured" "$OUT"; then ok; else bad "python: unconfigured tool"; fi
  printf '#!/bin/sh\necho checked\n' >.venv/bin/ruff; cp .venv/bin/ruff .venv/bin/pytest; chmod +x .venv/bin/ruff .venv/bin/pytest
  try "python: full" 0 "PASS pytest" init --full
  not_called "python: verification does not sync" "$installers"

  new "$G/unittest" python-uv
  echo '[project]' >pyproject.toml; : >uv.lock
  init >/dev/null
  printf '#!/bin/sh\necho "python $*" >>"$STUB_LOG"\nexit "${STUB_TESTS:-0}"\n' >"$G/python"; chmod +x "$G/python"; ln -sf "$G/python" .venv/bin/python
  try "python: no tests" 0 "SKIP tests: no test files found" init --verify test
  echo 'def test_x(): pass' >test_x.py
  try "python: tests without a runner" 1 "FAIL tests: there are test files" init --full
  echo 'class T(unittest.TestCase): pass' >test_x.py
  try "python: unittest at the root" 0 "PASS unittest" init --full
  called "python: unittest at the root" "python -m unittest discover -s ."
  mkdir tests; mv test_x.py tests/
  try "python: unittest directory" 0 "PASS unittest" init --verify test
  called "python: unittest directory" "python -m unittest discover -s tests"
  not_called "python: unittest directory" "-t"
  : >tests/__init__.py
  try "python: unittest package" 0 "PASS unittest" init --verify test
  called "python: unittest package" "python -m unittest discover -s tests -t ."
  STUB_TESTS=1 try "python: failing unittest" 1 "FAIL unittest" init --full
  printf '[project]\n[tool.pytest.ini_options]\n' >pyproject.toml; init >/dev/null
  try "python: pytest is preferred" 3 "NOT RUN pytest: .venv/bin/pytest not found" init --verify test

  new "$G/tf" infra
  echo 'resource "x" "y" {}' >main.tf
  try "infra: no requirements" 0 "initialized" init
  rm -rf .terraform
  printf 'terraform {\n  required_version = ">= 1.5"\n}\n' >main.tf; : >.terraform.lock.hcl
  mkdir .terraform; echo '{"backend":{}}' >.terraform/terraform.tfstate; cp .terraform/terraform.tfstate "$G/operator"
  export TF_CLI_ARGS=-upgrade TF_CLI_ARGS_init=-reconfigure
  try "infra: init" 0 "initialized" init
  called "infra: init" "terraform -chdir=. init -backend=false -input=false -lockfile=readonly [data=.terraform/harness checkpoint=1 args=]"
  if cmp -s "$G/operator" .terraform/terraform.tfstate && [ -e .terraform/harness/.harness-ready ]; then ok; else bad "infra: operator directory"; fi
  warm "infra"
  STUB_PM=1.9.9 try "infra: another terraform" 3 "stale: the package manager version changed" init --verify
  try "infra: check" 0 "WARN terraform environment: unverified" init --check
  not_called "infra: check does not run terraform" "$managers"
  echo 1.9.0 >.terraform-version; stale "infra: pin" "terraform"
  try "infra: pinned" 0 "PASS terraform environment: ready" init --check
  echo '# comment' >>main.tf; warm "infra: an unrelated edit"
  printf 'module "m" {\n  source = "./m"\n}\n' >>main.tf; stale "infra: a new module" "terraform"
  try "infra: verify" 0 "SKIP ansible: no playbook found" init --verify
  called "infra: fmt" "fmt -check -recursive"
  called "infra: validate" "validate [data=.terraform/harness checkpoint=1 args=]"
  echo '[]' >site.yml
  try "infra: playbook without ansible" 3 "NOT RUN ansible site.yml: ansible-playbook not found" init --verify
  rm -rf .terraform/harness
  HARNESS_OFFLINE=1 try "infra: offline, not declared local" 3 "NOT RUN terraform install: needs the network" init
  not_called "infra: offline does not start terraform" "$managers"
  sed 's/^TF_LOCAL_SOURCES=no/TF_LOCAL_SOURCES=yes/' init.sh >i && mv i init.sh
  HARNESS_OFFLINE=1 try "infra: offline, declared local" 0 "initialized" init
  : >.terraform/harness/terraform.tfstate; rm .terraform/harness/.harness-ready
  try "infra: a recorded backend" 3 "records a backend" init
  not_called "infra: a recorded backend is not contacted" "$installers"
  mkdir "$G/shared"; mv .terraform "$G/shared/"; ln -s "$G/shared/.terraform" .terraform
  try "infra: symlinked parent" 1 "not isolated: ./.terraform is a symlink" init
}

test_template_tool() {
  tool() { "$SH" "$skill/scripts/harness-template.sh" "$@"; }
  cd "$G" || exit 1
  current="$WORK/rendered/node.sh"
  try "core hash" 0 "intact" tool verify-core
  try "unknown profile" 2 "unknown profile" tool render nope
  try "no command" 2 "Usage" tool
  sed 's/^_h_main "\$@"$/&\n# edited/' "$current" >modified.sh
  # An intact core of an older version: change the body, then record its real hash.
  version="$(sed -n 's/^# >>> firstsun-harness core node@\([0-9.]*\) .*/\1/p' "$current")"
  body="$(awk '/^# <<< firstsun/ { exit } on { print } /^# >>> firstsun/ { on = 1 }' "$current" | grep -v '^$')"
  hash="$(printf '%s\n' "$body" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-64)"
  old() {
    awk '/^# >>> firstsun/ { exit } { print }' "$current"; echo 'CUSTOM="kept & \1"'
    printf '# >>> firstsun-harness core node@%s sha256:%s >>>\n%s\n# <<< firstsun-harness core <<<\n# trailer\n' "$1" "$hash" "$body"
  }
  old 0.9.0 >old.sh; old 9.0.0 >new.sh; old "$version" >forged.sh; chmod 755 old.sh
  echo 'echo hi' >unmanaged.sh
  sed 's/^# >>> firstsun-harness core node@/# >>> firstsun-harness core rust@/' "$current" >unknown.sh
  sed 's/^# >>> firstsun-harness core node@/# >>> firstsun-harness core /' "$current" >noid.sh
  grep -v '^# <<<' "$current" >malformed.sh
  cat "$current" "$core" >twice.sh
  sed 's/^\(# >>> firstsun.*sha256:\).*/\1xyz >>>/' "$current" >badhash.sh
  try "current" 0 "current node@$version" tool status "$current"
  try "outdated" 10 "outdated node@0.9.0" tool status old.sh
  try "modified" 11 "modified" tool status modified.sh
  try "same version, other core" 11 "modified" tool status forged.sh
  try "unmanaged" 12 "unmanaged" tool status unmanaged.sh
  try "unknown ID" 14 "unknown rust@$version" tool status unknown.sh
  for f in malformed twice badhash noid; do try "$f" 13 "malformed" tool status "$f.sh"; done
  try "missing file" 1 "cannot read" tool status nope.sh
  for f in modified forged unmanaged malformed twice unknown new; do
    cp "$f.sh" copy; try "update refuses $f" 1 "refusing" tool update "$f.sh"
    if cmp -s copy "$f.sh" 2>/dev/null || [ "$(cat copy)" = "$(cat "$f.sh")" ]; then ok; else bad "update changed $f"; fi
  done
  try "update" 0 "updated node@0.9.0 to $version" tool update old.sh
  try "updated is current" 0 "current node@$version" tool status old.sh
  if [ "$(sed -n '/^# >>> firstsun/,$p' old.sh | grep -v '^# trailer')" = "$(sed -n '/^# >>> firstsun/,$p' "$current")" ]; then ok; else bad "updated core"; fi
  cp -R "$skill" "$G/skill"; mkdir "$G/skill/templates/init/cores"
  sed 's/^_H_SPEC=1.0/& _H_NODE_ONLY=1/' "$core" >"$G/skill/templates/init/cores/node.sh"
  "$SH" "$G/skill/scripts/harness-template.sh" stamp-core >/dev/null
  try "own core: node differs" 11 "modified" "$SH" "$G/skill/scripts/harness-template.sh" status "$current"
  try "own core: others do not" 0 "current docs@" "$SH" "$G/skill/scripts/harness-template.sh" status "$WORK/rendered/docs.sh"
  if grep -qF 'CUSTOM="kept & \1"' old.sh && grep -q '^# trailer' old.sh && [ -x old.sh ]; then ok; else bad "update keeps the repository section and mode"; fi
  if [ "$(find . -name 'old.sh.*')" = "" ]; then ok; else bad "update left a temporary file"; fi

  new "$G/r" docs; echo x >README.md
  cp "$G/modified.sh" init.sh; echo '{}' >package.json
  try "check: modified core" 0 "WARN init.sh: managed core was modified" init --check
  cp "$G/badhash.sh" init.sh
  try "check: malformed core" 1 "FAIL init.sh: managed core markers are malformed" init --check
}

# --- run ----------------------------------------------------------------------------------------------------------------------

groups="${*:-cold_warm invalidation generated failure attestation secrets check_read_only exit_codes arguments kinds worktrees profiles template_tool}"
set -m # otherwise background jobs, and the scripts they test, ignore INT
for group in $groups; do
  (
    G="$WORK/$group" OUT="$WORK/$group.out" STUB_LOG="$WORK/$group.log" STUB_PY="$WORK/py/python3.12"
    export STUB_LOG STUB_PY HOME="$G/home" TMPDIR="$G/tmp"
    mkdir -p "$HOME" "$TMPDIR"; : >"$STUB_LOG"
    "test_$group"
    if [ -n "$(ls -A "$TMPDIR")" ]; then bad "temporary files remain: $(ls -A "$TMPDIR")"; fi
    echo "$count $failures" >"$WORK/$group.done"
  ) >"$WORK/$group.report" 2>&1 &
done
set +m
wait 2>/dev/null

status=0
for group in $groups; do
  cat "$WORK/$group.report"
  read -r count failures 2>/dev/null <"$WORK/$group.done" || { echo "FAIL $group: did not finish"; status=1; continue; }
  if [ "$failures" -eq 0 ]; then echo "PASS $group: $count assertions"; else echo "FAIL $group: $failures of $((count + failures)) assertions"; status=1; fi
done
exit "$status"

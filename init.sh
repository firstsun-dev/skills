#!/usr/bin/env bash
# Prepares and verifies this repository; see ./init.sh --help.
# shellcheck disable=SC2329 # the managed core calls the hooks

# Repository section: a skill library without an environment.
HARNESS_DEPS=""
HARNESS_REQUIRED=(AGENTS.md SKILLS_LIST.md skills-lock.json custom/basic/skill-manager/SKILL.md)

# Every skill directory has a SKILL.md, or is a category whose own subdirectories do.
repo_check() {
  local dir nested
  for dir in custom/*/*/ external/*/*/; do
    if [ ! -d "$dir" ] || [ -f "${dir}SKILL.md" ]; then continue; fi
    for nested in "$dir"*/SKILL.md; do
      [ -f "$nested" ] || result FAIL "$dir" "no SKILL.md here or one level below"
      break
    done
  done
}

repo_verify() {
  run "external marketplace parity" node scripts/sync-external-marketplace.mjs --check
}

repo_full() {
  run "external marketplace contract tests" node scripts/test-external-marketplace.mjs
  run "init.sh core is current" custom/basic/firstsun-harness/scripts/harness-template.sh status init.sh
  run "harness template tests" scripts/test-harness-templates.sh
}

# >>> firstsun-harness core 1.0.0 sha256:f8f4ab3db7c8b1e2c51dbf4f5fedc9c0ce9497e8ce0678fd1d6c8d1426ab2f3a >>>
# Template 1.0.0, implements Firstsun Harness Standard 1.0. Do not edit: put repository-specific code above this block.
# Everything prefixed _h_/_H_ is private. For hooks: result, run, run_in, run_script, require_path, need_history, need_network, require_env.
set +e -u -o pipefail
unset IFS
_H_CORE_VERSION=1.0.0 _H_SPEC=1.0 _H_TAB=$'\t' _H_NL=$'\n' _H_CR=$'\r'
_H_MODE="" _H_FAILS=0 _H_BLOCKED=0 _H_RESULTS=0 _H_DONE=0 _H_INSTALLING=0 _H_LOG="" _H_KINDS="" _H_KIND_ERROR=""

# --- results ----------------------------------------------------------------------------------------------------------------

# result <PASS|WARN|FAIL|SKIP|"NOT RUN"> <subject> <action>
result() {
  if [ "$BASH_SUBSHELL" -gt 0 ]; then # the counters below would be lost, so stop instead of hiding a failure
    printf 'FAIL init.sh: "%s" was reported from a subshell or pipe; call run/result directly, or use run_in\n' "$2"
    kill -TERM $$; exit 1
  fi
  _H_RESULTS=$((_H_RESULTS + 1))
  case "$1" in
    PASS | WARN | SKIP) ;;
    "NOT RUN") [ "$_H_MODE" = check ] || _H_BLOCKED=$((_H_BLOCKED + 1)) ;;
    *) _H_FAILS=$((_H_FAILS + 1)) ;;
  esac
  printf '%s %s: %s\n' "$1" "$2" "$3"
}

# run <label> <command> [arg...]: run one check and record its result. Returns 0 (PASS), 3 (NOT RUN) or 1 (FAIL).
run() { run_in . "$@"; }

# run_in <dir> <label> <command> [arg...]: the same, from a directory below the root.
run_in() {
  local dir="$1" label="$2" rc start="$SECONDS"
  shift 2
  if [ ! -d "$dir" ]; then result FAIL "$label" "directory $dir does not exist"; return 1; fi
  if ! (CDPATH='' cd "$dir" && command -v "$1") >/dev/null 2>&1; then
    result "NOT RUN" "$label" "$1 not found"; return 3
  fi
  if [ -z "${HARNESS_VERBOSE-${CI:-}}" ] && _H_LOG="$(mktemp "${TMPDIR:-/tmp}/harness.XXXXXX")"; then
    (CDPATH='' cd "$dir" && "$@") >"$_H_LOG" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then cat "$_H_LOG"; [ -z "$(tail -c 1 "$_H_LOG")" ] || echo; fi
    rm -f "$_H_LOG"
  else
    (CDPATH='' cd "$dir" && "$@")
    rc=$?
  fi
  _H_LOG=""
  case "$rc" in
    0) result PASS "$label" "succeeded ($((SECONDS - start))s)" ;;
    127) result "NOT RUN" "$label" "a command it needs was not found (status 127, output above)"; return 3 ;;
    *) result FAIL "$label" "status $rc (output above)"; return 1 ;;
  esac
}

# run_script <name> [alias...]: run the first of these scripts that package.json defines; SKIP when it defines none.
run_script() {
  local name first="$1" pm=npm
  case " $_H_KINDS " in *" pnpm "*) pm=pnpm ;; esac
  if ! command -v node >/dev/null 2>&1; then result "NOT RUN" "$first" "node not found"; return 3; fi
  for name in "$@"; do
    node -e 'const s = require(process.argv[1]).scripts || {}; process.exit(Object.keys(s).includes(process.argv[2]) ? 0 : 9)' \
      "$_H_ROOT/package.json" "$name" >/dev/null 2>&1
    case $? in
      0) run "$name" "$pm" run "$name"; return ;;
      9) ;;
      *) result FAIL "$first" "cannot read package.json"; return 1 ;;
    esac
  done
  result SKIP "$first" "package.json defines no such script"
}

# require_path <path>: structural requirement, for repo_check.
require_path() { [ -e "$1" ] || { result FAIL "$1" "required path is missing"; return 1; }; }

# need_history <label> / need_network <label>: use as "if need_history scan; then run scan ...; fi".
need_history() {
  [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = false ] && return 0
  result "NOT RUN" "$1" "needs full git history; run git fetch --unshallow, or fetch-depth: 0 in CI"; return 3
}
need_network() {
  [ "${HARNESS_OFFLINE:-}" = 1 ] || return 0
  result "NOT RUN" "$1" "needs the network and HARNESS_OFFLINE=1 is set"; return 3
}

# _h_hook <function> [arg...]: call a repository hook. A non-zero return that no result explains is a failure.
_h_hook() {
  local name="$1" rc fails="$_H_FAILS" blocked="$_H_BLOCKED"
  declare -F "$name" >/dev/null || return 0
  shift
  "$name" "$@"
  rc=$?
  CDPATH='' cd "$_H_ROOT" || exit 1
  if [ "$rc" -ne 0 ] && [ "$_H_FAILS" -eq "$fails" ] && { [ "$rc" -ne 3 ] || [ "$_H_BLOCKED" -eq "$blocked" ]; }; then
    result FAIL "$name" "returned $rc without reporting why; write each check as: run <label> <command>"
  fi
}

# _h_gate <function> [arg...]: a hook that must report at least one result.
_h_gate() {
  local before="$_H_RESULTS"
  _h_hook "$@"
  [ "$_H_RESULTS" -gt "$before" ] || result "NOT RUN" "$*" "no check is defined for it in init.sh"
}

# --- dependency kinds: dep_<kind>_dir, _inputs, _tool, _install; optional _runtime, _env, _prereq ------------------------------

_h_tracked() { git ls-files --error-unmatch -- "$1" >/dev/null 2>&1; }
_h_offline() { if [ "${HARNESS_OFFLINE:-}" = 1 ]; then echo --offline; else echo --prefer-offline; fi; }

# _h_manifests <name>: every manifest with this name, workspace members included.
_h_manifests() {
  git -c core.quotePath=false ls-files -co --exclude-standard -- "$1" "*/$1" ':(exclude,glob)**/node_modules/**' 2>/dev/null ||
    find . \( -name node_modules -o -name .venv \) -prune -o -name "$1" -print
}
_h_node_inputs() {
  _h_manifests package.json
  printf '%s\n' .nvmrc .node-version
  if _h_tracked .npmrc; then echo .npmrc; fi # an untracked .npmrc is machine-local and may hold a token
}

dep_pnpm_dir() { echo node_modules; }
dep_pnpm_tool() { echo node pnpm; }
dep_pnpm_runtime() { node -v; }
dep_pnpm_inputs() { _h_node_inputs; printf '%s\n' pnpm-lock.yaml pnpm-workspace.yaml .pnpmfile.cjs; }
dep_pnpm_install() { pnpm install --frozen-lockfile "$(_h_offline)" --config.confirmModulesPurge=false; }

dep_npm_dir() { echo node_modules; }
dep_npm_tool() { echo node npm; }
dep_npm_runtime() { node -v; }
dep_npm_inputs() { _h_node_inputs; printf '%s\n' package-lock.json npm-shrinkwrap.json; }
dep_npm_install() { npm ci "$(_h_offline)" --no-audit --no-fund; }

dep_uv_dir() { echo .venv; }
dep_uv_tool() { echo uv; }
dep_uv_inputs() { _h_manifests pyproject.toml; printf '%s\n' uv.lock uv.toml .python-version; }
dep_uv_env() { .venv/bin/python -V 2>&1; }
dep_uv_prereq() { uv python find >/dev/null 2>&1 || { echo "no Python satisfies the project; install one, for example with: uv python install"; return 1; }; }
dep_uv_install() {
  # Entry points in a moved or copied .venv still point at the old tree, and uv would consider them up to date.
  if [ -f .venv/bin/activate ] && ! grep -qF "$_H_ROOT/.venv" .venv/bin/activate; then rm -rf .venv || return; fi
  if [ "${HARNESS_OFFLINE:-}" = 1 ]; then uv sync --locked --offline; else uv sync --locked; fi
}

# _h_detect: print the kinds the lockfiles imply, or fail with the reason.
_h_detect() {
  local pnpm=0 npm=0 pinned=""
  if [ -f package.json ]; then
    [ ! -f pnpm-lock.yaml ] || pnpm=1
    if [ -f package-lock.json ] || [ -f npm-shrinkwrap.json ]; then npm=1; fi
    if grep -Eq '"packageManager"[[:space:]]*:[[:space:]]*"pnpm@' package.json; then pinned=pnpm
    elif grep -Eq '"packageManager"[[:space:]]*:[[:space:]]*"npm@' package.json; then pinned=npm; fi
    if [ "$pnpm$npm" = 11 ] && [ -z "$pinned" ]; then
      echo "both pnpm and npm lockfiles exist; remove one, or set HARNESS_DEPS in init.sh"; return 1
    elif [ "$pnpm$npm" = 11 ]; then echo "$pinned"
    elif [ "$pnpm" = 1 ]; then echo pnpm
    elif [ "$npm" = 1 ]; then echo npm
    elif [ -f yarn.lock ] || [ -f bun.lock ] || [ -f bun.lockb ]; then
      echo "this lockfile is not built in; define a dependency kind and set HARNESS_DEPS in init.sh"; return 1
    elif grep -Eq '"(dependencies|devDependencies|optionalDependencies)"' package.json; then
      echo "${pinned:-npm}" # no lockfile: the frozen install fails and says so
    fi
  fi
  if [ -f uv.lock ] || { [ -f pyproject.toml ] && grep -q '^\[tool\.uv' pyproject.toml; }; then echo uv; fi
}

# _h_kinds: set _H_KINDS from HARNESS_DEPS, or _H_KIND_ERROR.
_h_kinds() {
  local entry kind part detected
  for entry in ${HARNESS_DEPS-auto}; do
    if [ "$entry" = auto ]; then
      detected="$(_h_detect)" || { _H_KIND_ERROR="${detected##*"$_H_NL"}"; return; }
    else detected="$entry"; fi
    for kind in $detected; do
      for part in dir inputs tool install; do
        declare -F "dep_${kind}_$part" >/dev/null || { _H_KIND_ERROR="dep_${kind}_$part is not defined"; return; }
      done
      case " $_H_KINDS " in *" $kind "*) ;; *) _H_KINDS="${_H_KINDS:+$_H_KINDS }$kind" ;; esac
    done
  done
}

# --- fingerprint and state ----------------------------------------------------------------------------------------------------

_H_SHA=""
if command -v sha256sum >/dev/null 2>&1; then _H_SHA="sha256sum"
elif command -v shasum >/dev/null 2>&1; then _H_SHA="shasum -a 256"; fi
_h_sha() { [ -n "$_H_SHA" ] && $_H_SHA | cut -c1-64; }

# _h_extra_inputs: expand HARNESS_INPUTS (files, directories or quoted globs, relative to the root).
_h_extra_inputs() {
  local entry list
  for entry in ${HARNESS_INPUTS[@]+"${HARNESS_INPUTS[@]}"}; do
    if [ -d "$entry" ] || { [ ! -e "$entry" ] && [ "$entry" != "${entry//[*?]/}" ]; }; then
      list="$(git -c core.quotePath=false ls-files -co --exclude-standard -- "$entry" 2>/dev/null)"
      [ -n "$list" ] || list="$(find "$entry" -type f -print 2>/dev/null)" # ignored files, or no git
      printf '%s\n' "${list:-$entry}"
    else printf '%s\n' "$entry"; fi
  done
}

# _h_hash_files: hash the files named on stdin; environment files are never read.
_h_hash_files() {
  local path files
  files=()
  while IFS= read -r path; do
    case "${path##*/}" in
      .env.example | .env.sample | .env.template) ;;
      .env | .env.* | .dev.vars | .dev.vars.*) continue ;;
    esac
    if [ -f "$path" ]; then files[${#files[@]}]="$path"; else printf 'absent %s\n' "$path"; fi
  done
  # shellcheck disable=SC2086 # two words on macOS
  [ "${#files[@]}" -eq 0 ] || printf '%s\0' "${files[@]}" | LC_ALL=C xargs -0 $_H_SHA
}

# _h_fingerprint <kind>: everything that is known before the install.
_h_fingerprint() {
  local runtime=""
  if declare -F "dep_$1_runtime" >/dev/null; then runtime="$("dep_$1_runtime" 2>/dev/null)" || return 1; fi
  {
    printf 'kind %s\nroot %s\nos %s\nruntime %s\n' "$1" "$_H_ROOT" "$(uname -sm)" "$runtime"
    { "dep_$1_inputs" && _h_extra_inputs; } | LC_ALL=C sort -u | _h_hash_files
  } | _h_sha
}

# _h_marker <kind> <fingerprint>: marker value. Adds what only the installed environment can tell, such as its interpreter version.
_h_marker() {
  local env=""
  if declare -F "dep_$1_env" >/dev/null; then env="$("dep_$1_env" 2>/dev/null)" || return 1; fi
  printf '%s\n%s\n' "$2" "$env" | _h_sha
}

_h_absent_output() {
  local path
  for path in ${HARNESS_GENERATED[@]+"${HARNESS_GENERATED[@]}"}; do
    [ -e "$path" ] || { printf '%s\n' "$path"; return 0; }
  done
  return 1
}

# _h_state <kind>: set _H_STATE and _H_WHY.
_h_state() {
  local dir want have absent
  dir="$("dep_$1_dir")"
  if [ -L "$dir" ]; then _H_STATE="not isolated" _H_WHY="$dir is a symlink; remove the link, then run ./init.sh"
  elif [ ! -d "$dir" ]; then _H_STATE=missing _H_WHY="$dir does not exist; run ./init.sh"
  elif [ ! -e "$dir/.harness-ready" ]; then _H_STATE=unconfirmed _H_WHY="$dir was not prepared by init.sh; run ./init.sh to confirm it"
  elif absent="$(_h_absent_output)"; then _H_STATE=stale _H_WHY="generated output $absent is absent; run ./init.sh"
  elif ! { want="$(_h_fingerprint "$1")" && want="$(_h_marker "$1" "$want")"; }; then
    _H_STATE=stale _H_WHY="its runtime or inputs cannot be read; run ./init.sh"
  elif ! have="$(cat "$dir/.harness-ready" 2>/dev/null)" || [ "$have" != "$want" ]; then
    _H_STATE=stale _H_WHY="inputs changed or the last initialization did not finish; run ./init.sh"
  else _H_STATE=ready _H_WHY=ready; fi
}

# _h_environment: report every kind. Returns 3 when verification cannot rely on the environment.
_h_environment() {
  local kind absent blocked=0 bad="NOT RUN"
  [ "$_H_MODE" != check ] || bad=WARN
  if [ -n "$_H_KIND_ERROR" ]; then result "$bad" environment "$_H_KIND_ERROR"; return 3; fi
  for kind in $_H_KINDS; do
    _h_state "$kind"
    case "$_H_STATE" in
      ready) result PASS "$kind environment" ready ;;
      unconfirmed) result WARN "$kind environment" "unconfirmed: $_H_WHY" ;;
      *) result "$bad" "$kind environment" "$_H_STATE: $_H_WHY"; blocked=3 ;;
    esac
  done
  if [ -z "$_H_KINDS" ] && absent="$(_h_absent_output)"; then
    result "$bad" environment "missing: generated output $absent is absent; run ./init.sh"; blocked=3
  elif [ -z "$_H_KINDS" ] && [ "$_H_MODE" = check ]; then
    if [ "${#HARNESS_GENERATED[@]}" -gt 0 ]; then result PASS environment ready; else result SKIP environment "none needed"; fi
  fi
  return "$blocked"
}

# require_env: for added modes that need the environment: "require_env || return".
require_env() { _h_environment; }

# --- structure ------------------------------------------------------------------------------------------------------------------

# _h_core_status <file>: intact, modified, malformed or unmanaged (HS-TPL-2, HS-TPL-3).
_h_core_status() {
  local want have
  want="$(LC_ALL=C awk '
    /^[ \t]*# >>> firstsun-harness core/ { o++; ol = NR; if ($0 ~ /^# >>> firstsun-harness core [0-9]+\.[0-9]+\.[0-9]+ sha256:[0-9a-f]+ >>>$/) h = substr($6, 8) }
    /^[ \t]*# <<< firstsun-harness core/ { c++; cl = NR; if ($0 != "# <<< firstsun-harness core <<<") bad = 1 }
    END { if (!o && !c) print "unmanaged"; else if (o != 1 || c != 1 || bad || cl < ol || length(h) != 64) print "malformed"; else print h }' "$1")"
  case "$want" in unmanaged | malformed) echo "$want"; return ;; esac
  have="$(LC_ALL=C awk '/^# <<< firstsun-harness core/ { exit } on { print } /^# >>> firstsun-harness core/ { on = 1 }' "$1" | _h_sha)"
  if [ -z "$have" ]; then echo unknown; elif [ "$have" = "$want" ]; then echo intact; else echo modified; fi
}

_h_structure() {
  local path meta fails="$_H_FAILS" required=0 links=0
  case "$(_h_core_status "$_H_ROOT/${BASH_SOURCE[0]##*/}")" in
    intact) ;;
    modified) result WARN init.sh "managed core was modified locally; move the change into the repository section" ;;
    malformed) result FAIL init.sh "managed core markers are malformed; restore them from the template" ;;
    unmanaged) result WARN init.sh "managed core has no markers, so it cannot be updated" ;;
    *) result WARN init.sh "managed core was not checked: sha256sum or shasum not found" ;;
  esac
  for path in ${HARNESS_REQUIRED[@]+"${HARNESS_REQUIRED[@]}"}; do
    required=$((required + 1))
    require_path "$path"
  done
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    while IFS= read -r -d '' meta; do
      case "$meta" in 120000*) ;; *) continue ;; esac
      path="${meta#*"$_H_TAB"}" links=$((links + 1))
      if [ -L "$path" ] && [ ! -e "$path" ]; then result FAIL "$path" "tracked symlink is broken"; fi
    done < <(git ls-files -s -z)
  else result WARN symlinks "not checked: git not found or not a work tree"; fi
  _h_hook repo_check
  [ "$_H_FAILS" -gt "$fails" ] || result PASS structure "$required required paths, $links tracked symlinks, core $_H_CORE_VERSION"
}

# _h_pin <pin file> <actual version> <name>
_h_pin() {
  local pin="" actual="${2#v}"
  [ -f "$1" ] || return 0
  IFS=' ' read -r pin <"$1"
  pin="${pin%"$_H_CR"}" pin="${pin#v}"
  case "$pin" in "" | *[!0-9.]*) return 0 ;; esac # an alias such as lts/*
  case "$actual." in "$pin".*) ;; *) result WARN "$3" "version ${actual:-unknown} differs from $pin in $1" ;; esac
}

_h_pins() {
  local version
  case " $_H_KINDS " in *" pnpm "* | *" npm "*)
    if version="$(node -v 2>/dev/null)"; then _h_pin .nvmrc "$version" node; _h_pin .node-version "$version" node; fi ;;
  esac
  case " $_H_KINDS " in *" uv "*)
    if version="$(.venv/bin/python -V 2>&1)"; then _h_pin .python-version "${version#Python }" python; fi ;;
  esac
}

# --- modes ----------------------------------------------------------------------------------------------------------------------

_h_check() {
  local kind tool entry
  _h_structure
  for entry in ${HARNESS_LOCAL_FILES[@]+"${HARNESS_LOCAL_FILES[@]}"}; do # "<file>:<example or documentation>"
    [ -e "${entry%%:*}" ] || result WARN "${entry%%:*}" "absent; see ${entry#*:}"
  done
  for kind in $_H_KINDS; do
    for tool in $("dep_${kind}_tool"); do
      command -v "$tool" >/dev/null 2>&1 || result WARN "$tool" "not found; install it before running ./init.sh"
    done
  done
  _h_environment
  _h_pins
}

# _h_put <directory> <value>: write a marker atomically. _h_invalidate: make the state stale in every existing directory.
_h_put() { printf '%s\n' "$2" >"$1/.harness-ready.$$" && mv -f "$1/.harness-ready.$$" "$1/.harness-ready"; }
_h_invalidate() {
  local kind dir rc=0
  for kind in $_H_KINDS; do
    dir="$("dep_${kind}_dir")"
    if [ -d "$dir" ] && [ ! -L "$dir" ]; then _h_put "$dir" invalid || rc=1; fi
  done
  return "$rc"
}

_h_init() {
  local kind tool reason absent value dir todo="" i=0 prints
  prints=()
  if [ -n "$_H_KIND_ERROR" ]; then result FAIL environment "$_H_KIND_ERROR"; return; fi
  absent="$(_h_absent_output)"
  if [ -z "$_H_KINDS" ] && [ "${#HARNESS_GENERATED[@]}" -eq 0 ]; then
    result SKIP environment "this repository needs none; use ./init.sh --verify or --full to run checks"; return
  fi
  for kind in $_H_KINDS; do
    _h_state "$kind"
    [ "$_H_STATE" != "not isolated" ] || result FAIL "$kind environment" "$_H_STATE: $_H_WHY"
    [ "$_H_STATE" = ready ] || todo="$todo $kind"
  done
  [ "$_H_FAILS" -eq 0 ] || return
  if [ -z "$todo" ] && [ -z "$absent" ]; then
    result PASS environment "ready, nothing to do"; _h_pins; return
  fi

  for kind in $todo; do
    for tool in $("dep_${kind}_tool"); do
      command -v "$tool" >/dev/null 2>&1 || result "NOT RUN" "$kind install" "$tool not found; install it"
    done
    if [ "$_H_BLOCKED" -eq 0 ] && declare -F "dep_${kind}_prereq" >/dev/null; then
      reason="$("dep_${kind}_prereq")" || result "NOT RUN" "$kind install" "$reason"
    fi
  done
  if [ -z "$_H_SHA" ]; then result "NOT RUN" environment "sha256sum or shasum not found; install one"; fi
  [ "$_H_BLOCKED" -eq 0 ] || return
  for kind in $_H_KINDS; do
    value="$(_h_fingerprint "$kind")" || { result FAIL "$kind environment" "its inputs cannot be read"; return; }
    prints[${#prints[@]}]="$value"
  done

  _H_INSTALLING=1 # from here on, the exit trap leaves invalid markers unless initialization completes
  _h_invalidate || { result FAIL environment "cannot write to a dependency directory"; return; }
  for kind in $todo; do run "$kind install" "dep_${kind}_install" || return; done
  _h_hook repo_generate
  [ $((_H_FAILS + _H_BLOCKED)) -eq 0 ] || return
  if absent="$(_h_absent_output)"; then result FAIL "$absent" "declared as generated, but repo_generate did not create it"; return; fi
  for kind in $_H_KINDS; do
    dir="$("dep_${kind}_dir")"
    if ! { mkdir -p "$dir" && value="$(_h_marker "$kind" "${prints[$i]}")" && _h_put "$dir" "$value"; }; then
      result FAIL "$kind environment" "cannot confirm $dir"; return
    fi
    i=$((i + 1))
  done
  _H_INSTALLING=0
  result PASS environment "initialized"
  for kind in $_H_KINDS; do
    _h_state "$kind"
    [ "$_H_STATE" = ready ] || result WARN "$kind environment" "$_H_STATE again: an input changed during initialization"
  done
  _h_pins
}

_h_verify() { # _h_verify <scope...>
  local scope
  _h_structure
  _h_environment || return
  if [ $# -eq 0 ]; then _h_gate repo_verify; fi
  for scope in "$@"; do _h_gate repo_verify "$scope"; done
  [ "$_H_MODE" = full ] || return
  if declare -F repo_full >/dev/null; then _h_gate repo_full; else result SKIP full "no gates beyond --verify"; fi
}

_h_usage() {
  local entry
  printf '%s\n' "Usage: ./init.sh [mode]" "" \
    "  (none)                Initialize the environment if it is not ready" \
    "  --check               Read-only structural and readiness report" \
    "  --verify [scope...]   Cheap checks" \
    "  --full                Every gate of this repository" \
    "  -h, --help            This text"
  for entry in ${HARNESS_FLAGS[@]+"${HARNESS_FLAGS[@]}"}; do printf '  %-21s %s\n' "${entry%% *}" "${entry#* }"; done
  printf '%s\n' "" "Scopes: ${HARNESS_SCOPES:-none} (default: ${HARNESS_DEFAULT_SCOPES:-${HARNESS_SCOPES:-all checks}})" \
    "Environment: HARNESS_OFFLINE=1 never uses the network; HARNESS_VERBOSE=1 always shows tool output" \
    "Exit codes: 0 success, 1 failed, 2 usage error, 3 blocked by a missing or stale prerequisite (not success)" \
    "Harness Standard $_H_SPEC, template core $_H_CORE_VERSION"
}

_h_usage_error() { printf 'init.sh: %s\nRun ./init.sh --help for usage.\n' "$1" >&2; _H_DONE=1; exit 2; }

_h_on_exit() {
  local rc=$?
  trap - EXIT
  trap '' HUP INT PIPE TERM
  [ -z "$_H_LOG" ] || { cat "$_H_LOG"; rm -f "$_H_LOG"; } 2>/dev/null
  [ "$_H_INSTALLING" -eq 0 ] || _h_invalidate
  if [ "$_H_DONE" -eq 0 ]; then printf 'FAIL init.sh: stopped before finishing (status %s)\n' "$rc" 2>/dev/null; rc=1; fi
  exit "$rc"
}

_h_main() {
  local arg entry flag=""
  local -a scopes
  scopes=()
  if [ -z "${HARNESS_GENERATED+set}" ]; then HARNESS_GENERATED=(); fi
  trap _h_on_exit EXIT
  trap 'exit 1' HUP INT PIPE TERM
  for arg in "$@"; do
    case "$arg" in
      --check | --verify | --full | --help | -h)
        [ -z "$_H_MODE" ] || _h_usage_error "$arg cannot be combined with another mode"
        _H_MODE="${arg#--}" ;;
      -*)
        for entry in ${HARNESS_FLAGS[@]+"${HARNESS_FLAGS[@]}"}; do [ "${entry%% *}" != "$arg" ] || flag="$arg"; done
        [ "$flag" = "$arg" ] || _h_usage_error "unknown option $arg"
        [ -z "$_H_MODE" ] || _h_usage_error "$arg cannot be combined with another mode"
        _H_MODE=flag ;;
      *)
        [ "$_H_MODE" = verify ] || _h_usage_error "unexpected argument '$arg'"
        case "$arg" in *[!A-Za-z0-9_-]* | "") _h_usage_error "invalid scope '$arg'" ;; esac
        case " ${HARNESS_SCOPES:-} " in *" $arg "*) ;; *) _h_usage_error "unknown scope '$arg'" ;; esac
        scopes[${#scopes[@]}]="$arg" ;;
    esac
  done
  if [ "$_H_MODE" = help ] || [ "$_H_MODE" = -h ]; then _h_usage; _H_DONE=1; exit 0; fi

  exec </dev/null # nothing may wait for input
  _H_ROOT="$(CDPATH='' cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" && cd "$_H_ROOT" || exit 1
  export GIT_OPTIONAL_LOCKS=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0 UV_PYTHON_DOWNLOADS=never UV_PROJECT_ENVIRONMENT=.venv
  if [ "${HARNESS_OFFLINE:-}" = 1 ]; then export COREPACK_ENABLE_NETWORK=0 UV_OFFLINE=1 npm_config_offline=true; fi
  # Verification must not install: uv run and newer pnpm run would otherwise synchronize first.
  if [ -n "$_H_MODE" ]; then export UV_NO_SYNC=1 pnpm_config_verify_deps_before_run=false; fi
  _h_kinds

  case "$_H_MODE" in
    "") _h_init ;;
    check) _h_check ;;
    verify)
      [ "${#scopes[@]}" -gt 0 ] || for arg in ${HARNESS_DEFAULT_SCOPES:-${HARNESS_SCOPES:-}}; do scopes[${#scopes[@]}]="$arg"; done
      _h_verify ${scopes[@]+"${scopes[@]}"} ;;
    full) for arg in ${HARNESS_SCOPES:-}; do scopes[${#scopes[@]}]="$arg"; done; _h_verify ${scopes[@]+"${scopes[@]}"} ;;
    flag) arg="${flag#--}"; _h_gate "repo_flag_${arg//-/_}" ;;
  esac
  _H_DONE=1
  if [ "$_H_FAILS" -gt 0 ]; then exit 1; elif [ "$_H_BLOCKED" -gt 0 ]; then exit 3; fi
  exit 0
}

_h_main "$@"
# <<< firstsun-harness core <<<

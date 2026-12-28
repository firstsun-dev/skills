# Repository section: Node with pnpm or npm (detected from the lockfile). Uses the scripts package.json defines.
# run_script shows their output, also in CI. For a script that can print credentials, local configuration or remote data, use
# run_script_private. A script that is not defined is FAIL: delete the checks this repository does not have.
HARNESS_REQUIRED=(AGENTS.md package.json)
HARNESS_LOCAL_FILES=() # "<file>:<example>", such as ".env:.env.example"
HARNESS_SCOPES="lint typecheck test"
HARNESS_DEFAULT_SCOPES="lint typecheck" # what --verify runs without a scope; --full runs all scopes

repo_verify() {
  case "$1" in
    lint) run_script lint ;;
    typecheck) run_script typecheck type-check check-types ;;
    test) run_script test ;;
  esac
}

repo_full() {
  run_script build
}

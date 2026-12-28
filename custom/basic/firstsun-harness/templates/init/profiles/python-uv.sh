# Repository section: Python with uv. For Python without uv, see references/init-template.md in the firstsun-harness skill.
HARNESS_DEPS="auto uv" # uv is required even when uv.lock is missing, so that a missing lockfile fails
HARNESS_REQUIRED=(AGENTS.md pyproject.toml)
HARNESS_SCOPES="lint types test"
HARNESS_DEFAULT_SCOPES="lint types"

# tool_gate <label> <pattern in pyproject.toml> <config file> <command...>: run a tool the project configures. Its output is shown,
# also in CI; use run instead of run_shown for a tool that can print credentials, local configuration or remote data.
tool_gate() {
  local label="$1" pattern="$2" config="$3"
  shift 3
  if grep -Eq "$pattern" pyproject.toml || [ -f "$config" ]; then run_shown "$label" "$@"; else result SKIP "$label" "not configured"; fi
}

# test_gate: pytest where it is configured, otherwise unittest where a test file defines a TestCase. Test files that neither would run
# are FAIL, so that tests cannot go unnoticed. Replace this with your own command if the tests need another runner or directory.
test_gate() {
  local dir files=(":(glob)**/test*.py" ":(glob)**/*_test.py")
  if grep -Eq '^\[tool\.pytest|["'\'']pytest' pyproject.toml || [ -f pytest.ini ]; then run_shown pytest .venv/bin/pytest
  elif git grep -q --untracked TestCase -- "${files[@]}"; then
    for dir in tests test .; do [ ! -d "$dir" ] || break; done
    set -- -s "$dir"
    [ ! -f "$dir/__init__.py" ] || set -- "$@" -t . # a package: allow its relative imports
    run_shown unittest .venv/bin/python -m unittest discover "$@"
  elif [ -n "$(git ls-files -co --exclude-standard -- "${files[@]}")" ]; then
    result FAIL tests "there are test files, but pytest is not configured in pyproject.toml or pytest.ini and none defines a TestCase"
  else result SKIP tests "no test files found"; fi
}

repo_verify() {
  case "$1" in
    lint) tool_gate ruff '^\[tool\.ruff|["'\'']ruff' ruff.toml .venv/bin/ruff check . ;;
    types)
      tool_gate mypy '^\[tool\.mypy|["'\'']mypy' mypy.ini .venv/bin/mypy .
      tool_gate pyright '^\[tool\.pyright|["'\'']pyright' pyrightconfig.json .venv/bin/pyright
      ;;
    test) test_gate ;;
  esac
}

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

repo_verify() {
  case "$1" in
    lint) tool_gate ruff '^\[tool\.ruff|["'\'']ruff' ruff.toml .venv/bin/ruff check . ;;
    types)
      tool_gate mypy '^\[tool\.mypy|["'\'']mypy' mypy.ini .venv/bin/mypy .
      tool_gate pyright '^\[tool\.pyright|["'\'']pyright' pyrightconfig.json .venv/bin/pyright
      ;;
    test) tool_gate pytest '^\[tool\.pytest|["'\'']pytest' pytest.ini .venv/bin/pytest ;;
  esac
}

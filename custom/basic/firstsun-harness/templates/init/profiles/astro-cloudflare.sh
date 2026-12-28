# Repository section: Astro on Cloudflare Workers, with generated binding types.
HARNESS_REQUIRED=(AGENTS.md package.json)
HARNESS_LOCAL_FILES=() # "<file>:<example>", such as ".dev.vars:.dev.vars.example"
HARNESS_GENERATED=(worker-configuration.d.ts)
# wrangler also reads variable names from .env and .dev.vars, which are never hashed. After changing those, force
# regeneration: rm node_modules/.harness-ready && ./init.sh
HARNESS_INPUTS=(wrangler.jsonc wrangler.json wrangler.toml)
HARNESS_SCOPES="lint typecheck test"
HARNESS_DEFAULT_SCOPES="lint typecheck"

repo_generate() {
  # No metrics, update check or location lookup. The output stays private: it can include variables from .dev.vars.
  export WRANGLER_SEND_METRICS=false WRANGLER_HIDE_BANNER=true CLOUDFLARE_CF_FETCH_ENABLED=false
  if grep -q '"cf-typegen"' package.json; then run_script_private cf-typegen
  else run "wrangler types" node_modules/.bin/wrangler types; fi
}

# A script that is not defined is FAIL: delete the checks this repository does not have.
repo_verify() {
  case "$1" in
    lint) run_script lint ;;
    typecheck) run_script typecheck type-check check ;; # "check" is usually astro check
    test) run_script test ;;
  esac
}

repo_full() {
  run_script build
}

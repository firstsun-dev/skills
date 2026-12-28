# Repository section: Obsidian plugin.
HARNESS_REQUIRED=(AGENTS.md package.json manifest.json versions.json)
HARNESS_SCOPES="manifest lint typecheck test"
HARNESS_DEFAULT_SCOPES="manifest lint typecheck"

# manifest.json, package.json and versions.json must describe the same release.
check_manifest() {
  node -e '
    const read = (f) => JSON.parse(require("fs").readFileSync(f, "utf8"));
    const m = read("manifest.json"), p = read("package.json"), v = read("versions.json"), errors = [];
    for (const k of ["id", "name", "version", "minAppVersion"]) if (!m[k]) errors.push("manifest.json has no " + k);
    if (m.version !== p.version) errors.push("versions differ: manifest.json " + m.version + ", package.json " + p.version);
    if (v[m.version] ? v[m.version] !== m.minAppVersion : !Object.values(v).includes(m.minAppVersion))
      errors.push("versions.json does not map " + m.version + " to minAppVersion " + m.minAppVersion);
    if (errors.length) { console.error(errors.join("\n")); process.exit(1); }'
}

repo_verify() {
  case "$1" in
    manifest) if command -v node >/dev/null; then run_shown manifest check_manifest; else result "NOT RUN" manifest "node not found"; fi ;;
    lint) run_script lint ;;
    typecheck) run_script_optional typecheck type-check ;; # the usual plugin build also runs tsc
    test) run_script test ;;
  esac
}

repo_full() {
  run_script build
}

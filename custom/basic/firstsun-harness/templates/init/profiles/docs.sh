# Repository section: documentation or content without an environment.
HARNESS_DEPS=""
HARNESS_REQUIRED=(AGENTS.md README.md)

repo_verify() {
  # Replace with the repository's own checks: run <label> <command>
  result "NOT RUN" docs "no check is configured in init.sh yet"
}

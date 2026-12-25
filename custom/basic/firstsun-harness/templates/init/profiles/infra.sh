# Repository section: Terraform, with an optional Ansible syntax check. Never plans, applies or reaches a state backend.
HARNESS_DEPS="auto terraform"
HARNESS_REQUIRED=(AGENTS.md)
HARNESS_SCOPES="fmt validate ansible"
TF_DIR=. # the root module; for several, define one kind per module
ANSIBLE_PLAYBOOKS="site.yml playbooks/*.yml ansible/site.yml ansible/playbooks/*.yml"

dep_terraform_dir() { echo "$TF_DIR/.terraform"; }
dep_terraform_tool() { echo terraform; }
dep_terraform_inputs() { printf '%s\n' "$TF_DIR/.terraform.lock.hcl" .terraform-version .tool-versions; }
# Provider and module requirements only, so that editing a resource does not make the environment stale. The terraform
# version is represented by its pin and path: running the command could make a version manager download it.
dep_terraform_runtime() {
  command -v terraform && { grep -hE '^[[:space:]]*(source|version|required_version)[[:space:]]*=' "$TF_DIR"/*.tf || [ $? -eq 1 ]; }
}
dep_terraform_install() {
  set -- -backend=false -input=false -lockfile=readonly
  # Terraform has no offline flag: use only the plugin cache, and do not fetch modules.
  if [ "${HARNESS_OFFLINE:-}" = 1 ]; then
    [ -n "${TF_PLUGIN_CACHE_DIR:-}" ] || { echo "set TF_PLUGIN_CACHE_DIR to initialize offline"; return 1; }
    set -- "$@" -get=false "-plugin-dir=$TF_PLUGIN_CACHE_DIR"
  fi
  CHECKPOINT_DISABLE=1 terraform -chdir="$TF_DIR" init "$@"
}

repo_verify() {
  local playbook found=0
  case "$1" in
    fmt) run "terraform fmt" terraform fmt -check -recursive ;;
    validate) run "terraform validate" terraform -chdir="$TF_DIR" validate ;;
    ansible)
      for playbook in $ANSIBLE_PLAYBOOKS; do
        [ -f "$playbook" ] || continue
        found=1
        run "ansible $playbook" ansible-playbook --syntax-check "$playbook"
      done
      [ "$found" -eq 1 ] || result SKIP ansible "no playbook found"
      ;;
  esac
}

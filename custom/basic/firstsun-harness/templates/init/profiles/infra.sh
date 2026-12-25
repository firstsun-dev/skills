# Repository section: Terraform, with an optional Ansible syntax check. Never plans, applies or reaches a state backend.
HARNESS_DEPS="auto terraform"
HARNESS_REQUIRED=(AGENTS.md)
HARNESS_SCOPES="fmt validate ansible"
TF_DIR=. # the root module; for several, define one kind per module
TF_LOCAL_SOURCES=no # yes: providers come from a filesystem mirror or -plugin-dir, and all modules are local or vendored
ANSIBLE_PLAYBOOKS="site.yml playbooks/*.yml ansible/site.yml ansible/playbooks/*.yml"

# The separate data directory matters: with an operator's .terraform, init contacts the backend in spite of -backend=false.
tf() {
  unset TF_CLI_ARGS TF_CLI_ARGS_init
  CHECKPOINT_DISABLE=1 TF_DATA_DIR=.terraform/harness terraform -chdir="$TF_DIR" "$@"
}
dep_terraform_dir() { echo "$TF_DIR/.terraform/harness"; }
dep_terraform_tool() { echo terraform; }
dep_terraform_version() { tf version; }
dep_terraform_pinned() { grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+[[:space:]]*$' .terraform-version 2>/dev/null; }
dep_terraform_inputs() { printf '%s\n' "$TF_DIR/.terraform.lock.hcl" .terraform-version; }
# Provider and module requirements only, so that editing a resource does not make the environment stale.
dep_terraform_runtime() {
  { grep -rhE --include='*.tf' --exclude-dir=.terraform '^[[:space:]]*(source|version|required_version)[[:space:]]*=' "$TF_DIR" ||
    [ $? -eq 1 ]; } | LC_ALL=C sort
}
dep_terraform_prereq() {
  if [ -e "$TF_DIR/.terraform/harness/terraform.tfstate" ]; then
    echo "$TF_DIR/.terraform/harness records a backend; remove that directory"; return 3
  fi
  [ "${HARNESS_OFFLINE:-}" != 1 ] || [ "$TF_LOCAL_SOURCES" = yes ] ||
    { echo "needs the network, and HARNESS_OFFLINE=1 is set; see TF_LOCAL_SOURCES in init.sh"; return 3; }
}
# Machine configuration (TF_CLI_CONFIG_FILE, TF_PLUGIN_CACHE_DIR) applies. Never add -upgrade, -reconfigure, -migrate-state or -backend-config.
dep_terraform_install() { tf init -backend=false -input=false -lockfile=readonly; }

repo_verify() {
  local playbook found=0
  case "$1" in
    fmt) run "terraform fmt" tf fmt -check -recursive "$PWD" ;;
    validate) run "terraform validate" tf validate ;;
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

# A gate that needs remote state stays a separate command; name it here:
# repo_full() { result SKIP "terraform plan" "needs remote state; run: <documented command>"; }

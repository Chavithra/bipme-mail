# ---------------------------------------------------------------------------
# bipme-mail — thin command runner for the Outscale + Stalwart mail server.
#
# Mirrors bipme-infra's Makefile conventions: logic lives in Terraform
# (mail-infra/) and Ansible (mail-setup/), never here (except scripts/config_wizard.py).
#
# Run from the repository root:  make help
# Portable to GNU make 3.81 (macOS default) — avoid make 4.x-only features.
# ---------------------------------------------------------------------------

SHELL := /bin/bash
.DEFAULT_GOAL := help

# --- Tools (override on the command line: make setup-apply ANSIBLE_PLAYBOOK=...) --
TERRAFORM        ?= terraform
PYTHON           ?= python3
ANSIBLE_PLAYBOOK ?= $(if $(wildcard .venv/bin/ansible-playbook),.venv/bin/ansible-playbook,ansible-playbook)

# --- Extra arguments passed through untouched -------------------------------
#   make infra-apply TF_ARGS=-auto-approve
#   make setup-apply ANSIBLE_ARGS="-vvv"
TF_ARGS      ?=
ANSIBLE_ARGS ?=

# --- Directories ------------------------------------------------------------
INFRA_DIR     := mail-infra
SETUP_DIR     := mail-setup
GENERATED_DIR := generated

# --- Files that must exist before a phase can run ---------------------------
TFVARS   := $(INFRA_DIR)/config.auto.tfvars
ENV_FILE := $(INFRA_DIR)/.env
TFSTATE  := $(INFRA_DIR)/terraform.tfstate

SETUP_HOSTS      := $(SETUP_DIR)/hosts.ini
SETUP_INFRA_VARS := $(SETUP_DIR)/group_vars/all/infra_vars.yaml
SETUP_VARS       := $(SETUP_DIR)/group_vars/all/vars.yaml

# Everything the user fills in (all gitignored); 'make config-reset' deletes these.
USER_CONFIG := $(TFVARS) $(ENV_FILE) $(SETUP_VARS)

SETUP_PREREQS   := ansible-check $(SETUP_HOSTS) $(SETUP_INFRA_VARS) $(SETUP_VARS)
SETUP_PLAYBOOKS := $(wildcard $(SETUP_DIR)/*.yaml)

# --- Account management arguments -------------------------------------------
USER ?=
PASS ?=
DESC ?=

# --- Guard for destructive targets: refuse unless CONFIRM=yes ---------------
CONFIRM ?=
CONFIRM_GUARD = @test "$(CONFIRM)" = "yes" || { \
	echo "refusing: '$@' is destructive. Re-run with CONFIRM=yes once you have read the warning above." >&2; \
	exit 1; }

.PHONY: help config-init config-wizard config-reset env-check terraform-check ansible-check python-check venv-create \
	infra-init infra-plan infra-apply infra-output infra-destroy \
	setup-apply setup-host-apply setup-stalwart-install setup-stalwart-configure setup-dns-export \
	mail-account-list mail-account-add mail-account-remove mail-verify mail-ssh \
	all-validate all-deploy

##@ General

help: ## Show this help
	@echo "Usage: make <target> [VAR=value]"
	@echo ""
	@echo "Variables: TF_ARGS, ANSIBLE_ARGS (passed through), CONFIRM=yes (destructive targets),"
	@echo "           TERRAFORM, ANSIBLE_PLAYBOOK, PYTHON (tool paths),"
	@echo "           USER + PASS + DESC (mail-account-add), USER (mail-account-remove)."
	@awk 'BEGIN { FS = ":.*## " } \
	     /^##@/ { printf "\n%s\n", substr($$0, 5); next } \
	     /^[a-zA-Z0-9_-]+:.*## / { printf "  %-28s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@echo ""

config-init: ## Create every missing config file from its .example (never overwrites)
	@test -f $(TFVARS)     && echo "present: $(TFVARS)"     || { cp $(INFRA_DIR)/config.auto.tfvars.example $(TFVARS)         && echo "created: $(TFVARS)"; }
	@test -f $(SETUP_VARS) && echo "present: $(SETUP_VARS)" || { cp $(SETUP_DIR)/group_vars/all/vars.example.yaml $(SETUP_VARS) && echo "created: $(SETUP_VARS)"; }
	@test -f $(ENV_FILE)   && echo "present: $(ENV_FILE)"   || { cp $(INFRA_DIR)/.env.example $(ENV_FILE)                        && echo "created: $(ENV_FILE)"; }
	@echo "Now run 'make config-wizard' for guided setup (or edit the created files by hand), then load credentials: set -a; . $(ENV_FILE); set +a"

config-wizard: python-check ## Guided setup: prompts for Outscale credentials, domain, SSH/WebUI CIDRs, and admin mailbox
	@$(MAKE) --no-print-directory config-init >/dev/null
	@TFVARS=$(TFVARS) ENV_FILE=$(ENV_FILE) SETUP_VARS=$(SETUP_VARS) TFSTATE=$(TFSTATE) \
	  $(PYTHON) scripts/config_wizard.py

config-reset: ## Delete every config file created by 'make config-init' / 'make config-wizard' (requires CONFIRM=yes)
	@echo "WARNING: this deletes your local settings (Outscale credentials, mail admin password) and $(GENERATED_DIR)/:" >&2
	@for f in $(USER_CONFIG); do test ! -f $$f || echo "           $$f" >&2; done
	@test ! -d $(GENERATED_DIR) || echo "           $(GENERATED_DIR)/" >&2
	@! grep -q '"mode": "managed"' $(TFSTATE) 2>/dev/null || { \
	  echo "refusing: $(TFSTATE) still tracks deployed infrastructure." >&2; \
	  echo "          run 'make infra-destroy CONFIRM=yes' first." >&2; \
	  exit 1; }
	$(CONFIRM_GUARD)
	@for f in $(USER_CONFIG); do test ! -f $$f || { rm -f $$f && echo "removed: $$f"; }; done
	@test ! -d $(GENERATED_DIR) || { rm -rf $(GENERATED_DIR) && echo "removed: $(GENERATED_DIR)/"; }

ansible-check: ## Fail unless ansible-playbook is available (via .venv or PATH)
	@command -v $(ANSIBLE_PLAYBOOK) >/dev/null 2>&1 || { \
	  echo "error: '$(ANSIBLE_PLAYBOOK)' not found." >&2; \
	  echo "       run 'make venv-create' to install Ansible into .venv, or install Ansible on PATH." >&2; \
	  exit 1; \
	}

terraform-check: ## Fail unless terraform is available on PATH
	@command -v $(TERRAFORM) >/dev/null 2>&1 || { \
	  echo "error: '$(TERRAFORM)' not found on PATH. Install Terraform, or set TERRAFORM=/path/to/terraform." >&2; \
	  exit 1; \
	}

python-check: ## Fail unless python3 is available on PATH
	@command -v $(PYTHON) >/dev/null 2>&1 || { \
	  echo "error: '$(PYTHON)' not found on PATH. Install Python 3, or set PYTHON=/path/to/python3." >&2; \
	  exit 1; \
	}

env-check: ## Fail unless OSC_ACCESS_KEY, OSC_SECRET_KEY and OSC_REGION are exported
	@missing=""; \
	for v in OSC_ACCESS_KEY OSC_SECRET_KEY OSC_REGION; do \
	  [ -n "$${!v}" ] || missing="$$missing $$v"; \
	done; \
	if [ -n "$$missing" ]; then \
	  echo "error: missing environment variable(s):$$missing" >&2; \
	  echo "       load them from $(ENV_FILE):" >&2; \
	  echo "         set -a; . $(ENV_FILE); set +a" >&2; \
	  exit 1; \
	fi

venv-create: python-check ## Create .venv and install ansible into it (skipped if already installed)
	@if test -x .venv/bin/ansible-playbook; then \
	  echo "ansible already installed in .venv"; \
	elif $(PYTHON) -m pip --version >/dev/null 2>&1 || $(PYTHON) -c "import ensurepip" >/dev/null 2>&1; then \
	  test -d .venv || $(PYTHON) -m venv .venv; \
	  .venv/bin/python -m pip install ansible; \
	elif command -v uv >/dev/null 2>&1 || test -x "$$HOME/.local/bin/uv"; then \
	  UV_BIN=$$(command -v uv 2>/dev/null || echo "$$HOME/.local/bin/uv"); \
	  test -d .venv || "$$UV_BIN" venv --python "$(PYTHON)" .venv; \
	  "$$UV_BIN" pip install --python .venv/bin/python ansible; \
	else \
	  echo "error: ensurepip/pip not available for '$(PYTHON)' and 'uv' not found on PATH." >&2; \
	  echo "       install python3-venv (Debian/Ubuntu) or uv, then re-run 'make venv-create'." >&2; \
	  exit 1; \
	fi

##@ Phase 1 — Infrastructure (Terraform)

infra-init: env-check terraform-check $(TFVARS) ## terraform -chdir=mail-infra init
	$(TERRAFORM) -chdir=$(INFRA_DIR) init $(TF_ARGS)

infra-plan: env-check terraform-check $(TFVARS) ## terraform -chdir=mail-infra plan
	$(TERRAFORM) -chdir=$(INFRA_DIR) plan $(TF_ARGS)

infra-apply: env-check terraform-check $(TFVARS) ## terraform -chdir=mail-infra apply (writes hosts.ini + infra_vars.yaml)
	$(TERRAFORM) -chdir=$(INFRA_DIR) apply $(TF_ARGS)

infra-output: env-check terraform-check ## terraform -chdir=mail-infra output
	$(TERRAFORM) -chdir=$(INFRA_DIR) output $(TF_ARGS)

infra-destroy: env-check terraform-check $(TFVARS) ## terraform -chdir=mail-infra destroy (requires CONFIRM=yes)
	@echo "WARNING: this destroys the Outscale mail VM, BSU disk, Flexible IP, Net, Security Group, and keypair." >&2
	$(CONFIRM_GUARD)
	$(TERRAFORM) -chdir=$(INFRA_DIR) destroy $(TF_ARGS)

##@ Phase 2 — Server Setup (Ansible)

setup-apply: $(SETUP_PREREQS) ## Full orchestrator: mail-setup.yaml (host -> install -> configure -> dns-export)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/mail-setup.yaml $(ANSIBLE_ARGS)

setup-host-apply: $(SETUP_PREREQS) ## host-setup.yaml (Debian hardening, hostname, UFW, disable legacy MTAs)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/host-setup.yaml $(ANSIBLE_ARGS)

setup-stalwart-install: $(SETUP_PREREQS) ## stalwart-install.yaml (pinned Stalwart + stalwart-cli + systemd unit)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/stalwart-install.yaml $(ANSIBLE_ARGS)

setup-stalwart-configure: $(SETUP_PREREQS) ## stalwart-configure.yaml (headless bootstrap, NDJSON apply, retire recovery admin)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/stalwart-configure.yaml $(ANSIBLE_ARGS)

setup-dns-export: $(SETUP_PREREQS) ## dns-export.yaml (export live DKIM + Route53 records to generated/route53-records.md)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/dns-export.yaml $(ANSIBLE_ARGS)

##@ Phase 3 — Operations

mail-account-list: $(SETUP_PREREQS) ## List mail accounts on the Stalwart server
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/account-manage.yaml -e account_action=list $(ANSIBLE_ARGS)

mail-account-add: $(SETUP_PREREQS) ## Add or update a mail account (USER=noreply PASS=... [DESC="..."])
	@test -n "$(USER)" -a -n "$(PASS)" || { \
	  echo "usage: make mail-account-add USER=noreply PASS='<strong-password>' [DESC='Description']" >&2; \
	  exit 1; }
	BIPME_MAIL_ACCOUNT_DESC='$(DESC)' $(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/account-manage.yaml \
	  -e account_action=add -e account_user='$(USER)' -e account_pass='$(PASS)' $(ANSIBLE_ARGS)

mail-account-remove: $(SETUP_PREREQS) ## Delete a mail account (USER=name CONFIRM=yes)
	@test -n "$(USER)" || { \
	  echo "usage: make mail-account-remove USER=name CONFIRM=yes" >&2; \
	  exit 1; }
	@echo "WARNING: permanently deletes mailbox '$(USER)' and its messages." >&2
	$(CONFIRM_GUARD)
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/account-manage.yaml \
	  -e account_action=remove -e account_user='$(USER)' $(ANSIBLE_ARGS)

mail-verify: $(SETUP_PREREQS) ## Verify service health, socket bindings, DNS (A/MX/SPF/DKIM/DMARC/PTR), TLS, and outbound port 25
	$(ANSIBLE_PLAYBOOK) -i $(SETUP_HOSTS) $(SETUP_DIR)/verify.yaml $(ANSIBLE_ARGS)

mail-ssh: $(SETUP_HOSTS) ## Open an SSH shell to the mail server VM
	@host=$$(awk '/^mail-server/{for(i=1;i<=NF;i++)if($$i~/^ansible_host=/){sub(/^ansible_host=/,"",$$i);print $$i}}' $(SETUP_HOSTS)); \
	key=$$(awk '/^mail-server/{for(i=1;i<=NF;i++)if($$i~/^ansible_ssh_private_key_file=/){sub(/^ansible_ssh_private_key_file=/,"",$$i);print $$i}}' $(SETUP_HOSTS)); \
	key="$${key/#\~/$$HOME}"; \
	exec ssh -i "$$key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "outscale@$$host"

##@ Aggregates

all-validate: ansible-check terraform-check ## terraform validate + ansible-playbook --syntax-check (no cloud creds needed)
	@test -d $(INFRA_DIR)/.terraform || $(TERRAFORM) -chdir=$(INFRA_DIR) init -backend=false -input=false >/dev/null
	$(TERRAFORM) -chdir=$(INFRA_DIR) validate
	$(ANSIBLE_PLAYBOOK) --syntax-check -i $(SETUP_DIR)/hosts.ini.example $(SETUP_PLAYBOOKS)

all-deploy: ## Phases 1->2 in order: infra-apply, setup-apply
	$(MAKE) infra-apply
	$(MAKE) setup-apply

# --- Missing-file rules: print a pointer instead of a cryptic tool error ----

$(TFVARS):
	@echo "error: $@ is missing. Run 'make config-wizard' for guided setup (or 'make config-init' and edit it by hand)." >&2
	@exit 1

$(SETUP_HOSTS) $(SETUP_INFRA_VARS):
	@echo "error: $@ is missing. It is generated by Terraform: run 'make infra-apply' first." >&2
	@exit 1

$(SETUP_VARS):
	@echo "error: $@ is missing. Run 'make config-wizard' for guided setup (or 'make config-init' and edit it by hand)." >&2
	@exit 1

# Terraform Infrastructure for Mail Server on Outscale

This directory provisions the 3DS Outscale cloud infrastructure for the **`bipme-mail`** server on a standalone VPC (`Net`) using a Debian VM (matching the `bipme-infra` bastion image and SSH conventions).

> **Note**: Run all commands from the **repository root** (`bipme-mail/`).

The configuration mirrors `bipme-infra/k8s-infra` with four sub-modules:
1. **[network](network)**: Dedicated Outscale Net (`10.30.0.0/16`), public subnet (`10.30.1.0/24`), Internet Service (IGW), and default route table.
2. **[security](security)**: SSH keypair (derived from `ansible_ssh_private_key_file`) and `mail-sg` security group allowing SSH (`22` from `admin_allowed_ip_ranges`), SMTP (`25`), HTTPS (`443` for TLS-ALPN-01 ACME & IP-restricted Admin WebUI), SMTPS (`465`), Submission (`587`), and IMAPS (`993`). Ports `80` and `8080` stay closed externally.
3. **[compute](compute)**: Debian `outscale_vm` with a configurable `gp2` root BSU volume and linked Flexible Public IP (`outscale_public_ip`).
4. **[ansible_config](ansible_config)**: Generates `mail-setup/hosts.ini` and `mail-setup/group_vars/all/infra_vars.yaml`.

---

## 1. Getting Started

### 1.1 Prerequisites

Configure your Outscale credentials in `mail-infra/.env` (created by `make config-init` or `make config-wizard`) and load them into your shell:

```bash
set -a; . mail-infra/.env; set +a
```

### 1.2 Provisioning Steps

```bash
make config-wizard                 # guided setup of .env, config.auto.tfvars, and mail-setup/vars.yaml
set -a; . mail-infra/.env; set +a
make infra-init
make infra-plan
make infra-apply
```

> ⚠️ **`admin_allowed_ip_ranges` is enforced by applied state, not by editing `config.auto.tfvars` alone.** After updating `admin_allowed_ip_ranges`, run `make infra-apply` (to update the Outscale Security Group) and `make setup-stalwart-configure` (when `stalwart_webui_access: "admin_cidrs"`).

### 1.3 Teardown

```bash
make infra-destroy CONFIRM=yes
```

> ⚠️ **Destroying removes the Flexible Public IP and all VM data (`/var/lib/stalwart/`).** Re-provisioning afterwards allocates a new Public IP, which requires updating your Route53 `A` record and requesting a new Reverse DNS (`PTR`) record from Outscale Support.

---

## 2. Module Topology & Dependencies

```mermaid
graph TD
    M_Net["network module<br/>(Net 10.30.0.0/16, Subnet, IGW, Route Table)"]
    M_Sec["security module<br/>(Keypair, mail-sg Rules)"]
    M_Comp["compute module<br/>(Debian VM, BSU Volume, Flexible IP)"]
    M_Ans["ansible_config module<br/>(hosts.ini & infra_vars.yaml)"]

    M_Net -->|mail_net_id| M_Sec
    M_Net -->|mail_subnet_id| M_Comp
    M_Sec -->|keypair_name, mail_security_group_id| M_Comp
    M_Comp -->|mail_public_ip, mail_private_ip| M_Ans
```

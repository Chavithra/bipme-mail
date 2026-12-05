#!/usr/bin/env python3
"""Guided configuration behind `make config-wizard`.

Asks for the essential settings and writes them into the gitignored config
files that `make config-init` created from the examples.

  * Enter keeps the value shown in [brackets]; current values are the defaults,
    so the wizard is safe to re-run on an already configured checkout.
  * Nothing is written until the summary is confirmed, and only the lines whose
    value actually changed are touched (comments and optional settings stay).

Standard library only; works with Python 3.8+.
"""

import getpass
import ipaddress
import os
import re
import secrets
import string
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Dict, List, Optional, Tuple

# ---------------------------------------------------------------------------
# Terminal output
# ---------------------------------------------------------------------------

USE_STYLE = sys.stdout.isatty()


def bold(text: str) -> str:
    return f"\033[1m{text}\033[0m" if USE_STYLE else text


def dim(text: str) -> str:
    return f"\033[2m{text}\033[0m" if USE_STYLE else text


def problem(message: str) -> None:
    sys.stdout.flush()
    print(f"  {message}", file=sys.stderr)


def die(message: str) -> "NoReturn":  # noqa: F821
    sys.stdout.flush()
    print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


# ---------------------------------------------------------------------------
# 1. Config files
# ---------------------------------------------------------------------------


class ConfigFile:
    """A file made of `key <separator> value` lines."""

    key_pattern = ""
    new_key = ""

    def __init__(self, path: str):
        self.path = Path(path)
        self.lines = self.path.read_text().splitlines()
        self.changed = False

    def get(self, key: str) -> str:
        _, line, prefix = self._find(key)
        return self._decode(line[len(prefix):]) if line is not None else ""

    def set(self, key: str, value: str) -> None:
        if self.get(key) == value:
            return
        index, _, prefix = self._find(key)
        new_line = (prefix or self.new_key.format(key=key)) + self._encode(value)
        if index is None:
            self.lines.append(new_line)
        else:
            self.lines[index] = new_line
        self.changed = True

    def save(self) -> None:
        if self.changed:
            self.path.write_text("\n".join(self.lines) + "\n")

    def _find(self, key: str) -> Tuple[Optional[int], Optional[str], str]:
        pattern = re.compile(self.key_pattern.format(key=re.escape(key)))
        for index, line in enumerate(self.lines):
            match = pattern.match(line)
            if match:
                return index, line, match.group(0)
        return None, None, ""

    def _decode(self, text: str) -> str:
        match = re.match(r'"([^"]*)"', text)
        return match.group(1) if match else ""

    def _encode(self, value: str) -> str:
        return f'"{value}"'


class HclFile(ConfigFile):
    """Terraform variables:  key = "value"  and  key = ["a", "b"]."""

    key_pattern = r"\s*{key}\s*=\s*"
    new_key = "{key} = "

    def get_list(self, key: str) -> List[str]:
        start, end = self._list_span(key)
        if start is None:
            return []
        text = " ".join(_without_comment(line) for line in self.lines[start:end])
        return re.findall(r'"([^"]*)"', text)

    def set_list(self, key: str, values: List[str]) -> None:
        if self.get_list(key) == values:
            return
        new_line = f"{key} = [" + ", ".join(f'"{v}"' for v in values) + "]"
        start, end = self._list_span(key)
        if start is None:
            self.lines.append(new_line)
        else:
            self.lines[start:end] = [new_line]
        self.changed = True

    def _list_span(self, key: str) -> Tuple[Optional[int], Optional[int]]:
        start, _, _ = self._find(key)
        if start is None:
            return None, None
        end = start
        while end < len(self.lines) - 1 and "]" not in _without_comment(self.lines[end]):
            end += 1
        return start, end + 1


class YamlFile(ConfigFile):
    """Ansible group_vars:  key: "value"  (top-level keys only)."""

    key_pattern = r"{key}:\s*"
    new_key = "{key}: "


class EnvFile(ConfigFile):
    """Shell-sourced .env:  KEY=value  (written unquoted)."""

    key_pattern = r"{key}="
    new_key = "{key}="

    def _decode(self, text: str) -> str:
        text = text.strip()
        if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
            return text[1:-1]
        return text

    def _encode(self, value: str) -> str:
        return value


def _without_comment(line: str) -> str:
    return line.split("#", 1)[0]


# ---------------------------------------------------------------------------
# 2. Validators
# ---------------------------------------------------------------------------


def valid_team(value: str) -> str:
    if not re.fullmatch(r"[a-z]([a-z0-9-]{0,61}[a-z0-9])?", value):
        raise ValueError("use lowercase letters, digits and '-' only.")
    return value


def valid_domain(value: str) -> str:
    if not re.fullmatch(r"([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}", value):
        raise ValueError("expected a domain such as bipme.link.")
    return value


def valid_hostname_label(value: str) -> str:
    if not re.fullmatch(r"[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?", value):
        raise ValueError("expected a single DNS label such as mail or mx1.")
    return value


def valid_region(value: str) -> str:
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)+", value):
        raise ValueError("expected an Outscale region such as eu-west-2 or cloudgouv-eu-west-1.")
    return value


def valid_api_key(value: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9/+=]+", value):
        raise ValueError("unexpected characters - paste the key exactly as shown in the Outscale console.")
    return value


def valid_omi(value: str) -> str:
    if not re.fullmatch(r"ami-[0-9a-f]{8}", value):
        raise ValueError("expected an OMI id such as ami-c0e586e2.")
    return value


def valid_ssh_key(value: str) -> str:
    path = Path(value).expanduser()
    if not path.is_file():
        problem(f"no such file: {path}  (create one with: ssh-keygen -t ed25519 -f {path})")
        if not confirm("  Use this path anyway? [y/N]", default=False):
            raise ValueError("enter another path.")
    elif not Path(f"{path}.pub").is_file():
        problem(f"note: {path}.pub not found - make sure this is the private key.")
    return value


def valid_ssh_sources(value: str) -> str:
    cidrs = []
    for item in re.split(r"[,\s]+", value.strip()):
        if not item:
            continue
        try:
            interface = ipaddress.IPv4Interface(item)
        except ValueError:
            raise ValueError(f"'{item}' is not an IPv4 address or CIDR (e.g. 198.51.100.7 or 198.51.100.0/24).")
        if interface.network.prefixlen == 0:
            raise ValueError(f"refusing {item}: it would open SSH (and admin WebUI) to the whole internet.")
        cidrs.append(f"{interface.ip}/{interface.network.prefixlen}")
    if not cidrs:
        raise ValueError("at least one address is required.")
    return ",".join(cidrs)


def valid_webui_access(value: str) -> str:
    allowed = ("admin_cidrs", "public", "loopback_only")
    if value not in allowed:
        raise ValueError(f"must be one of: {', '.join(allowed)}.")
    return value


def valid_local_part(value: str) -> str:
    if not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,63}", value):
        raise ValueError("use lowercase letters, digits, '.', '_' or '-' (local part before @ only).")
    return value


def valid_admin_password(value: str) -> str:
    if any(bad in value for bad in ('"', "\\", "{{", "{%")):
        raise ValueError("must not contain double quotes, backslashes or '{{' / '{%'.")
    strong = len(value) >= 12 and all(re.search(cls, value) for cls in ("[a-z]", "[A-Z]", "[0-9]"))
    if not strong:
        raise ValueError("use at least 12 characters with an uppercase letter, a lowercase letter and a digit.")
    return value


SES_PORTS = ("587", "2587", "465", "2465", "25")


def valid_ses_host(value: str) -> str:
    if not re.fullmatch(r"email-smtp\.[a-z0-9-]+\.amazonaws\.com", value):
        raise ValueError("expected an SES SMTP endpoint such as email-smtp.eu-west-3.amazonaws.com.")
    return value


def valid_ses_port(value: str) -> str:
    if value not in SES_PORTS:
        raise ValueError(f"must be one of: {', '.join(SES_PORTS)} (587/2587 STARTTLS, 465/2465 implicit TLS).")
    return value


def valid_ses_username(value: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9]+", value):
        raise ValueError("unexpected characters - paste the SES SMTP user name exactly as shown in the AWS console.")
    return value


def valid_ses_password(value: str) -> str:
    if any(bad in value for bad in ('"', "\\", "{{", "{%")) or any(ch.isspace() for ch in value):
        raise ValueError("must not contain spaces, double quotes, backslashes or '{{' / '{%'.")
    return value


def generate_strong_password() -> str:
    alphabet = string.ascii_letters + string.digits
    while True:
        password = "".join(secrets.choice(alphabet) for _ in range(24))
        try:
            return valid_admin_password(password)
        except ValueError:
            continue


# ---------------------------------------------------------------------------
# 3. Prompts
# ---------------------------------------------------------------------------


def ask(label: str, default: str, validator: Callable[[str], str]) -> str:
    prompt = f"{label} [{default}]: " if default else f"{label}: "
    while True:
        answer = input(prompt).strip() or default
        if not answer:
            problem("a value is required.")
            continue
        try:
            return validator(answer)
        except ValueError as error:
            problem(str(error))


def ask_secret(label: str, validator: Callable[[str], str], when_empty: str = "") -> str:
    prompt = f"{label} [{when_empty}]: " if when_empty else f"{label}: "
    while True:
        answer = _read_hidden(prompt)
        if not answer:
            if when_empty:
                return ""
            problem("a value is required.")
            continue
        try:
            return validator(answer)
        except ValueError as error:
            problem(str(error))


def confirm(question: str, default: bool) -> bool:
    answer = input(f"{question} ").strip().lower()
    return default if not answer else answer in ("y", "yes")


def _read_hidden(prompt: str) -> str:
    if sys.stdin.isatty():
        return getpass.getpass(prompt)
    answer = input(prompt)
    print()
    return answer


# ---------------------------------------------------------------------------
# 4. Settings
# ---------------------------------------------------------------------------


@dataclass
class Target:
    file: ConfigFile
    key: str
    is_list: bool = False

    def read(self) -> str:
        if self.is_list:
            return ",".join(self.file.get_list(self.key))
        return self.file.get(self.key)

    def write(self, value: str) -> None:
        if self.is_list:
            self.file.set_list(self.key, value.split(","))
        else:
            self.file.set(self.key, value)


@dataclass
class Setting:
    name: str
    label: str
    validator: Callable[[str], str]
    targets: List[Target]
    hint: str = ""
    placeholders: Tuple[str, ...] = ()
    fallback: str = ""
    tool_default: str = ""
    secret: bool = False
    generate: Optional[Callable[[], str]] = None

    def current(self) -> str:
        for target in self.targets:
            value = target.read()
            if value and value not in self.placeholders:
                return value
        return ""


@dataclass
class Section:
    title: str
    settings: List[Setting]


@dataclass
class Files:
    tfvars: HclFile
    env: EnvFile
    setup_vars: YamlFile

    def all(self) -> List[ConfigFile]:
        return [self.tfvars, self.env, self.setup_vars]


def build_sections(files: Files) -> List[Section]:
    f = files
    return [
        Section("Identity & Domain", [
            Setting(
                "team", "Team name", valid_team,
                [Target(f.tfvars, "team_name"), Target(f.setup_vars, "team_name")],
                hint="Prefixes every Outscale cloud resource created for this mail server.",
                fallback="bipme",
            ),
            Setting(
                "mail_domain", "Primary mail domain", valid_domain,
                [Target(f.tfvars, "mail_domain")],
                hint="Hosted Route53 domain served by Stalwart (e.g. bipme.link).",
                fallback="bipme.link",
            ),
            Setting(
                "mail_hostname", "Mail server hostname", valid_hostname_label,
                [Target(f.tfvars, "mail_hostname")],
                hint="DNS label combined with the domain (default 'mail' -> mail.bipme.link).",
                tool_default="mail",
            ),
        ]),
        Section("Outscale account", [
            Setting(
                "region", "Region", valid_region,
                [Target(f.tfvars, "region"), Target(f.env, "OSC_REGION")],
                fallback="eu-west-2",
            ),
            Setting(
                "access_key", "Access key", valid_api_key,
                [Target(f.env, "OSC_ACCESS_KEY")],
                placeholders=("TO_REPLACE",),
            ),
            Setting(
                "secret_key", "Secret key", valid_api_key,
                [Target(f.env, "OSC_SECRET_KEY")],
                placeholders=("TO_REPLACE",), secret=True,
            ),
        ]),
        Section("VM & Access", [
            Setting(
                "ssh_sources", "Allowed admin CIDRs", valid_ssh_sources,
                [Target(f.tfvars, "admin_allowed_ip_ranges", is_list=True)],
                hint="Public IPs / CIDRs allowed for SSH (port 22) and Admin WebUI (when mode=admin_cidrs), comma-separated.",
                placeholders=("203.0.113.10/32",),
            ),
            Setting(
                "ssh_key", "SSH private key file", valid_ssh_key,
                [Target(f.tfvars, "ansible_ssh_private_key_file")],
                hint="Private key used for SSH and Ansible; its public half becomes the Outscale keypair.",
                fallback="~/.ssh/id_ed25519",
            ),
            Setting(
                "mail_omi", "Debian OMI id", valid_omi,
                [Target(f.tfvars, "mail_omi_id")],
                hint="Debian Outscale Machine Image ID (default matches bipme-infra bastion in eu-west-2).",
                fallback="ami-c0e586e2",
            ),
            Setting(
                "webui_access", "Admin Web UI access", valid_webui_access,
                [Target(f.setup_vars, "stalwart_webui_access")],
                hint="Stalwart has no webmail. Choose how /admin is exposed: admin_cidrs (recommended), public, or loopback_only.",
                fallback="admin_cidrs",
            ),
        ]),
        Section("Mail admin", [
            Setting(
                "admin_user", "Admin mailbox local-part", valid_local_part,
                [Target(f.setup_vars, "mail_admin_user")],
                hint="Permanent Stalwart administrator account (<local-part>@<mail_domain>).",
                fallback="postmaster",
            ),
            Setting(
                "admin_password", "Admin mailbox password", valid_admin_password,
                [Target(f.setup_vars, "mail_admin_password")],
                placeholders=("CHANGE_ME_STRONG_ADMIN_PASSWORD",),
                secret=True, generate=generate_strong_password,
            ),
        ]),
        Section("AWS SES relay", [
            Setting(
                "ses_host", "SES SMTP endpoint", valid_ses_host,
                [Target(f.setup_vars, "ses_smtp_host")],
                hint="All outgoing mail is relayed through AWS SES: email-smtp.<region>.amazonaws.com.",
                fallback="email-smtp.eu-west-3.amazonaws.com",
            ),
            Setting(
                "ses_port", "SES SMTP port", valid_ses_port,
                [Target(f.setup_vars, "ses_smtp_port")],
                hint="587 (STARTTLS, recommended), 2587, 465 or 2465 (implicit TLS).",
                fallback="587",
            ),
            Setting(
                "ses_username", "SES SMTP user name", valid_ses_username,
                [Target(f.setup_vars, "ses_smtp_username")],
                hint="SMTP credentials from the SES console (SMTP settings), created in the endpoint's region.",
                placeholders=("CHANGE_ME_SES_SMTP_USERNAME",),
            ),
            Setting(
                "ses_password", "SES SMTP password", valid_ses_password,
                [Target(f.setup_vars, "ses_smtp_password")],
                placeholders=("CHANGE_ME_SES_SMTP_PASSWORD",), secret=True,
            ),
        ]),
    ]


# ---------------------------------------------------------------------------
# 5. Wizard steps
# ---------------------------------------------------------------------------


@dataclass
class Answer:
    setting: Setting
    value: str
    previous: str
    generated: bool = False

    def for_display(self) -> str:
        if not self.setting.secret:
            return self.value.replace(",", ", ")
        if self.generated:
            return "(generated)"
        return "(unchanged)" if self.value == self.previous else "(new value)"


def ask_setting(setting: Setting) -> Answer:
    current = setting.current()
    if setting.hint:
        print(dim(f"  {setting.hint}"))

    if not setting.secret:
        value = ask(setting.label, current or setting.fallback or setting.tool_default, setting.validator)
        return Answer(setting, value, current)

    if current:
        when_empty = "already set - Enter keeps it"
    elif setting.generate:
        when_empty = "Enter generates a random one"
    else:
        when_empty = ""
    typed = ask_secret(f"{setting.label} (hidden)", setting.validator, when_empty)
    if typed:
        return Answer(setting, typed, current)
    if current:
        return Answer(setting, current, current)
    return Answer(setting, setting.generate(), current, generated=True)


def ask_everything(sections: List[Section]) -> Dict[str, Answer]:
    print(f"{bold('Guided configuration')} - Enter keeps the value in [brackets], Ctrl-C aborts without writing anything.")
    answers = {}
    for number, section in enumerate(sections, start=1):
        print(f"\n{bold(f'{number}/{len(sections)}  {section.title}')}")
        for setting in section.settings:
            answers[setting.name] = ask_setting(setting)
    return answers


def show_summary(answers: Dict[str, Answer]) -> None:
    print(f"\n{bold('Summary')}")
    for answer in answers.values():
        print(f"  {answer.setting.label:<26} {answer.for_display()}")


def warn_if_renaming_deployed_team(files: Files, tfstate: Path, new_team: str) -> None:
    deployed_team = files.tfvars.get("team_name")
    is_rename = deployed_team and deployed_team != new_team
    has_infrastructure = tfstate.is_file() and tfstate.stat().st_size > 0
    if is_rename and has_infrastructure:
        print(
            f'\n{bold("WARNING")}: infrastructure already exists for team "{deployed_team}". '
            f'Renaming it to "{new_team}" makes the next\n'
            "         terraform apply replace resources named after the team."
        )


def write_answers(files: Files, answers: Dict[str, Answer]) -> None:
    for answer in answers.values():
        if not answer.previous and answer.value == answer.setting.tool_default:
            continue
        for target in answer.setting.targets:
            target.write(answer.value)

    for file in files.all():
        file.save()
    os.chmod(files.env.path, 0o600)
    os.chmod(files.setup_vars.path, 0o600)


def next_steps(files: Files) -> str:
    steps = [
        (f"set -a; . {files.env.path}; set +a", "export Outscale credentials"),
        ("make infra-init infra-apply", "phase 1: provision Outscale Debian VM & Flexible IP"),
        ("make setup-apply", "phase 2: harden host, install/configure Stalwart, export Route53 DNS"),
        ("make mail-verify", "phase 3: verify ports, DNS (A/MX/SPF/DKIM/DMARC/PTR), TLS & SES relay"),
    ]
    width = max(len(command) for command, _ in steps)
    return "\n".join(f"  {command.ljust(width)}   # {comment}" for command, comment in steps)


def report(files: Files, answers: Dict[str, Answer]) -> None:
    changed = [file for file in files.all() if file.changed]
    print()
    if not changed:
        print("Nothing to change - every file already holds these values.")
    for file in changed:
        print(f"updated: {file.path}")
    if answers["admin_password"].generated:
        print(f"Generated Stalwart admin password - stored in {files.setup_vars.path} (mail_admin_password).")
    print(
        f"""
Next steps:
{next_steps(files)}
Optional settings (VM type, BSU disk size, additional mailboxes) keep their defaults -
edit mail-infra/config.auto.tfvars or mail-setup/group_vars/all/vars.yaml to customize them."""
    )


# ---------------------------------------------------------------------------
# 6. main
# ---------------------------------------------------------------------------


def open_files() -> Files:
    paths = {
        "tfvars": os.environ.get("TFVARS", "mail-infra/config.auto.tfvars"),
        "env": os.environ.get("ENV_FILE", "mail-infra/.env"),
        "setup_vars": os.environ.get("SETUP_VARS", "mail-setup/group_vars/all/vars.yaml"),
    }
    for path in paths.values():
        if not Path(path).is_file():
            die(f"{path} is missing - run 'make config-wizard' from the repository root.")
    return Files(
        tfvars=HclFile(paths["tfvars"]),
        env=EnvFile(paths["env"]),
        setup_vars=YamlFile(paths["setup_vars"]),
    )


def main() -> None:
    files = open_files()
    tfstate = Path(os.environ.get("TFSTATE", "mail-infra/terraform.tfstate"))

    answers = ask_everything(build_sections(files))
    show_summary(answers)
    warn_if_renaming_deployed_team(files, tfstate, answers["team"].value)
    print()
    if not confirm("Write these settings? [Y/n]", default=True):
        die("aborted - nothing was written.")

    write_answers(files, answers)
    report(files, answers)


if __name__ == "__main__":
    try:
        main()
    except (EOFError, KeyboardInterrupt):
        print()
        die("aborted - nothing was written.")

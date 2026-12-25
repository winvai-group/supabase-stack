# Developer & CI Toolchain Matrix

This document defines the runtime operator prerequisites and the full **11-tool contributor & CI toolchain** for `supabase-stack` across native **Ubuntu 24.04/26.04 LTS**, **WSL2**, and **GitHub Actions CI**.

> **Supply-Chain Policy**: Never execute unverified remote installer scripts (such as `curl ... | sudo bash`). Install tools only from official GPG-verified APT repositories or pinned, SHA-256-verified official GitHub release archives into `$HOME/.local/bin` or `/usr/local/bin`.

---

## 1. Runtime Operator Prerequisites

Minimum tools required on an operator workstation to run `bin/supabase-stack`:

| Tool | Minimum Version | Verification Command | Purpose |
| :--- | :--- | :--- | :--- |
| `bash` | 4.4+ | `bash --version` | Orchestrator execution |
| `ssh` / `scp` | OpenSSH 8.9+ | `ssh -V` | Remote host transport & jump host |
| `curl` | 7.81+ | `curl --version` | HTTP/TLS probes & mirror checks |
| `jq` | 1.6+ | `jq --version` | JSON parsing for hooks, MCP, and API checks |
| `openssl` | 1.1+ | `openssl version` | Dev Root CA & SAN certificate generation |

---

## 2. Contributor & CI Toolchain (11 Required Tools)

Run `make check-tools` (invoking [`../.agents/scripts/check-tools.sh`](../.agents/scripts/check-tools.sh)) to print installed versions and paths. It fails closed (exit code `1`) if any required tool or Docker Compose v2 is missing.

| Tool | Purpose | Verification Command | Workstation (Ubuntu 24.04/26.04 / WSL) | GitHub Actions CI |
| :--- | :--- | :--- | :--- | :--- |
| `shellcheck` | Shell static analysis | `shellcheck --version` | `sudo apt-get install -y shellcheck` (or pinned SHA-256 release in `$HOME/.local/bin`) | APT package or pinned SHA-256 release |
| `shfmt` | Shell formatting (`-i 4 -ci`) | `shfmt --version` | `sudo apt-get install -y shfmt` (or pinned SHA-256 release in `$HOME/.local/bin`) | APT package or pinned SHA-256 release |
| `actionlint` | GitHub Actions workflow linting | `actionlint --version` | Pinned SHA-256-verified release archive into `$HOME/.local/bin` | Pinned SHA-256-verified release binary |
| `yamllint` | YAML config & workflow linting | `yamllint --version` | `sudo apt-get install -y yamllint` | APT package (`yamllint`) |
| `gitleaks` | Secret scanning (repo + history) | `gitleaks version` | Pinned SHA-256-verified release archive into `$HOME/.local/bin` | SHA-pinned `gitleaks/gitleaks-action` or pinned binary |
| `kcov` | Real Bash execution coverage | `kcov --version` | `sudo apt-get install -y kcov` | APT package (`kcov`) |
| `trivy` | Filesystem/IaC/misconfig/secret scan | `trivy --version` | Official GPG-verified Trivy APT repo (or pinned SHA-256 release) | SHA-pinned `aquasecurity/trivy-action` or APT |
| `docker` | Engine + Compose v2 contract tests | `docker --version && docker compose version` | Official GPG-verified Docker APT repo, or Docker Desktop WSL integration | Pre-installed on `ubuntu-latest` |
| `gh` | GitHub CLI (PRs, rulesets, checks) | `gh --version` | Official GPG-verified GitHub CLI APT repo | Pre-installed on `ubuntu-latest` |
| `jq` | Structured JSON parsing | `jq --version` | `sudo apt-get install -y jq` | Pre-installed / APT package (`jq`) |
| `bats` | Bash unit testing (`bats-core`) | `bats --version` | `sudo apt-get install -y bats` (or pinned SHA-256 `bats-core` tarball) | APT package (`bats`) |

---

## 3. Verified Installation Recipes (Ubuntu 24.04 / 26.04 & WSL)

Ensure `$HOME/.local/bin` exists and is on `PATH`:

```bash
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"
```

### 3.1 Official Ubuntu APT Packages

```bash
sudo timeout 60s apt-get update -qq
sudo timeout 180s apt-get install -y shellcheck shfmt yamllint kcov jq bats
```

### 3.2 Pinned SHA-256-Verified Release Binaries (`actionlint`, `gitleaks`)

Download both the release tarball and its published checksums file with explicit timeouts, verify SHA-256 **before** extracting, and install into `$HOME/.local/bin`:

```bash
# Example pattern (replace <VERSION> with the pinned release tag and confirm checksum from the release page):
# actionlint
VER="<ACTIONLINT_VERSION>"
ARCHIVE="actionlint_${VER}_linux_amd64.tar.gz"
BASE="https://github.com/rhysd/actionlint/releases/download/v${VER}"
timeout 30s curl -fsSL --connect-timeout 5 --max-time 25 -o "/tmp/${ARCHIVE}" "${BASE}/${ARCHIVE}"
timeout 30s curl -fsSL --connect-timeout 5 --max-time 25 -o "/tmp/actionlint_checksums.txt" "${BASE}/actionlint_${VER}_checksums.txt"
(cd /tmp && grep " ${ARCHIVE}$" actionlint_checksums.txt | sha256sum -c -)
tar -xzf "/tmp/${ARCHIVE}" -C "$HOME/.local/bin" actionlint
rm -f "/tmp/${ARCHIVE}" "/tmp/actionlint_checksums.txt"

# gitleaks
VER="<GITLEAKS_VERSION>"
ARCHIVE="gitleaks_${VER}_linux_x64.tar.gz"
BASE="https://github.com/gitleaks/gitleaks/releases/download/v${VER}"
timeout 30s curl -fsSL --connect-timeout 5 --max-time 25 -o "/tmp/${ARCHIVE}" "${BASE}/${ARCHIVE}"
timeout 30s curl -fsSL --connect-timeout 5 --max-time 25 -o "/tmp/gitleaks_checksums.txt" "${BASE}/gitleaks_${VER}_checksums.txt"
(cd /tmp && grep " ${ARCHIVE}$" gitleaks_checksums.txt | sha256sum -c -)
tar -xzf "/tmp/${ARCHIVE}" -C "$HOME/.local/bin" gitleaks
rm -f "/tmp/${ARCHIVE}" "/tmp/gitleaks_checksums.txt"
```

### 3.3 Official GPG-Signed APT Repositories (`docker`, `gh`, `trivy`)

Use signed keyrings under `/etc/apt/keyrings/` (never `apt-key` and never `curl | sudo bash`), and verify each key's fingerprint before installing:

- **Docker Engine + Compose v2**:
  ```bash
  sudo install -m 0755 -d /etc/apt/keyrings
  timeout 20s curl -fsSL --connect-timeout 5 --max-time 15 \
      https://download.docker.com/linux/ubuntu/gpg -o /tmp/docker.asc
  gpg --show-keys --with-fingerprint /tmp/docker.asc
  # Expected official Docker fingerprint: 9DC8 5822 9FC7 DD38 854A E2D8 8D81 803C 0EBF CD88
  sudo mv /tmp/docker.asc /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  # Add deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu <codename> stable
  sudo timeout 60s apt-get update -qq
  sudo timeout 180s apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
  ```
  On WSL2, alternatively enable **Docker Desktop WSL Integration**.
- **GitHub CLI (`gh`)**:
  ```bash
  sudo install -m 0755 -d /etc/apt/keyrings
  timeout 20s curl -fsSL --connect-timeout 5 --max-time 15 \
      https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /tmp/githubcli-archive-keyring.gpg
  gpg --show-keys --with-fingerprint /tmp/githubcli-archive-keyring.gpg
  sudo mv /tmp/githubcli-archive-keyring.gpg /etc/apt/keyrings/githubcli-archive-keyring.gpg
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  # Add deb [signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main
  sudo timeout 60s apt-get update -qq
  sudo timeout 180s apt-get install -y gh
  ```
- **Trivy**:
  ```bash
  sudo install -m 0755 -d /etc/apt/keyrings
  timeout 20s curl -fsSL --connect-timeout 5 --max-time 15 \
      https://aquasecurity.github.io/trivy-repo/deb/public.key -o /tmp/trivy.asc
  gpg --show-keys --with-fingerprint /tmp/trivy.asc
  sudo gpg --dearmor --yes -o /etc/apt/keyrings/trivy.gpg /tmp/trivy.asc
  rm -f /tmp/trivy.asc
  # Add deb [signed-by=/etc/apt/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main
  sudo timeout 60s apt-get update -qq
  sudo timeout 180s apt-get install -y trivy
  ```
  Alternatively, install a pinned SHA-256-verified Trivy release archive into `$HOME/.local/bin`.

---

## 4. WSL2 vs Native Ubuntu & Container Notes

- **Docker**: On WSL2 workstations, `docker` commonly connects via **Docker Desktop WSL integration** rather than a native `dockerd` daemon. `make check-tools` detects WSL kernels via `uname -r` and verifies both `docker compose version` and daemon reachability.
- **`kcov` and `ptrace`**: `kcov` relies on Linux `ptrace` (or `DEBUG` trap fallback in bash mode). In hardened containers or restricted kernels where `ptrace` is disabled, grant `SYS_PTRACE` or run `kcov` on native Ubuntu 24.04/26.04 or standard WSL2. Always invoke `kcov` with absolute `--include-path="$(pwd)/lib,$(pwd)/bin"` directly on each executable `tests/test_*.sh` script (not prefixed with `bash`), which `make coverage-kcov` handles automatically. Note: under `--bash-method=PS4`, `kcov` exports `PS4` referencing `BASH_SOURCE`; mock `remote_exec`/`remote_sudo` shells simulating a remote host use `env -u BASH_ENV -u BASH_XTRACEFD -u KCOV_BASH_XTRACEFD PS4='+ ' bash -c ...` so local trace state does not leak into isolated `set -u` scripts.
- **Trivy Offline/Proxy Note**: `make trivy` runs full policy check updates by default (suitable for CI). In offline or restricted WSL environments, pass `make trivy TRIVY_FLAGS=--skip-check-update` to reuse cached/embedded checks. Note that `trivy fs --scanners misconfig,secret` currently reports `0` built-in IaC config files in this repository because there are no Dockerfiles, Terraform, or Kubernetes manifests (secret scanning still runs).

---

## 5. Optional PowerShell Linting Toolchain

PowerShell scripts under [`../scripts/`](../scripts) (`Manage-HostsFile.ps1`, `Start-McpTunnel.ps1`, `HostsManager.psm1`) can optionally be linted and tested on Windows 11 or Linux hosts with PowerShell 7+:

| Tool | Purpose | Verification Command |
| :--- | :--- | :--- |
| `pwsh` | PowerShell 7+ runtime | `pwsh --version` |
| `PSScriptAnalyzer` | PowerShell static analysis | `pwsh -NoProfile -Command "Get-Module -ListAvailable PSScriptAnalyzer"` |
| `Pester` | PowerShell unit testing | `pwsh -NoProfile -Command "Get-Module -ListAvailable Pester"` |

These tools are reported as optional by `make check-tools` and do not fail standard Linux CI runners where `pwsh` is unavailable.

---

## 6. Verification Checklist

```bash
make check-tools
make syntax
make shellcheck
make yamllint
make actionlint
make format
make gitleaks
make trivy
```

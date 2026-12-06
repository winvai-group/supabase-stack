# Changelog

All notable changes to **Supabase Stack** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-02

### Added
- **Edge Proxy Port Conflict Guard (`lib/port_guard.sh`)**: Preflight check before `docker compose up` honoring `PORT_CONFLICT_POLICY` (`"fail"` host-neutral default or `"stop-host-nginx"` opt-in), with configurable `HTTP_PORT`, `HTTPS_PORT`, and `PROXY_BIND_ADDR`.
- **Modular MCP Tunnel Extraction (`lib/mcp_tunnel.sh`)**: Decomposed MCP SSH tunnel lifecycle out of `lib/mcp.sh` to enforce strict < 350-line module sizing.
- **Tri-Branch Agentic Development Lifecycle**: Added `Makefile`, `.agents/scripts/dev-workflow.sh`, `format-code.sh`, `audit-magic-numbers.sh`, `audit-github.sh`, `release-version.sh`, `worktree-cleanup.sh`, `bootstrap-github.sh`, and `configure-branch-protection.sh` (`--allow-free-plan`).
- **GitHub Actions CI/CD Workflows**: Added `.github/workflows/ci.yml` (lint, static analysis, unit tests, Trivy security scan, tri-branch promotion gatekeeper) and `.github/workflows/release.yml` (automated SemVer tagging & GitHub Release creation).
- **Production Governance Root Files**: Added `VERSION`, `CHANGELOG.md`, `LICENSE`, `SECURITY.md`, `CONTRIBUTING.md`, `.editorconfig`, `.yamllint.yml`, `.gitleaks.toml`, and `.pre-commit-config.yaml`.

### Changed
- **100% Standalone Identity**: Removed all external project references and replaced machine-specific `file://` URIs with portable relative repository Markdown links.
- **Docker Socket Security (`lib/deploy.sh`)**: Replaced world-writable `chmod 666 /var/run/docker.sock` with `docker` group ownership (`0660`) and SSH ControlMaster reset, and fixed remote `daemon.json` quoting.
- **Dynamic Port Verification (`lib/verify.sh`, `lib/studio.sh`, `overlays/docker-compose.custom.yml`)**: Parameterized `PROXY_BIND_ADDR`, `HTTP_PORT`, and `HTTPS_PORT` across Compose port bindings and health probes.

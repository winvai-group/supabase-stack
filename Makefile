# ==============================================================================
# Supabase Stack - Unified Developer & CI/CD Lifecycle Makefile
# ==============================================================================
SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

BRANCH ?=
BUMP ?= patch
REPO ?=
TRIVY_FLAGS ?=

SHELL_FILES := $(shell find bin lib tests .agents/scripts .agents/hooks .githooks governance -type f \( -name '*.sh' -o -path '*/bin/supabase-stack' -o -name 'pre-commit' -o -name 'pre-push' \) 2>/dev/null | sort)

.PHONY: help check-tools lint syntax shellcheck yamllint actionlint zizmor format format-fix \
        test bats coverage coverage-kcov audit audit-secrets gitleaks trivy \
        check worktree-new worktree-clean worktree-prune \
        pr-develop promote-stage release-pr hooks github-bootstrap governance-dry-run clean

help:
	@echo "Supabase Stack - Available Targets"
	@echo "=================================="
	@echo "Toolchain & Quality Gates:"
	@echo "  make check-tools        Verify all 11 required developer & CI tools (fails closed)"
	@echo "  make check              Run full lint, format, audit, and unit test gate"
	@echo "  make lint               Run syntax, shellcheck, yamllint, actionlint, and format check"
	@echo "  make syntax             Validate bash syntax (bash -n) on all scripts"
	@echo "  make shellcheck         Run ShellCheck static analysis (fails if missing)"
	@echo "  make yamllint           Validate YAML files (.github, overlays, config)"
	@echo "  make actionlint         Lint GitHub Actions workflows via actionlint"
	@echo "  make zizmor             Static security audit of workflows via zizmor (optional)"
	@echo "  make format             Check shell formatting via shfmt (-i 4 -ci)"
	@echo "  make format-fix         Auto-format shell scripts via shfmt"
	@echo "  make test               Run automated test suite (tests/run_all.sh)"
	@echo "  make bats               Run bats-core unit tests (tests/*.bats)"
	@echo "  make coverage-kcov      Measure real Bash line coverage via kcov (excludes live smoke)"
	@echo "  make coverage           [DEPRECATED] Legacy regex analyzer (use make coverage-kcov)"
	@echo "  make audit              Run magic-number, GitHub readiness, secret & doc audits"
	@echo "  make audit-secrets      Run operational literal & secret audit"
	@echo "  make gitleaks           Run Gitleaks secret scan across repo history"
	@echo "  make trivy              Run Trivy filesystem misconfig & secret scan"
	@echo ""
	@echo "Tri-Branch Workflow (develop -> stage -> main):"
	@echo "  make hooks              Install local Git pre-commit & pre-push hooks"
	@echo "  make worktree-new BRANCH=feat/name  Create isolated worktree from develop"
	@echo "  make worktree-clean     Preview stale worktrees and merged branches (dry-run)"
	@echo "  make worktree-prune     Prune stale worktrees and merged non-protected branches"
	@echo "  make pr-develop         Rebase, run check, and open PR -> develop"
	@echo "  make promote-stage      Verify develop and open promotion PR -> stage"
	@echo "  make release-pr BUMP=patch|minor|major  Bump VERSION/CHANGELOG & open PR -> main"
	@echo "  make github-bootstrap   Preview declarative public GitHub governance (dry-run)"
	@echo "  make governance-dry-run Validate governance/*.json and preview apply-governance.sh"
	@echo "  make clean              Remove temporary test and coverage artifacts"

check-tools:
	@bash .agents/scripts/check-tools.sh

syntax:
	@bash -n $(SHELL_FILES)
	@echo "[PASS] Bash syntax valid."

shellcheck:
	@command -v shellcheck >/dev/null 2>&1 || { \
		echo "[ERROR] shellcheck is not installed. Install via 'sudo apt-get install -y shellcheck' or a pinned SHA-256-verified release (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@printf '%s\n' $(SHELL_FILES) | xargs -P 8 -n 1 timeout 10s shellcheck -S warning -e SC1091
	@echo "[PASS] ShellCheck passed."

yamllint:
	@command -v yamllint >/dev/null 2>&1 || { \
		echo "[ERROR] yamllint is not installed. Install via 'sudo apt-get install -y yamllint' (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@yamllint -c .yamllint.yml .github overlays .pre-commit-config.yaml
	@echo "[PASS] yamllint passed."

actionlint:
	@command -v actionlint >/dev/null 2>&1 || { \
		echo "[ERROR] actionlint is not installed. Install a pinned SHA-256-verified official release into \$$HOME/.local/bin or /usr/local/bin (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@timeout 30s actionlint
	@echo "[PASS] actionlint passed."

zizmor:
	@command -v zizmor >/dev/null 2>&1 || { \
		echo "[ERROR] zizmor is not installed. Install a pinned SHA-256-verified official release into \$$HOME/.local/bin or /usr/local/bin (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@timeout 30s zizmor --offline --min-severity medium .github/workflows/
	@echo "[PASS] zizmor passed."

format:
	@bash .agents/scripts/format-code.sh --check

format-fix:
	@bash .agents/scripts/format-code.sh --fix

lint: syntax shellcheck yamllint actionlint format

audit-secrets:
	@bash .agents/scripts/audit-secrets.sh

gitleaks:
	@command -v gitleaks >/dev/null 2>&1 || { \
		echo "[ERROR] gitleaks is not installed. Install a pinned SHA-256-verified official release into \$$HOME/.local/bin or /usr/local/bin (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@timeout 60s gitleaks detect --config .gitleaks.toml --no-banner
	@echo "[PASS] gitleaks passed."

trivy:
	@command -v trivy >/dev/null 2>&1 || { \
		echo "[ERROR] trivy is not installed. Install via the official GPG-verified Trivy APT repo or a pinned SHA-256-verified release (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@timeout 120s trivy fs --scanners misconfig,secret --severity HIGH,CRITICAL --exit-code 1 $(TRIVY_FLAGS) .
	@echo "[PASS] trivy passed."

audit: audit-secrets
	@bash .agents/scripts/audit-magic-numbers.sh
	@bash .agents/scripts/audit-github.sh
	@bash .agents/scripts/check-readme-sync.sh

test:
	@bash tests/run_all.sh

bats:
	@command -v bats >/dev/null 2>&1 || { \
		echo "[ERROR] bats is not installed. Install via 'sudo apt-get install -y bats' or a pinned SHA-256-verified bats-core release (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@set -euo pipefail; shopt -s nullglob; files=(tests/*.bats); \
	if [[ $${#files[@]} -eq 0 ]]; then \
		echo "[INFO] No *.bats test files found in tests/ yet."; \
	else \
		timeout 120s bats "$${files[@]}"; \
	fi

coverage-kcov:
	@command -v kcov >/dev/null 2>&1 || { \
		echo "[ERROR] kcov is not installed. Install via 'sudo apt-get install -y kcov' (see docs/toolchain.md)." >&2; \
		exit 1; \
	}
	@set -euo pipefail; \
	repo_root="$$(pwd)"; \
	rm -rf "$${repo_root}/coverage"; \
	mkdir -p "$${repo_root}/coverage"; \
	run_dirs=(); \
	for t in "$${repo_root}"/tests/test_*.sh; do \
		name="$$(basename "$${t}" .sh)"; \
		out="$${repo_root}/coverage/$${name}"; \
		timeout 240s kcov --bash-method=PS4 --include-path="$${repo_root}/lib,$${repo_root}/bin" --exclude-pattern="$${repo_root}/tests" "$${out}" "$${t}"; \
		run_dirs+=("$${out}"); \
	done; \
	kcov --merge "$${repo_root}/coverage/merged" "$${run_dirs[@]}"; \
	python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print("[INFO] kcov real Bash coverage: {pct}% ({cov}/{tot} lines, {n} files)".format(pct=d["percent_covered"], cov=d["covered_lines"], tot=d["total_lines"], n=len(d["files"])))' "$${repo_root}/coverage/merged/kcov-merged/coverage.json"

coverage:
	@echo "[WARN] coverage_analyzer.py is a deprecated regex heuristic. Use 'make coverage-kcov' for real Bash execution coverage." >&2
	@python3 tests/coverage_analyzer.py

check:
	@bash .agents/scripts/dev-workflow.sh check

hooks:
	@bash .agents/hooks/install-git-hooks.sh

worktree-new:
	@test -n "$(BRANCH)" || { echo "Usage: make worktree-new BRANCH=feat/my-feature" >&2; exit 2; }
	@bash .agents/scripts/dev-workflow.sh worktree-new --branch "$(BRANCH)"

worktree-clean:
	@bash .agents/scripts/worktree-cleanup.sh --dry-run

worktree-prune:
	@bash .agents/scripts/dev-workflow.sh worktree-prune

pr-develop:
	@bash .agents/scripts/dev-workflow.sh pr-develop

promote-stage:
	@bash .agents/scripts/dev-workflow.sh promote-stage

release-pr:
	@bash .agents/scripts/dev-workflow.sh release-pr --bump "$(BUMP)"

github-bootstrap:
	@bash .agents/scripts/bootstrap-github.sh $(if $(REPO),--repo "$(REPO)",)

governance-dry-run:
	@bash governance/apply-governance.sh $(if $(REPO),--repo "$(REPO)",)

clean:
	@rm -rf /tmp/supa_* coverage 2>/dev/null || true
	@find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
	@echo "[PASS] Temporary artifacts cleaned."

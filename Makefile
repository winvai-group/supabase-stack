# ==============================================================================
# Supabase Stack - Unified Developer & CI/CD Lifecycle Makefile
# ==============================================================================
SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

BRANCH ?=
BUMP ?= patch
REPO ?=

SHELL_FILES := $(shell find bin lib tests .agents/scripts .agents/hooks .githooks -type f \( -name '*.sh' -o -path '*/bin/supabase-stack' -o -name 'pre-commit' -o -name 'pre-push' \) 2>/dev/null | sort)

.PHONY: help lint syntax shellcheck yamllint format format-fix test coverage \
        audit audit-secrets check worktree-new worktree-clean worktree-prune \
        pr-develop promote-stage release-pr hooks github-bootstrap clean

help:
	@echo "Supabase Stack - Available Targets"
	@echo "=================================="
	@echo "Quality & Testing:"
	@echo "  make check              Run full lint, format, audit, and unit test gate"
	@echo "  make lint               Run syntax, shellcheck, yamllint, and format check"
	@echo "  make syntax             Validate bash syntax (bash -n) on all scripts"
	@echo "  make shellcheck         Run ShellCheck static analysis"
	@echo "  make yamllint           Validate YAML files (.github, overlays, config)"
	@echo "  make format             Check shell formatting via shfmt (-i 4 -ci)"
	@echo "  make format-fix         Auto-format shell scripts via shfmt"
	@echo "  make test               Run automated test suite (tests/run_all.sh)"
	@echo "  make coverage           Run function utility & coverage analyzer"
	@echo "  make audit              Run magic-number, GitHub readiness, secret & doc audits"
	@echo "  make audit-secrets      Run operational literal & secret audit"
	@echo ""
	@echo "Tri-Branch Workflow (develop -> stage -> main):"
	@echo "  make hooks              Install local Git pre-commit & pre-push hooks"
	@echo "  make worktree-new BRANCH=feat/name  Create isolated worktree from develop"
	@echo "  make worktree-clean     Preview stale worktrees and merged branches (dry-run)"
	@echo "  make worktree-prune     Prune stale worktrees and merged non-protected branches"
	@echo "  make pr-develop         Rebase, run check, and open PR -> develop"
	@echo "  make promote-stage      Verify develop and open promotion PR -> stage"
	@echo "  make release-pr BUMP=patch|minor|major  Bump VERSION/CHANGELOG & open PR -> main"
	@echo "  make github-bootstrap   Configure private GitHub repo (--allow-free-plan)"
	@echo "  make clean              Remove temporary test artifacts"

syntax:
	@bash -n $(SHELL_FILES)
	@echo "[PASS] Bash syntax valid."

shellcheck:
	@if command -v shellcheck >/dev/null 2>&1; then \
		printf '%s\n' $(SHELL_FILES) | xargs -P 8 -n 1 timeout 10s shellcheck -S warning -e SC1090,SC1091,SC2034,SC2329,SC2337; \
		echo "[PASS] ShellCheck passed."; \
	else \
		echo "[WARN] shellcheck not installed; skipping."; \
	fi

yamllint:
	@if command -v yamllint >/dev/null 2>&1; then \
		yamllint -c .yamllint.yml .github overlays .pre-commit-config.yaml; \
		echo "[PASS] yamllint passed."; \
	else \
		python3 -c "import glob, yaml; [yaml.safe_load(open(f)) for f in glob.glob('.github/**/*.yml', recursive=True) + glob.glob('overlays/*.yml') + ['.pre-commit-config.yaml', '.yamllint.yml']]"; \
		echo "[PASS] YAML syntax validated (PyYAML fallback)."; \
	fi

format:
	@bash .agents/scripts/format-code.sh --check

format-fix:
	@bash .agents/scripts/format-code.sh --fix

lint: syntax shellcheck yamllint format

audit-secrets:
	@bash .agents/scripts/audit-secrets.sh

audit: audit-secrets
	@bash .agents/scripts/audit-magic-numbers.sh
	@bash .agents/scripts/audit-github.sh
	@bash .agents/scripts/check-readme-sync.sh

test:
	@bash tests/run_all.sh

coverage:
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
	@bash .agents/scripts/bootstrap-github.sh --allow-free-plan $(if $(REPO),--repo "$(REPO)",)

clean:
	@rm -rf /tmp/supa_* 2>/dev/null || true
	@find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
	@echo "[PASS] Temporary artifacts cleaned."

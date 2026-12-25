## Summary

Describe what changed and why.

## Checklist

- [ ] **Upstream immutability**: No files inside `supabase-master/` were edited, renamed, or deleted.
- [ ] **Zero hardcoded environment data**: No real IPs, domains, usernames, secrets, third-party registry mirrors, or naked configurable ports.
- [ ] **Security & secret masking**: No secrets passed via `argv`; secret-bearing commands mask both `stdout` and `stderr` (`2>&1`); no `-k` TLS bypasses.
- [ ] **Backups & error handling**: Millisecond-precision backups (`*.bak.YYYYMMDD_HHMMSS_mmm`) before config edits; no `|| true` hiding security/control failures.
- [ ] **Tests & coverage**: Relevant unit (`bats`/shell), contract, and negative security tests added/updated and passing; real `kcov` report verified.
- [ ] **Documentation parity**: `README.md` and `README_RU.md` (and `docs/` where relevant) updated in this **same PR**.
- [ ] **Rollback impact**: Documented rollback path or backup restoration verified.
- [ ] **VMware E2E verification** *(required for promotion PRs to `stage` / `main`)*: `tests/live_server_smoke.sh` executed on clean Ubuntu 24.04 & 26.04 snapshots.

## Verification Output

Paste summarized command results (`make check-tools`, `make lint`, `make gitleaks`, `make trivy`, `make test`, `make coverage-kcov`).

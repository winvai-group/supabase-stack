# Production Operations & Maintenance Runbook

This guide outlines operational procedures, verification checklists, backup workflows, and troubleshooting steps required to maintain the **Supabase Stack** continuously at Production level.

---

## 1. Production Invariant Checklist

Before initiating any maintenance, upgrade, or deployment on Production:

- [ ] **No Upstream Edits**: Confirm `supabase-master/` is clean and unpatched (`git status supabase-master`).
- [ ] **Configuration Loaded**: Verify that `config/supabase-stack.conf` exists, has appropriate file permissions (`600`), and contains valid credentials.
- [ ] **Zero Hardcoded Secrets**: Run `./.agents/scripts/audit-secrets.sh` to confirm zero credentials are hardcoded.
- [ ] **Timeouts Enforced**: Confirm all remote calls use `timeout <N>s` and non-blocking flags.
- [ ] **Backups Generated**: Verify millisecond-precision backups (`.bak.YYYYMMDD_HHMMSS_mmm`) exist before modifying server configuration.

---

## 2. Standard Operational Workflows

### 2.1 Provisioning a Target Server
```bash
# 1. Verify SSH reachability (direct or via jump host)
./bin/supabase-stack -e <stage|prod> check-connection
./bin/supabase-stack -e <stage|prod> check-connection --jump

# 2. Bootstrap dependencies & sync project files (with optional jump host)
./bin/supabase-stack -e <stage|prod> setup
./bin/supabase-stack -e <stage|prod> setup --jump

# 3. Start containers
./bin/supabase-stack -e <stage|prod> start

# 4. Verify all endpoints
./bin/supabase-stack -e <stage|prod> verify
```

### 2.2 Security Hardening Application
```bash
# Apply full security baseline: SSH migration to port 22222, 3-port firewall perimeter,
# DOCKER-USER isolation, VictoriaMetrics monitoring, and Telegram watchdog bot
./bin/supabase-stack -e <stage|prod> harden

# Inspect security hardening posture and open listening ports
./bin/supabase-stack -e <stage|prod> security-check

# Test autonomous Telegram alert notification dispatch
./bin/supabase-stack -e <stage|prod> tg-bot test
```

### 2.3 Secret & Key Rotation
```bash
# Rotate API keys (anon and service_role)
./bin/supabase-stack -e <stage|prod> rotate-new-api-keys --update-env

# Add new authentication signing keys
./bin/supabase-stack -e <stage|prod> add-new-auth-keys --update-env

# Restart services to apply new keys
./bin/supabase-stack -e <stage|prod> restart
```

### 2.4 SSL Certificate Backup & Restore (Stage & Prod)
```bash
# Backup Let's Encrypt certificates locally
./bin/supabase-stack -e stage backup-certs
./bin/supabase-stack -e prod backup-certs

# Check cached certificate expiration status
./bin/supabase-stack -e stage cert-status
./bin/supabase-stack -e prod cert-status

# Restore cached certificates to a freshly provisioned target
./bin/supabase-stack -e stage restore-certs
./bin/supabase-stack -e prod restore-certs
```

### 2.5 SSH Host Key & Known Hosts Recovery (OS Reinstall / Re-creation)
When an operating system is reinstalled or a virtual server recreated, a new SSH host keypair is generated. The orchestrator automatically remediates key mismatches on connection. You can also explicitly manage known_hosts:
```bash
# Safely remove existing known_hosts entry for the target host
./bin/supabase-stack -e <dev|stage|prod> clean-known-hosts

# Safely refresh host keys via targeted removal and keyscan
./bin/supabase-stack -e <dev|stage|prod> refresh-known-hosts

# Setup with automatic known_hosts cleanup prior to provisioning
./bin/supabase-stack -e <stage|prod> setup --clean-known-hosts
```

---

## 3. Disaster Recovery & Troubleshooting

### Graceful Host Reboot & Disaster Recovery
1. Gracefully reboot target machine and wait for recovery:
   ```bash
   ./bin/supabase-stack -e <env> reboot --wait
   ```
2. Verify host connectivity:
   ```bash
   ./bin/supabase-stack -e <env> check-connection
   ```
3. Verify container states:
   ```bash
   ./bin/supabase-stack -e <env> status
   ```
4. Run end-to-end service verification:
   ```bash
   ./bin/supabase-stack -e <env> verify
   ```
5. If containers need manual restart:
   ```bash
   ./bin/supabase-stack -e <env> start
   ```

### Database Health & Logs
```bash
# Inspect PostgreSQL logs
./bin/supabase-stack -e <env> logs db

# View container resource stats
./bin/supabase-stack -e <env> status
```

### Inspect Studio Access Credentials
```bash
./bin/supabase-stack -e <env> studio-credentials
```

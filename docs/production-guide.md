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
# 1. Verify SSH reachability
./bin/supabase-stack -e <stage|prod> test-ssh

# 2. Bootstrap dependencies & sync project files
./bin/supabase-stack -e <stage|prod> setup

# 3. Start containers
./bin/supabase-stack -e <stage|prod> start

# 4. Verify all endpoints
./bin/supabase-stack -e <stage|prod> verify
```

### 2.2 Security Hardening Application
```bash
# Apply SSH port migration, 3-port firewall perimeter, and DOCKER-USER isolation
./bin/supabase-stack -e <stage|prod> harden

# Deploy VictoriaMetrics monitoring
./bin/supabase-stack -e <stage|prod> setup-monitoring

# Deploy Telegram watchdog bot
./bin/supabase-stack -e <stage|prod> setup-tg-bot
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

### 2.4 SSL Certificate Backup & Restore
```bash
# Backup Let's Encrypt certificates locally
./bin/supabase-stack -e stage backup-certs

# Check cached certificate expiration status
./bin/supabase-stack -e stage cert-status

# Restore cached certificates to a freshly provisioned target
./bin/supabase-stack -e stage restore-certs
```

---

## 3. Disaster Recovery & Troubleshooting

### Target Machine Reboot or Reset
1. Verify host connectivity:
   ```bash
   ./bin/supabase-stack -e <env> test-ssh
   ```
2. Verify container states:
   ```bash
   ./bin/supabase-stack -e <env> status
   ```
3. If containers failed to restart automatically:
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

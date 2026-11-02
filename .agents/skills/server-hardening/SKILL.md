---
name: server-hardening
description: Applies standalone host security hardening, SSH migration to port 22222, standalone 3-port firewall perimeter with DOCKER-USER isolation, VictoriaMetrics monitoring, and Telegram watchdog bot.
---

# Server Hardening & Security Skill

Use this skill when provisioning, auditing, or strengthening host security on development, staging, or production servers running Supabase Stack.

## Hardening Operations

### 1. Apply Full Security Hardening
Apply complete host hardening suite:
```bash
./bin/supabase-stack -e <stage|prod> harden
```

This procedure automates:
- **SSH Daemon Hardening**: Migrating SSH listening port from 22 to `22222`, disabling root login, and enforcing key-based authentication.
- **Standalone 3-Port Perimeter**: Configuring UFW to permit ingress ONLY on SSH (`22222`), HTTP (`80`), and HTTPS (`443`).
- **`DOCKER-USER` Isolation**: Configuring iptables `DOCKER-USER` chain to prevent Docker daemon from bypassing UFW and exposing internal service ports (`5432`, `8000`, `3000`) to the public internet.
- **Fail2ban Integration**: Protecting SSH and Nginx against brute-force attacks.

### 2. Deploy VictoriaMetrics Monitoring
Deploy lightweight metrics collector and Supabase container exporter:
```bash
./bin/supabase-stack -e <stage|prod> setup-monitoring
```

### 3. Deploy Multi-Host Telegram Watchdog Bot
Deploy autonomous host watchdog and interactive Telegram control bot:
```bash
./bin/supabase-stack -e <stage|prod> setup-tg-bot
```

### 4. Verify Hardening
Verify that hardening and monitoring services are active:
```bash
./bin/supabase-stack -e <stage|prod> test-harden
```

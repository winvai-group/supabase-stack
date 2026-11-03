# Target Environments Matrix

| Parameter | Dev (`dev`) | Stage (`stage`) | Prod (`prod`) |
| :--- | :--- | :--- | :--- |
| **Infrastructure** | VMware Local VM | Cloud VPS | Cloud VPS |
| **Operating System** | Ubuntu 26.04 | Ubuntu 24.04 | Ubuntu 24.04 / 26.04 |
| **Domain Schema** | `dev.supabase.local` / `dev.localhost` | `STAGE_DOMAIN` (from config) | `PROD_DOMAIN` (from config) |
| **SSL / TLS Mode** | Self-signed X.509 SAN certificate | Let's Encrypt (`nginx-certbot`) | Let's Encrypt (`nginx-certbot`) |
| **Network Routing** | Direct local subnet | Direct or Jump Host (`STAGE_JUMP_HOST`) | Direct or Jump Host (`PROD_JUMP_HOST`) |
| **Remote Install Dir**| `/opt/supabase-project` | `/opt/supabase-project` | `/opt/supabase-project` |
| **Analytics/Logs** | Logflare + Vector enabled | Logflare + Vector enabled | Logflare + Vector enabled |
| **Email Relay** | `DEV_SMTP_*` (or global SMTP) | Global SMTP (`SMTP_*`) | Global SMTP (`SMTP_*`) |

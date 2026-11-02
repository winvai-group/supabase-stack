# Target Environments Matrix

| Parameter | Dev (`dev`) | Stage (`stage`) | Prod (`prod`) |
| :--- | :--- | :--- | :--- |
| **Infrastructure** | VMware Local VM | Cloud VPS | Cloud VPS |
| **Operating System** | Ubuntu 26.04 | Ubuntu 24.04 | Ubuntu 24.04 / 26.04 |
| **Domain Schema** | `dev.supabase.local` / `dev.localhost` | `stage.winvai.ru` | `prod.winvai.ru` |
| **SSL / TLS Mode** | Self-signed X.509 SAN certificate | Let's Encrypt (`nginx-certbot`) | Let's Encrypt (`nginx-certbot`) |
| **Network Routing** | Direct local subnet | Via Jump Host (`192.168.59.134`) | Via Jump Host / Direct |
| **Remote Install Dir**| `/opt/supabase-project` | `/opt/supabase-project` | `/opt/supabase-project` |
| **Analytics/Logs** | Logflare + Vector enabled | Logflare + Vector enabled | Logflare + Vector enabled |
| **Email Relay** | Yandex SMTPS (465) / Dev relay | Google Workspace SMTP (587) | Google Workspace SMTP (587) |

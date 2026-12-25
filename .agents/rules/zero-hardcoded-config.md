---
trigger: always_on
description: "Zero hardcoded operational data (IPs, domains, ports, mirrors, credentials) and constants registry."
---

# Zero Hardcoded Environment Data & Constants

1. **No Hardcoded Literals**: Executable scripts, tests, CI, and configs (except `*.example`) MUST NOT embed real IPs, domains, usernames, secrets, third-party registry mirrors, or naked configurable ports. In docs, use placeholders (`<DEV_DOMAIN>`, `<STAGE_DOMAIN>`, `<PROD_DOMAIN>`, `<DEV_HOST_IP>`, `<DOCKER_REGISTRY_MIRROR>`).
2. **4-Tier Precedence**: `CLI Flags > config/supabase-stack.conf > Environment Variables > lib/constants.sh`.
3. **Target OS**: Strictly Ubuntu Server 24.04 & 26.04 LTS (`SUPPORTED_OS_ID="ubuntu"`, `SUPPORTED_OS_VERSIONS="24.04 26.04"` in [`lib/constants.sh`](../../lib/constants.sh)).
4. **Audit Separation**: Run [`.agents/scripts/audit-secrets.sh`](../scripts/audit-secrets.sh) and `audit-magic-numbers.sh`. Keep custom signatures only in git-ignored `config/.secret_signatures`; scanners must never print matched secret text or exclude themselves.

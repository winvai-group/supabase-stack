---
name: telegram-webhook-deploy
description: >-
  Configure, audit, and troubleshoot Telegram Bot API Webhooks (setWebhook, getWebhookInfo, deleteWebhook), TLS certificates, supported ports (443, 80, 88, 8443), and X-Telegram-Bot-Api-Secret-Token verification. Use when deploying a bot to production or debugging missing updates.
license: Apache-2.0
---
# Telegram Webhook Deployment & Diagnostics

Follow this workflow to configure or troubleshoot Telegram Webhooks according to the official [Telegram Bot API — Getting Updates](https://core.telegram.org/bots/api#getting-updates) and [Bots FAQ — Webhooks](https://core.telegram.org/bots/faq#im-having-problems-with-webhooks).

## Step 1: Pre-Flight URL & Security Audit

Verify all four mandatory webhook constraints before calling `setWebhook`:
1. **HTTPS Protocol**: Must be `https://` with a verifiable TLS certificate chain (`fullchain.pem` including intermediate CA certificates) or a self-signed PEM certificate uploaded via the `certificate` `InputFile` field.
2. **Supported Port**: Telegram only delivers webhooks to ports **`443`, `80`, `88`, or `8443`**.
3. **Secret Token Header**: Generate a high-entropy `secret_token` (`1–256` characters matching `[A-Za-z0-9_-]`) and verify the `X-Telegram-Bot-Api-Secret-Token` HTTP header using constant-time comparison (`crypto.timingSafeEqual`) on every POST request.
4. **Fast Acknowledgement**: Return HTTP `200 OK` within a few seconds (or reply directly with a JSON payload containing `"method"` in the webhook response body) and offload long-running tasks to a background worker.

## Step 2: Inspect Live Webhook State via MCP

Call the `telegram-bot-studio_bot-api` MCP server tool `get_webhook_info` and inspect:
- `pending_update_count`: Growing counts indicate your endpoint is timing out or returning non-2xx responses.
- `last_error_date` & `last_error_message`: Diagnose SSL handshake errors (`unable to get local issuer certificate`) or connection timeouts.
- `ip_address`: Confirm DNS resolves to your active ingress load balancer.
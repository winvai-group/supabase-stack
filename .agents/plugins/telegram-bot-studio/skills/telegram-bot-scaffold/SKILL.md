---
name: telegram-bot-scaffold
description: >-
  Scaffold production-ready Telegram bots in TypeScript/Node.js (grammY), Python (aiogram 3), or Go with Long Polling and Webhook modes, secret token verification, rate limiting, and Docker configuration. Use when the user asks to create, initialize, or architect a new Telegram bot.
license: Apache-2.0
---
# Telegram Bot Production Scaffolding

Follow this workflow to scaffold a production-grade Telegram bot grounded in the official [Telegram Bot API](https://core.telegram.org/bots/api) and [From BotFather to 'Hello World'](https://core.telegram.org/bots/tutorial) documentation.

## Step 1: Gather or Confirm Architecture Parameters

1. **Runtime & Framework**:
   - **TypeScript / Node.js**: `grammY` (recommended for middleware, session storage, auto-retry, and serverless/webhook adapters) or `Telegraf`.
   - **Python 3.11+**: `aiogram 3.x` (async-first with routers, finite state machines, and `aiohttp` webhook server) or `python-telegram-bot v21+`.
   - **Go 1.22+**: `gopkg.in/telebot.v3` or `github.com/go-telegram/bot`.
2. **Update Delivery Mode**:
   - **Long Polling (`getUpdates`)**: Ideal for local development and private VPC workers without public ingress (`timeout=30`, `allowed_updates` explicitly set). Before switching to polling, always call `deleteWebhook`.
   - **Webhooks (`setWebhook`)**: Mandatory for high-concurrency production and serverless environments. Requires HTTPS on ports `443`, `80`, `88`, or `8443` and header verification of `X-Telegram-Bot-Api-Secret-Token`.

## Step 2: Enforce Production Guardrails

- **Token Security**: Load `TELEGRAM_BOT_TOKEN` and `TELEGRAM_WEBHOOK_SECRET` exclusively from environment variables; never commit tokens to version control.
- **Explicit `allowed_updates`**: Pass an explicit array of handled update types (`["message", "callback_query", "inline_query", "pre_checkout_query"]`) to `getUpdates` or `setWebhook`.
- **CallbackQuery Closure**: Every `callback_query` handler MUST invoke `answerCallbackQuery` within 10 seconds so the Telegram client stops displaying the loading spinner.
- **Rate Limits & Flood Control**: Respect Telegram's limits (30 messages/sec globally across chats, 1 message/sec to the same private chat, 20 messages/min to the same group) and honor `parameters.retry_after` on HTTP `429 Too Many Requests`.
- **Graceful Shutdown**: Catch `SIGINT` and `SIGTERM` to stop polling or drain active HTTP webhook requests cleanly.
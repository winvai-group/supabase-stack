# Telegram Bot Studio — Always-On Workspace Guardrails

Whenever creating, modifying, or debugging Telegram Bots or Mini Apps in this workspace, adhere to these official [Telegram Bot API](https://core.telegram.org/bots/api) rules:

- **Never Hardcode Bot Tokens**: Never write raw `@BotFather` tokens (`<bot_id>:<secret>`) into source code, tests, or documentation. Always reference `process.env.TELEGRAM_BOT_TOKEN` or `os.environ["TELEGRAM_BOT_TOKEN"]`.
- **Always Close Callback Queries**: Every `callback_query` handler must call `answerCallbackQuery` so the client button spinner stops spinning.
- **Respect the 64-Byte `callback_data` Limit**: Keep `InlineKeyboardButton.callback_data` between 1 and 64 UTF-8 bytes. Store complex state server-side and pass compact identifiers in `callback_data`.
- **Secure Webhooks with `secret_token`**: Always configure `secret_token` in `setWebhook` (`1–256` characters `[A-Za-z0-9_-]`) and verify the `X-Telegram-Bot-Api-Secret-Token` HTTP header on incoming webhook POST requests.
- **Enforce Rate Limits & Retry-After**: Respect Telegram's delivery limits (1 message/sec per chat, 20 messages/min per group, 30 messages/sec across chats) and honor `parameters.retry_after` on HTTP `429` responses.
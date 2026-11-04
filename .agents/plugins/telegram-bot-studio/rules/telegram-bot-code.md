---
trigger: glob
globs: "**/*bot*.ts, **/*bot*.js, **/*bot*.py, **/*bot*.go, **/*telegram*.ts, **/*telegram*.py, **/webhook*.ts, **/webhook*.py"
description: Coding standards and API safety rules for Telegram Bot and Webhook source files
---
- Explicitly specify `allowed_updates` in `setWebhook` and `getUpdates` so the bot only receives update types it handles (including `"pre_checkout_query"` whenever payments are enabled).
- Escape dynamic user strings (`user.first_name`, `user.username`, `message.text`) before interpolating into `HTML` (`&`, `<`, `>`, `"`) or `MarkdownV2` messages.
- Catch `"Bad Request: message is not modified"` when calling `editMessageText` or `editMessageReplyMarkup` on inline menu navigation.
- Register `SIGINT` and `SIGTERM` signal handlers to stop long polling (`bot.stop()`) or drain the webhook HTTP server cleanly on container shutdown.
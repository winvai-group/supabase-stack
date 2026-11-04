---
name: telegram-ui-keyboards
description: >-
  Design, validate, and implement Telegram InlineKeyboardMarkup, ReplyKeyboardMarkup, CallbackQuery navigation menus, HTML/MarkdownV2 formatting, and Telegram Mini Apps (WebAppInfo + initData HMAC validation). Use when building interactive bot menus, buttons, or Mini Apps.
license: Apache-2.0
---
# Telegram Interactive Keyboards, Formatting & Mini Apps

Follow this workflow when building interactive menus, keyboards, rich text messages, or Telegram Mini Apps grounded in [Telegram Bot Features](https://core.telegram.org/bots/features) and [From BotFather to 'Hello World' — Buttons and Keyboards](https://core.telegram.org/bots/tutorial#buttons-and-keyboards).

## Step 1: Choose the Right Interaction Surface

1. **Inline Keyboards (`InlineKeyboardMarkup`)**:
   - Attached directly beneath a message; buttons do not send chat messages on behalf of the user.
   - Use for multi-step menu navigation (`editMessageText` + `editMessageReplyMarkup`), toggles, pagination, external links (`url`), Mini Apps (`web_app`), and payments (`pay: true`).
   - **Hard Limit**: `callback_data` must be **1 to 64 bytes** in UTF-8. Use compact colon-delimited tokens like `order:view:4821` and store full state in your database.
   - **Mandatory Closure**: Always call `answerCallbackQuery` after receiving a `CallbackQuery` so the loading spinner on the user's button disappears.
2. **Reply Keyboards (`ReplyKeyboardMarkup`)**:
   - Replaces the user's system keyboard with predefined text triggers, `request_contact`, `request_location`, `request_users`, `request_chat`, or `request_poll`.
   - Set `resize_keyboard: true` and `one_time_keyboard: true` for single-step prompts.
3. **Telegram Mini Apps (`WebAppInfo`)**:
   - Launch rich HTML5/JS interfaces via an inline button (`web_app: { url }`), reply keyboard button, or chat menu button (`setChatMenuButton` with `MenuButtonWebApp`).
   - Always verify `window.Telegram.WebApp.initData` on your backend using HMAC-SHA256 keyed with `HMAC_SHA256("WebAppData", TELEGRAM_BOT_TOKEN)`.

## Step 2: Safe HTML & MarkdownV2 Escaping

- Prefer `parse_mode: "HTML"` and escape `&`, `<`, `>`, and `"` in all untrusted user strings (`first_name`, `username`, `text`).
- Validate keyboard structures before deployment using the MCP tool `validate_bot_payload`.
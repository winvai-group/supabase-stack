---
name: telegram-payments-stars
description: >-
  Implement Telegram Payments 2.0 and Telegram Stars (XTR currency) for digital goods, subscriptions, sendInvoice, createInvoiceLink, answerPreCheckoutQuery, SuccessfulPayment verification, and refundStarPayment. Use when adding monetization or payments to a Telegram bot.
license: Apache-2.0
---
# Telegram Payments 2.0 & Telegram Stars (`XTR`)

Follow this workflow to implement compliant digital goods or physical product checkout flows using the official [Telegram Bot API — Payments](https://core.telegram.org/bots/api#payments).

## Step 1: Select Payment Mode (Telegram Stars vs. Fiat Providers)

1. **Digital Goods & Services (`currency: "XTR"` — Telegram Stars)**:
   - Mandatory for digital goods, in-app credits, AI generations, and digital subscriptions inside Telegram.
   - Omit `provider_token` (or pass an empty string `""`) when calling `sendInvoice` or `createInvoiceLink`.
   - `prices` array must contain **exactly one** `LabeledPrice` item representing the integer count of Telegram Stars.
2. **Physical Goods & Services (Fiat Currencies like `USD`, `EUR`)**:
   - Connect a payment provider in `@BotFather` (`/mybots` > Payments) to obtain a `provider_token`.
   - Supports multiple `LabeledPrice` line items, shipping address collection (`need_shipping_address: true`), and `ShippingQuery` (`answerShippingQuery`).

## Step 2: Implement the 3-Stage Payment Lifecycle

1. **Stage 1 — Issue Invoice (`sendInvoice` or `createInvoiceLink`)**:
   - Provide a unique `payload` string (`1–128` bytes) linking the invoice to an internal order record in your database.
2. **Stage 2 — Pre-Checkout Confirmation (`pre_checkout_query`)**:
   - Ensure `pre_checkout_query` is included in your `allowed_updates` list.
   - When Telegram sends `pre_checkout_query`, verify inventory and order validity and call `answerPreCheckoutQuery` **within 10 seconds** (`ok: true` or `ok: false` with a human-readable `error_message`).
3. **Stage 3 — Fulfillment & Refunds (`message.successful_payment`)**:
   - Persist `telegram_payment_charge_id` and `provider_payment_charge_id` before granting access or credits.
   - For Telegram Stars refunds, call `refundStarPayment` with `user_id` and `telegram_payment_charge_id`.
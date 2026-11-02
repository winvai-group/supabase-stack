#!/usr/bin/env python3
"""
services/supabase-tg-bot.py - Multi-Host Interactive Telegram Bot for Supabase Stack
Target: Ubuntu 22.04 - 26.04 LTS (POSIX.1-2024 / Python 3.10+)
Library: python-telegram-bot (v21+)
Security: Strict Owner-Only Access (TELEGRAM_OWNER_ID), drops unauthorized messages.
"""

import logging
import os
import sys

# Ensure services directory is in sys.path
script_dir = os.path.dirname(os.path.abspath(__file__))
if script_dir not in sys.path:
    sys.path.insert(0, script_dir)

from telegram import BotCommand
from telegram.error import InvalidToken
from telegram.ext import (
    Application,
    ApplicationBuilder,
    CallbackQueryHandler,
    CommandHandler,
    MessageHandler,
    filters,
)

from tg_bot.config import BOT_TOKEN, OWNER_ID
from tg_bot.containers import cmd_containers
from tg_bot.fail2ban import cmd_fail2ban
from tg_bot.logs import cmd_logs
from tg_bot.router import callback_router, cmd_start_or_help, unauthorized_message_handler
from tg_bot.status import cmd_status

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[logging.StreamHandler(sys.stdout)],
)
logger = logging.getLogger("supabase-tg-bot")

# Suppress noisy HTTP client logs
logging.getLogger("httpx").setLevel(logging.WARNING)
logging.getLogger("httpcore").setLevel(logging.WARNING)


async def post_init(application: Application) -> None:
    """Register commands directory with Telegram API."""
    try:
        commands = [
            BotCommand("status", "🖥️ Multi-host cluster health"),
            BotCommand("containers", "🐳 Supabase Docker services"),
            BotCommand("fail2ban", "⛔ Intrusion defense status"),
            BotCommand("logs", "📋 Security events log"),
            BotCommand("help", "ℹ️ Display command directory"),
        ]
        await application.bot.set_my_commands(commands)
    except Exception as e:
        logger.debug("Failed setting bot commands: %s", e)
    logger.info("Bot application initialized for Owner ID: %d", OWNER_ID)


def main() -> None:
    if not BOT_TOKEN:
        logger.error("TELEGRAM_BOT_TOKEN environment variable is missing. Daemon exiting.")
        sys.exit(1)

    if not OWNER_ID:
        logger.error("TELEGRAM_OWNER_ID environment variable is missing or invalid. Daemon exiting.")
        sys.exit(1)

    masked_token = BOT_TOKEN[:6] + "..." + BOT_TOKEN[-4:] if len(BOT_TOKEN) > 10 else "******"
    logger.info("Starting supabase-tg-bot (Token: %s, Owner ID: %d)...", masked_token, OWNER_ID)

    app = (
        ApplicationBuilder()
        .token(BOT_TOKEN)
        .post_init(post_init)
        .build()
    )

    owner_filter = filters.User(user_id=OWNER_ID)

    app.add_handler(CommandHandler(["start", "help"], cmd_start_or_help, filters=owner_filter))
    app.add_handler(CommandHandler("status", cmd_status, filters=owner_filter))
    app.add_handler(CommandHandler("containers", cmd_containers, filters=owner_filter))
    app.add_handler(CommandHandler("fail2ban", cmd_fail2ban, filters=owner_filter))
    app.add_handler(CommandHandler("logs", cmd_logs, filters=owner_filter))

    app.add_handler(CallbackQueryHandler(callback_router))
    app.add_handler(MessageHandler(filters.ALL & ~owner_filter, unauthorized_message_handler))

    try:
        app.run_polling(drop_pending_updates=True)
    except InvalidToken:
        logger.critical("Fatal: Provided TELEGRAM_BOT_TOKEN rejected by Telegram API.")
        sys.exit(2)


if __name__ == "__main__":
    main()

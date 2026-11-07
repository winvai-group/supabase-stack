#!/usr/bin/env python3
"""
services/supabase-tg-bot.py - Multi-Host Interactive Telegram Bot for Supabase Stack
Target: Linux (POSIX.1-2024 / Python 3.10+)
Library: python-telegram-bot (v21+)
Security: Strict Owner-Only Access (TELEGRAM_OWNER_ID), drops unauthorized messages.
Architecture: Non-blocking asynchronous event loop with parallel background cache worker.
"""

import asyncio
import logging
import os
import sys

# Ensure services directory is in sys.path
script_dir = os.path.dirname(os.path.abspath(__file__))
if script_dir not in sys.path:
    sys.path.insert(0, script_dir)

from telegram import BotCommand
from telegram.error import InvalidToken
from telegram.request import HTTPXRequest
from telegram.ext import (
    Application,
    ApplicationBuilder,
    CallbackQueryHandler,
    CommandHandler,
    ContextTypes,
    MessageHandler,
    filters,
)

from tg_bot.cache import telemetry_background_worker
from tg_bot.config import BOT_TOKEN, OWNER_ID
from tg_bot.containers import cmd_containers
from tg_bot.fail2ban import cmd_fail2ban
from tg_bot.logs import cmd_logs
from tg_bot.reboot import cmd_reboot, cmd_restart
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
    """Register commands directory with Telegram API and launch background poller."""
    try:
        commands = [
            BotCommand("status", "🖥️ Multi-host cluster health"),
            BotCommand("containers", "🐳 Supabase Docker services"),
            BotCommand("restart", "🔄 Restart Supabase stack"),
            BotCommand("reboot", "🔌 Safe reboot host OS"),
            BotCommand("fail2ban", "⛔ Intrusion defense status"),
            BotCommand("logs", "📋 Security events log"),
            BotCommand("help", "ℹ️ Display command directory"),
        ]
        await application.bot.set_my_commands(commands)
    except Exception as e:
        logger.debug("Failed setting bot commands: %s", e)

    # Launch non-blocking telemetry background cache worker
    asyncio.create_task(telemetry_background_worker(interval_sec=30))
    logger.info("Bot application initialized for Owner ID: %d", OWNER_ID)


async def global_error_handler(update: object, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Log network glitches and transient Telegram errors without crashing daemon."""
    err = context.error
    if err:
        logger.warning("Telegram network or request event: %s (%s)", type(err).__name__, err)


def main() -> None:
    if not BOT_TOKEN:
        logger.error("TELEGRAM_BOT_TOKEN environment variable is missing. Daemon exiting.")
        sys.exit(1)

    if not OWNER_ID:
        logger.error("TELEGRAM_OWNER_ID environment variable is missing or invalid. Daemon exiting.")
        sys.exit(1)

    masked_token = BOT_TOKEN[:6] + "..." + BOT_TOKEN[-4:] if len(BOT_TOKEN) > 10 else "******"
    logger.info("Starting supabase-tg-bot (Token: %s, Owner ID: %d)...", masked_token, OWNER_ID)

    request = HTTPXRequest(
        connection_pool_size=8,
        connect_timeout=20.0,
        read_timeout=20.0,
        write_timeout=20.0,
        pool_timeout=10.0,
    )
    app = (
        ApplicationBuilder()
        .token(BOT_TOKEN)
        .request(request)
        .post_init(post_init)
        .build()
    )

    owner_filter = filters.User(user_id=OWNER_ID)

    app.add_handler(CommandHandler(["start", "help"], cmd_start_or_help, filters=owner_filter))
    app.add_handler(CommandHandler("status", cmd_status, filters=owner_filter))
    app.add_handler(CommandHandler("containers", cmd_containers, filters=owner_filter))
    app.add_handler(CommandHandler("restart", cmd_restart, filters=owner_filter))
    app.add_handler(CommandHandler("reboot", cmd_reboot, filters=owner_filter))
    app.add_handler(CommandHandler("fail2ban", cmd_fail2ban, filters=owner_filter))
    app.add_handler(CommandHandler("logs", cmd_logs, filters=owner_filter))

    app.add_handler(CallbackQueryHandler(callback_router))
    app.add_handler(MessageHandler(filters.ALL & ~owner_filter, unauthorized_message_handler))
    app.add_error_handler(global_error_handler)

    try:
        app.run_polling(drop_pending_updates=True, allowed_updates=["message", "callback_query"])
    except InvalidToken:
        logger.critical("Fatal: Provided TELEGRAM_BOT_TOKEN rejected by Telegram API.")
        sys.exit(2)


if __name__ == "__main__":
    main()

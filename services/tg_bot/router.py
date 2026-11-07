"""
services/tg_bot/router.py - Command & Callback Routing with Strict Owner-Only Access
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import OWNER_ID
from tg_bot.containers import cmd_containers, handle_containers_callback
from tg_bot.fail2ban import cmd_fail2ban, handle_fail2ban_callback
from tg_bot.logs import cmd_logs, handle_logs_callback
from tg_bot.reboot import (
    cmd_reboot,
    cmd_restart,
    handle_reboot_confirm_callback,
    handle_reboot_execute_callback,
    handle_restart_confirm_callback,
    handle_restart_execute_callback,
)
from tg_bot.status import cmd_status, format_multi_host_dashboard, handle_env_switch_callback, handle_status_callback
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_reply

logger = logging.getLogger("supabase-tg-bot")


async def cmd_start_or_help(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handle /start and /help commands."""
    welcome = (
        f"🤖 *Supabase Stack Multi-Host Bot*\n"
        f"{DIVIDER}\n"
        f"🔒 *Access:* `Owner ID: {OWNER_ID}`\n"
        f"🛡️ *Security Profile:* `standalone (3 perimeter ports)`\n"
        f"📊 *Metrics Engine:* `VictoriaMetrics`\n"
        f"{DIVIDER}\n"
        f"*Commands Directory:*\n"
        f"• `/status`     — 🖥️ Cluster health overview\n"
        f"• `/containers` — 🐳 Supabase Docker services\n"
        f"• `/restart`    — 🔄 Restart Supabase stack\n"
        f"• `/reboot`     — 🔌 Safe reboot host OS\n"
        f"• `/fail2ban`   — ⛔ Intrusion defense status\n"
        f"• `/logs`       — 📋 SSH security events\n"
        f"• `/help`       — ℹ️ Display this directory\n"
        f"{DIVIDER}\n"
        f"👇 _Select an environment below:_"
    )
    await safe_reply(update, welcome, get_main_keyboard("dev"))


async def callback_router(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Authenticate and dispatch callback queries."""
    query = update.callback_query
    if not query:
        return

    user = update.effective_user
    if not user or user.id != OWNER_ID:
        user_info = f"id={user.id}" if user else "unknown"
        logger.warning("[SECURITY] Blocked unauthorized callback query from %s", user_info)
        await query.answer("Access denied.", show_alert=False)
        return

    try:
        await query.answer()
    except Exception as e:
        logger.debug("Non-fatal callback query.answer exception: %s", e)
    data = query.data or ""

    if data.startswith("env_"):
        env = data.split("_")[1]
        await handle_env_switch_callback(query, env)
    elif data.startswith("status_"):
        env = data.split("_")[1]
        await handle_status_callback(query, env)
    elif data.startswith("containers_"):
        env = data.split("_")[1]
        await handle_containers_callback(query, env)
    elif data.startswith("fail2ban_"):
        env = data.split("_")[1]
        await handle_fail2ban_callback(query, env)
    elif data.startswith("logs_"):
        env = data.split("_")[1]
        await handle_logs_callback(query, env)
    elif data.startswith("reboot_confirm_"):
        env = data.split("_")[2]
        await handle_reboot_confirm_callback(query, env)
    elif data.startswith("reboot_exec_"):
        env = data.split("_")[2]
        await handle_reboot_execute_callback(query, env)
    elif data.startswith("restart_confirm_"):
        env = data.split("_")[2]
        await handle_restart_confirm_callback(query, env)
    elif data.startswith("restart_exec_"):
        env = data.split("_")[2]
        await handle_restart_execute_callback(query, env)


async def unauthorized_message_handler(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Drop unauthorized messages without leaking information."""
    user = update.effective_user
    user_info = f"id={user.id}" if user else "unknown"
    logger.warning("[SECURITY] Dropped unauthorized message from %s", user_info)

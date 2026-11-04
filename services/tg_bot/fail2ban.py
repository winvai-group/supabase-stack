"""
services/tg_bot/fail2ban.py - Fail2ban Intrusion Defense Status
Target: Linux (POSIX.1-2024 / Python 3.10+)
Rule: Fully asynchronous non-blocking; handles partial host availability.
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.cache import get_or_fetch_telemetry
from tg_bot.config import (
    DEFAULT_FAIL2BAN_BANTIME,
    DEFAULT_FAIL2BAN_MAXRETRY,
    ENVIRONMENTS,
    is_rate_limited,
)
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


async def format_fail2ban_status(env: str) -> str:
    """Format fail2ban status report asynchronously."""
    info = ENVIRONMENTS.get(env, {})
    domain = info.get("domain", env)

    data = await get_or_fetch_telemetry(env)
    if not data.get("online"):
        reason = data.get("reason", "Host unreachable")
        return (
            f"⛔ *Fail2ban Intrusion Defense: [{env.upper()}]*\n"
            f"{DIVIDER}\n"
            f"❌ *Host Unreachable:* `{domain}`\n"
            f"⚠️ *Diagnostic:* `{reason}`\n"
            f"{DIVIDER}\n"
            f"ℹ️ _Cannot inspect Fail2ban while host is offline._"
        )

    banned_count = data.get("banned", 0)
    return (
        f"⛔ *Fail2ban Intrusion Defense: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"🛡️ *Status:* `Active & Enforcing`\n"
        f"🔌 *Jail:* `sshd`\n"
        f"🚫 *Currently Banned IPs:* `{banned_count}`\n"
        f"{DIVIDER}\n"
        f"🔒 _Filtering (maxretry={DEFAULT_FAIL2BAN_MAXRETRY}, bantime={DEFAULT_FAIL2BAN_BANTIME}s)_"
    )


async def cmd_fail2ban(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    if is_rate_limited():
        return
    text = await format_fail2ban_status("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_fail2ban_callback(query, env: str) -> None:
    text = await format_fail2ban_status(env)
    await safe_edit(query, text, get_main_keyboard(env))

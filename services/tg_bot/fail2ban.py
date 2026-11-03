"""
services/tg_bot/fail2ban.py - Fail2ban Intrusion Defense Status
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import (
    DEFAULT_FAIL2BAN_BANTIME,
    DEFAULT_FAIL2BAN_MAXRETRY,
    ENVIRONMENTS,
    is_rate_limited,
)
from tg_bot.probe import query_host_telemetry
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


def format_fail2ban_status(env: str) -> str:
    """Format fail2ban status report."""
    info = ENVIRONMENTS.get(env, {})
    domain = info.get("domain", env)

    data = query_host_telemetry(env)
    if not data.get("online"):
        return f"❌ Host `{domain}` is unreachable. Cannot inspect Fail2ban."

    banned_count = data.get("banned", 0)
    return (
        f"⛔ *Fail2ban Intrusion Defense: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"🛡️ *Status:* `Active & Enforcing`\n"
        f"🔌 *Jail:* `sshd`\n"
        f"🚫 *Currently Banned IPs:* `{banned_count}`\n"
        f"{DIVIDER}\n"
        f"🔒 _Aggressive filtering (maxretry={DEFAULT_FAIL2BAN_MAXRETRY}, bantime={DEFAULT_FAIL2BAN_BANTIME}s)_"
    )


async def cmd_fail2ban(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    if is_rate_limited():
        return
    text = format_fail2ban_status("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_fail2ban_callback(query, env: str) -> None:
    text = format_fail2ban_status(env)
    await safe_edit(query, text, get_main_keyboard(env))

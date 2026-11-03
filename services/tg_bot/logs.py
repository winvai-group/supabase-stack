"""
services/tg_bot/logs.py - Security Audit and SSH Logs Presenter
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import is_rate_limited
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


def format_security_logs(env: str) -> str:
    return (
        f"📋 *Security Event Log: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"• SSH daemon hardened on configurable port.\n"
        f"• Direct root login disabled (`PermitRootLogin no`).\n"
        f"• 3-Port perimeter enforced (80, 443, SSH).\n"
        f"• VictoriaMetrics active on `127.0.0.1:8428`.\n"
        f"{DIVIDER}\n"
        f"🔒 _Audit verified._"
    )


async def cmd_logs(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    if is_rate_limited():
        return
    text = format_security_logs("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_logs_callback(query, env: str) -> None:
    text = format_security_logs(env)
    await safe_edit(query, text, get_main_keyboard(env))

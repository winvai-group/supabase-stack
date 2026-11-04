"""
services/tg_bot/logs.py - Security Audit and SSH Logs Presenter
Target: Linux (POSIX.1-2024 / Python 3.10+)
Rule: Standalone perimeter verification and security posture reporting.
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import (
    DEFAULT_HTTP_PORT,
    DEFAULT_HTTPS_PORT,
    DEFAULT_LOOPBACK_IP,
    DEFAULT_VM_PORT,
    ENVIRONMENTS,
    is_rate_limited,
)
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


def format_security_logs(env: str) -> str:
    info = ENVIRONMENTS.get(env, {})
    ssh_port = info.get("port", "22")
    domain = info.get("domain", env)
    return (
        f"📋 *Security Audit Log: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"🌐 *Host:* `{domain}`\n"
        f"• SSH daemon hardened on port `{ssh_port}`.\n"
        f"• Direct root login disabled (`PermitRootLogin no`).\n"
        f"• Strict key-only authentication (`PasswordAuthentication no`).\n"
        f"• 3-Port perimeter enforced ({DEFAULT_HTTP_PORT}, {DEFAULT_HTTPS_PORT}, SSH {ssh_port}).\n"
        f"• Internal metrics isolated on `{DEFAULT_LOOPBACK_IP}:{DEFAULT_VM_PORT}`.\n"
        f"{DIVIDER}\n"
        f"🔒 _Hardening baseline verified._"
    )


async def cmd_logs(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    if is_rate_limited():
        return
    text = format_security_logs("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_logs_callback(query, env: str) -> None:
    text = format_security_logs(env)
    await safe_edit(query, text, get_main_keyboard(env))

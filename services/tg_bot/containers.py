"""
services/tg_bot/containers.py - Supabase Container Health Inspector
Target: Linux (POSIX.1-2024 / Python 3.10+)
Rule: Fully asynchronous non-blocking; handles partial host availability.
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.cache import get_or_fetch_telemetry
from tg_bot.config import ENVIRONMENTS, is_rate_limited
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


async def format_containers_status(env: str) -> str:
    """Format container status cards for the given environment asynchronously."""
    info = ENVIRONMENTS.get(env, {})
    domain = info.get("domain", env)

    data = await get_or_fetch_telemetry(env)
    if not data.get("online"):
        reason = data.get("reason", "Host unreachable")
        return (
            f"🐳 *Supabase Containers: [{env.upper()}]*\n"
            f"{DIVIDER}\n"
            f"❌ *Host Unreachable:* `{domain}`\n"
            f"⚠️ *Diagnostic:* `{reason}`\n"
            f"{DIVIDER}\n"
            f"ℹ️ _Cannot inspect containers while host is offline._\n"
            f"Tap [🔄 Refresh Status] once host comes online."
        )

    c_list = data.get("containers", [])
    if not c_list:
        return (
            f"🐳 *Supabase Containers: [{env.upper()}]*\n"
            f"{DIVIDER}\n"
            f"ℹ️ _No active Supabase containers found._\n"
            f"Run `bin/supabase-stack -e {env} setup` to deploy.\n"
            f"{DIVIDER}"
        )

    cards = []
    for c in sorted(c_list, key=lambda x: x["name"]):
        icon = "🟢" if c.get("up") else "🔴"
        cards.append(f"{icon} `{c['name']}`: _{c.get('status', 'Unknown')}_")

    card_str = "\n".join(cards)
    return (
        f"🐳 *Supabase Containers: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"{card_str}\n"
        f"{DIVIDER}\n"
        f"🛡️ _Isolated via DOCKER-USER chain._"
    )


async def cmd_containers(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handle /containers command."""
    if is_rate_limited():
        return
    text = await format_containers_status("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_containers_callback(query, env: str) -> None:
    """Handle containers button callback."""
    text = await format_containers_status(env)
    await safe_edit(query, text, get_main_keyboard(env))

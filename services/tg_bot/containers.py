"""
services/tg_bot/containers.py - Supabase Container Health Inspector
"""

import logging
from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import ENVIRONMENTS, is_rate_limited
from tg_bot.probe import query_host_telemetry
from tg_bot.utils import DIVIDER, get_main_keyboard, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


def format_containers_status(env: str) -> str:
    """Format container status cards for the given environment."""
    info = ENVIRONMENTS.get(env, {})
    domain = info.get("domain", env)

    data = query_host_telemetry(env)
    if not data.get("online"):
        return f"❌ Host `{domain}` is unreachable. Cannot inspect containers."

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
    text = format_containers_status("dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_containers_callback(query, env: str) -> None:
    """Handle containers button callback."""
    text = format_containers_status(env)
    await safe_edit(query, text, get_main_keyboard(env))

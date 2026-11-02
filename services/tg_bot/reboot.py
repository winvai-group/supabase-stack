"""
services/tg_bot/reboot.py - Safe Host Reboot Handler
"""

import logging
from tg_bot.utils import DIVIDER, get_main_keyboard, get_reboot_confirm_keyboard, safe_edit

logger = logging.getLogger("supabase-tg-bot")


async def handle_reboot_confirm_callback(query, env: str) -> None:
    """Prompt owner for explicit reboot confirmation."""
    text = (
        f"🔌 *Host Reboot Confirmation: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Are you sure you want to reboot `{env.upper()}`?\n"
        f"Running containers and active connections will be terminated.\n"
        f"{DIVIDER}"
    )
    await safe_edit(query, text, get_reboot_confirm_keyboard(env))


async def handle_reboot_execute_callback(query, env: str) -> None:
    """Execute host reboot."""
    text = (
        f"🔌 *Reboot Initiated: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"Server is restarting now. Watchdog will report when online.\n"
        f"{DIVIDER}"
    )
    await safe_edit(query, text, get_main_keyboard(env))

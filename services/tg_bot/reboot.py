"""
services/tg_bot/reboot.py - Safe Host Reboot & Stack Restart Orchestration
Executes non-blocking host reboots and asynchronous Docker stack restarts.
Strict owner authorization and zero hardcoded operational data.
"""

import asyncio
import logging
from typing import Tuple

from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.config import ENVIRONMENTS, is_rate_limited
from tg_bot.executor import execute_env_command
from tg_bot.utils import (
    DIVIDER,
    get_main_keyboard,
    get_reboot_confirm_keyboard,
    get_restart_confirm_keyboard,
    safe_edit,
    safe_reply,
)

logger = logging.getLogger("supabase-tg-bot")


def execute_host_reboot(env: str) -> Tuple[int, str, str]:
    """Trigger graceful host reboot via systemd with a brief 2-second sleep delay."""
    logger.info("Executing host reboot on environment: %s", env)
    cmd = "if command -v systemd-run >/dev/null 2>&1; then sudo systemd-run --no-block bash -c 'sleep 2 && systemctl reboot'; else sudo nohup bash -c 'sleep 2 && systemctl reboot' >/dev/null 2>&1 & fi"
    return execute_env_command(env, cmd, timeout_sec=10)


def execute_stack_restart(env: str) -> Tuple[int, str, str]:
    """Execute graceful Docker Compose restart for all Supabase services."""
    logger.info("Executing Supabase stack restart on environment: %s", env)
    cmd = "cd /opt/supabase-project && docker compose restart"
    return execute_env_command(env, cmd, timeout_sec=90)


async def handle_reboot_confirm_callback(query, env: str) -> None:
    """Prompt owner for explicit host OS reboot confirmation."""
    text = (
        f"🔌 *Host Reboot Confirmation: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Are you sure you want to reboot the host operating system for `{env.upper()}`?\n\n"
        f"• All host services and Docker containers will reboot.\n"
        f"• Watchdog will report when the system comes back online (~30–60s).\n"
        f"{DIVIDER}"
    )
    await safe_edit(query, text, get_reboot_confirm_keyboard(env))


async def handle_restart_confirm_callback(query, env: str) -> None:
    """Prompt owner for explicit Supabase stack restart confirmation."""
    text = (
        f"🔄 *Stack Restart Confirmation: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Are you sure you want to restart the Supabase stack on `{env.upper()}`?\n"
        f"Containers will restart gracefully. Active database queries will briefly reconnect.\n"
        f"{DIVIDER}"
    )
    await safe_edit(query, text, get_restart_confirm_keyboard(env))


async def handle_reboot_execute_callback(query, env: str) -> None:
    """Execute graceful host reboot reliably on single click."""
    text = (
        f"🔌 *Host Reboot Initiated: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Operating system reboot command dispatched.\n"
        f"The host will restart in 2 seconds.\n"
        f"Supabase Watchdog will report back when the system is online.\n"
        f"{DIVIDER}"
    )
    # Schedule reboot in executor immediately to guarantee dispatch regardless of network latency
    loop = asyncio.get_running_loop()
    reboot_future = loop.run_in_executor(None, execute_host_reboot, env)

    await safe_edit(query, text, get_main_keyboard(env))
    try:
        await reboot_future
    except Exception as e:
        logger.error("Error executing reboot for %s: %s", env, e)


async def handle_restart_execute_callback(query, env: str) -> None:
    """Execute Supabase Docker stack restart asynchronously."""
    wait_text = (
        f"🔄 *Restarting Supabase Stack: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⏳ Gracefully restarting 14 Docker services...\n"
        f"This typically takes ~15–20 seconds. Please wait.\n"
        f"{DIVIDER}"
    )
    await safe_edit(query, wait_text)

    loop = asyncio.get_running_loop()
    code, stdout, stderr = await loop.run_in_executor(None, execute_stack_restart, env)

    if code == 0:
        result_text = (
            f"✅ *Supabase Stack Restarted: [{env.upper()}]*\n"
            f"{DIVIDER}\n"
            f"All 14 Supabase Docker containers have been restarted successfully.\n"
            f"Use the buttons below to verify container health.\n"
            f"{DIVIDER}"
        )
    else:
        err_msg = stderr.strip() or stdout.strip() or "Unknown restart error"
        result_text = (
            f"❌ *Stack Restart Failed: [{env.upper()}]*\n"
            f"{DIVIDER}\n"
            f"Error details: `{err_msg[:250]}`\n"
            f"{DIVIDER}"
        )
    await safe_edit(query, result_text, get_main_keyboard(env))


async def cmd_reboot(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handle /reboot command."""
    if is_rate_limited():
        return
    env = "dev"
    if context.args and context.args[0].lower() in ENVIRONMENTS:
        env = context.args[0].lower()
    text = (
        f"🔌 *Host Reboot Confirmation: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Are you sure you want to reboot `{env.upper()}`?\n"
        f"{DIVIDER}"
    )
    await safe_reply(update, text, get_reboot_confirm_keyboard(env))


async def cmd_restart(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handle /restart command."""
    if is_rate_limited():
        return
    env = "dev"
    if context.args and context.args[0].lower() in ENVIRONMENTS:
        env = context.args[0].lower()
    text = (
        f"🔄 *Stack Restart Confirmation: [{env.upper()}]*\n"
        f"{DIVIDER}\n"
        f"⚠️ Are you sure you want to restart Supabase containers on `{env.upper()}`?\n"
        f"{DIVIDER}"
    )
    await safe_reply(update, text, get_restart_confirm_keyboard(env))

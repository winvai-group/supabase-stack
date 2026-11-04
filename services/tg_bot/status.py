"""
services/tg_bot/status.py - Status Dashboard & Telemetry Presenter
Target: Linux (POSIX.1-2024 / Python 3.10+)
Rule: Fully asynchronous non-blocking; handles dynamic partial node availability.
"""

from datetime import datetime
import logging
from typing import Any, Dict

from telegram import Update
from telegram.ext import ContextTypes

from tg_bot.cache import get_cluster_snapshot, get_or_fetch_telemetry
from tg_bot.config import (
    DEFAULT_HTTP_PORT,
    DEFAULT_HTTPS_PORT,
    DEFAULT_PORT,
    ENVIRONMENTS,
    OWNER_ID,
    is_rate_limited,
)
from tg_bot.utils import DIVIDER, get_main_keyboard, make_progress_bar, safe_edit, safe_reply

logger = logging.getLogger("supabase-tg-bot")


def format_host_summary(env: str, entry: Dict[str, Any]) -> str:
    """Format single host summary line from cache entry."""
    info = ENVIRONMENTS.get(env, {})
    host = info.get("host", "")
    domain = info.get("domain", host)
    if not host:
        return f"• *{env.upper()}:* ⚪ _Not configured_"

    online = entry.get("online", False)
    data = entry.get("data", {})
    last_seen = entry.get("last_seen", "Unknown")

    if not online:
        reason = entry.get("reason") or data.get("reason") or "Unreachable"
        return f"• *{env.upper()}* (`{domain}`): 🔴 _Offline / Unreachable_\n  └ Reason: `{reason}` (Last seen: `{last_seen}`)"

    cpu = data.get("cpu", 0.0)
    ram = data.get("ram_pct", 0.0)
    c_list = data.get("containers", [])
    c_up = sum(1 for c in c_list if c.get("up"))
    c_tot = len(c_list)
    c_info = f"{c_up}/{c_tot} UP" if c_tot > 0 else "0 containers"

    status_icon = "🟢" if c_tot > 0 and c_up == c_tot else "🟡"
    status_label = "Online" if status_icon == "🟢" else "Degraded"

    return f"• *{env.upper()}* (`{domain}`): {status_icon} _{status_label}_\n  └ CPU: `{cpu}%` | RAM: `{ram}%` | Docker: `{c_info}`"


async def format_multi_host_dashboard(active_env: str = "dev", force_refresh: bool = False) -> str:
    """Format overall multi-host cluster status dashboard asynchronously."""
    now_str = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    snapshot = await get_cluster_snapshot(force_refresh=force_refresh)

    lines = []
    for env in ["dev", "stage", "prod"]:
        entry = snapshot.get(env, {})
        lines.append(format_host_summary(env, entry))

    env_overview = "\n".join(lines)

    return (
        f"🖥️ *Supabase Stack Multi-Host Cluster*\n"
        f"{DIVIDER}\n"
        f"🕒 *Time:* `{now_str}` UTC\n"
        f"🔒 *Access:* `Owner ID {OWNER_ID}`\n"
        f"{DIVIDER}\n"
        f"*Environment Overview:*\n"
        f"{env_overview}\n"
        f"{DIVIDER}\n"
        f"👉 _Select an environment above for granular control._"
    )


async def format_single_host_detail(env: str, force_refresh: bool = False) -> str:
    """Format granular metrics for a specific environment asynchronously."""
    info = ENVIRONMENTS.get(env, {})
    host = info.get("host", "")
    domain = info.get("domain", host)
    port = info.get("port", DEFAULT_PORT)

    if not host:
        return f"⚠️ *Environment {env.upper()} is not configured.*"

    data = await get_or_fetch_telemetry(env, force_refresh=force_refresh)
    if not data.get("online"):
        reason = data.get("reason", "Host unreachable")
        return (
            f"🖥️ *Host Telemetry:* `[{env.upper()}]`\n"
            f"{DIVIDER}\n"
            f"❌ *Status:* `Offline / Unreachable`\n"
            f"🌐 *Domain:* `{domain}`\n"
            f"🔌 *Target Port:* `{port}`\n"
            f"⚠️ *Diagnostic:* `{reason}`\n"
            f"{DIVIDER}\n"
            f"💡 _Recommendations:_\n"
            f"• Check VPS power state in cloud control panel.\n"
            f"• Verify SSH service status on port `{port}`.\n"
            f"• Tap [🔄 Refresh Status] to retry connection."
        )

    cpu_val = data.get("cpu", 0.0)
    ram_pct = data.get("ram_pct", 0.0)
    ram_used = data.get("ram_used", 0.0)
    ram_total = data.get("ram_total", 0.0)
    disk_pct = data.get("disk_pct", 0.0)
    disk_used = data.get("disk_used", 0.0)
    disk_total = data.get("disk_total", 0.0)
    uptime_str = data.get("uptime", "unknown")
    reboot_icon = "⚠️ Reboot required" if data.get("reboot") else "🟢 Normal"
    banned = data.get("banned", 0)

    cpu_bar = make_progress_bar(cpu_val, length=8)
    ram_bar = make_progress_bar(ram_pct, length=8)
    disk_bar = make_progress_bar(disk_pct, length=8)

    return (
        f"🖥️ *Host Telemetry:* `[{env.upper()}]`\n"
        f"{DIVIDER}\n"
        f"🌐 *Domain:* `{domain}`\n"
        f"⏱️ *Uptime:* `{uptime_str}`\n"
        f"🔄 *Kernel:* {reboot_icon}\n"
        f"⛔ *Banned IPs:* `{banned}`\n\n"
        f"*Resource Utilization:*\n"
        f"🔥 *CPU:*  `{cpu_bar}` `{cpu_val}%`\n"
        f"📊 *RAM:*  `{ram_bar}` `{ram_pct}%` (`{ram_used}G / {ram_total}G`)\n"
        f"💾 *Disk:* `{disk_bar}` `{disk_pct}%` (`{disk_used}G / {disk_total}G`)\n"
        f"{DIVIDER}\n"
        f"🛡️ _Hardened Perimeter: 3 Ports ({DEFAULT_HTTP_PORT}, {DEFAULT_HTTPS_PORT}, {port})_"
    )


async def cmd_status(update: Update, context: ContextTypes.DEFAULT_TYPE) -> None:
    """Handle /status command."""
    if is_rate_limited():
        return
    text = await format_multi_host_dashboard(active_env="dev")
    await safe_reply(update, text, get_main_keyboard("dev"))


async def handle_status_callback(query, env: str) -> None:
    """Handle status refresh callback (force refresh)."""
    text = await format_single_host_detail(env, force_refresh=True)
    await safe_edit(query, text, get_main_keyboard(env))


async def handle_env_switch_callback(query, env: str) -> None:
    """Switch active environment view."""
    text = await format_single_host_detail(env, force_refresh=False)
    await safe_edit(query, text, get_main_keyboard(env))

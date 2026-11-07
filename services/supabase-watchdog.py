#!/usr/bin/env python3
"""
services/supabase-watchdog.py - Autonomous Host Watchdog & Alert Dispatcher
Runs as a lightweight systemd service on each server of Supabase Stack.
Zero third-party pip dependencies (uses Python standard library: urllib, json, subprocess).
Alerts TELEGRAM_OWNER_ID via HTTPS POST whenever critical thresholds are breached.
Provides granular root-cause diagnostics (top processes) for CPU and RAM spikes.
"""

import json
import logging
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    handlers=[logging.StreamHandler(sys.stdout)],
)
logger = logging.getLogger("supabase-watchdog")

# Load environment configuration
BOT_TOKEN = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
OWNER_ID = os.environ.get("TELEGRAM_OWNER_ID", "").strip()
TELEGRAM_API_URL = os.environ.get("TELEGRAM_API_URL", "https://api.telegram.org").rstrip("/")
ENV_NAME = os.environ.get("ENVIRONMENT_NAME", "unknown").upper()
SERVER_NAME = os.environ.get("SERVER_NAME", os.uname().nodename).strip()
CPU_THRESHOLD = float(os.environ.get("ALERT_CPU_THRESHOLD", "90.0"))
RAM_THRESHOLD = float(os.environ.get("ALERT_RAM_THRESHOLD", "90.0"))
DISK_THRESHOLD = float(os.environ.get("ALERT_DISK_THRESHOLD", "85.0"))
CHECK_INTERVAL = int(os.environ.get("ALERT_CHECK_INTERVAL", "30"))
COOLDOWN_SEC = int(os.environ.get("ALERT_COOLDOWN_SEC", "900"))
TELEGRAM_PROXY_URL = os.environ.get("TELEGRAM_PROXY_URL", "").strip()
DEV_HOST = os.environ.get("DEV_HOST", "").strip()
DEV_PROXY_PORT = os.environ.get("DEV_PROXY_PORT", "8080").strip()

DEFAULT_HTTP_TIMEOUT_SEC = 10
HTTP_STATUS_OK = 200

LAST_ALERT_TIMES = {"cpu": 0.0, "ram": 0.0, "disk": 0.0, "container": 0.0, "f2b": 0.0}
KNOWN_BANNED_IPS = set()


def resolve_telegram_proxy():
    """Resolve Telegram proxy: explicit TELEGRAM_PROXY_URL or fallback via DEV."""
    if TELEGRAM_PROXY_URL:
        return TELEGRAM_PROXY_URL
    if DEV_HOST and ENV_NAME.lower() != "dev":
        return f"http://{DEV_HOST}:{DEV_PROXY_PORT}"
    return None


def send_telegram_alert(text: str) -> bool:
    """Send alert to Telegram: tries direct connection first; if blocked, falls back to DEV proxy."""
    if not BOT_TOKEN or not OWNER_ID:
        logger.warning("TELEGRAM_BOT_TOKEN or TELEGRAM_OWNER_ID not configured; alert suppressed.")
        return False

    url = f"{TELEGRAM_API_URL}/bot{BOT_TOKEN}/sendMessage"
    payload = {
        "chat_id": OWNER_ID,
        "text": text,
        "parse_mode": "Markdown",
        "disable_web_page_preview": True,
    }

    data = json.dumps(payload).encode("utf-8")
    headers = {"Content-Type": "application/json"}

    # 1. Attempt direct connection first (no proxy)
    direct_err = None
    try:
        req = urllib.request.Request(
            url,
            data=data,
            headers=headers,
            method="POST",
        )
        direct_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with direct_opener.open(req, timeout=DEFAULT_HTTP_TIMEOUT_SEC) as resp:
            if resp.status == HTTP_STATUS_OK:
                logger.info("Telegram alert sent successfully (direct connection).")
                return True
    except Exception as e:
        direct_err = e
        logger.warning("Direct Telegram dispatch failed: %s", e)

    # 2. Attempt fallback proxy through DEV (or configured proxy) if direct access failed
    proxy_url = resolve_telegram_proxy()
    if proxy_url:
        logger.info("Attempting fallback Telegram dispatch via proxy: %s", proxy_url)
        try:
            proxy_handler = urllib.request.ProxyHandler({
                "http": proxy_url,
                "https": proxy_url,
            })
            proxy_opener = urllib.request.build_opener(proxy_handler)
            req = urllib.request.Request(
                url,
                data=data,
                headers=headers,
                method="POST",
            )
            with proxy_opener.open(req, timeout=DEFAULT_HTTP_TIMEOUT_SEC) as resp:
                if resp.status == HTTP_STATUS_OK:
                    logger.info("Telegram alert sent successfully via proxy (%s).", proxy_url)
                    return True
        except Exception as proxy_err:
            logger.error(
                "Fallback proxy (%s) failed: %s (direct access also failed: %s). Alert not delivered.",
                proxy_url,
                proxy_err,
                direct_err,
            )
    else:
        logger.error(
            "Direct Telegram dispatch failed (%s) and no DEV proxy is available or configured. Alert not delivered.",
            direct_err,
        )

    return False


def get_cpu_percent(sample_duration: float = 0.5) -> float:
    """Calculate CPU utilization from /proc/stat."""
    try:
        def read_stat():
            with open("/proc/stat", "r") as f:
                fields = [float(x) for x in f.readline().strip().split()[1:]]
            idle = fields[3] + (fields[4] if len(fields) > 4 else 0)
            return idle, sum(fields)

        idle1, total1 = read_stat()
        time.sleep(sample_duration)
        idle2, total2 = read_stat()

        diff_total = total2 - total1
        diff_idle = idle2 - idle1
        if diff_total > 0:
            return round((1.0 - (diff_idle / diff_total)) * 100.0, 1)
    except Exception as e:
        logger.debug("CPU calculation error: %s", e)
    return 0.0


def get_ram_percent() -> tuple[float, float, float]:
    """Calculate RAM percentage from /proc/meminfo."""
    total_kb = 0.0
    avail_kb = 0.0
    try:
        with open("/proc/meminfo", "r") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    total_kb = float(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    avail_kb = float(line.split()[1])
        if total_kb > 0:
            used_kb = total_kb - avail_kb
            pct = round((used_kb / total_kb) * 100.0, 1)
            return pct, round(used_kb / (1024 * 1024), 2), round(total_kb / (1024 * 1024), 2)
    except Exception as e:
        logger.debug("RAM calculation error: %s", e)
    return 0.0, 0.0, 0.0


def get_disk_percent() -> tuple[float, float, float]:
    """Calculate Root / disk percentage."""
    try:
        st = os.statvfs("/")
        total_b = st.f_blocks * st.f_frsize
        avail_b = st.f_bavail * st.f_frsize
        used_b = total_b - avail_b
        if total_b > 0:
            pct = round((used_b / total_b) * 100.0, 1)
            return pct, round(used_b / (1024**3), 2), round(total_b / (1024**3), 2)
    except Exception as e:
        logger.debug("Disk calculation error: %s", e)
    return 0.0, 0.0, 0.0


def get_top_cpu_processes(limit: int = 3) -> str:
    """Retrieve top CPU-consuming processes for diagnostic alerting."""
    try:
        out = subprocess.check_output(
            ["ps", "-eo", "pid,comm,%cpu,%mem", "--sort=-%cpu"],
            stderr=subprocess.DEVNULL,
            timeout=3,
        ).decode("utf-8")
        lines = [l.strip() for l in out.strip().split("\n") if l.strip()][1 : limit + 1]
        items = []
        for l in lines:
            parts = l.split(None, 3)
            if len(parts) >= 4:
                pid, cmd, cpu, mem = parts[0], parts[1], parts[2], parts[3]
                items.append(f"• `[{pid}]` `{cmd}`: `{cpu}% CPU` | `{mem}% RAM`")
        return "\n".join(items) if items else "• None"
    except Exception:
        return "• N/A"


def get_top_ram_processes(limit: int = 3) -> str:
    """Retrieve top RAM-consuming processes for diagnostic alerting."""
    try:
        out = subprocess.check_output(
            ["ps", "-eo", "pid,comm,%mem,%cpu", "--sort=-%mem"],
            stderr=subprocess.DEVNULL,
            timeout=3,
        ).decode("utf-8")
        lines = [l.strip() for l in out.strip().split("\n") if l.strip()][1 : limit + 1]
        items = []
        for l in lines:
            parts = l.split(None, 3)
            if len(parts) >= 4:
                pid, cmd, mem, cpu = parts[0], parts[1], parts[2], parts[3]
                items.append(f"• `[{pid}]` `{cmd}`: `{mem}% RAM` | `{cpu}% CPU`")
        return "\n".join(items) if items else "• None"
    except Exception:
        return "• N/A"


def check_failed_supabase_containers() -> list[str]:
    """Check for any stopped or restarting Supabase containers."""
    failed = []
    try:
        out = subprocess.check_output(
            ["docker", "ps", "-a", "--filter", "name=supabase", "--format", "{{.Names}}|{{.Status}}"],
            stderr=subprocess.DEVNULL,
            timeout=5,
        ).decode("utf-8")
        for line in out.strip().split("\n"):
            line = line.strip()
            if not line:
                continue
            parts = line.split("|")
            c_name = parts[0]
            c_status = parts[1] if len(parts) > 1 else ""
            if "Up" not in c_status and "Restarting" in c_status or "Exited (" in c_status:
                failed.append(f"`{c_name}` ({c_status})")
    except Exception:
        pass
    return failed


def check_new_banned_ips() -> list[str]:
    """Check for newly banned IPs in fail2ban safely without crashing."""
    newly_banned = []
    try:
        out = subprocess.check_output(
            ["fail2ban-client", "status", "sshd"],
            stderr=subprocess.DEVNULL,
            timeout=5,
        ).decode("utf-8")
        for line in out.split("\n"):
            if "Banned IP list:" in line:
                ips = line.split(":", 1)[1].strip().split()
                for ip in ips:
                    if ip not in KNOWN_BANNED_IPS:
                        KNOWN_BANNED_IPS.add(ip)
                        newly_banned.append(ip)
    except Exception:
        pass
    return newly_banned


def main_watchdog_loop():
    logger.info("Supabase Watchdog daemon active for host %s [%s]", SERVER_NAME, ENV_NAME)

    while True:
        now = time.time()

        # 1. CPU Check with granular process identification
        cpu_pct = get_cpu_percent(sample_duration=0.5)
        if cpu_pct >= CPU_THRESHOLD and (now - LAST_ALERT_TIMES["cpu"]) >= COOLDOWN_SEC:
            LAST_ALERT_TIMES["cpu"] = now
            top_cpu = get_top_cpu_processes(limit=3)
            msg = (
                f"🚨 *[CPU ALERT]* `[{ENV_NAME}]`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🖥️ *Host:* `{SERVER_NAME}`\n"
                f"🔥 *Utilization:* `{cpu_pct}%` (Threshold: `{CPU_THRESHOLD}%`)\n"
                f"🕒 *Time:* `{time.strftime('%Y-%m-%d %H:%M:%S')}`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🔝 *Top Consuming Processes:*\n"
                f"{top_cpu}\n"
            )
            send_telegram_alert(msg)

        # 2. RAM Check with process identification
        ram_pct, ram_used, ram_total = get_ram_percent()
        if ram_pct >= RAM_THRESHOLD and (now - LAST_ALERT_TIMES["ram"]) >= COOLDOWN_SEC:
            LAST_ALERT_TIMES["ram"] = now
            top_ram = get_top_ram_processes(limit=3)
            msg = (
                f"🚨 *[RAM ALERT]* `[{ENV_NAME}]`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🖥️ *Host:* `{SERVER_NAME}`\n"
                f"📊 *Memory:* `{ram_pct}%` (`{ram_used} GB` / `{ram_total} GB`)\n"
                f"⚠️ *Threshold:* `{RAM_THRESHOLD}%`\n"
                f"🕒 *Time:* `{time.strftime('%Y-%m-%d %H:%M:%S')}`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🔝 *Top Memory Processes:*\n"
                f"{top_ram}\n"
            )
            send_telegram_alert(msg)

        # 3. Disk Check
        disk_pct, disk_used, disk_total = get_disk_percent()
        if disk_pct >= DISK_THRESHOLD and (now - LAST_ALERT_TIMES["disk"]) >= COOLDOWN_SEC:
            LAST_ALERT_TIMES["disk"] = now
            msg = (
                f"🚨 *[DISK ALERT]* `[{ENV_NAME}]`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🖥️ *Host:* `{SERVER_NAME}`\n"
                f"💾 *Disk Root:* `{disk_pct}%` (`{disk_used} GB` / `{disk_total} GB`)\n"
                f"⚠️ *Threshold:* `{DISK_THRESHOLD}%`\n"
                f"🕒 *Time:* `{time.strftime('%Y-%m-%d %H:%M:%S')}`\n"
            )
            send_telegram_alert(msg)

        # 4. Containers Check
        failed_containers = check_failed_supabase_containers()
        if failed_containers and (now - LAST_ALERT_TIMES["container"]) >= COOLDOWN_SEC:
            LAST_ALERT_TIMES["container"] = now
            c_list = "\n• ".join(failed_containers)
            msg = (
                f"⚠️ *[CONTAINER ALERT]* `[{ENV_NAME}]`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🖥️ *Host:* `{SERVER_NAME}`\n"
                f"❗ *Service failure detected:*\n• {c_list}\n"
                f"🕒 *Time:* `{time.strftime('%Y-%m-%d %H:%M:%S')}`\n"
            )
            send_telegram_alert(msg)

        # 5. Fail2ban Check
        new_bans = check_new_banned_ips()
        if new_bans and (now - LAST_ALERT_TIMES["f2b"]) >= 60:
            LAST_ALERT_TIMES["f2b"] = now
            ip_str = ", ".join(new_bans)
            msg = (
                f"⛔ *[FAIL2BAN BAN]* `[{ENV_NAME}]`\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"🖥️ *Host:* `{SERVER_NAME}`\n"
                f"🚫 *Banned IP(s):* `{ip_str}`\n"
                f"🕒 *Time:* `{time.strftime('%Y-%m-%d %H:%M:%S')}`\n"
            )
            send_telegram_alert(msg)

        time.sleep(CHECK_INTERVAL)


if __name__ == "__main__":
    main_watchdog_loop()

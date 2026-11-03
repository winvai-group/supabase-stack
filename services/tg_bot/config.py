"""
services/tg_bot/config.py - Unified Multi-Host Configuration Loader
Dynamically parses configuration from config/supabase-stack.conf.
Zero hardcoded IPs, ports, tokens, or usernames.
"""

import logging
import os
import re
import time
from typing import Any, Dict

logger = logging.getLogger("supabase-tg-bot")

# Global loaded configuration dictionary
CONFIG: Dict[str, str] = {}


def load_unified_config() -> None:
    """Find and load supabase-stack.conf into CONFIG and os.environ."""
    script_dir = os.path.dirname(os.path.abspath(__file__))
    candidates = [
        os.path.join(script_dir, "..", "..", "config", "supabase-stack.conf"),
        os.path.join(script_dir, "..", "config", "supabase-stack.conf"),
        "/etc/supabase-stack/supabase-stack.conf",
        os.path.join(script_dir, "..", "..", "config", "supabase-stack.conf.example"),
    ]

    for path in candidates:
        if os.path.isfile(path) and os.access(path, os.R_OK):
            try:
                with open(path, "r", encoding="utf-8", errors="ignore") as f:
                    for line in f:
                        line = line.strip()
                        if not line or line.startswith("#"):
                            continue
                        m = re.match(r"^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$", line)
                        if m:
                            k = m.group(1)
                            raw = m.group(2).strip()
                            if (raw.startswith('"') and raw.endswith('"')) or (
                                raw.startswith("'") and raw.endswith("'")
                            ):
                                val = raw[1:-1]
                            else:
                                val = re.sub(r"\s+#.*$", "", raw).strip()
                            CONFIG[k] = val
                            if k not in os.environ:
                                os.environ[k] = val
                break
            except Exception as e:
                logger.debug("Failed reading config %s: %s", path, e)


load_unified_config()

# Global Bot Credentials & Owner Authorization
BOT_TOKEN = os.environ.get("TELEGRAM_BOT_TOKEN", CONFIG.get("TELEGRAM_BOT_TOKEN", "")).strip()
OWNER_ID_RAW = os.environ.get("TELEGRAM_OWNER_ID", CONFIG.get("TELEGRAM_OWNER_ID", "")).strip()

try:
    OWNER_ID = int(OWNER_ID_RAW) if OWNER_ID_RAW else 0
except ValueError:
    logger.error("Invalid TELEGRAM_OWNER_ID: '%s'. Must be an integer.", OWNER_ID_RAW)
    OWNER_ID = 0

DEFAULT_PORT = os.environ.get("SSH_PORT", CONFIG.get("SSH_PORT", "22")).strip()

# Configured Environments Metadata
ENVIRONMENTS: Dict[str, Dict[str, Any]] = {
    "dev": {
        "host": os.environ.get("DEV_HOST", CONFIG.get("DEV_HOST", "")).strip(),
        "port": os.environ.get("DEV_PORT", CONFIG.get("DEV_PORT", DEFAULT_PORT)).strip(),
        "user": os.environ.get("DEV_USER", CONFIG.get("DEV_USER", "")).strip(),
        "domain": os.environ.get("DEV_DOMAIN", CONFIG.get("DEV_DOMAIN", "dev.supabase.local")).strip(),
        "auth_method": os.environ.get("DEV_AUTH_METHOD", CONFIG.get("DEV_AUTH_METHOD", "password")).strip(),
        "pass": os.environ.get("DEV_PASS", CONFIG.get("DEV_PASS", "")).strip(),
        "ssh_key": os.environ.get("DEV_SSH_KEY", CONFIG.get("DEV_SSH_KEY", "")).strip(),
        "jump_host": os.environ.get("DEV_JUMP_HOST", CONFIG.get("DEV_JUMP_HOST", "")).strip(),
        "jump_pass": os.environ.get("DEV_JUMP_PASS", CONFIG.get("DEV_JUMP_PASS", "")).strip(),
    },
    "stage": {
        "host": os.environ.get("STAGE_HOST", CONFIG.get("STAGE_HOST", "")).strip(),
        "port": os.environ.get("STAGE_PORT", CONFIG.get("STAGE_PORT", DEFAULT_PORT)).strip(),
        "user": os.environ.get("STAGE_USER", CONFIG.get("STAGE_USER", "")).strip(),
        "domain": os.environ.get("STAGE_DOMAIN", CONFIG.get("STAGE_DOMAIN", "")).strip(),
        "auth_method": os.environ.get("STAGE_AUTH_METHOD", CONFIG.get("STAGE_AUTH_METHOD", "key")).strip(),
        "pass": os.environ.get("STAGE_PASS", CONFIG.get("STAGE_PASS", "")).strip(),
        "ssh_key": os.environ.get("STAGE_SSH_KEY", CONFIG.get("STAGE_SSH_KEY", "")).strip(),
        "jump_host": os.environ.get("STAGE_JUMP_HOST", CONFIG.get("STAGE_JUMP_HOST", "")).strip(),
        "jump_pass": os.environ.get("STAGE_JUMP_PASS", CONFIG.get("STAGE_JUMP_PASS", "")).strip(),
    },
    "prod": {
        "host": os.environ.get("PROD_HOST", CONFIG.get("PROD_HOST", "")).strip(),
        "port": os.environ.get("PROD_PORT", CONFIG.get("PROD_PORT", DEFAULT_PORT)).strip(),
        "user": os.environ.get("PROD_USER", CONFIG.get("PROD_USER", "")).strip(),
        "domain": os.environ.get("PROD_DOMAIN", CONFIG.get("PROD_DOMAIN", "")).strip(),
        "auth_method": os.environ.get("PROD_AUTH_METHOD", CONFIG.get("PROD_AUTH_METHOD", "key")).strip(),
        "pass": os.environ.get("PROD_PASS", CONFIG.get("PROD_PASS", "")).strip(),
        "ssh_key": os.environ.get("PROD_SSH_KEY", CONFIG.get("PROD_SSH_KEY", "")).strip(),
        "jump_host": os.environ.get("PROD_JUMP_HOST", CONFIG.get("PROD_JUMP_HOST", "")).strip(),
        "jump_pass": os.environ.get("PROD_JUMP_PASS", CONFIG.get("PROD_JUMP_PASS", "")).strip(),
    },
}

# Rate limiting
LAST_COMMAND_TIME = 0.0
COMMAND_COOLDOWN_SEC = 1.0


def is_rate_limited() -> bool:
    """Enforce minimal cooldown between commands to prevent rapid hammering."""
    global LAST_COMMAND_TIME
    now = time.time()
    if now - LAST_COMMAND_TIME < COMMAND_COOLDOWN_SEC:
        return True
    LAST_COMMAND_TIME = now
    return False

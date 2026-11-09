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
                            raw = re.sub(r"\s+#.*$", "", raw).strip()
                            if (raw.startswith('"') and raw.endswith('"')) or (
                                raw.startswith("'") and raw.endswith("'")
                            ):
                                val = raw[1:-1]
                            else:
                                val = raw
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

DEFAULT_SSH_PORT = os.environ.get("DEFAULT_SSH_PORT", CONFIG.get("DEFAULT_SSH_PORT", "22")).strip()
DEFAULT_HARDENED_PORT = os.environ.get("DEFAULT_HARDENED_SSH_PORT", CONFIG.get("DEFAULT_HARDENED_SSH_PORT", "22222")).strip()
DEFAULT_HTTP_PORT = os.environ.get("DEFAULT_HTTP_PORT", CONFIG.get("HTTP_PORT", "80")).strip()
DEFAULT_HTTPS_PORT = os.environ.get("DEFAULT_HTTPS_PORT", CONFIG.get("HTTPS_PORT", "443")).strip()
DEFAULT_VM_PORT = os.environ.get("DEFAULT_VM_PORT", CONFIG.get("VM_PORT", "8428")).strip()
DEFAULT_LOOPBACK_IP = os.environ.get("DEFAULT_LOOPBACK_IP", "127.0.0.1").strip()
DEFAULT_PORT = os.environ.get("SSH_PORT", CONFIG.get("SSH_PORT", DEFAULT_SSH_PORT)).strip()
DEFAULT_FAIL2BAN_MAXRETRY = os.environ.get("FAIL2BAN_MAXRETRY", CONFIG.get("FAIL2BAN_MAXRETRY", "5")).strip()
DEFAULT_FAIL2BAN_BANTIME = os.environ.get("FAIL2BAN_BANTIME", CONFIG.get("FAIL2BAN_BANTIME", "3600")).strip()

DEFAULT_CONNECT_TIMEOUT_SEC = 10
DEFAULT_PROBE_TIMEOUT_SEC = 15
DEFAULT_SUBPROCESS_TIMEOUT_SEC = 15

# Centralized Jump Host / Bastion Configuration
USE_JUMP_HOST = os.environ.get("USE_JUMP_HOST", CONFIG.get("USE_JUMP_HOST", "false")).strip().lower() in ("true", "1", "yes")
CENTRAL_JUMP_HOST = os.environ.get("JUMP_HOST", CONFIG.get("JUMP_HOST", "")).strip()
CENTRAL_JUMP_PORT = os.environ.get("JUMP_PORT", CONFIG.get("JUMP_PORT", "22")).strip()
CENTRAL_JUMP_USER = os.environ.get("JUMP_USER", CONFIG.get("JUMP_USER", "")).strip()
CENTRAL_JUMP_PASS = os.environ.get("JUMP_PASS", CONFIG.get("JUMP_PASS", "")).strip()
CENTRAL_JUMP_KEY = os.environ.get("JUMP_SSH_KEY", CONFIG.get("JUMP_SSH_KEY", "")).strip()

if CENTRAL_JUMP_HOST:
    if "@" in CENTRAL_JUMP_HOST:
        DEFAULT_JUMP_SPEC = CENTRAL_JUMP_HOST
    elif CENTRAL_JUMP_USER:
        DEFAULT_JUMP_SPEC = f"{CENTRAL_JUMP_USER}@{CENTRAL_JUMP_HOST}:{CENTRAL_JUMP_PORT}"
    else:
        DEFAULT_JUMP_SPEC = f"{CENTRAL_JUMP_HOST}:{CENTRAL_JUMP_PORT}"
else:
    DEFAULT_JUMP_SPEC = ""

def resolve_ssh_key_path(path_str: str) -> str:
    """Resolve SSH private key path, expanding ~ and falling back to current user's .ssh."""
    if path_str:
        expanded = os.path.expanduser(path_str)
        if os.path.isfile(expanded):
            return expanded
        basename = os.path.basename(path_str)
        fallback = os.path.expanduser(f"~/.ssh/{basename}")
        if os.path.isfile(fallback):
            return fallback
    for default_k in ["~/.ssh/id_ed25519", "~/.ssh/id_rsa"]:
        def_path = os.path.expanduser(default_k)
        if os.path.isfile(def_path):
            return def_path
    return ""


def is_env_deployed(env_name: str) -> bool:
    prefix = env_name.upper()
    val = os.environ.get(f"{prefix}_DEPLOYED", CONFIG.get(f"{prefix}_DEPLOYED", "false")).strip().lower()
    return val in ("true", "1", "yes")

def resolve_target_port(env_name: str) -> str:
    prefix = env_name.upper()
    default_p = os.environ.get(f"{prefix}_SSH_DEFAULT_PORT", CONFIG.get(f"{prefix}_SSH_DEFAULT_PORT", DEFAULT_SSH_PORT)).strip()
    custom_p = os.environ.get(f"{prefix}_SSH_CUSTOM_PORT", CONFIG.get(f"{prefix}_SSH_CUSTOM_PORT", DEFAULT_HARDENED_PORT)).strip()
    if is_env_deployed(env_name):
        return custom_p
    legacy_p = os.environ.get(f"{prefix}_PORT", CONFIG.get(f"{prefix}_PORT", "")).strip()
    if legacy_p:
        return legacy_p
    return default_p

def resolve_jump_host_for_env(env_name: str, target_host: str) -> str:
    """Resolve bastion jump host specification with self-jump prevention."""
    prefix = env_name.upper()
    explicit = os.environ.get(f"{prefix}_JUMP_HOST", CONFIG.get(f"{prefix}_JUMP_HOST", "")).strip()
    if explicit:
        return explicit
    if not DEFAULT_JUMP_SPEC or not CENTRAL_JUMP_HOST:
        return ""
    jump_ip = CENTRAL_JUMP_HOST.split("@")[-1].split(":")[0]
    if target_host and target_host == jump_ip:
        return ""
    env_use_jump = os.environ.get(f"{prefix}_USE_JUMP", CONFIG.get(f"{prefix}_USE_JUMP", "")).strip().lower()
    if env_use_jump in ("true", "1", "yes") or USE_JUMP_HOST or env_name.lower() == "prod":
        return DEFAULT_JUMP_SPEC
    return ""

def is_env_use_jump(env_name: str, target_host: str) -> bool:
    """Check whether connection to the target host should route through the jump host."""
    prefix = env_name.upper()
    jump_ip = CENTRAL_JUMP_HOST.split("@")[-1].split(":")[0] if CENTRAL_JUMP_HOST else ""
    if target_host and target_host == jump_ip:
        return False
    env_use_jump = os.environ.get(f"{prefix}_USE_JUMP", CONFIG.get(f"{prefix}_USE_JUMP", "")).strip().lower()
    if env_use_jump in ("true", "1", "yes"):
        return True
    if env_use_jump in ("false", "0", "no"):
        return False
    if USE_JUMP_HOST or (env_name.lower() == "prod" and bool(DEFAULT_JUMP_SPEC)):
        return True
    return False

# Configured Environments Metadata
ENVIRONMENTS: Dict[str, Dict[str, Any]] = {
    "dev": {
        "host": os.environ.get("DEV_HOST", CONFIG.get("DEV_HOST", "")).strip(),
        "ssh_default_port": os.environ.get("DEV_SSH_DEFAULT_PORT", CONFIG.get("DEV_SSH_DEFAULT_PORT", DEFAULT_SSH_PORT)).strip(),
        "ssh_custom_port": os.environ.get("DEV_SSH_CUSTOM_PORT", CONFIG.get("DEV_SSH_CUSTOM_PORT", DEFAULT_HARDENED_PORT)).strip(),
        "deployed": is_env_deployed("dev"),
        "port": resolve_target_port("dev"),
        "user": os.environ.get("DEV_USER", CONFIG.get("DEV_USER", "")).strip(),
        "domain": os.environ.get("DEV_DOMAIN", CONFIG.get("DEV_DOMAIN", "")).strip(),
        "auth_method": os.environ.get("DEV_AUTH_METHOD", CONFIG.get("DEV_AUTH_METHOD", "password")).strip(),
        "pass": os.environ.get("DEV_PASS", CONFIG.get("DEV_PASS", "")).strip(),
        "ssh_key": resolve_ssh_key_path(os.environ.get("DEV_SSH_KEY", CONFIG.get("DEV_SSH_KEY", "")).strip()),
        "jump_host": resolve_jump_host_for_env("dev", os.environ.get("DEV_HOST", CONFIG.get("DEV_HOST", "")).strip()),
        "use_jump": is_env_use_jump("dev", os.environ.get("DEV_HOST", CONFIG.get("DEV_HOST", "")).strip()),
        "jump_pass": os.environ.get("DEV_JUMP_PASS", CONFIG.get("DEV_JUMP_PASS", CENTRAL_JUMP_PASS if USE_JUMP_HOST else "")).strip(),
    },
    "stage": {
        "host": os.environ.get("STAGE_HOST", CONFIG.get("STAGE_HOST", "")).strip(),
        "ssh_default_port": os.environ.get("STAGE_SSH_DEFAULT_PORT", CONFIG.get("STAGE_SSH_DEFAULT_PORT", DEFAULT_SSH_PORT)).strip(),
        "ssh_custom_port": os.environ.get("STAGE_SSH_CUSTOM_PORT", CONFIG.get("STAGE_SSH_CUSTOM_PORT", DEFAULT_HARDENED_PORT)).strip(),
        "deployed": is_env_deployed("stage"),
        "port": resolve_target_port("stage"),
        "user": os.environ.get("STAGE_USER", CONFIG.get("STAGE_USER", "")).strip(),
        "domain": os.environ.get("STAGE_DOMAIN", CONFIG.get("STAGE_DOMAIN", "")).strip(),
        "auth_method": os.environ.get("STAGE_AUTH_METHOD", CONFIG.get("STAGE_AUTH_METHOD", "key")).strip(),
        "pass": os.environ.get("STAGE_PASS", CONFIG.get("STAGE_PASS", "")).strip(),
        "ssh_key": resolve_ssh_key_path(os.environ.get("STAGE_SSH_KEY", CONFIG.get("STAGE_SSH_KEY", "")).strip()),
        "jump_host": resolve_jump_host_for_env("stage", os.environ.get("STAGE_HOST", CONFIG.get("STAGE_HOST", "")).strip()),
        "use_jump": is_env_use_jump("stage", os.environ.get("STAGE_HOST", CONFIG.get("STAGE_HOST", "")).strip()),
        "jump_pass": os.environ.get("STAGE_JUMP_PASS", CONFIG.get("STAGE_JUMP_PASS", CENTRAL_JUMP_PASS if USE_JUMP_HOST else "")).strip(),
    },
    "prod": {
        "host": os.environ.get("PROD_HOST", CONFIG.get("PROD_HOST", "")).strip(),
        "ssh_default_port": os.environ.get("PROD_SSH_DEFAULT_PORT", CONFIG.get("PROD_SSH_DEFAULT_PORT", DEFAULT_SSH_PORT)).strip(),
        "ssh_custom_port": os.environ.get("PROD_SSH_CUSTOM_PORT", CONFIG.get("PROD_SSH_CUSTOM_PORT", DEFAULT_HARDENED_PORT)).strip(),
        "deployed": is_env_deployed("prod"),
        "port": resolve_target_port("prod"),
        "user": os.environ.get("PROD_USER", CONFIG.get("PROD_USER", "")).strip(),
        "domain": os.environ.get("PROD_DOMAIN", CONFIG.get("PROD_DOMAIN", "")).strip(),
        "auth_method": os.environ.get("PROD_AUTH_METHOD", CONFIG.get("PROD_AUTH_METHOD", "key")).strip(),
        "pass": os.environ.get("PROD_PASS", CONFIG.get("PROD_PASS", "")).strip(),
        "ssh_key": resolve_ssh_key_path(os.environ.get("PROD_SSH_KEY", CONFIG.get("PROD_SSH_KEY", "")).strip()),
        "jump_host": resolve_jump_host_for_env("prod", os.environ.get("PROD_HOST", CONFIG.get("PROD_HOST", "")).strip()),
        "use_jump": is_env_use_jump("prod", os.environ.get("PROD_HOST", CONFIG.get("PROD_HOST", "")).strip()),
        "jump_pass": os.environ.get("PROD_JUMP_PASS", CONFIG.get("PROD_JUMP_PASS", CENTRAL_JUMP_PASS if USE_JUMP_HOST else "")).strip(),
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

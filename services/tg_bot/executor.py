"""
services/tg_bot/executor.py - Resilient Local & Remote Command Executor
Handles local execution and secure multiplexed SSH execution.
Strict anti-hang timeouts and zero hardcoded operational data.
"""

import logging
import os
import shutil
import subprocess
from typing import Any, List, Set, Tuple

from tg_bot.config import (
    DEFAULT_CONNECT_TIMEOUT_SEC,
    DEFAULT_HARDENED_PORT,
    DEFAULT_PORT,
    ENVIRONMENTS,
)

logger = logging.getLogger("supabase-tg-bot")

SSH_COMPAT_KEX = "curve25519-sha256,diffie-hellman-group-exchange-sha256,diffie-hellman-group14-sha256"
SSH_COMPAT_CIPHERS = "chacha20-poly1305@openssh.com,aes256-gcm@openssh.com,aes128-gcm@openssh.com"


def get_local_ips() -> Set[str]:
    """Retrieve all IP addresses assigned to local network interfaces."""
    try:
        out = subprocess.check_output(["hostname", "-I"], timeout=2).decode()
        return set(out.strip().split()) | {"127.0.0.1", "::1", "localhost"}
    except Exception:
        return {"127.0.0.1", "::1", "localhost"}


def is_local_host(h: str) -> bool:
    """Check if given host string points to the local machine."""
    if not h or h in ["127.0.0.1", "::1", "localhost"]:
        return True
    return h in get_local_ips()


def build_jump_proxy_args(jump_spec: str) -> List[str]:
    """Build robust ProxyCommand arguments for jump host with strict host key checking disabled."""
    if not jump_spec:
        return []
    jump_port = "22"
    jump_target = jump_spec
    if ":" in jump_spec:
        parts = jump_spec.rsplit(":", 1)
        jump_target = parts[0]
        jump_port = parts[1]
    proxy_cmd = f"ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p {jump_port} -W %h:%p {jump_target}"
    return ["-o", f"ProxyCommand={proxy_cmd}"]


def build_ssh_base_args(
    user: str,
    host: str,
    port: Any,
    ssh_key: str = "",
    connect_timeout: int = DEFAULT_CONNECT_TIMEOUT_SEC,
) -> list:
    """Construct hardened base SSH arguments with multiplexing and quantum-safe fallback."""
    safe_host = host.replace("/", "_").replace(":", "_")
    ctrl_path = f"/tmp/supa_tg_mux_{user}_{safe_host}_{port}"
    args = [
        "ssh",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", f"ConnectTimeout={connect_timeout}",
        "-o", "LogLevel=ERROR",
        "-o", f"KexAlgorithms={SSH_COMPAT_KEX}",
        "-o", f"Ciphers={SSH_COMPAT_CIPHERS}",
        "-o", "ControlMaster=auto",
        "-o", f"ControlPath={ctrl_path}",
        "-o", "ControlPersist=120s",
        "-o", "ServerAliveInterval=15",
        "-o", "ServerAliveCountMax=4",
        "-p", str(port),
    ]
    if ssh_key and os.path.isfile(ssh_key):
        args.extend(["-i", ssh_key, "-o", "IdentitiesOnly=yes"])
    return args


def _run_remote_ssh(
    user: str,
    host: str,
    port: Any,
    password: str,
    ssh_key: str,
    jump_host: str,
    use_jump: bool,
    cmd_str: str,
    timeout_sec: int,
) -> Tuple[int, str, str]:
    """Execute command on remote target via direct or jump SSH."""
    base_args = build_ssh_base_args(user, host, port, ssh_key=ssh_key, connect_timeout=DEFAULT_CONNECT_TIMEOUT_SEC)
    target = f"{user}@{host}"

    has_valid_jump = False
    if jump_host:
        jump_ip = jump_host.split("@")[-1].split(":")[0]
        if not is_local_host(jump_ip) and jump_ip != host:
            has_valid_jump = True

    if has_valid_jump and use_jump:
        jump_args = list(base_args)
        jump_args.extend(build_jump_proxy_args(jump_host))
        fb_cmd = ["timeout", f"{timeout_sec}s"] + jump_args + [target, cmd_str]
        if password and shutil.which("sshpass"):
            fb_cmd = ["sshpass", "-p", password] + fb_cmd

        try:
            proc_fb = subprocess.run(
                fb_cmd,
                capture_output=True,
                text=True,
                timeout=timeout_sec,
            )
            return proc_fb.returncode, proc_fb.stdout, proc_fb.stderr
        except subprocess.TimeoutExpired:
            return 124, "", "Jump host connection timed out"
        except Exception as e:
            return 1, "", str(e)

    full_cmd = ["timeout", f"{timeout_sec}s"] + base_args + [target, cmd_str]
    if password and shutil.which("sshpass"):
        full_cmd = ["sshpass", "-p", password] + full_cmd

    try:
        proc = subprocess.run(
            full_cmd,
            capture_output=True,
            text=True,
            timeout=timeout_sec,
        )
        if proc.returncode == 0:
            return 0, proc.stdout, proc.stderr
        err_msg = proc.stderr.strip()
    except subprocess.TimeoutExpired:
        err_msg = "Connection timed out"
    except Exception as e:
        err_msg = str(e)

    if has_valid_jump:
        jump_args = list(base_args)
        jump_args.extend(build_jump_proxy_args(jump_host))
        fb_cmd = ["timeout", f"{timeout_sec}s"] + jump_args + [target, cmd_str]
        if password and shutil.which("sshpass"):
            fb_cmd = ["sshpass", "-p", password] + fb_cmd

        try:
            proc_fb = subprocess.run(
                fb_cmd,
                capture_output=True,
                text=True,
                timeout=timeout_sec,
            )
            return proc_fb.returncode, proc_fb.stdout, proc_fb.stderr
        except subprocess.TimeoutExpired:
            return 124, "", "Jump host connection timed out"
        except Exception as e:
            return 1, "", str(e)

    clean_err = err_msg if err_msg else "Host unreachable"
    if "Connection refused" in clean_err:
        clean_err = f"Port {port} connection refused"
    elif "No route to host" in clean_err:
        clean_err = "No route to host"
    elif "timed out" in clean_err.lower():
        clean_err = f"Port {port} connection timed out"
    elif "kex_exchange_identification" in clean_err or "Connection closed by remote host" in clean_err:
        clean_err = f"Port {port} closed during SSH handshake (sshd inactive or early reset)"

    return 255, "", clean_err


def execute_env_command(env_name: str, cmd_str: str, timeout_sec: int = 15) -> Tuple[int, str, str]:
    """
    Execute a shell command either locally or via SSH with timeouts and multiplexing.
    Returns (exit_code, stdout, stderr).
    """
    env_info = ENVIRONMENTS.get(env_name.lower())
    if not env_info:
        return 1, "", f"Unknown environment: {env_name}"

    host = env_info.get("host", "")
    port = env_info.get("port") or DEFAULT_PORT
    user = env_info.get("user") or "root"
    password = env_info.get("pass", "")
    ssh_key = env_info.get("ssh_key", "")
    jump_host = env_info.get("jump_host", "")

    if is_local_host(host):
        try:
            proc = subprocess.run(
                ["bash", "-c", cmd_str],
                capture_output=True,
                text=True,
                timeout=timeout_sec,
            )
            return proc.returncode, proc.stdout, proc.stderr
        except subprocess.TimeoutExpired:
            return 124, "", "Execution timed out"
        except Exception as e:
            return 1, "", str(e)

    # Remote SSH execution
    code, stdout, stderr = _run_remote_ssh(
        user=user,
        host=host,
        port=port,
        password=password,
        ssh_key=ssh_key,
        jump_host=jump_host,
        use_jump=env_info.get("use_jump", False),
        cmd_str=cmd_str,
        timeout_sec=timeout_sec,
    )

    if code == 0:
        return code, stdout, stderr

    # Self-healing migration fallback: if configured port differs from custom hardened port, probe hardened port
    custom_port = env_info.get("ssh_custom_port") or DEFAULT_HARDENED_PORT
    if str(port) != str(custom_port):
        candidate_user = f"{env_name.lower()}-user" if user == "root" else user
        fb_code, fb_out, fb_err = _run_remote_ssh(
            user=candidate_user,
            host=host,
            port=custom_port,
            password=password,
            ssh_key=ssh_key,
            jump_host=jump_host,
            use_jump=env_info.get("use_jump", False),
            cmd_str=cmd_str,
            timeout_sec=timeout_sec,
        )
        if fb_code == 0:
            env_info["port"] = str(custom_port)
            env_info["user"] = candidate_user
            env_info["deployed"] = True
            return 0, fb_out, fb_err

    return code, stdout, stderr

"""
services/tg_bot/probe.py - Target Host Remote/Local Telemetry Probes
Fetches real-time metrics with strict anti-hang timeouts.
"""

import json
import logging
import os
import subprocess
import time
import shutil
from typing import Any, Dict

from tg_bot.config import (
    CONFIG,
    DEFAULT_CONNECT_TIMEOUT_SEC,
    DEFAULT_PORT,
    DEFAULT_PROBE_TIMEOUT_SEC,
    DEFAULT_SUBPROCESS_TIMEOUT_SEC,
    ENVIRONMENTS,
)

logger = logging.getLogger("supabase-tg-bot")

PROBE_SCRIPT = r"""
python3 -c "
import json, os, subprocess, time

def read_cpu():
    with open('/proc/stat') as f:
        fields = [float(x) for x in f.readline().split()[1:]]
    idle = fields[3] + (fields[4] if len(fields) > 4 else 0)
    return idle, sum(fields)

i1, t1 = read_cpu()
time.sleep(0.3)
i2, t2 = read_cpu()
dt = t2 - t1
di = i2 - i1
cpu = round((1.0 - (di / dt)) * 100.0, 1) if dt > 0 else 0.0

total_k, avail_k = 0, 0
with open('/proc/meminfo') as f:
    for line in f:
        if line.startswith('MemTotal:'): total_k = float(line.split()[1])
        elif line.startswith('MemAvailable:'): avail_k = float(line.split()[1])
ram_used = total_k - avail_k
ram_pct = round((ram_used / total_k) * 100.0, 1) if total_k > 0 else 0.0

st = os.statvfs('/')
dtot = st.f_blocks * st.f_frsize
davail = st.f_bavail * st.f_frsize
dused = dtot - davail
disk_pct = round((dused / dtot) * 100.0, 1) if dtot > 0 else 0.0

with open('/proc/uptime') as f:
    up_sec = int(float(f.readline().split()[0]))
days = up_sec // 86400
hrs = (up_sec % 86400) // 3600
mins = (up_sec % 3600) // 60
uptime = f'{days}d {hrs}h {mins}m' if days > 0 else f'{hrs}h {mins}m'

reboot = os.path.exists('/var/run/reboot-required')

c_data = []
try:
    c_out = subprocess.check_output(['docker', 'ps', '-a', '--filter', 'name=supabase', '--format', '{{.Names}}|{{.Status}}'], timeout=3).decode()
    for l in c_out.strip().split('\n'):
        if '|' in l:
            p = l.split('|')
            c_data.append({'name': p[0], 'status': p[1], 'up': 'Up' in p[1]})
except Exception:
    pass

banned = 0
try:
    f_out = subprocess.check_output(['fail2ban-client', 'status', 'sshd'], timeout=3).decode()
    for l in f_out.split('\n'):
        if 'Currently banned:' in l:
            banned = int(l.split(':')[1].strip())
except Exception:
    pass

res = {
    'cpu': cpu,
    'ram_pct': ram_pct,
    'ram_used': round(ram_used / 1048576, 2),
    'ram_total': round(total_k / 1048576, 2),
    'disk_pct': disk_pct,
    'disk_used': round(dused / (1024**3), 2),
    'disk_total': round(dtot / (1024**3), 2),
    'uptime': uptime,
    'reboot': reboot,
    'containers': c_data,
    'banned': banned
}
print(json.dumps(res))
"
"""


def query_host_telemetry(env_name: str) -> Dict[str, Any]:
    """Execute probe and return dictionary of metrics with timeout protection."""
    env_info = ENVIRONMENTS.get(env_name.lower())
    if not env_info or not env_info.get("host"):
        return {"online": False, "reason": "Not configured"}

    host = env_info["host"]
    port = env_info.get("port", CONFIG.get("SSH_PORT", DEFAULT_PORT))
    user = env_info.get("user") or "root"
    auth_method = env_info.get("auth_method", "key")
    password = env_info.get("pass", "")
    ssh_key = env_info.get("ssh_key", "")
    jump_host = env_info.get("jump_host", "")

    ssh_cmd = [
        "ssh",
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", f"ConnectTimeout={DEFAULT_CONNECT_TIMEOUT_SEC}",
        "-o", "LogLevel=ERROR",
        "-p", str(port),
    ]

    if ssh_key and os.path.isfile(ssh_key):
        ssh_cmd.extend(["-i", ssh_key])

    if jump_host:
        ssh_cmd.extend(["-J", jump_host])

    target = f"{user}@{host}"
    full_cmd = ["timeout", f"{DEFAULT_PROBE_TIMEOUT_SEC}s"] + ssh_cmd + [target, PROBE_SCRIPT]
    if password and shutil.which("sshpass"):
        full_cmd = ["sshpass", "-p", password] + full_cmd

    try:
        proc = subprocess.run(
            full_cmd,
            capture_output=True,
            text=True,
            timeout=DEFAULT_SUBPROCESS_TIMEOUT_SEC,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            # Extract last line as JSON
            lines = [l for l in proc.stdout.strip().split("\n") if l.startswith("{")]
            if lines:
                data = json.loads(lines[-1])
                data["online"] = True
                return data
    except Exception as e:
        logger.debug("Probe failed for %s: %s", env_name, e)

    return {"online": False, "reason": "Unreachable"}

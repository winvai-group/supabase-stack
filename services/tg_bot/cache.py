"""
services/tg_bot/cache.py - Non-Blocking In-Memory Telemetry Cache & Parallel Worker
Target: Linux (POSIX.1-2024 / Python 3.10+)
Rule: Zero asyncio event-loop blocking; standing background cache refresher;
      handles dynamic node availability across {dev, stage, prod}.
"""

import asyncio
from datetime import datetime
import logging
import time
from typing import Any, Dict, Optional

from tg_bot.config import ENVIRONMENTS
from tg_bot.probe import query_host_telemetry

logger = logging.getLogger("supabase-tg-bot")

# Global in-memory cache for all environments
# Structure: { env_name: { "data": dict, "timestamp": float, "last_seen": str, "online": bool, "reason": str } }
TELEMETRY_CACHE: Dict[str, Dict[str, Any]] = {}

CACHE_TTL_SEC: float = 25.0
CACHE_LOCK = asyncio.Lock()


def get_cached_env_data(env: str) -> Optional[Dict[str, Any]]:
    """Retrieve raw cached telemetry data if present."""
    entry = TELEMETRY_CACHE.get(env.lower())
    if entry:
        return entry.get("data")
    return None


def is_cache_valid(env: str, max_age_sec: float = CACHE_TTL_SEC) -> bool:
    """Check if cache for given environment is fresh."""
    entry = TELEMETRY_CACHE.get(env.lower())
    if not entry:
        return False
    return (time.time() - entry.get("timestamp", 0.0)) < max_age_sec


async def probe_single_env_async(env: str) -> Dict[str, Any]:
    """Execute probe in a thread pool without blocking the asyncio loop."""
    env_lower = env.lower()
    try:
        data = await asyncio.to_thread(query_host_telemetry, env_lower)
    except Exception as e:
        logger.error("Async probe exception for %s: %s", env_lower, e)
        data = {"online": False, "reason": f"Probe error: {e}"}

    now_ts = time.time()
    now_str = datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    async with CACHE_LOCK:
        prev_entry = TELEMETRY_CACHE.get(env_lower, {})
        last_seen = prev_entry.get("last_seen", "Never")
        if data.get("online"):
            last_seen = now_str

        TELEMETRY_CACHE[env_lower] = {
            "data": data,
            "timestamp": now_ts,
            "last_seen": last_seen,
            "online": data.get("online", False),
            "reason": data.get("reason", ""),
        }

    return data


async def refresh_cluster_async() -> Dict[str, Dict[str, Any]]:
    """Probe all configured environments concurrently in parallel."""
    tasks = [probe_single_env_async(env) for env in ENVIRONMENTS.keys()]
    await asyncio.gather(*tasks, return_exceptions=True)

    result: Dict[str, Dict[str, Any]] = {}
    async with CACHE_LOCK:
        for env in ENVIRONMENTS.keys():
            result[env] = TELEMETRY_CACHE.get(env, {
                "data": {"online": False, "reason": "Not probed"},
                "timestamp": 0.0,
                "last_seen": "Never",
                "online": False,
                "reason": "Not probed",
            })
    return result


async def get_or_fetch_telemetry(env: str, force_refresh: bool = False) -> Dict[str, Any]:
    """Return cached telemetry immediately if fresh, or fetch asynchronously."""
    env_lower = env.lower()
    if not force_refresh and is_cache_valid(env_lower):
        cached = get_cached_env_data(env_lower)
        if cached is not None:
            return cached

    return await probe_single_env_async(env_lower)


async def get_cluster_snapshot(force_refresh: bool = False) -> Dict[str, Dict[str, Any]]:
    """Return snapshot of entire cluster, refreshing if stale or forced."""
    all_fresh = all(is_cache_valid(env) for env in ENVIRONMENTS.keys())
    if not force_refresh and all_fresh:
        async with CACHE_LOCK:
            return dict(TELEMETRY_CACHE)

    return await refresh_cluster_async()


async def telemetry_background_worker(interval_sec: int = 30) -> None:
    """Background polling loop keeping cluster cache warm and tracking state transitions."""
    logger.info("Telemetry background cache poller started (Interval: %ds)", interval_sec)
    
    # Initial immediate refresh
    try:
        await refresh_cluster_async()
    except Exception as e:
        logger.debug("Initial background telemetry sweep error: %s", e)

    while True:
        try:
            await asyncio.sleep(interval_sec)
            prev_states = {k: v.get("online", False) for k, v in TELEMETRY_CACHE.items()}
            await refresh_cluster_async()

            for k in ENVIRONMENTS.keys():
                curr_online = TELEMETRY_CACHE.get(k, {}).get("online", False)
                prev_online = prev_states.get(k)
                if prev_online is not None and curr_online != prev_online:
                    state_str = "🟢 ONLINE" if curr_online else "🔴 OFFLINE"
                    logger.info("Cluster Node [%s] transitioned to %s", k.upper(), state_str)

        except asyncio.CancelledError:
            logger.info("Telemetry background cache poller cancelled.")
            break
        except Exception as e:
            logger.warning("Telemetry background worker encountered error: %s", e)
            await asyncio.sleep(5)

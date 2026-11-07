"""
services/tg_bot/utils.py - Mobile-optimized UI formatting and Keyboards
"""

import logging
from typing import Optional

from telegram import InlineKeyboardButton, InlineKeyboardMarkup, Update
from telegram.constants import ParseMode
from telegram.error import BadRequest, NetworkError, TelegramError, TimedOut

logger = logging.getLogger("supabase-tg-bot")

DIVIDER = "━━━━━━━━━━━━━━━━━━━━"


def make_progress_bar(percent: float, length: int = 8) -> str:
    """Render a visual gauge bar using unicode blocks."""
    percent = max(0.0, min(100.0, percent))
    if 0.0 < percent < 5.0:
        filled = 1
    else:
        filled = int(round((percent / 100.0) * length))
    filled = max(0, min(length, filled))
    empty = length - filled
    return "▰" * filled + "▱" * empty


def get_main_keyboard(active_env: str = "dev") -> InlineKeyboardMarkup:
    """Generate multi-host interactive keyboard with active environment highlighting."""
    dev_btn = f"• DEV •" if active_env == "dev" else "🖥️ Dev"
    stage_btn = f"• STAGE •" if active_env == "stage" else "🌐 Stage"
    prod_btn = f"• PROD •" if active_env == "prod" else "🚀 Prod"

    keyboard = [
        [
            InlineKeyboardButton(dev_btn, callback_data="env_dev"),
            InlineKeyboardButton(stage_btn, callback_data="env_stage"),
            InlineKeyboardButton(prod_btn, callback_data="env_prod"),
        ],
        [
            InlineKeyboardButton("🔄 Refresh Status", callback_data=f"status_{active_env}"),
            InlineKeyboardButton("🐳 Containers", callback_data=f"containers_{active_env}"),
        ],
        [
            InlineKeyboardButton("⛔ Fail2ban", callback_data=f"fail2ban_{active_env}"),
            InlineKeyboardButton("📋 Security Logs", callback_data=f"logs_{active_env}"),
        ],
        [
            InlineKeyboardButton("🔄 Restart Stack", callback_data=f"restart_confirm_{active_env}"),
            InlineKeyboardButton("🔌 Safe Reboot", callback_data=f"reboot_confirm_{active_env}"),
        ],
    ]
    return InlineKeyboardMarkup(keyboard)


def get_reboot_confirm_keyboard(env: str) -> InlineKeyboardMarkup:
    """Confirmation keyboard specifically for host OS reboot."""
    keyboard = [
        [
            InlineKeyboardButton(f"🔴 Safe Reboot Host OS ({env.upper()})", callback_data=f"reboot_exec_{env}"),
            InlineKeyboardButton("❌ Cancel", callback_data=f"status_{env}"),
        ]
    ]
    return InlineKeyboardMarkup(keyboard)


def get_restart_confirm_keyboard(env: str) -> InlineKeyboardMarkup:
    """Confirmation keyboard specifically for Supabase stack restart."""
    keyboard = [
        [
            InlineKeyboardButton(f"🟢 Yes, Restart Stack ({env.upper()})", callback_data=f"restart_exec_{env}"),
            InlineKeyboardButton("❌ Cancel", callback_data=f"status_{env}"),
        ]
    ]
    return InlineKeyboardMarkup(keyboard)


async def safe_reply(update: Update, text: str, reply_markup: Optional[InlineKeyboardMarkup] = None) -> None:
    """Safely deliver message with Markdown, falling back to plain text on syntax errors."""
    if not update.message:
        return
    try:
        await update.message.reply_text(
            text=text,
            reply_markup=reply_markup,
            parse_mode=ParseMode.MARKDOWN,
            disable_web_page_preview=True,
        )
    except BadRequest as e:
        logger.warning("Markdown formatting failed (%s), delivering as plain text.", e)
        try:
            await update.message.reply_text(
                text=text,
                reply_markup=reply_markup,
                parse_mode=None,
                disable_web_page_preview=True,
            )
        except Exception as ex:
            logger.debug("Failed delivering plain text reply: %s", ex)
    except (TimedOut, NetworkError, TelegramError) as e:
        logger.warning("Network or Telegram delivery glitch in safe_reply: %s", e)


async def safe_edit(query, text: str, reply_markup: Optional[InlineKeyboardMarkup] = None) -> None:
    """Safely edit message with Markdown, ignoring unmodified errors and network glitches."""
    try:
        await query.edit_message_text(
            text=text,
            reply_markup=reply_markup,
            parse_mode=ParseMode.MARKDOWN,
            disable_web_page_preview=True,
        )
    except BadRequest as e:
        if "Message is not modified" not in str(e):
            logger.warning("Failed editing message with Markdown (%s), fallback plain text.", e)
            try:
                await query.edit_message_text(
                    text=text,
                    reply_markup=reply_markup,
                    parse_mode=None,
                    disable_web_page_preview=True,
                )
            except Exception:
                pass
    except (TimedOut, NetworkError, TelegramError) as e:
        logger.warning("Network or Telegram edit glitch in safe_edit: %s", e)

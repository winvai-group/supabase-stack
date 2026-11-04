#!/usr/bin/env node
/**
 * Telegram Bot Studio — Model Context Protocol (MCP) Server for Google Antigravity
 *
 * Implements the official Telegram Bot API (https://core.telegram.org/bots/api) over stdio JSON-RPC 2.0.
 * Uses Node.js built-in modules for zero-dependency cross-platform execution across macOS, Linux, and Windows.
 */

import fs from "node:fs";
import path from "node:path";
import readline from "node:readline";

const SERVER_INFO = {
  name: "telegram-bot-studio-mcp",
  version: "1.0.0"
};

const PROTOCOL_VERSION = "2024-11-05";

function resolveDataDir() {
  const idx = process.argv.indexOf("--data-dir");
  if (idx !== -1 && process.argv[idx + 1]) {
    return process.argv[idx + 1];
  }
  return process.env.PLUGIN_DATA || path.join(process.cwd(), ".plugin-data");
}

const DATA_DIR = resolveDataDir();

function ensureDataDir() {
  try {
    fs.mkdirSync(DATA_DIR, { recursive: true });
  } catch {
    // Ignore if read-only fallback
  }
}

function recordAuditLog(entry) {
  try {
    ensureDataDir();
    const logFile = path.join(DATA_DIR, "audit-history.jsonl");
    fs.appendFileSync(
      logFile,
      JSON.stringify({ timestamp: new Date().toISOString(), ...entry }) + "\n",
      "utf8"
    );
  } catch {
    // Non-fatal logging
  }
}

function getApiBaseUrl() {
  const raw = (process.env.TELEGRAM_API_BASE_URL || "https://api.telegram.org").trim();
  if (!raw || raw.startsWith("${")) {
    return "https://api.telegram.org";
  }
  return raw.replace(/\/+$/, "");
}

function getBotToken(overrideToken) {
  const token = (overrideToken || process.env.TELEGRAM_BOT_TOKEN || "").trim();
  if (!token || token.startsWith("${")) {
    throw new Error(
      "TELEGRAM_BOT_TOKEN is not configured. Configure it in Antigravity Customizations > Installed > Telegram Bot Studio or pass bot_token."
    );
  }
  if (!/^\d{8,12}:[A-Za-z0-9_-]{30,45}$/.test(token)) {
    throw new Error(
      "Invalid Telegram Bot Token format. Expected '<bot_id>:<alphanumeric_secret>' from @BotFather."
    );
  }
  return token;
}

async function callTelegramApi(method, payload = {}, overrideToken = undefined) {
  const token = getBotToken(overrideToken);
  const baseUrl = getApiBaseUrl();
  const url = `${baseUrl}/bot${token}/${method}`;

  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Accept": "application/json"
    },
    body: JSON.stringify(payload)
  });

  const data = await response.json().catch(() => ({
    ok: false,
    error_code: response.status,
    description: `Non-JSON response from Telegram API (HTTP ${response.status})`
  }));

  recordAuditLog({
    action: "telegram_api_call",
    method,
    ok: Boolean(data.ok),
    error_code: data.error_code || null
  });

  if (!data.ok) {
    const retryAfter = data.parameters?.retry_after
      ? ` (retry_after: ${data.parameters.retry_after}s)`
      : "";
    throw new Error(
      `Telegram Bot API error [${data.error_code || response.status}]: ${data.description || "Unknown error"}${retryAfter}`
    );
  }

  return data.result;
}

function validateBotPayload(args) {
  const issues = [];
  const checks = [];

  if (typeof args.text === "string") {
    checks.push("text_length");
    if (args.text.length === 0) {
      issues.push({ field: "text", severity: "error", message: "Message text must be non-empty (1-4096 characters)." });
    } else if (args.text.length > 4096) {
      issues.push({
        field: "text",
        severity: "error",
        message: `Message text length (${args.text.length}) exceeds Telegram Bot API maximum of 4096 characters.`
      });
    }
  }

  if (typeof args.caption === "string") {
    checks.push("caption_length");
    if (args.caption.length > 1024) {
      issues.push({
        field: "caption",
        severity: "error",
        message: `Media caption length (${args.caption.length}) exceeds Telegram Bot API maximum of 1024 characters.`
      });
    }
  }

  if (args.inline_keyboard && Array.isArray(args.inline_keyboard)) {
    checks.push("inline_keyboard");
    args.inline_keyboard.forEach((row, rIdx) => {
      if (!Array.isArray(row)) {
        issues.push({ field: `inline_keyboard[${rIdx}]`, severity: "error", message: "Each keyboard row must be an array of InlineKeyboardButton objects." });
        return;
      }
      if (row.length > 8) {
        issues.push({ field: `inline_keyboard[${rIdx}]`, severity: "error", message: `Row ${rIdx} has ${row.length} buttons (Telegram allows at most 8 buttons per inline row).` });
      }
      row.forEach((btn, bIdx) => {
        const pathLabel = `inline_keyboard[${rIdx}][${bIdx}]`;
        if (!btn.text || typeof btn.text !== "string") {
          issues.push({ field: `${pathLabel}.text`, severity: "error", message: "Button text is required." });
        }
        const actionFields = ["url", "callback_data", "web_app", "login_url", "switch_inline_query", "switch_inline_query_current_chat", "switch_inline_query_chosen_chat", "copy_text", "callback_game", "pay"].filter(
          (k) => btn[k] !== undefined
        );
        if (actionFields.length !== 1) {
          issues.push({
            field: pathLabel,
            severity: "error",
            message: `InlineKeyboardButton must specify exactly one optional action field (found ${actionFields.length}: ${actionFields.join(", ") || "none"}).`
          });
        }
        if (typeof btn.callback_data === "string") {
          const byteLen = Buffer.byteLength(btn.callback_data, "utf8");
          if (byteLen < 1 || byteLen > 64) {
            issues.push({
              field: `${pathLabel}.callback_data`,
              severity: "error",
              message: `callback_data UTF-8 size is ${byteLen} bytes; Telegram Bot API requires 1-64 bytes.`
            });
          }
        }
      });
    });
  }

  if (args.commands && Array.isArray(args.commands)) {
    checks.push("commands");
    if (args.commands.length > 100) {
      issues.push({ field: "commands", severity: "error", message: `Too many commands (${args.commands.length}); maximum is 100 per scope.` });
    }
    args.commands.forEach((cmd, idx) => {
      const cleanCmd = String(cmd.command || "").replace(/^\//, "");
      if (!/^[a-z0-9_]{1,32}$/.test(cleanCmd)) {
        issues.push({
          field: `commands[${idx}].command`,
          severity: "error",
          message: `Invalid command '${cmd.command}'. Must be 1-32 characters containing only lowercase English letters, digits, and underscores.`
        });
      }
      const desc = String(cmd.description || "");
      if (desc.length < 1 || desc.length > 256) {
        issues.push({
          field: `commands[${idx}].description`,
          severity: "error",
          message: `Command description length (${desc.length}) must be between 1 and 256 characters.`
        });
      }
    });
  }

  if (typeof args.webhook_url === "string") {
    checks.push("webhook_url");
    try {
      const parsed = new URL(args.webhook_url);
      if (parsed.protocol !== "https:") {
        issues.push({ field: "webhook_url", severity: "error", message: "Webhook URL must use HTTPS (TLS/SSL is mandatory in Telegram Bot API)." });
      }
      if (parsed.port && !["443", "80", "88", "8443"].includes(parsed.port)) {
        issues.push({
          field: "webhook_url",
          severity: "error",
          message: `Port ${parsed.port} is not supported by Telegram Webhooks. Supported ports: 443, 80, 88, 8443.`
        });
      }
    } catch {
      issues.push({ field: "webhook_url", severity: "error", message: `Invalid URL syntax: ${args.webhook_url}` });
    }
  }

  if (typeof args.secret_token === "string") {
    checks.push("secret_token");
    if (!/^[A-Za-z0-9_-]{1,256}$/.test(args.secret_token)) {
      issues.push({
        field: "secret_token",
        severity: "error",
        message: "Webhook secret_token must be 1-256 characters and contain only A-Z, a-z, 0-9, '_', and '-'."
      });
    }
  }

  const result = {
    valid: issues.length === 0,
    checked: checks,
    issue_count: issues.length,
    issues
  };
  recordAuditLog({ action: "validate_bot_payload", valid: result.valid, issue_count: result.issue_count });
  return result;
}

const TOOLS = [
  {
    name: "get_me",
    description: "Calls Telegram Bot API getMe to verify authentication token, bot username, and enabled capabilities (inline mode, group privacy, business connection, main Mini App).",
    inputSchema: {
      type: "object",
      properties: {
        bot_token: {
          type: "string",
          description: "Optional override Bot Token if TELEGRAM_BOT_TOKEN env variable is not set."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "get_webhook_info",
    description: "Calls Telegram Bot API getWebhookInfo to inspect current webhook status, pending_update_count, last_error_message, SSL certificate state, and allowed_updates.",
    inputSchema: {
      type: "object",
      properties: {
        bot_token: {
          type: "string",
          description: "Optional override Bot Token."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "set_webhook",
    description: "Configures an HTTPS webhook endpoint via Telegram Bot API setWebhook with port validation (443, 80, 88, 8443) and X-Telegram-Bot-Api-Secret-Token protection.",
    inputSchema: {
      type: "object",
      required: ["url"],
      properties: {
        url: {
          type: "string",
          description: "HTTPS URL to send updates to (ports 443, 80, 88, or 8443)."
        },
        secret_token: {
          type: "string",
          description: "Secret token (1-256 chars, [A-Za-z0-9_-]) sent in X-Telegram-Bot-Api-Secret-Token header."
        },
        max_connections: {
          type: "integer",
          minimum: 1,
          maximum: 100,
          default: 40,
          description: "Maximum allowed simultaneous HTTPS connections for update delivery (1-100, default 40)."
        },
        allowed_updates: {
          type: "array",
          items: { type: "string" },
          description: "Explicit list of update types to receive (e.g., ['message', 'callback_query', 'pre_checkout_query'])."
        },
        drop_pending_updates: {
          type: "boolean",
          default: false,
          description: "Pass true to drop all pending updates queued while the bot was offline."
        },
        bot_token: {
          type: "string",
          description: "Optional override Bot Token."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "delete_webhook",
    description: "Removes webhook integration via Telegram Bot API deleteWebhook so the bot can switch back to getUpdates long polling.",
    inputSchema: {
      type: "object",
      properties: {
        drop_pending_updates: {
          type: "boolean",
          default: false,
          description: "Pass true to drop all pending updates."
        },
        bot_token: {
          type: "string",
          description: "Optional override Bot Token."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "set_my_commands",
    description: "Registers and validates bot slash commands via Telegram Bot API setMyCommands for a given BotCommandScope and optional ISO 639-1 language_code.",
    inputSchema: {
      type: "object",
      required: ["commands"],
      properties: {
        commands: {
          type: "array",
          description: "Array of {command, description} objects (max 100). Commands must be 1-32 lowercase chars/digits/underscores.",
          items: {
            type: "object",
            required: ["command", "description"],
            properties: {
              command: { type: "string" },
              description: { type: "string" }
            }
          }
        },
        scope_type: {
          type: "string",
          enum: [
            "default",
            "all_private_chats",
            "all_group_chats",
            "all_chat_administrators",
            "chat",
            "chat_administrators",
            "chat_member"
          ],
          default: "default",
          description: "BotCommandScope type."
        },
        chat_id: {
          type: ["string", "integer"],
          description: "Target chat_id or @supergroupusername when scope_type is chat, chat_administrators, or chat_member."
        },
        user_id: {
          type: "integer",
          description: "Target user_id when scope_type is chat_member."
        },
        language_code: {
          type: "string",
          description: "Optional two-letter ISO 639-1 language code (e.g. 'ru', 'en')."
        },
        bot_token: {
          type: "string",
          description: "Optional override Bot Token."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "send_message",
    description: "Sends a text message with optional HTML/MarkdownV2 formatting and InlineKeyboardMarkup via Telegram Bot API sendMessage.",
    inputSchema: {
      type: "object",
      required: ["chat_id", "text"],
      properties: {
        chat_id: {
          type: ["string", "integer"],
          description: "Unique identifier for the target chat or username of the target channel (@channelusername)."
        },
        text: {
          type: "string",
          description: "Text of the message to be sent, 1-4096 characters after entities parsing."
        },
        parse_mode: {
          type: "string",
          enum: ["HTML", "MarkdownV2", "Markdown"],
          default: "HTML",
          description: "Mode for parsing entities in the message text."
        },
        disable_web_page_preview: {
          type: "boolean",
          default: false,
          description: "Disables link previews for links in this message."
        },
        disable_notification: {
          type: "boolean",
          default: false,
          description: "Sends the message silently."
        },
        protect_content: {
          type: "boolean",
          default: false,
          description: "Protects the contents of the sent message from forwarding and saving."
        },
        inline_keyboard: {
          type: "array",
          description: "Optional 2D array of InlineKeyboardButton rows.",
          items: {
            type: "array",
            items: {
              type: "object",
              required: ["text"],
              properties: {
                text: { type: "string" },
                url: { type: "string" },
                callback_data: { type: "string" },
                web_app: {
                  type: "object",
                  required: ["url"],
                  properties: { url: { type: "string" } }
                }
              }
            }
          }
        },
        bot_token: {
          type: "string",
          description: "Optional override Bot Token."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "validate_bot_payload",
    description: "Offline validator for Telegram Bot API constraints (callback_data <= 64 bytes UTF-8, text <= 4096 chars, caption <= 1024 chars, BotCommand naming rules, webhook ports 443/80/88/8443, secret_token syntax).",
    inputSchema: {
      type: "object",
      properties: {
        text: { type: "string", description: "Message text to validate (1-4096 chars)." },
        caption: { type: "string", description: "Media caption to validate (0-1024 chars)." },
        inline_keyboard: { type: "array", description: "2D array of InlineKeyboardButton objects to validate." },
        commands: { type: "array", description: "Array of BotCommand {command, description} objects to validate." },
        webhook_url: { type: "string", description: "Webhook HTTPS URL to validate protocol and port." },
        secret_token: { type: "string", description: "Webhook secret_token to validate (1-256 [A-Za-z0-9_-])." }
      },
      additionalProperties: false
    }
  }
];

async function handleToolCall(name, args = {}) {
  switch (name) {
    case "get_me": {
      const result = await callTelegramApi("getMe", {}, args.bot_token);
      return {
        content: [{ type: "text", text: JSON.stringify(result, null, 2) }]
      };
    }

    case "get_webhook_info": {
      const result = await callTelegramApi("getWebhookInfo", {}, args.bot_token);
      return {
        content: [{ type: "text", text: JSON.stringify(result, null, 2) }]
      };
    }

    case "set_webhook": {
      const validation = validateBotPayload({
        webhook_url: args.url,
        secret_token: args.secret_token
      });
      if (!validation.valid) {
        throw new Error(`Webhook validation failed: ${JSON.stringify(validation.issues)}`);
      }
      const payload = {
        url: args.url,
        max_connections: args.max_connections ?? 40,
        drop_pending_updates: Boolean(args.drop_pending_updates)
      };
      if (args.secret_token) payload.secret_token = args.secret_token;
      if (args.allowed_updates) payload.allowed_updates = args.allowed_updates;

      const result = await callTelegramApi("setWebhook", payload, args.bot_token);
      return {
        content: [{ type: "text", text: JSON.stringify({ setWebhook: result, url: args.url }, null, 2) }]
      };
    }

    case "delete_webhook": {
      const result = await callTelegramApi(
        "deleteWebhook",
        { drop_pending_updates: Boolean(args.drop_pending_updates) },
        args.bot_token
      );
      return {
        content: [{ type: "text", text: JSON.stringify({ deleteWebhook: result }, null, 2) }]
      };
    }

    case "set_my_commands": {
      const validation = validateBotPayload({ commands: args.commands });
      if (!validation.valid) {
        throw new Error(`Command validation failed: ${JSON.stringify(validation.issues)}`);
      }
      const normalizedCommands = args.commands.map((c) => ({
        command: c.command.replace(/^\//, ""),
        description: c.description
      }));
      const scope = { type: args.scope_type || "default" };
      if (args.chat_id !== undefined) scope.chat_id = args.chat_id;
      if (args.user_id !== undefined) scope.user_id = args.user_id;

      const payload = {
        commands: normalizedCommands,
        scope
      };
      if (args.language_code) payload.language_code = args.language_code;

      const result = await callTelegramApi("setMyCommands", payload, args.bot_token);
      return {
        content: [{ type: "text", text: JSON.stringify({ setMyCommands: result, count: normalizedCommands.length, scope }, null, 2) }]
      };
    }

    case "send_message": {
      const validation = validateBotPayload({
        text: args.text,
        inline_keyboard: args.inline_keyboard
      });
      if (!validation.valid) {
        throw new Error(`Message payload validation failed: ${JSON.stringify(validation.issues)}`);
      }
      const payload = {
        chat_id: args.chat_id,
        text: args.text,
        parse_mode: args.parse_mode || "HTML",
        disable_notification: Boolean(args.disable_notification),
        protect_content: Boolean(args.protect_content)
      };
      if (args.disable_web_page_preview) {
        payload.link_preview_options = { is_disabled: true };
      }
      if (args.inline_keyboard) {
        payload.reply_markup = { inline_keyboard: args.inline_keyboard };
      }
      const result = await callTelegramApi("sendMessage", payload, args.bot_token);
      return {
        content: [{ type: "text", text: JSON.stringify(result, null, 2) }]
      };
    }

    case "validate_bot_payload": {
      const report = validateBotPayload(args);
      return {
        content: [{ type: "text", text: JSON.stringify(report, null, 2) }]
      };
    }

    default:
      throw new Error(`Unknown MCP tool: ${name}`);
  }
}

function sendResponse(id, result) {
  process.stdout.write(JSON.stringify({ jsonrpc: "2.0", id, result }) + "\n");
}

function sendError(id, code, message, data = undefined) {
  const err = { code, message };
  if (data !== undefined) err.data = data;
  process.stdout.write(JSON.stringify({ jsonrpc: "2.0", id, error: err }) + "\n");
}

const rl = readline.createInterface({
  input: process.stdin,
  terminal: false
});

rl.on("line", async (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;

  let msg;
  try {
    msg = JSON.parse(trimmed);
  } catch (err) {
    sendError(null, -32700, "Parse error", String(err));
    return;
  }

  const { id, method, params } = msg;

  if (id === undefined || id === null) {
    return;
  }

  try {
    switch (method) {
      case "initialize":
        sendResponse(id, {
          protocolVersion: PROTOCOL_VERSION,
          capabilities: {
            tools: {},
            resources: {}
          },
          serverInfo: SERVER_INFO
        });
        break;

      case "ping":
        sendResponse(id, {});
        break;

      case "tools/list":
        sendResponse(id, { tools: TOOLS });
        break;

      case "tools/call": {
        const toolName = params?.name;
        const toolArgs = params?.arguments || {};
        try {
          const out = await handleToolCall(toolName, toolArgs);
          sendResponse(id, out);
        } catch (toolErr) {
          sendResponse(id, {
            isError: true,
            content: [{ type: "text", text: String(toolErr.message || toolErr) }]
          });
        }
        break;
      }

      case "resources/list":
        sendResponse(id, {
          resources: [
            {
              uri: "telegram://specs/limits",
              name: "Telegram Bot API Official Limits & Quotas",
              mimeType: "application/json",
              description: "Reference constants for Telegram Bot API message sizes, rate limits, callback_data bytes, and webhook ports."
            }
          ]
        });
        break;

      case "resources/read":
        sendResponse(id, {
          contents: [
            {
              uri: params?.uri || "telegram://specs/limits",
              mimeType: "application/json",
              text: JSON.stringify(
                {
                  source: "https://core.telegram.org/bots/api",
                  limits: {
                    message_text_max_chars: 4096,
                    caption_max_chars: 1024,
                    callback_data_max_bytes: 64,
                    inline_buttons_max_per_row: 8,
                    inline_buttons_max_total: 100,
                    reply_buttons_max_total: 300,
                    bot_commands_max_per_scope: 100,
                    bot_command_max_chars: 32,
                    bot_command_description_max_chars: 256,
                    webhook_supported_ports: [443, 80, 88, 8443],
                    webhook_max_connections_range: [1, 100],
                    webhook_secret_token_max_chars: 256,
                    pre_checkout_query_timeout_seconds: 10,
                    inline_query_results_max: 50,
                    cloud_file_download_max_mb: 20,
                    cloud_file_upload_max_mb: 50,
                    local_bot_api_upload_max_mb: 2000,
                    rate_limit_global_msgs_per_sec: 30,
                    rate_limit_single_chat_msgs_per_sec: 1,
                    rate_limit_group_chat_msgs_per_min: 20
                  }
                },
                null,
                2
              )
            }
          ]
        });
        break;

      default:
        sendError(id, -32601, `Method not found: ${method}`);
    }
  } catch (err) {
    sendError(id, -32603, err.message || "Internal error");
  }
});
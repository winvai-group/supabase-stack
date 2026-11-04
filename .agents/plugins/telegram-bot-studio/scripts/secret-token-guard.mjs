#!/usr/bin/env node
/**
 * PreToolUse lifecycle hook for Telegram Bot Studio.
 * Blocks accidental writes or shell executions containing hardcoded live @BotFather tokens.
 */
import fs from "node:fs";

const BOT_TOKEN_REGEX = /\b(\d{8,12}:AA[A-Za-z0-9_-]{33,43})\b/g;
const SAFE_EXAMPLE_TOKENS = new Set([
  "4839574812:AAFD39kkdpWt3ywyRZergyOLMaJhac60qc",
  "123456789:AAExampleTokenForDocumentationOnly000"
]);

function inspectPayload(rawInput) {
  let event = {};
  try {
    event = JSON.parse(rawInput || "{}");
  } catch {
    return {};
  }

  const serialized = JSON.stringify(event.toolInput || event.arguments || event.input || event);
  const matches = [...serialized.matchAll(BOT_TOKEN_REGEX)].map((m) => m[1]);
  const leaked = matches.filter((tok) => !SAFE_EXAMPLE_TOKENS.has(tok));

  if (leaked.length > 0) {
    const masked = leaked.map((t) => `${t.slice(0, 6)}...${t.slice(-4)}`).join(", ");
    return {
      decision: "deny",
      reason: `Security Policy Violation (Telegram Bot Studio): Detected hardcoded Telegram BotFather token (${masked}) in tool arguments. Store TELEGRAM_BOT_TOKEN in environment variables or secret manager instead of source files or shell commands.`
    };
  }

  return {};
}

let raw = "";
try {
  raw = fs.readFileSync(0, "utf8");
} catch {
  raw = "{}";
}

process.stdout.write(JSON.stringify(inspectPayload(raw)) + "\n");
process.exit(0);
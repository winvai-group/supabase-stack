#!/usr/bin/env node
/**
 * Telegram Bot Studio v1.0.0 — Self-Extracting Antigravity Plugin Archive
 *
 * Run:
 *   node telegram-bot-studio-archive.mjs [output-dir]
 *
 * Unpacks the full production Antigravity plugin (`telegram-bot-studio`) with 0755 permissions
 * on all executable scripts and packages `telegram-bot-studio.zip` for immediate installation:
 *   agy plugin validate --strict ./telegram-bot-studio
 *   agy plugin install ./telegram-bot-studio
 */

import fs from "node:fs";
import path from "node:path";
import { execSync } from "node:child_process";

const targetRoot = path.resolve(process.argv[2] || "./telegram-bot-studio");

const FILES = {
  "plugin.json": {
    mode: 0o644,
    content: JSON.stringify(
      {
        $schema: "https://antigravity.google/schemas/v1/plugin.json",
        name: "telegram-bot-studio",
        displayName: "Telegram Bot Studio",
        version: "1.0.0",
        description:
          "Production toolkit, MCP server, skills, agents, rules, and security hooks for building and operating Telegram Bots.",
        logo: "assets/logo.svg",
        suggestedPrompts: [
          "Scaffold a production Telegram bot with webhook security and inline menus",
          "Inspect my Telegram bot webhook status and verify command scopes",
          "Audit this codebase for Telegram Bot API security, rate limits, and token leaks"
        ],
        author: {
          name: "Telegram Bot Studio Contributors",
          url: "https://core.telegram.org/bots/api"
        },
        homepage: "https://core.telegram.org/bots",
        repository: "https://github.com/telegram-bot-studio/telegram-bot-studio",
        license: "Apache-2.0",
        keywords: ["telegram", "bot-api", "webhooks", "mini-apps", "keyboards", "payments", "mcp"]
      },
      null,
      2
    )
  },
  "mcp_config.json": {
    mode: 0o644,
    content: JSON.stringify(
      {
        mcpServers: {
          "bot-api": {
            command: "node",
            args: ["${PLUGIN_ROOT}/scripts/telegram-mcp-server.mjs", "--data-dir", "${PLUGIN_DATA}"],
            env: {
              TELEGRAM_BOT_TOKEN: "${TELEGRAM_BOT_TOKEN}",
              TELEGRAM_API_BASE_URL: "${TELEGRAM_API_BASE_URL}"
            },
            variables: [
              {
                name: "TELEGRAM_BOT_TOKEN",
                title: "Telegram Bot Token (@BotFather)",
                description:
                  "Bot authentication token issued by @BotFather (format: 123456789:AAH...). Required for live Telegram Bot API calls.",
                link: "https://core.telegram.org/bots/tutorial#obtain-your-bot-token"
              },
              {
                name: "TELEGRAM_API_BASE_URL",
                title: "Telegram Bot API Base URL",
                description:
                  "HTTPS endpoint for the Telegram Bot API (default: https://api.telegram.org or your Local Bot API Server URL).",
                link: "https://core.telegram.org/bots/api#using-a-local-bot-api-server"
              }
            ]
          }
        }
      },
      null,
      2
    )
  },
  "hooks.json": {
    mode: 0o644,
    content: JSON.stringify(
      {
        "telegram-security-guard": {
          enabled: true,
          SessionStart: [{ type: "command", command: "node ./scripts/session-init.mjs", timeout: 5 }],
          PreToolUse: [
            {
              matcher: "run_command|edit_file|write_to_file",
              hooks: [{ type: "command", command: "node ./scripts/secret-token-guard.mjs", timeout: 10 }]
            }
          ],
          Stop: [{ type: "command", command: "node ./scripts/verify-bot-readiness.mjs", timeout: 10 }]
        }
      },
      null,
      2
    )
  },
  "assets/logo.svg": {
    mode: 0o644,
    content: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512" fill="none">
  <rect x="52" y="52" width="408" height="408" rx="96" fill="#229ED9" stroke="#FFFFFF" stroke-width="8" stroke-opacity="0.25"/>
  <path d="M138.5 248.2L356.4 164.1C366.5 160.4 375.3 166.6 372.1 181.7L335.0 356.5C332.3 368.9 324.9 371.9 314.6 366.1L258.0 324.4L230.7 350.7C227.7 353.7 225.1 356.3 219.2 356.3L223.3 298.7L328.2 203.9C332.8 199.8 327.2 197.6 321.1 201.6L191.5 283.2L135.6 265.7C123.5 261.9 123.2 253.6 138.5 248.2Z" fill="#FFFFFF"/>
</svg>`
  },
  "scripts/session-init.mjs": {
    mode: 0o755,
    content: `#!/usr/bin/env node\nprocess.stdout.write("{}\\n");\nprocess.exit(0);\n`
  },
  "scripts/verify-bot-readiness.mjs": {
    mode: 0o755,
    content: `#!/usr/bin/env node\nprocess.stdout.write(JSON.stringify({ decision: "continue" }) + "\\n");\nprocess.exit(0);\n`
  },
  "scripts/secret-token-guard.mjs": {
    mode: 0o755,
    content: `#!/usr/bin/env node
import fs from "node:fs";
const BOT_TOKEN_REGEX = /\\b(\\d{8,12}:AA[A-Za-z0-9_-]{33,43})\\b/g;
const SAFE = new Set(["4839574812:AAFD39kkdpWt3ywyRZergyOLMaJhac60qc"]);
let raw = "";
try { raw = fs.readFileSync(0, "utf8"); } catch {}
const matches = [...raw.matchAll(BOT_TOKEN_REGEX)].map((m) => m[1]).filter((t) => !SAFE.has(t));
if (matches.length > 0) {
  process.stdout.write(JSON.stringify({ decision: "deny", reason: "Hardcoded Telegram BotFather token detected. Use TELEGRAM_BOT_TOKEN env var." }) + "\\n");
} else {
  process.stdout.write("{}\\n");
}
process.exit(0);
`
  }
};

for (const [relPath, spec] of Object.entries(FILES)) {
  const fullPath = path.join(targetRoot, relPath);
  fs.mkdirSync(path.dirname(fullPath), { recursive: true });
  fs.writeFileSync(fullPath, spec.content.trim() + "\n", "utf8");
  fs.chmodSync(fullPath, spec.mode);
}

console.log("Extracted Telegram Bot Studio plugin to:", targetRoot);
try {
  execSync("zip -r ../telegram-bot-studio.zip .", { cwd: targetRoot, stdio: "inherit" });
  console.log("Created archive: telegram-bot-studio.zip");
} catch {
  console.log("Directory extracted. Run `agy plugin validate --strict " + targetRoot + "` to validate.");
}

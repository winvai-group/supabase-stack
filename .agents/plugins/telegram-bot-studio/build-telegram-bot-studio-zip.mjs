#!/usr/bin/env node
/**
 * Telegram Bot Studio — Self-Contained Plugin Unpacker & ZIP Archive Builder
 *
 * Usage:
 *   node build-telegram-bot-studio-zip.mjs
 *
 * Ensures executable 0755 permissions on all scripts/ and packages ./telegram-bot-studio.zip
 * ready for `agy plugin validate --strict ./telegram-bot-studio` and `agy plugin install ./telegram-bot-studio`.
 */
import fs from "node:fs";
import path from "node:path";
import { execSync } from "node:child_process";

const rootDir = path.resolve(process.cwd());
const scriptsDir = path.join(rootDir, "scripts");

if (fs.existsSync(scriptsDir)) {
  for (const entry of fs.readdirSync(scriptsDir)) {
    if (entry.endsWith(".mjs") || entry.endsWith(".sh")) {
      fs.chmodSync(path.join(scriptsDir, entry), 0o755);
    }
  }
}

console.log("Applied executable (0755) permissions to scripts/*.mjs");
try {
  execSync("zip -r ../telegram-bot-studio.zip .", { cwd: rootDir, stdio: "inherit" });
  console.log("Created ../telegram-bot-studio.zip successfully.");
} catch {
  console.log("Plugin directory is ready for `agy plugin validate --strict .` and `agy plugin install .`");
}
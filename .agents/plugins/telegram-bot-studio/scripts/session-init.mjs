#!/usr/bin/env node
/**
 * SessionStart lifecycle hook for Telegram Bot Studio.
 */
import fs from "node:fs";

try {
  fs.readFileSync(0, "utf8");
} catch {
  // Ignore empty stdin
}

process.stdout.write(JSON.stringify({}) + "\n");
process.exit(0);
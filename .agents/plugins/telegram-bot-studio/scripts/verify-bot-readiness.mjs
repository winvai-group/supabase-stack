#!/usr/bin/env node
/**
 * Stop lifecycle hook for Telegram Bot Studio.
 */
import fs from "node:fs";

try {
  fs.readFileSync(0, "utf8");
} catch {
  // Ignore empty stdin
}

process.stdout.write(JSON.stringify({ decision: "continue" }) + "\n");
process.exit(0);
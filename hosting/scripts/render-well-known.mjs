#!/usr/bin/env node
// Renders environment-specific .well-known files for Firebase Hosting (#65).
// Usage: node hosting/scripts/render-well-known.mjs --env <dev|prod> [--out <dir>]
import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const defaultOutDir = path.resolve(scriptDir, "../public/.well-known");

const fail = (message) => {
  process.stderr.write(`render-well-known: ${message}\n`);
  process.exit(1);
};

const hasPlaceholder = (value) => value.includes("REPLACE_ME");

const parseArgs = (argv) => {
  let envName = "";
  let outDir = defaultOutDir;
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--env") {
      envName = argv[++i] ?? "";
    } else if (arg === "--out") {
      outDir = argv[++i] ?? "";
    } else {
      fail(`unknown argument: ${arg}`);
    }
  }
  if (envName !== "dev" && envName !== "prod") {
    fail(`--env must be "dev" or "prod" (got "${envName}")`);
  }
  if (!outDir) {
    fail("--out requires a directory path");
  }
  return { envName, outDir };
};

const normalizeSha256Fingerprint = (raw) => {
  if (hasPlaceholder(raw)) {
    fail("ANDROID_SHA256_FINGERPRINTS must not contain REPLACE_ME");
  }
  const isRawHex = /^[0-9a-fA-F]{64}$/.test(raw);
  const isColonHex = /^([0-9a-fA-F]{2}:){31}[0-9a-fA-F]{2}$/.test(raw);
  if (!isRawHex && !isColonHex) {
    fail(
      `ANDROID_SHA256_FINGERPRINTS entry "${raw}" must be a 64-hex-character SHA-256 fingerprint (with or without colons)`,
    );
  }
  return raw
    .replace(/:/g, "")
    .toUpperCase()
    .match(/.{2}/g)
    .join(":");
};

const { envName, outDir } = parseArgs(process.argv.slice(2));
const appId = (process.env.APP_ID ?? "").trim();
const appleTeamId = (process.env.APPLE_TEAM_ID ?? "").trim();

if (!appId || hasPlaceholder(appId)) {
  fail("APP_ID must be set and must not contain REPLACE_ME");
}
if (appleTeamId && hasPlaceholder(appleTeamId)) {
  fail("APPLE_TEAM_ID must not contain REPLACE_ME");
}
const fingerprints = (process.env.ANDROID_SHA256_FINGERPRINTS ?? "")
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean)
  .map(normalizeSha256Fingerprint);
if (envName === "prod") {
  if (!appleTeamId) {
    fail("APPLE_TEAM_ID is required for prod");
  }
  if (fingerprints.length === 0) {
    fail("ANDROID_SHA256_FINGERPRINTS is required for prod");
  }
}

const aasa = {
  applinks: {
    details: [
      {
        appIDs: appleTeamId ? [`${appleTeamId}.${appId}`] : [],
        components: [{ "/": "/join/*", comment: "Share link (#10)" }],
      },
    ],
  },
};

const assetlinks =
  fingerprints.length > 0
    ? [
        {
          relation: ["delegate_permission/common.handle_all_urls"],
          target: {
            namespace: "android_app",
            package_name: appId,
            sha256_cert_fingerprints: fingerprints,
          },
        },
      ]
    : [];

mkdirSync(outDir, { recursive: true });
writeFileSync(path.join(outDir, "apple-app-site-association"), `${JSON.stringify(aasa, null, 2)}\n`);
writeFileSync(path.join(outDir, "assetlinks.json"), `${JSON.stringify(assetlinks, null, 2)}\n`);

// Checks what Firebase Hosting serves for Share links (#10) and the Privacy policy (#56):
// the two .well-known files, their content type, the /join/<token> fallback page, and /privacy.
// Run: node --test 'hosting/test/*.test.mjs'   (no dependencies)
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, existsSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import path from "node:path";
import vm from "node:vm";

const hosting = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const repo = path.resolve(hosting, "..");
const rendererScript = path.join(hosting, "scripts/render-well-known.mjs");
const config = JSON.parse(readFileSync(path.join(hosting, "firebase.json"), "utf8")).hosting;
const publicDir = path.join(hosting, config.public);
const readPublic = (p) => readFileSync(path.join(publicDir, p), "utf8");

// The app identifiers come from the native projects, so the files can't drift from them.
const gradleBuild = readFileSync(path.join(repo, "app/android/app/build.gradle.kts"), "utf8");
const pbxproj = readFileSync(path.join(repo, "app/ios/Runner.xcodeproj/project.pbxproj"), "utf8");
const androidBaseAppId = gradleBuild.match(/applicationId = "([\w.]+)"/)[1];
const androidFlavorBlock = (flavor) =>
  gradleBuild.match(new RegExp(`create\\("${flavor}"\\)\\s*\\{([\\s\\S]*?)\\n\\s*\\}`))[1];
const androidAppIdFor = (flavor) => {
  const suffix = androidFlavorBlock(flavor).match(/applicationIdSuffix = "([^"]+)"/)?.[1] ?? "";
  return `${androidBaseAppId}${suffix}`;
};
const iosBundleIdFor = (flavor) =>
  readFileSync(path.join(repo, `app/ios/Flutter/${flavor}.xcconfig`), "utf8")
    .match(/^PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([\w.]+)$/m)[1];

const iosBundleId = iosBundleIdFor("prod");
const androidAppId = androidAppIdFor("prod");

const runRenderer = (args, env = {}) =>
  spawnSync(process.execPath, [rendererScript, ...args], {
    env: { PATH: process.env.PATH, ...env },
    encoding: "utf8",
  });

const withTempDir = (fn) => {
  const dir = mkdtempSync(path.join(tmpdir(), "cesta-well-known-"));
  try {
    return fn(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
};

// Firebase Hosting glob: ** matches across slashes, * within one segment.
const globToRegExp = (glob) =>
  new RegExp(
    "^" +
      glob
        .replace(/[.+^${}()|[\]\\]/g, "\\$&")
        .replace(/\*\*/g, "\u0000")
        .replace(/\*/g, "[^/]*")
        .replace(/\u0000/g, ".*") +
      "$",
  );
const headersFor = (url) =>
  Object.fromEntries(
    config.headers
      .filter((h) => globToRegExp(h.source).test(url))
      .flatMap((h) => h.headers.map(({ key, value }) => [key.toLowerCase(), value])),
  );
// What Hosting serves for a URL: a static file wins over rewrites, first matching rewrite next.
const served = (url) => {
  if (existsSync(path.join(publicDir, url))) return { file: url };
  const rewrite = config.rewrites.find((r) => globToRegExp(r.source).test(url));
  return rewrite ?? null;
};

test("apple-app-site-association is JSON served as application/json", () => {
  const url = "/.well-known/apple-app-site-association";
  assert.deepEqual(served(url), { file: url });
  JSON.parse(readPublic(url));
  assert.equal(headersFor(url)["content-type"], "application/json");
});

test("apple-app-site-association opens /join/* in the iOS app", () => {
  const aasa = JSON.parse(readPublic("/.well-known/apple-app-site-association"));
  const [detail] = aasa.applinks.details;
  assert.equal(aasa.applinks.details.length, 1);
  assert.equal(detail.appIDs.length, 1);
  assert.match(detail.appIDs[0], new RegExp(`^[A-Z0-9_]+\\.${iosBundleId.replace(/\./g, "\\.")}$`));
  assert.deepEqual(
    detail.components.map((c) => c["/"]),
    ["/join/*"],
  );
});

test("assetlinks.json is JSON served as application/json", () => {
  const url = "/.well-known/assetlinks.json";
  assert.deepEqual(served(url), { file: url });
  JSON.parse(readPublic(url));
  assert.equal(headersFor(url)["content-type"], "application/json");
});

test("assetlinks.json lets the Android app handle links on this domain", () => {
  const links = JSON.parse(readPublic("/.well-known/assetlinks.json"));
  assert.equal(links.length, 1);
  assert.deepEqual(links[0].relation, ["delegate_permission/common.handle_all_urls"]);
  assert.equal(links[0].target.namespace, "android_app");
  assert.equal(links[0].target.package_name, androidAppId);
  assert.ok(links[0].target.sha256_cert_fingerprints.length >= 1);
});

test("/join/<token> serves the store fallback page, not the API", () => {
  const target = served("/join/abc123");
  assert.ok(target?.destination, "no rewrite for /join/<token>");
  const page = readPublic(target.destination);
  assert.match(page, /<html/i);
  assert.match(page, /apps\.apple\.com/);
  assert.match(page, /play\.google\.com\/store\/apps\/details\?id=/);
  assert.ok(page.includes(androidAppId), "Play Store link must point at the app's package");
  assert.doesNotMatch(page, /e-?mail/i, "Share links come through any channel, not only email");
  assert.equal(served("/api/v1/lists")?.run?.serviceId, "cesta-backend");
});

test("/join/<token> is never cached, so a token isn't kept at the edge", () => {
  assert.match(headersFor("/join/abc123")["cache-control"] ?? "", /no-store/);
});

test("/invite/ links are not served", () => {
  assert.equal(served("/invite/abc123"), null);
});

test("/privacy and /privacy/ rewrite to /privacy.html, not the API", () => {
  for (const url of ["/privacy", "/privacy/"]) {
    const target = served(url);
    assert.equal(target?.destination, "/privacy.html", `expected ${url} to rewrite to /privacy.html`);
  }
  const page = readPublic("/privacy.html");
  assert.match(page, /<html\b/i);
});

test("/privacy provides pt-BR and English sections, language switcher, and light/dark tokens", () => {
  const page = readPublic("/privacy.html");
  assert.match(page, /<html[^>]*\blang="pt-BR"/i, "default document language should be pt-BR");
  assert.match(page, /<(?:article|section|div)[^>]*\blang="pt-BR"/i, "missing pt-BR content block");
  assert.match(page, /<(?:article|section|div)[^>]*\blang="en"/i, "missing English content block");
  assert.match(page, /navigator\.language/, "should detect browser locale like join.html");
  assert.match(page, /<button\b[^>]*>[^<]*Português[^<]*<\/button>/i, "missing Português switcher button");
  assert.match(page, /<button\b[^>]*>[^<]*English[^<]*<\/button>/i, "missing English switcher button");
  assert.match(page, /prefers-color-scheme:\s*dark/i, "missing dark mode styling");
  assert.match(page, /#edf3ea/i, "missing Cesta light alface token");
  assert.match(page, /#0e1a14/i, "missing Cesta dark alface token");
});

test("/privacy discloses collection, storage, account deletion, LGPD rights, and contact in pt-BR and English", () => {
  const page = readPublic("/privacy.html");
  const pt = page.match(/<article[^>]*\blang="pt-BR"[^>]*>([\s\S]*?)<\/article>/i)?.[1] ?? "";
  const en = page.match(/<article[^>]*\blang="en"[^>]*>([\s\S]*?)<\/article>/i)?.[1] ?? "";

  assert.ok(pt.length > 0, "expected pt-BR article content");
  assert.ok(en.length > 0, "expected English article content");

  // pt-BR disclosures
  assert.match(pt, /e-mail/i);
  assert.match(pt, /nome de exibição/i);
  assert.match(pt, /hash/i);
  assert.match(pt, /São Paulo/);
  assert.match(pt, /Firebase Authentication/i);
  assert.match(pt, /Estados Unidos|EUA/);
  assert.match(pt, /IP/i);
  assert.match(pt, /excluir(?: sua)? conta|exclusão de conta/i);
  assert.match(pt, /ex-membro/i);
  assert.match(pt, /30 dias/);
  assert.match(pt, /7 dias/);
  assert.match(pt, /LGPD/);
  assert.match(pt, /privacy@cesta\.tsantana\.dev/);

  // English disclosures
  assert.match(en, /email/i);
  assert.match(en, /display name/i);
  assert.match(en, /hash/i);
  assert.match(en, /São Paulo/);
  assert.match(en, /Firebase Authentication/i);
  assert.match(en, /United States|\bUS\b/);
  assert.match(en, /IP/i);
  assert.match(en, /delete(?: your)? account|account deletion/i);
  assert.match(en, /former member/i);
  assert.match(en, /30 days/);
  assert.match(en, /7 days/);
  assert.match(en, /LGPD/);
  assert.match(en, /privacy@cesta\.tsantana\.dev/);
});

test("/privacy language auto-detection and interactive toggle work across locales", () => {
  const page = readPublic("/privacy.html");
  const scripts = [...page.matchAll(/<script>([\s\S]*?)<\/script>/gi)].map((m) => m[1]);
  assert.ok(scripts.length >= 1, "expected inline language script(s)");

  const runPage = ({ language, search = "" }) => {
    const classes = new Set();
    const makeButton = (lang) => {
      const listeners = {};
      const attrs = { "aria-pressed": String(lang === "pt-BR") };
      return {
        dataset: { lang },
        addEventListener: (ev, fn) => {
          listeners[ev] = fn;
        },
        setAttribute: (k, v) => {
          attrs[k] = v;
        },
        getAttribute: (k) => attrs[k],
        click: () => listeners.click?.(),
      };
    };
    const ptBtn = makeButton("pt-BR");
    const enBtn = makeButton("en");
    const doc = {
      title: "Política de Privacidade — Cesta",
      documentElement: {
        lang: "pt-BR",
        classList: {
          add: (c) => classes.add(c),
          contains: (c) => classes.has(c),
          toggle: (c, force) => (force ? classes.add(c) : classes.delete(c)),
        },
      },
      querySelectorAll: () => [ptBtn, enBtn],
    };
    const sandbox = {
      URLSearchParams,
      navigator: { language },
      window: { location: { search } },
      document: doc,
    };
    for (const code of scripts) vm.runInNewContext(code, sandbox);
    return { doc, ptBtn, enBtn, classes };
  };

  // Portuguese browser defaults to pt-BR and can toggle to English and back
  const ptVisit = runPage({ language: "pt-BR" });
  assert.equal(ptVisit.doc.documentElement.lang, "pt-BR");
  assert.equal(ptVisit.ptBtn.getAttribute("aria-pressed"), "true");
  assert.equal(ptVisit.enBtn.getAttribute("aria-pressed"), "false");

  ptVisit.enBtn.click();
  assert.equal(ptVisit.doc.documentElement.lang, "en");
  assert.equal(ptVisit.classes.has("en"), true);
  assert.equal(ptVisit.enBtn.getAttribute("aria-pressed"), "true");
  assert.equal(ptVisit.ptBtn.getAttribute("aria-pressed"), "false");

  ptVisit.ptBtn.click();
  assert.equal(ptVisit.doc.documentElement.lang, "pt-BR");
  assert.equal(ptVisit.classes.has("en"), false);
  assert.equal(ptVisit.ptBtn.getAttribute("aria-pressed"), "true");

  // Non-Portuguese browser defaults to English
  const enVisit = runPage({ language: "en-US" });
  assert.equal(enVisit.doc.documentElement.lang, "en");
  assert.equal(enVisit.enBtn.getAttribute("aria-pressed"), "true");

  // Unknown ?lang parameter falls back to navigator.language
  const unknownParam = runPage({ language: "en-US", search: "?lang=fr" });
  assert.equal(unknownParam.doc.documentElement.lang, "en");

  // Explicit ?lang=pt overrides an English browser locale
  const explicitPt = runPage({ language: "en-US", search: "?lang=pt-BR" });
  assert.equal(explicitPt.doc.documentElement.lang, "pt-BR");
});

const sampleSha256Raw = "639ce9be9687fcb43ed5dfce080071fe41308c4f38cb08d8cc1636a588168ee3";
const sampleSha256Colon =
  "63:9C:E9:BE:96:87:FC:B4:3E:D5:DF:CE:08:00:71:FE:41:30:8C:4F:38:CB:08:D8:CC:16:36:A5:88:16:8E:E3";
const sampleSha256AltColon =
  "AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99";

test("render-well-known renders prod .well-known files matching native prod app IDs", () => {
  const prodAndroidId = androidAppIdFor("prod");
  const prodIosId = iosBundleIdFor("prod");
  assert.equal(prodAndroidId, prodIosId);

  withTempDir((outDir) => {
    const res = runRenderer(["--env", "prod", "--out", outDir], {
      APP_ID: prodAndroidId,
      APPLE_TEAM_ID: "ABCDE12345",
      ANDROID_SHA256_FINGERPRINTS: ` ${sampleSha256AltColon} , , ${sampleSha256Raw} `,
    });
    assert.equal(res.status, 0, res.stderr);

    const aasa = JSON.parse(readFileSync(path.join(outDir, "apple-app-site-association"), "utf8"));
    assert.deepEqual(aasa, {
      applinks: {
        details: [
          {
            appIDs: [`ABCDE12345.${prodIosId}`],
            components: [{ "/": "/join/*", comment: "Share link (#10)" }],
          },
        ],
      },
    });

    const assetlinks = JSON.parse(readFileSync(path.join(outDir, "assetlinks.json"), "utf8"));
    assert.deepEqual(assetlinks, [
      {
        relation: ["delegate_permission/common.handle_all_urls"],
        target: {
          namespace: "android_app",
          package_name: prodAndroidId,
          sha256_cert_fingerprints: [sampleSha256AltColon, sampleSha256Colon],
        },
      },
    ]);
  });
});

test("render-well-known renders dev .well-known files with credentials and permissive empty fallbacks", () => {
  const devAndroidId = androidAppIdFor("dev");
  const devIosId = iosBundleIdFor("dev");
  assert.equal(devAndroidId, devIosId);
  assert.notEqual(devAndroidId, androidAppIdFor("prod"));

  withTempDir((outDir) => {
    const res = runRenderer(["--env", "dev", "--out", outDir], {
      APP_ID: devAndroidId,
      APPLE_TEAM_ID: "DEVTEAM999",
      ANDROID_SHA256_FINGERPRINTS: sampleSha256Colon.toLowerCase(),
    });
    assert.equal(res.status, 0, res.stderr);

    const aasa = JSON.parse(readFileSync(path.join(outDir, "apple-app-site-association"), "utf8"));
    assert.deepEqual(aasa.applinks.details[0].appIDs, [`DEVTEAM999.${devIosId}`]);

    const assetlinks = JSON.parse(readFileSync(path.join(outDir, "assetlinks.json"), "utf8"));
    assert.equal(assetlinks[0].target.package_name, devAndroidId);
    assert.deepEqual(assetlinks[0].target.sha256_cert_fingerprints, [sampleSha256Colon]);
  });

  withTempDir((outDir) => {
    const res = runRenderer(["--env", "dev", "--out", outDir], {
      APP_ID: devAndroidId,
    });
    assert.equal(res.status, 0, res.stderr);

    const aasa = JSON.parse(readFileSync(path.join(outDir, "apple-app-site-association"), "utf8"));
    assert.deepEqual(aasa, {
      applinks: {
        details: [
          {
            appIDs: [],
            components: [{ "/": "/join/*", comment: "Share link (#10)" }],
          },
        ],
      },
    });

    const assetlinks = JSON.parse(readFileSync(path.join(outDir, "assetlinks.json"), "utf8"));
    assert.deepEqual(assetlinks, []);
  });
});

test("render-well-known rejects invalid --env and missing or placeholder APP_ID", () => {
  withTempDir((outDir) => {
    for (const args of [
      ["--out", outDir],
      ["--env", "staging", "--out", outDir],
    ]) {
      const res = runRenderer(args, { APP_ID: "dev.tsantana.cesta.dev" });
      assert.notEqual(res.status, 0, `expected failure for args ${args.join(" ")}`);
      assert.match(res.stderr, /--env/i);
    }

    for (const envName of ["dev", "prod"]) {
      for (const appId of [undefined, "", "   ", "REPLACE_ME_APP_ID"]) {
        const env = {
          APPLE_TEAM_ID: "ABCDE12345",
          ANDROID_SHA256_FINGERPRINTS: sampleSha256AltColon,
        };
        if (appId !== undefined) env.APP_ID = appId;
        const res = runRenderer(["--env", envName, "--out", outDir], env);
        assert.notEqual(res.status, 0, `expected failure for ${envName} with APP_ID=${appId}`);
        assert.match(res.stderr, /APP_ID/);
      }
    }
  });
});

test("render-well-known fails fast in prod on missing or placeholder signing credentials", () => {
  const prodAppId = androidAppIdFor("prod");
  withTempDir((outDir) => {
    const invalidCases = [
      {
        name: "missing APPLE_TEAM_ID",
        env: { APP_ID: prodAppId, ANDROID_SHA256_FINGERPRINTS: sampleSha256AltColon },
        pattern: /APPLE_TEAM_ID/,
      },
      {
        name: "placeholder APPLE_TEAM_ID",
        env: {
          APP_ID: prodAppId,
          APPLE_TEAM_ID: "REPLACE_ME_APPLE_TEAM_ID",
          ANDROID_SHA256_FINGERPRINTS: sampleSha256AltColon,
        },
        pattern: /APPLE_TEAM_ID/,
      },
      {
        name: "missing ANDROID_SHA256_FINGERPRINTS",
        env: { APP_ID: prodAppId, APPLE_TEAM_ID: "ABCDE12345" },
        pattern: /ANDROID_SHA256_FINGERPRINTS/,
      },
      {
        name: "empty commas ANDROID_SHA256_FINGERPRINTS",
        env: { APP_ID: prodAppId, APPLE_TEAM_ID: "ABCDE12345", ANDROID_SHA256_FINGERPRINTS: " , , " },
        pattern: /ANDROID_SHA256_FINGERPRINTS/,
      },
      {
        name: "placeholder ANDROID_SHA256_FINGERPRINTS",
        env: {
          APP_ID: prodAppId,
          APPLE_TEAM_ID: "ABCDE12345",
          ANDROID_SHA256_FINGERPRINTS: `${sampleSha256AltColon},REPLACE_ME_SHA256_FINGERPRINT`,
        },
        pattern: /ANDROID_SHA256_FINGERPRINTS/,
      },
    ];

    for (const c of invalidCases) {
      const res = runRenderer(["--env", "prod", "--out", outDir], c.env);
      assert.notEqual(res.status, 0, `expected prod failure for ${c.name}`);
      assert.match(res.stderr, c.pattern, `expected stderr for ${c.name}`);
    }
  });
});

test("render-well-known rejects placeholder and malformed signing credentials even in dev", () => {
  const devAppId = androidAppIdFor("dev");
  withTempDir((outDir) => {
    const resApple = runRenderer(["--env", "dev", "--out", outDir], {
      APP_ID: devAppId,
      APPLE_TEAM_ID: "REPLACE_ME_APPLE_TEAM_ID",
    });
    assert.notEqual(resApple.status, 0);
    assert.match(resApple.stderr, /APPLE_TEAM_ID/);

    for (const bad of [
      "REPLACE_ME_SHA256_FINGERPRINT",
      "c8d2c832f5295e8b09960fa75557af96c24a50b8", // SHA-1 (40 hex chars)
      "AA:BB:CC", // truncated
      "ZZ".repeat(32), // non-hex
    ]) {
      const resAndroid = runRenderer(["--env", "dev", "--out", outDir], {
        APP_ID: devAppId,
        ANDROID_SHA256_FINGERPRINTS: bad,
      });
      assert.notEqual(resAndroid.status, 0, `expected failure for ${bad}`);
      assert.match(resAndroid.stderr, /ANDROID_SHA256_FINGERPRINTS/);
    }
  });
});

test("native dev and prod app IDs match across Android, iOS xcconfigs, and Xcode project", () => {
  const expectedByFlavor = {
    dev: "dev.tsantana.cesta.dev",
    prod: "dev.tsantana.cesta",
  };

  for (const [flavor, expectedId] of Object.entries(expectedByFlavor)) {
    assert.equal(androidAppIdFor(flavor), expectedId, `Android ${flavor} applicationId mismatch`);
    assert.equal(iosBundleIdFor(flavor), expectedId, `iOS ${flavor}.xcconfig bundle ID mismatch`);

    for (const mode of ["Debug", "Release", "Profile"]) {
      const configName = `${mode}-${flavor}`;
      const match = pbxproj.match(
        new RegExp(
          `baseConfigurationReference = [^;]+/\\* ${configName}\\.xcconfig \\*/;[\\s\\S]*?PRODUCT_BUNDLE_IDENTIFIER = ([\\w.]+);[\\s\\S]*?name = "${configName}";`,
        ),
      );
      assert.ok(match, `missing Runner build configuration ${configName} in project.pbxproj`);
      assert.equal(match[1], expectedId, `project.pbxproj ${configName} bundle ID mismatch`);
    }
  }
});

test("native dev and prod configs each claim only their own Share link host", () => {
  const manifest = readFileSync(path.join(repo, "app/android/app/src/main/AndroidManifest.xml"), "utf8");
  const autoVerifyFilters = [...manifest.matchAll(/<intent-filter\b[^>]*android:autoVerify="true"[^>]*>([\s\S]*?)<\/intent-filter>/g)];
  assert.equal(autoVerifyFilters.length, 1, "expected exactly one autoVerify intent-filter");
  const dataTags = [...autoVerifyFilters[0][1].matchAll(/<data\b[^>]*>/g)].map((m) => m[0]);
  assert.equal(dataTags.length, 1, "expected a single <data> element in App Links intent-filter");
  assert.match(dataTags[0], /android:scheme="https"/);
  assert.match(dataTags[0], /android:host="\$\{appLinkHost\}"/);
  assert.match(dataTags[0], /android:pathPrefix="\/join\/"/);

  const expectedHostByFlavor = {
    dev: "cesta-dev.tsantana.dev",
    prod: "cesta.tsantana.dev",
  };

  for (const [flavor, expectedHost] of Object.entries(expectedHostByFlavor)) {
    const androidHosts = [
      ...androidFlavorBlock(flavor).matchAll(/manifestPlaceholders\["appLinkHost"\]\s*=\s*"([^"]+)"/g),
    ].map((m) => m[1]);
    assert.deepEqual(androidHosts, [expectedHost], `Android ${flavor} must claim only ${expectedHost}`);

    const xcconfig = readFileSync(path.join(repo, `app/ios/Flutter/${flavor}.xcconfig`), "utf8");
    const entitlementsRel = xcconfig.match(/^CESTA_ENTITLEMENTS\s*=\s*(\S+)$/m)?.[1];
    assert.equal(entitlementsRel, `Runner/Runner-${flavor}.entitlements`);

    const entitlements = readFileSync(path.join(repo, "app/ios", entitlementsRel), "utf8");
    const domainsBlock = entitlements.match(
      /<key>com\.apple\.developer\.associated-domains<\/key>\s*<array>([\s\S]*?)<\/array>/,
    )?.[1];
    assert.ok(domainsBlock, `missing associated-domains array in ${entitlementsRel}`);
    const domains = [...domainsBlock.matchAll(/<string>([^<]+)<\/string>/g)].map((m) => m[1]);
    assert.deepEqual(domains, [`applinks:${expectedHost}`], `iOS ${flavor} must claim only ${expectedHost}`);
  }
});

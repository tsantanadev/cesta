// Checks what Firebase Hosting serves for Share links (#10) and the Privacy policy (#56):
// the two .well-known files, their content type, the /join/<token> fallback page, and /privacy.
// Run: node --test 'hosting/test/*.test.mjs'   (no dependencies)
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";
import vm from "node:vm";

const hosting = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const repo = path.resolve(hosting, "..");
const config = JSON.parse(readFileSync(path.join(hosting, "firebase.json"), "utf8")).hosting;
const publicDir = path.join(hosting, config.public);
const readPublic = (p) => readFileSync(path.join(publicDir, p), "utf8");

// The app identifiers come from the native projects, so the files can't drift from them.
const iosBundleId = readFileSync(path.join(repo, "app/ios/Runner.xcodeproj/project.pbxproj"), "utf8")
  .match(/PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);/)[1];
const androidAppId = readFileSync(path.join(repo, "app/android/app/build.gradle.kts"), "utf8")
  .match(/applicationId = "([\w.]+)"/)[1];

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

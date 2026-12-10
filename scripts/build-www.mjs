// Builds www/, the copy of the game that ships inside the iOS app.
//
// The game itself stays exactly as it is in index.html (the GitHub Pages version). This script copies it and
// makes the few changes an app needs to work with no network:
//   - the Google Fonts stylesheet is swapped for the copies bundled in native-shell/fonts
//   - the Content-Security-Policy no longer allows the Google Fonts hosts, and allows the bundled fonts
//   - the service worker is not registered (the app has every file already, and iOS apps can't use one)
// Each change must match exactly once, so if index.html changes in a way this script doesn't expect,
// the build stops with a clear message instead of shipping something broken.
//
// Run it with:  npm run build   (or npm run ios:sync, which also copies www/ into the Xcode project)

import { readFileSync, writeFileSync, rmSync, mkdirSync, cpSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(root, "www");

function replaceOnce(html, label, find, replacement) {
  const count = typeof find === "string" ? html.split(find).length - 1 : (html.match(new RegExp(find.source, find.flags.includes("g") ? find.flags : find.flags + "g")) || []).length;
  if (count !== 1) {
    console.error(`build-www: expected to find ${label} exactly once in index.html, found it ${count} times.`);
    console.error("index.html has changed in a way this script does not expect; update scripts/build-www.mjs.");
    process.exit(1);
  }
  return html.replace(find, replacement);
}

let html = readFileSync(join(root, "index.html"), "utf8");

html = replaceOnce(html, "the Google Fonts stylesheet link",
  /<link href="https:\/\/fonts\.googleapis\.com\/css2\?[^"]*" rel="stylesheet">/,
  '<link href="fonts/fonts.css" rel="stylesheet">');

html = replaceOnce(html, "the CSP style-src", " https://fonts.googleapis.com;", ";");
html = replaceOnce(html, "the CSP font-src", "font-src https://fonts.gstatic.com;", "font-src 'self';");

html = replaceOnce(html, "the service worker registration",
  /<script>\s*if \("serviceWorker" in navigator\) \{[\s\S]*?<\/script>\s*/,
  "");

// Nothing should be left pointing at the network.
const remote = html.match(/https?:\/\/(fonts\.googleapis\.com|fonts\.gstatic\.com)[^\s"')]*/g);
if (remote) {
  console.error("build-www: index.html still references Google Fonts after the rewrite:", remote.slice(0, 3));
  process.exit(1);
}

rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
writeFileSync(join(out, "index.html"), html);
cpSync(join(root, "icons"), join(out, "icons"), { recursive: true });
cpSync(join(root, "manifest.webmanifest"), join(out, "manifest.webmanifest"));
cpSync(join(root, "native-shell", "fonts"), join(out, "fonts"), { recursive: true });

if (!existsSync(join(out, "fonts", "fonts.css"))) {
  console.error("build-www: native-shell/fonts/fonts.css is missing.");
  process.exit(1);
}
console.log(`build-www: wrote ${out} (${(html.length / 1024 / 1024).toFixed(2)} MB index.html)`);

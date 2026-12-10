// Draws the iOS app icon and launch screen from native-shell/art/icon.svg.
// The PNGs it makes are committed, so this only needs running when the artwork changes.
// Needs Playwright with Chromium (npx playwright install chromium) and ImageMagick (to drop the alpha
// channel, which App Store icons must not have).
//
//   npm run ios:assets

import { readFileSync, copyFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const svg = readFileSync(join(root, "native-shell/art/icon.svg"), "utf8");
const assets = join(root, "ios/App/App/Assets.xcassets");
const BG = "#F4F2FB";

async function render(html, size, file) {
  const page = await browser.newPage({ viewport: { width: size, height: size }, deviceScaleFactor: 1 });
  await page.setContent(html);
  await page.screenshot({ path: file, omitBackground: false });
  await page.close();
  execFileSync("convert", [file, "-background", BG, "-alpha", "remove", "-alpha", "off", file]);
}

const browser = await chromium.launch();

// App icon: 1024x1024, square and full-bleed.
const iconFile = join(assets, "AppIcon.appiconset/AppIcon-512@2x.png");
await render(`<style>html,body{margin:0}svg{display:block;width:1024px;height:1024px}</style>${svg}`, 1024, iconFile);

// Launch screen: the icon, with iOS-style rounded corners, centred on the game's background colour.
// The storyboard fills the screen with this square, so only its middle shows on a phone: keep the art small.
const icon = svg.replace(/width="1024" height="1024"/, 'width="520" height="520"');
const splash = `<style>
  html,body{margin:0;width:2732px;height:2732px;background:${BG};display:flex;align-items:center;justify-content:center}
  .i{width:520px;height:520px;border-radius:116px;overflow:hidden;box-shadow:0 40px 90px -30px rgba(58,36,170,.45)}
  svg{display:block}
</style><div class="i">${icon}</div>`;
const splashFile = join(assets, "Splash.imageset/splash-2732x2732.png");
await render(splash, 2732, splashFile);
copyFileSync(splashFile, join(assets, "Splash.imageset/splash-2732x2732-1.png"));
copyFileSync(splashFile, join(assets, "Splash.imageset/splash-2732x2732-2.png"));

await browser.close();
console.log("make-assets: wrote the app icon and launch screen images");

# BYTELIFE

A life simulation game that runs in the browser and installs as an app.

**Play:** https://linkplayt.github.io/ByteLife/

## Install it like an app
- **iPhone/iPad (Safari):** Share → *Add to Home Screen*
- **Android (Chrome):** menu ⋮ → *Install app* / *Add to Home screen*
- **Desktop (Chrome/Edge):** click the install icon in the address bar

Once installed it works offline. Your game saves automatically on the device and picks up where you left off when you reopen it (Start a new life is in Settings ⚙).

## Updating the game
Edit `index.html`, bump `CACHE` in `sw.js` (e.g. `ledger-v2`), and push to `main`.
GitHub Actions redeploys automatically.

## Copyright
© 2026 LinKPlayt. All rights reserved. The game is free to play at the link above, but the code and content may not be copied, modified or re-hosted without permission. See [LICENSE](LICENSE).

## iOS app
The `ios/` folder is a native iOS app (built with [Capacitor](https://capacitorjs.com)) that ships the game inside it, so it runs with no internet connection.

**Build it (on a Mac with Xcode 26 and Node 24):**
```
npm install
npm run ios:sync     # builds www/ from index.html and copies it into the Xcode project
npm run ios:open     # opens Xcode; pick a simulator or your iPhone and press Run
```
Run `npm run ios:sync` again after every change to `index.html`, then rebuild in Xcode. To ship an update to the App Store, also raise the version and build number in Xcode (target App → General).

**What the app version changes**, all done by `scripts/build-www.mjs` on a copy (index.html itself is untouched):
- the fonts come from `native-shell/fonts` instead of Google Fonts
- the service worker is left out

**Saves:** the game still saves to localStorage, and the app also keeps a copy of every save in its own files (`ios/App/App/CapacitorView.swift`). iOS can clear a web view's storage when a phone runs low on space; if that happens, the app puts the save back before the game starts. The copy is included in iCloud/device backups.

**Icon and launch screen:** drawn from `native-shell/art/icon.svg` by `npm run ios:assets` (needs Playwright and ImageMagick). The PNGs are committed, so you only need this when the art changes.

**Bundle ID:** `com.linkplayt.bytelife`, set in `capacitor.config.json` and in Xcode. Change both before your first App Store upload if you want a different one.

The **iOS build** workflow in GitHub Actions builds the app for the simulator, runs it, and saves a screenshot. It never signs or uploads anything.

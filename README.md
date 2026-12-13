<img src="assets/icon.png" width="128" alt="Update My Spool logo" />

# Update My Spool

A filament library for the **Bambu Lab A1 mini** that keeps itself up to date: load and unload filament from your browser, watch the printer, and every print takes its grams off the right spool.

This repo holds the **releases** and the installer. The source code is kept in a separate private repository.

## Install (macOS)

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/TotallyIndecisive/UMS-releases/main/install.sh | bash
```

Then open **Update My Spool** from your home folder's **Applications**, Launchpad or Spotlight. It runs in the background and opens in your browser at <http://localhost:4560>. Allow **Local Network** access when macOS asks, so it can reach your printer.

While it runs, a spool icon sits in the menu bar: click it to see the current print and the loaded spool, check for updates, turn on notifications or Open at Login, or **Quit**.

**Needs:** macOS 12 or newer and Node.js 20+ (the installer offers to install it with Homebrew). The menu bar is built with Apple's command line tools (`xcode-select --install`); without them the app still works, without the menu bar.

## Android

The Android app (phones and tablets, Android 7 or newer) is in the releases named **Update My Spool for Android** (tags `android-v…`). On the phone, open the newest one, tap `update-my-spool-android-<version>.apk` and open the download:

1. Allow **Install unknown apps** for your browser or My Files when asked.
2. Samsung: if the install is blocked, turn off **Settings › Security › Auto Blocker** (you can turn it back on afterwards).
3. If Play Protect warns about an unknown developer, tap **Install anyway**.

To update, install the newer APK over the old one; your library stays. Check a download with `SHA256SUMS` in the same release.

## Update

The app tells you when there's a new version (a small pill, bottom left) and updates itself with one click, after backing up your library. Running the install command again also updates.

## Options

Add options after `bash -s --`, for example:

```bash
curl -fsSL https://raw.githubusercontent.com/TotallyIndecisive/UMS-releases/main/install.sh | bash -s -- --import ~/old-copy/data
```

| Option | What it does |
|---|---|
| `--import <folder>` | Copy your library and settings from an earlier copy's `data` folder |
| `--version 0.16.0` | Install a specific version instead of the latest |
| `--uninstall` | Remove the app (and Open at Login), keep your library |
| `--uninstall --purge` | Remove the app and delete your library, settings and backups |
| `--no-open` | Don't open the app when the install finishes |

## Where things are

| What | Where |
|---|---|
| The app you click | `~/Applications/Update My Spool.app` |
| Your library, settings, sign-in token | `~/Library/Application Support/Update My Spool/data` |
| Backups before each update | `~/Library/Application Support/Update My Spool/backups` |
| Port and Wi-Fi sharing | `~/Library/Application Support/Update My Spool/config.env` |
| Log | `~/Library/Logs/Update My Spool/server.log` |

## Releases

Each [release](https://github.com/TotallyIndecisive/UMS-releases/releases) has `update-my-spool-<version>.zip` and `SHA256SUMS`. The installer and the app check the checksum before installing.

Not affiliated with or endorsed by Bambu Lab. It uses unofficial printer and cloud interfaces that can change at any time. MIT licensed.

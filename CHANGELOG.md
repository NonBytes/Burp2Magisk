# Changelog

## 1.2.1

- Stop persisting the last-used **Project Name** across app launches so new sessions always start clean and avoid accidentally tagging a new certificate with a previous engagement's name.
- Add `SECURITY.md` security policy.

## 1.2.0

- Add a required **Project Name** field above the certificate card. It is woven into the
  Magisk module's id and display name (e.g. `Burp CA - Client ABC Pentest (<hash>)`), so
  certificates for different engagements install as separate modules and are easy to tell
  apart in the Magisk app's module list. The last-used project name is remembered between
  launches. The project text is passed to the packaging script as plain data (via `printf`,
  never a shell heredoc) and has its control characters, including newlines, stripped before
  use, so it can neither execute shell syntax nor corrupt `module.prop`'s one-key-per-line format.
- Add **Fetch Burp** Quick Action to download `/cert` directly from a local Burp Proxy listener
  (bypassing macOS system proxy settings) and auto-detect the project name from open local
  Burp Pro `.burp` files via `lsof`.
- Replace path-only Recent files with a **Saved Certs** vault (`~/Library/Application Support/Burp2Magisk/SavedCerts/`)
  storing copies of validated public CA certificates as `filename (project) - yyyy-MM-dd`, with
  per-item delete and Clear All controls.
- Document software and ADB requirements in `README.md` and refresh the app screenshot.

## 1.1.1

- Add a standard macOS main menu (`App`, `File`, `Window`) so system keyboard shortcuts (`⌘Q`, `⌘W`, `⌘O`, `⌘H`, `⌘M`) work properly.
- Center-align text and headers inside the four dashboard metric cards, fix the idle `CA Status` shield icon, and replace the raw `subject_hash_old` caption with `Android CA hash`.
- Update the README screenshot.

## 1.1.0

- Redesign the macOS interface into a modern single-window dashboard with a light/dark indigo-lavender theme, live metric cards (`CA Status`, `Expiration`, `Subject Hash`, `ADB Device`), contextual status banner, and pastel Quick Actions tiles.
- Switch all UI copy, dialogs, tooltips, and validation errors to English.
- Focus on a streamlined single-certificate workflow with live subject, expiration, format/size, and Android hash (`<subject_hash_old>.0`) preview.
- Allow one-click **Install via ADB** directly after selecting a valid certificate (automatically builds into a temporary ZIP, pushes via `adb`, runs `magisk --install-module`, and cleans up). Re-checks connected devices when returning to the app window; reboot remains an explicit opt-in confirmation.
- Remember recently used certificates in the **Recent** menu.
- Prevent quitting mid-build or mid-ADB install, harden `adb devices` parsing and relative-path handling, and bundle only explicit `ModuleTemplate` files during builds.
- Removed the GitHub Actions CI workflow; run `./scripts/test.sh` and `./build.sh` locally instead.

## 1.0.1

- Split application lifetime, window/UI components and module packaging into focused Swift files.
- Extract a testable packaging service with disk-backed logs and bounded error details.
- Add integration checks, shared Swift formatting and contributor documentation.
- Update Xcode build to compile the new source structure; add a GitHub Actions CI workflow.
- Drop Intel (x86_64) support; `build.sh` now produces an arm64-only (Apple Silicon) app.

The app does not install certificates on macOS or deploy modules to Android automatically.
The release is ad hoc signed and is not Apple notarized. Android compatibility depends on
the device, ROM and Magisk configuration. Certificate pinning is not bypassed.

## 1.0.0

- Native macOS Swift/AppKit interface in Thai, with certificate drag and drop.
- Converts DER/PEM CA certificates to PEM and Android legacy subject-hash filenames.
- Requires Basic Constraints CA:TRUE; rejects malformed files and certificate bundles.
- Exports a Magisk module ZIP with the project's own system/Conscrypt overlay scripts.
- Orange and green Burp2Magisk icon, including reproducible Swift artwork generator.
- Universal macOS app for Intel and Apple Silicon; macOS 12 or newer.

The app does not install certificates on macOS or deploy modules to Android automatically.
The release is ad hoc signed and is not Apple notarized. Android compatibility depends on
the device, ROM and Magisk configuration. Certificate pinning is not bypassed.

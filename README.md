<div align="center">

<img src="icons/icon-1024.png" width="120" alt="Private Diary icon" />

# Private Diary

**A private, ad-free diary app for Android — no ads, no account, no internet permission.**

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Android](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)](https://www.android.com)
[![Version](https://img.shields.io/badge/version-1.3.0-B0542C)](https://github.com/sourabh1607/private-diary/releases/tag/v1.3.0)
[![License](https://img.shields.io/badge/license-all%20rights%20reserved-lightgrey)](#license)

### [⬇ Download the APK](https://github.com/sourabh1607/private-diary/releases/download/v1.3.0/private-diary-v1.3.0.apk) &nbsp;·&nbsp; [▶ Watch the tutorial video](https://github.com/sourabh1607/private-diary/releases/download/v1.1.0/private-diary-tutorial.mp4)

</div>

Private Diary is a personal project by [Sourabh Kumar](https://github.com/sourabh1607): a focused journaling app that keeps entries entirely on the device, protected by a PIN with optional biometric unlock, and backs up to a dated ZIP file in your own Google Drive or Files. There is no sign-in inside the app and no network access at all — the release build does not request the internet permission.

## Table of contents

- [Features](#features)
- [Download and install](#download-and-install)
- [Tutorial](#tutorial)
- [How backup and restore work](#how-backup-and-restore-work)
- [Tech stack](#tech-stack)
- [Architecture](#architecture)
- [Testing](#testing)
- [Build from source](#build-from-source)
- [Security and privacy](#security-and-privacy)
- [Limitations and roadmap](#limitations-and-roadmap)
- [Author](#author)
- [License](#license)

## Features

- **Block editor** — an entry is an ordered list of text and photo blocks, so a photo sits exactly between two paragraphs. Blocks can be reordered; text blocks support heading/quote styles, bold, and italic.
- **Lock** — 4–6 digit PIN on launch and on return from the background, wrong-PIN delays, optional fingerprint/face unlock, change PIN in Settings.
- **Organisation** — mood, tags, favourite, pin, archive, and trash (restore or delete permanently).
- **Search and filters** — full-text search across title, body, and tags; filter by favourites, archived, tag, or mood.
- **Calendar** — month view with entry/mood markers; tap a day to see its entries.
- **Themes** — warm paper (light), dark, and eye-comfort sepia.
- **Export** — all entries as plain text (TXT), or a diary-book PDF (A4, photos in place, page numbers, full-colour emoji rendered with the device emoji font, Devanagari support); single entries export as TXT/PDF too.
- **Manual backup** — one dated ZIP containing entries and photos, saved through Android's system save dialog to Google Drive or Files, or shared through the share sheet.
- **Preview-first restore** — import shows entry/photo counts, date range, and duplicates before anything is written; merging is by entry ID, the newer version wins, and existing entries are never deleted.

## Download and install

**[Download Private Diary v1.3.0 APK](https://github.com/sourabh1607/private-diary/releases/download/v1.3.0/private-diary-v1.3.0.apk)** (62 MB, Android 7.0+)

1. Download the APK to your phone.
2. Open it from Files/Downloads and allow installation from that source when Android asks ("Install unknown apps") — standard for apps installed outside the Play Store.
3. Open **Private Diary** and set a 4–6 digit PIN. There is no PIN recovery, so keep a backup ZIP somewhere safe.
4. Optional: enable fingerprint/face unlock in Settings.

Updating: install the newer APK over the existing app (same signing key); entries and PIN are preserved.

## Tutorial

**[Watch the 86-second tutorial video](https://github.com/sourabh1607/private-diary/releases/download/v1.1.0/private-diary-tutorial.mp4)** — install, PIN setup, writing with photos, search and calendar, themes, export, backup to Drive, and restore.

## How backup and restore work

Backup is deliberately manual and account-free: the app never signs in to anything and cannot access the network.

**Back up**

1. Settings → **Save backup to Drive / Files**.
2. In Android's save dialog, choose **Google Drive** (using your own account in the Drive app) and a private folder, or choose Downloads.
3. The file is saved with a dated name, e.g. `private-diary-backup-2026-12-22.zip`. Cancelling writes nothing.
4. Alternatively, Settings → **Share backup ZIP** sends the same file through the share sheet.

**Restore**

1. Install Private Diary on the new phone and set your PIN.
2. Settings → **Import backup ZIP or TXT** and pick the newest backup ZIP from Drive or Files.
3. Review the preview (counts, date range, duplicates), then tap **Restore**. Entries and photos merge in safely.

Settings shows when the last backup was saved or shared, as a reminder to back up regularly.

## Tech stack

| Area | Technology |
| --- | --- |
| Framework | Flutter / Dart (Material UI) |
| Local database | SQLite via `sqflite` |
| Secure settings | `flutter_secure_storage` (PIN hash and app settings) |
| Biometrics | `local_auth` |
| Photos | `image_picker` |
| Backup files | `archive` (ZIP), `file_picker` (Android Storage Access Framework), `share_plus` |
| Export | `pdf` (diary-book PDF), plain-text writer |
| Hashing | `crypto` (PIN hashing) |
| Tests | `flutter_test`, `integration_test`, Firebase Test Lab |

## Architecture

The app is a single Flutter codebase with a small, layered structure:

- **`lib/models.dart`** — entry model and the ordered block model (text/photo blocks serialised as JSON), plus TXT/ZIP import-export formats and duplicate detection.
- **`lib/db.dart`** — SQLite persistence for entries and attachments.
- **`lib/app_state.dart`** — application state: entries, filters, theme, lock state, backup bookkeeping.
- **`lib/services.dart`** — PIN/biometric handling, export generation, backup ZIP creation, and import/restore merging.
- **`lib/screens.dart` / `lib/screens2.dart`** — home, editor, calendar, entry view, lock screen, and settings.
- **`lib/main.dart`** — app entry point and theme wiring.

Key design decisions:

- **Block model over rich-text deltas** — an entry is a deterministic ordered list of blocks, which makes photo placement exact, storage simple, and export/import lossless.
- **Offline by construction** — no backend, no account system, and no internet permission in the release build; cloud storage is reached only through Android's system file picker, under the user's own account.
- **Preview-first import** — parsing and duplicate detection run before any write, so a restore can never silently overwrite or delete data.

## Testing

- **Unit tests** (`flutter test`, 8/8 passing): block JSON round-trip with a photo between paragraphs, TXT export/import round-trip, flexible date-header parsing, duplicate detection, backup ZIP round-trip including attachment bytes, and rejection of foreign ZIP files.
- **Integration test** (`integration_test/app_test.dart`): fresh-install flow — set PIN, create and save an entry, verify it in the list, and verify the backup option in Settings.
- **Device verification**: the integration test and a Robo crawl were run on Firebase Test Lab virtual devices (Pixel 5 / API 30 and Medium Phone Arm / API 35) and passed with no crashes.
- **Static analysis**: `flutter analyze` reports no issues.

## Build from source

Requires Flutter (stable) and the Android SDK.

```bash
git clone https://github.com/sourabh1607/private-diary.git
cd private-diary
flutter pub get
flutter test
flutter build apk --release
```

Release signing reads `signing/key.properties` if present (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`); signing material is not part of this repository. Without it, the release build falls back to the debug key, which installs fine for testing but cannot update an APK signed with the release key.

## Security and privacy

- **No network access** — the release build does not request the internet permission and makes no network calls. There are no ads, analytics, or trackers.
- **No account** — nothing to sign up for; the app holds no credentials for any cloud service.
- **PIN and biometrics** — the app locks on launch and on return from the background, with delays after wrong PIN attempts. The PIN hash and settings are kept in Android secure storage.
- **Data ownership** — entries can be exported at any time as TXT, PDF, or a complete backup ZIP; nothing is locked into a proprietary cloud.

## Limitations and roadmap

- **Manual backup** — backup is user-initiated rather than automatic sync, by design: it keeps the app account-free and offline. Saving a backup ZIP regularly is recommended.
- **Readable backup files** — the backup ZIP and TXT/PDF exports are standard readable files and are not additionally encrypted. Store them in a private folder and do not share their links.
- **Database encryption** — entries are stored in SQLite behind the PIN lock; the database file itself is not additionally encrypted in this version. Encrypted storage (SQLCipher) is on the roadmap.
- **PDF typography** — PDF export embeds Unicode fonts and renders emoji in colour using the device emoji font; scripts beyond Latin and Devanagari may fall back to a monochrome emoji font. TXT and ZIP exports preserve content exactly.
- **Planned** — encrypted local storage, encrypted backup option, reminders, and voice/video notes.

## Author

**Sourabh Kumar** — [github.com/sourabh1607](https://github.com/sourabh1607)

## License

All rights reserved. This repository is published for portfolio and evaluation purposes; no license is granted for redistribution or commercial use.

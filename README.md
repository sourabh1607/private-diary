# Private Diary (v1.1)

A no-ads, offline Android diary for two people, each with a **separate
private diary**: install the same APK on both phones, each person sets their
own PIN and keeps their own backup ZIP. Diaries never mix. Original name,
icon and artwork — inspired by the features of the "My Diary" app, not a
copy of its branding or assets.

**No sign-in, no Google account inside the app, no internet permission.**
The app makes zero network calls. Backup is manual: you save the backup ZIP
into your own Google Drive folder (or Files/Downloads) yourself, and import
it back on a new phone. No OAuth, no Google Cloud project, nothing to set
up — on any phone, ever.

Package: `com.sourabh.privatediary`

## Install

1. Copy `private-diary-v1.1.apk` to the phone.
2. Open it from Files/Downloads. Android will ask to allow installing apps
   from that source ("Install unknown apps") — allow it for Files, then
   install. This is normal for an app installed outside the Play Store.
3. Open **Private Diary** and set a 4–6 digit PIN. **There is no PIN
   recovery.** Remember it, and keep a backup ZIP somewhere safe (below).
4. Optional: Settings → turn on fingerprint/face unlock.

Updating: install the newer APK over the old one (same signing key);
entries and PIN stay. v1.1 installs over v1.0.0 keeping all data.

## What it does

- **Entries:** title, date/time, mood, tags, favourite, pin, archive, trash
  (restore or delete forever).
- **Block editor:** an entry is an ordered list of text and photo blocks, so
  a photo sits exactly between two paragraphs. Add text/photo, reorder with
  up/down arrows, delete blocks. Text blocks can be normal / heading / quote,
  bold, italic.
- **Home:** pinned first, then newest; search title/text/tags; filter by
  favourites, archived, tag, mood.
- **Calendar:** month view with mood/entry markers; tap a day to see entries.
- **Themes:** warm paper (light), dark, eye-comfort sepia.
- **Lock:** PIN on launch and when returning from background, wrong-PIN
  delays, optional fingerprint/face. Change PIN in Settings.
- **Export:** all entries as TXT, or a diary-book PDF (A4, photos in place,
  page numbers). Single entries can be exported as TXT/PDF from the entry
  screen. **Exports are readable files** — anyone who gets one can read it.
- **Manual backup (entries + photos, one ZIP):**
  - Settings → **Save backup to Drive / Files** — Android's save dialog
    opens; pick your Google Drive folder (signed into your own account in
    the Drive app) or Downloads. The file is named like
    `private-diary-backup-2026-12-22.zip`. Cancelling writes nothing.
  - Settings → **Share backup ZIP** — send the same ZIP to Drive, WhatsApp
    or email yourself.
  - Settings shows when you last saved/shared a backup.
- **Import / restore:** Settings → **Import backup ZIP or TXT** — pick the
  backup ZIP from Google Drive or Files, or a TXT export (old app or this
  app). You always see a preview (counts, date range, duplicates) before
  anything is saved. ZIP restore merges by entry id; the newer version of
  an entry wins; merging never deletes phone-only entries.

## Backup & restore with Google Drive (manual, no sign-in)

Each person does this on their own phone, with their own Google account in
the Drive app. The diary app itself never signs in to anything.

**Back up (do this regularly, e.g. weekly):**

1. Settings → **Save backup to Drive / Files**.
2. In the save dialog, choose **Google Drive** and a private folder (make
   one called e.g. "Diary backup"). Keep the dated filename, tap Save.
3. That's it. Old dated backups can stay as history, or delete older ones
   in Drive to save space.

**Restore on a new phone:**

1. Install Private Diary, set your PIN.
2. Settings → **Import backup ZIP or TXT**.
3. In the picker, choose **Google Drive**, open your backup folder, pick
   the newest `private-diary-backup-….zip`.
4. Check the preview, tap **Restore**. Entries and photos merge in.

**Keep the ZIP private.** It is a readable file: anyone who gets it can
read your diary. Keep it in a private Drive folder, never share its link,
and keep your Google account protected with 2-Step Verification.

## Importing from the old "My Diary" app

The old app (Play Store id
`mydiary.journal.diary.diarywithlock.diaryjournal.secretdiary`) advertises
TXT/PDF/print export and Drive/Dropbox sync, but its exact export format
could not be live-tested while building this (no Android device/emulator was
available in the build environment, and no APK was taken from a mirror).

So the TXT importer is deliberately flexible: it splits entries on common
date headers (`2026-12-22`, `22/12/2026`, `22 Dec 2026`,
`December 22, 2026`, with optional time/title), reads `Mood:` / `Tags:`
lines, turns paragraphs into text blocks, and previews duplicates before
importing.

**To finish exact import (including PDF):** in the old app, write 2–3 dummy
entries (a photo between paragraphs, a mood, a tag), export them as TXT and
PDF, and share those dummy files plus a screenshot of the export options.
Never share your real diary. The importer can then be matched to the exact
format, and PDF import (text + photos in reading order) added.

Note: a TXT export contains no photos. If some old entries only exist as
TXT, their photos must come from the PDF export or your gallery.

## Signing key — back this up

The release APK is signed with a keystore at
`signing/private-diary-release.jks` in the build workspace (not in the
source zip, passwords in a local `signing/key.properties`, also not in the
zip). **Back up that keystore and its password somewhere safe.** Future
updates must be signed with the same key or Android will refuse to install
them over this version.

Signing certificate SHA-1:
`CB:00:78:F7:5F:6B:14:DC:CE:D0:E4:C9:82:A5:F6:24:36:98:A2:EE`

SHA-256 fingerprint: `42:0D:69:03:83:94:DF:35:C3:CE:90:B9:D3:23:FE:00:1C:19:1A:A8:F5:8B:F8:8C:FB:CF:59:A4:48:47:A1:1B`

## Known limits

- **Backup is manual, not auto-sync.** Nothing uploads by itself (the app
  has no internet permission). If you don't save a backup ZIP, there is no
  copy off the phone. Save one regularly.
- **Backup ZIP is readable** (not encrypted by the app). Keep it in a
  private Drive folder; don't share the link.
- **Database encryption:** entries are stored in plain SQLite (sqflite).
  The PIN locks the app UI and the PIN hash/settings live in Android secure
  storage, but the database file itself is not SQLCipher-encrypted. Someone
  with full file-system access to an unlocked/rooted phone could read it.
  SQLCipher is the planned upgrade if it builds cleanly.
- **PDF export font** is the built-in Helvetica: Latin text is fine, but
  emoji (including mood) and some scripts (e.g. Devanagari) may not render
  in the PDF. TXT/ZIP exports keep everything exactly.
- **PDF import** from the old app is not included yet (see dummy-sample
  note above). TXT import works.
- **Not built yet:** video/voice notes, sticker pack, reminders, shared
  diary between the two of you.
- **No device testing was possible** in the build environment (no Android
  device or emulator). The app is verified with `flutter analyze` and unit
  tests. Please test on your phone: PIN setup, writing with a photo
  between paragraphs, Save backup to Drive / Files, import preview, and
  restore from the saved ZIP.

## Build status

v1.0.0 was built and installed on Sourabh's phone on 22 Dec 2026; its
Google Drive OAuth backup failed there (`serverClientId must be provided
on Android`), so v1.1.0 removes Google sign-in entirely and replaces it
with the manual save/share/restore flow above. Same package and signing
key, so v1.1 installs over v1.0.0 keeping data.

## Build from source

Requires Flutter (stable) + Android SDK.

```bash
flutter pub get
flutter test
flutter build apk --release
```

Release signing reads `signing/key.properties` if present
(`storeFile`, `storePassword`, `keyAlias`, `keyPassword`); without it the
release build falls back to the debug key, which installs fine for testing
but cannot update an APK signed with the release key.

# NoteFlow 0.2 (Android phone + tablet)

One codebase, one APK. The layout switches by screen size:

| | Phone (shortest side < 600dp) | Tablet (8 to 13 inch, 600dp and up) |
|---|---|---|
| Navigation | bottom bar | permanent left sidebar |
| Library | single column list | multi-column grid |
| Toolbar | docked bottom bar | floating pen toolbar |
| Orientation | portrait + landscape | portrait + landscape |

Shared by both: full-screen canvas, pen / highlighter / eraser / text, full colour
picker, thickness, undo / redo, stylus pressure, palm rejection, PDF import (write and
draw on a PDF), PDF export, auto save, offline use, Google Drive sync.

## Build the APK

### Option A: on your computer (Flutter 3.22+ with Android set up)

```bash
bash tool/build.sh
# APK: app/build/app/outputs/flutter-apk/app-release.apk
```

### Option B: no Flutter on your computer, build on GitHub

1. Put this folder in a new **private** GitHub repository.
2. Open the repository, Actions tab, "Build NoteFlow APK", Run workflow.
3. When it finishes, download the `noteflow-apk` artifact and unzip it.

Install on the tablet: copy `app-release.apk` to it, open it, allow "install unknown apps".

## Turn on Google Drive sync (one time)

Sync uses the hidden app folder of your own Drive. Google needs to know your app:

1. console.cloud.google.com: create a project, enable **Google Drive API**.
2. OAuth consent screen: user type External, add your own Gmail as a **test user**.
   Add the scope `.../auth/drive.appdata`.
3. Credentials, Create OAuth client ID, type **Android**:
   - Package name: `com.noteflow.noteflow`
   - SHA-1 of the key that signed your APK. The release build uses the debug key:
     `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`
     If you built on GitHub, the key is a different one: build locally once, or
     read the SHA-1 from the installed APK with `apksigner verify --print-certs`.
4. Install the APK on phone and tablet, Settings, "Google দিয়ে সংযুক্ত হন", same account on both.

While the consent screen is in "Testing" mode Google may ask you to sign in again about
every 7 days. For personal use that is fine.

## How the pieces behave

- **Stylus / S Pen**: pressure changes line width. The S Pen side button and the
  flipped stylus end erase. A device that reports no pressure draws a steady line.
- **Palm rejection**: when the first stylus event arrives, finger drawing turns off
  (fingers only scroll). While the pen is near the screen, scrolling is frozen. Touches
  within 1.2 s of the pen, or with a large contact area, never draw. You can turn
  finger drawing back on with the hand button.
- **PDF import**: each PDF page becomes a notebook page. The first page decides the
  page size. Mixed-size PDFs are fitted inside that size.
- **PDF export**: saves what you see (page + writing) into a PDF, opens the share sheet.
  Pages are images, so exported text is not selectable.
- **Sync**: per notebook, the newer copy wins. Do not edit the same notebook on both
  devices at the same time. Deleting a notebook hides it everywhere.

## Keyboard shortcuts (Bluetooth keyboard)

Ctrl+Z undo, Ctrl+Shift+Z or Ctrl+Y redo, Ctrl+N new page, Ctrl+S save and sync,
Ctrl+E export PDF, P pen, H highlighter, E eraser, T text, V scroll, [ and ] thinner
and thicker, F full-screen, Esc leave full-screen.

## Not in yet

Pinch zoom, lasso select, images, search, trash screen, app lock, version history,
selectable PDF text, collaborative editing.

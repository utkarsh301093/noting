<p align="center">
  <img src="docs/logo.svg" width="140" alt="OkNoted logo">
</p>

<h1 align="center">OkNoted</h1>

<p align="center">A free, private, handwriting-first note-taking app for iPad — that you build and own yourself.</p>

<p align="center">
  <a href="https://github.com/utkarsh301093/noting/actions/workflows/ci.yml"><img src="https://github.com/utkarsh301093/noting/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/iPadOS-17%2B-b68235" alt="iPadOS 17 or newer">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-b68235" alt="MIT license"></a>
</p>

---

## Why I built this

I wanted a note-taking app for my iPad that was **free**, that I could **customize however I liked**, and that was **completely private** — my notes stay on my iPad, with no accounts, no subscriptions and no cloud in between.

So I built my own, for my personal use. And I'd love for you to use it too.

**This app is AI-generated.** I built it by describing what I wanted to an AI coding assistant, testing it on my iPad, and asking for changes until it worked the way I wanted.

That's also why I'm sharing it. I believe traditional SaaS — paying every month for software that someone else controls — is dying. When anyone can have software made for exactly their needs, it makes more sense to own a small app that does what *you* want than to rent a big one that does what everyone wants. **OkNoted is my experiment with that idea.** Fork it, make it yours, and change it however you like.

## What it does

- ✍️ **Handwritten notebooks** with Apple Pencil — ruled, grid, dot-grid, Cornell and more paper styles.
- 📄 **Write on PDFs** — import lecture slides, readings or cases and write directly on them, or in a margin beside the page (hide it when you just want to read).
- 🔷 **Snap to shape** — draw a line, box, circle or triangle and hold the pencil still for 2 seconds; it becomes a clean shape.
- 🔍 **Zoom window** — write large in a magnified strip at the bottom; it appears small and neat on the page as you write.
- 🗂️ **Folders** — nest them, rename, move, delete. Deleted notes go to *Recently Deleted* for 30 days.
- 🌙 **Light and dark mode**, bookmarks, page thumbnails, focus mode, and **export to PDF** to share your notes.
- ☁️ **Optional iCloud sync** — off by default; when you turn it on, your library stays in step across your iPads (and future iPhone/Mac builds) within seconds.

## Privacy

- By default everything is stored **only on your iPad**, inside the app. There's no account, no server and no analytics.
- Notes are **encrypted by iPadOS whenever your iPad is locked** (as long as it has a passcode).
- **iCloud sync is opt-in** (Settings in the sidebar). If you turn it on, notes go only to *your own* private iCloud storage through Apple's CloudKit — never to the developer or anyone else. Notebook details are encrypted, and with Advanced Data Protection everything is end-to-end encrypted. Turning sync off never deletes notes from the iPad.
- Separately, if you use iCloud Backup for your iPad, Apple includes app data in that backup (as it does for every app).

---

## Set it up on your own iPad

You don't need to know how to code. It takes about 20–30 minutes the first time.

### What you need

| | |
|---|---|
| **A Mac** | Required. Apple only lets you install your own apps using Xcode, which runs only on macOS. |
| **Xcode** | Free from the Mac App Store (version 16 or newer). It's a large download — start it first. |
| **An Apple ID** | The one you already use is fine. No paid developer account needed. |
| **An iPad** | Running iPadOS 17 or newer, plus a cable to connect it to your Mac. |
| **Apple Pencil** | Recommended. You can also turn on finger drawing inside the app. |

> **Good to know:** with a free Apple ID, apps you install yourself stop opening after **7 days**. Your notes are safe — just plug your iPad in and press Run in Xcode again (step 6) to refresh it. A paid Apple Developer account ($99/year) extends this to a year.

### Steps

**1. Get your own copy of the code**
- Click **Fork** at the top of this page (you'll need a free GitHub account). This gives you your own copy you can change.
- On your fork, click the green **Code** button → **Download ZIP**, and unzip it on your Mac.
  *(Or, if you use Git: `git clone` your fork.)*

**2. Open it in Xcode**
- Double-click **`NoteTaker.xcodeproj`** in the folder you downloaded.

**3. Sign in with your Apple ID**
- In Xcode's menu bar: **Xcode → Settings → Accounts**, click **+**, choose **Apple ID**, and sign in.

**4. Make the app yours**
- In the left sidebar, click the blue **NoteTaker** project icon at the top, then **Signing & Capabilities**.
- **Team:** choose your name (it will say *Personal Team*).
- **Bundle Identifier:** change `com.example.noting` to something unique, like `com.yourname.noting`.

**5. Prepare your iPad**
- Connect your iPad to your Mac with a cable and tap **Trust** on the iPad if asked.
- On the iPad, turn on **Settings → Privacy & Security → Developer Mode**, and restart when asked.
  *(If you don't see Developer Mode yet, do step 6 once first — it appears after Xcode sees your iPad.)*

**6. Install it**
- At the top of the Xcode window, click the device menu and choose **your iPad**.
- Press the **▶ Run** button (or **⌘R**). The first build takes a few minutes.
- The first time, your iPad will block the app: go to **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**. Then press Run again.

OkNoted is now on your Home Screen. 🎉

### Changing things

This is the fun part. Open the folder in an AI coding assistant (for example Claude Code, Cursor or GitHub Copilot), describe what you want — *"add a highlighter-only mode"*, *"make the paper yellow"* — then press Run in Xcode again to see the change on your iPad.

---

### Optional: turn on iCloud sync

Sync needs a **paid Apple Developer account** (Apple doesn't give iCloud to free Personal Teams); everything else works without it.

1. Create `Config/Signing.local.xcconfig` if you haven't, and add:
   ```
   NOTING_ICLOUD_CONTAINER = iCloud.com.yourname.noting
   CODE_SIGN_ENTITLEMENTS = Config/Noting-iCloud.entitlements
   ```
2. In Xcode, open **Signing & Capabilities** once and check that the iCloud container appears and is ticked (Xcode registers it for you; press the refresh button if it shows an error).
3. Run the app, open **Settings** at the bottom of the sidebar, and choose **iCloud**. Do the same on your other devices.

Pick a container name once and keep it — it's where your synced notes live. Before shipping a build through TestFlight or the App Store, deploy the CloudKit schema to Production in the [CloudKit Console](https://icloud.developer.apple.com/).

## For developers

SwiftUI, PencilKit, PDFKit and CloudKit. No third-party dependencies.

| Folder | What's in it |
|---|---|
| `NoteTaker/Models` | Folders, documents, pages and paper templates |
| `NoteTaker/Services` | Storage (`DocumentStore`, `LibraryStorage`), iCloud sync (`CloudSyncManager`, `SyncMerge`), PDF export |
| `NoteTaker/Utils` | Page coordinates, shape recognition, Apple Pencil handling, colors |
| `NoteTaker/Views` | The library, the editor and the dialogs |
| `Tests` | Unit tests for storage, sync merging and shape recognition |

A few decisions worth knowing before you change things:

- **Ink lives in a fixed page space.** Drawings are stored in logical page coordinates (`PageGeometry`) and scaled to the screen, so they stay aligned across rotation, devices and PDF export.
- **One file per record.** Each folder, document and drawing is its own file, so two devices editing different notebooks never rewrite the same one.
- **Notes are never silently dropped.** A file that can't be read is moved aside, not overwritten, and strokes made on two devices are combined.

Run the tests on your Mac; no iPad or simulator needed:

```bash
swift test
```

Check that the app compiles, without signing:

```bash
xcodebuild -project NoteTaker.xcodeproj -scheme NoteTaker -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Keep your team and bundle ID out of commits by putting them in `Config/Signing.local.xcconfig`, which is git-ignored, instead of setting them in Xcode:

```
DEVELOPMENT_TEAM = YOURTEAMID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.noting
```

[CLAUDE.md](CLAUDE.md) describes the architecture in detail, for people and for AI coding assistants. The app was called Folio and then Noting before it became OkNoted, so you'll see both names in the code. Leave the `OkNoted…` storage and sync keys as they are: existing installs use them to find their notes.

## License

[MIT](LICENSE) — free to use, change and share.

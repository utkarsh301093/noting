# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**OkNoted** — a private, on-device, handwriting-first iPad note-taking app (SwiftUI + PencilKit + PDFKit, iPadOS 17+, no third-party dependencies; the only network code is opt-in iCloud sync via CloudKit). Public repo; the app is AI-generated and meant to be forked and customized. The app was called "Folio", then "Noting". User-visible strings say "OkNoted"; type names still start with `Folio`, and storage, build-setting and CloudKit identifiers still start with `Noting`/`NOTING_`. Never rename those identifiers (data folder, `UserDefaults` keys, `NotingSync`, the `NotingLibrary` zone, the entitlements file): existing installs would lose track of their notes or sync state.

## Build & test

Unit tests cover the code that doesn't need an iPad (models, `LibraryStorage`, `SyncMerge`, `ShapeSnapper`). They run on macOS through `Package.swift`, which compiles those files into a `NotingCore` module:

```bash
swift test
```

A new file under `NoteTaker/` must be listed in either `sources` or `exclude` in `Package.swift` (all of `Models` is included, all of `Views` excluded). Files in `sources` can't import UIKit. CI (`.github/workflows/ci.yml`) runs the tests and the build below.

Compile-check the app without signing (works even with no simulator runtime installed):

```bash
xcodebuild -project NoteTaker.xcodeproj -scheme NoteTaker -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Real testing happens on a physical iPad via Xcode (⌘R).

## Project file gotcha

`NoteTaker.xcodeproj/project.pbxproj` uses **explicit file references** (no synchronized folders). Adding, removing or renaming a `.swift` file requires editing the pbxproj (PBXBuildFile, PBXFileReference, group child, Sources phase entry — 4 lines per file), otherwise it silently isn't compiled. Log with `os.Logger`, not `print`.

## Signing / identity

`Config/Signing.xcconfig` (committed) is the base configuration for the target and supplies `DEVELOPMENT_TEAM` (empty), `PRODUCT_BUNDLE_IDENTIFIER` (`com.example.noting`) and `NOTING_DATA_FOLDER`. It optionally includes `Config/Signing.local.xcconfig`, which is **git-ignored** and holds the maintainer's real team ID / bundle ID / legacy data folder name. Never move those values into the pbxproj or the committed xcconfig. `NOTING_DATA_FOLDER` flows through Info.plist (`NotingDataFolder`) into `DocumentStore` so existing installs keep reading their old data folder.

## Architecture

**Navigation.** `FolioMainContainerView` switches between `FolioLibraryView` (sidebar + folder/document grid, file management, Recently Deleted) and `FolioImmersiveEditorView` (continuous vertical page stack). The editor is recreated per document via `.id(docId)`.

**Persistence (`DocumentStore`, singleton, `@MainActor`).** Metadata is one JSON file per record, written by `LibraryStorage`: `Library/Folders/<id>.json` and `Library/Documents/<id>.json` (a document's metadata plus its pages), each wrapped with a `SyncStamp` (modified date + device ID). `saveLibrary()` diffs against what's on disk and rewrites only changed records. Every write or delete of a record, drawing or PDF is recorded in `Library/pending-changes.json` (coalesced per path; deletions act as tombstones) for a future sync engine. Old single-file libraries (`library_v1.json`) are migrated on load and kept as `library_v1.migrated.json`. Each page's ink is a separate `PKDrawing` file (`<pageId>.drawing`, plus `<pageId>-margin.drawing` for the PDF side margin); imported PDFs are copied in as `<docId>.pdf`. Files are written with complete file protection. Deleting a document is a soft delete (`deletedDate`, purged after 30 days); `permanentlyDeleteDocument`/`emptyTrash` remove files. Deleting a folder soft-deletes its documents. New model fields must be optional (or have defaults) so older record files (and `library_v1.json` during migration) still decode — unreadable files are moved aside (`Library/Unreadable/`), never overwritten. A silent push can launch the app while the iPad is locked, when files exist but can't be read: `LibraryStorage.load()` then returns `.locked` without touching anything, `DocumentStore.isLoaded` stays false (saves are ignored), and `loadIfNeeded()` retries on unlock or activation. Never treat a failed read as a missing or damaged file. First launch creates one folder with one empty notebook.

**iCloud sync (`CloudSyncManager`, `CKSyncEngine`).** Off by default; chosen in `SettingsSheet` (sidebar → Settings) together with a frequency (Instant = engine's automatic sync + silent push; timed/manual = `automaticallySync = false` plus explicit fetch/send while the app is open). Only available when the build sets `NOTING_ICLOUD_CONTAINER` (→ Info.plist `NotingCloudKitContainer`) and `CODE_SIGN_ENTITLEMENTS = Config/Noting-iCloud.entitlements` — both belong in the git-ignored local xcconfig; never create a `CKContainer` without them (it traps). Every synced file is one `LibraryFile` record in zone `NotingLibrary`, named after its path with `/`→`:`; library JSON in `encryptedValues["data"]`, drawings/PDFs as `asset`. Local edits reach the engine via `LibraryStorage.onChange`/the pending-changes journal (re-queued on launch, foreground and unlock); remote changes are applied through `DocumentStore.applySyncedFile`/`applySyncedDeletion`, which don't journal. Conflicts: folders newer-wins, documents newer-wins plus pages only the other side has, drawings stroke union (`SyncMerge`). Sync bookkeeping (engine state, record system fields, an inbox for changes fetched while locked) lives in Application Support/NotingSync, protected until first unlock. Account sign-out/switch or iCloud data deletion turns sync off and never deletes local notes.

**Logical page space (`PageGeometry`).** Drawings are stored in fixed logical coordinates: notebook pages are 768 × 998.4; PDF pages are 768 wide with the PDF crop box's real aspect ratio; the margin is 320 wide. Every on-screen canvas is a `PKCanvasView` pinned at `zoomScale = displayWidth / 768` (`PencilCanvasContainer` / `PinnedCanvasView`), and `PaperBackgroundView` takes the same `contentScale`. This keeps ink aligned across rotation, margin toggling, devices and PDF export (`PDFExportService` scales logical drawings onto the real page size). Never store screen-space coordinates.

**Paper templates.** `PaperRuling` is the single description of each template's lines; `PaperBackgroundView` (screen) and `PDFExportService` (export) both draw its layers.

**Canvas ↔ state sync (`PencilCanvasContainer`).** The coordinator tracks the last binding value it saw and only pushes a binding change into the canvas when it changed from outside; programmatic assignments are wrapped in `withExternalUpdate` so the delegate doesn't echo them back as user edits. Writes to a page drawing from anything other than that page's own canvas must call `store.saveDrawing(_:for:notifyCanvases: true)`, which bumps `drawingRevisions` so the on-screen page reloads.

**Zoom window.** Not a scratch pad: it's a second `PencilCanvasContainer` bound to the *same* page drawing with a larger `contentScale` and a `contentOffset` into the target region (`ZoomWindowState` holds region/magnification in logical coordinates). Edits propagate both ways through the store in real time.

**Ink colors & dark mode.** PencilKit stores ink in light-mode colors and adapts on display. Canvases set `overrideUserInterfaceStyle` to match the *paper* under them (PDF pages are always light), and exports render inside `UITraitCollection(userInterfaceStyle: .light).performAsCurrent`. Do not rewrite stored stroke colors on theme change.

**Tool picker & Pencil.** One shared `PKToolPicker` observed by every canvas. Apple Pencil double-tap is handled once centrally in `PencilInteractionManager` by changing the shared picker's tool (per-canvas handling caused double toggles). A visible `PKToolPicker` handles double-tap natively, so the manager only toggles while the picker is hidden (otherwise the two toggles cancel out). On iPadOS 18+ the picker selects *items*: use `selectedToolItem`/`selectedToolItemIdentifier` and `toolPickerSelectedToolItemDidChange` — the old `selectedTool` observer callback isn't reliable there.

**Snap to shape.** `ShapeHoldGestureRecognizer` watches touches without cancelling them and records the stroke's points; when the pencil is held still for 2 s (common-mode timer, because default-mode timers don't fire during touch tracking) it asks the canvas to snap. PencilKit doesn't expose in-progress strokes, so the canvas recognizes the shape from the recorded points, cancels the live stroke by toggling `drawingGestureRecognizer.isEnabled`, and inserts the clean `PKStroke` (undoable). A lift after a 2 s hold is a fallback path.

## Privacy constraints for this public repo

Personal material lives outside git: `_personal-files/`, `folio_design/`, `*.zip`, `create_project.py`, and `Config/Signing.local.xcconfig` are git-ignored. Commits use the GitHub no-reply identity configured in the repo-local git config; don't add names, emails, team IDs, school/course names or bundled documents to tracked files.

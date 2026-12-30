# Agents7.md — booknotes (iPhone, iPad)

Swift version of `gitlab/booknotes` (Android, the original). Same features, same documents, same sharing protocol. Desktop version: `github/booknotes_desktop`. Scope: read, make notes, select text and share it, share books with friends. No AI, accounts, translation, statistics or read-aloud.

## Stack
- SwiftUI, Observation, iOS 17.5 (the iroh package needs it), Swift 5 language mode
- The Xcode project is generated from `project.yml` by XcodeGen; never edit `Booknotes.xcodeproj` or `Info.plist`
- iroh: Swift package `n0-computer/iroh-ffi` 2.0.0, product `IrohLib`; use the same version as Android
- SQLite from the system; file `booknotes.sqlite`, same `documents` table as Android

## Structure (`Booknotes`)
- `BooknotesApp.swift`, `LibraryView.swift` — start, library, Gutenberg
- `ReaderView.swift`, `ReaderController.swift` — book page, WebView, messages from the page
- `NotesView.swift`, `FriendsView.swift`, `Drawers.swift` — My notes, friends and sharing, side drawers with settings, help, about, contact
- `LibraryModel.swift`, `DocumentStore.swift` — data and SQLite
- `PeerLibrary.swift`, `Invite.swift`, `QRCode.swift` — iroh, invite link, QR code
- `ZipArchive.swift`, `EpubFile.swift`, `BookFiles.swift` — book files
- `reader/` — copy of `app/src/main/assets/reader` from Android. Change `reader.js` in the Android project first, then copy it here. `window.host` is made by a script in `ReaderController.swift`.

## Rules
- Documents, invite link and protocol are described in `gitlab/booknotes/Agents7.md`. Change them in all three apps together.
- Books can contain scripts. The Content-Security-Policy in `ReaderController.swift` blocks them; keep it.
- iOS stops network connections in the background, so the iroh endpoint closes there and starts again when the app opens.

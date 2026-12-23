# Flow for Mac

A native macOS version of Flow, written in Swift with SwiftUI. It lives next to the
Android app in this repo and is being built in four steps:

1. **Project setup** (this folder): app shell, sidebar, menus, settings, CI.
2. **Playback**: a Swift InnerTube client and an AVKit player.
3. **Subscriptions and recommendations**: local storage, subscription feed, FlowNeuro.
4. **Sync**: link the Mac to the Android app with the sync2 protocol.

## Getting started

You need Xcode 15.3 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
cd mac
make open      # generates FlowMac.xcodeproj and opens it in Xcode
```

In Xcode press **⌘R** to build and run. From Terminal, `make run` does the same
and `make test` runs the FlowCore tests.

## How it is laid out

```
mac/
├── project.yml          XcodeGen spec: the source of truth for the Xcode project
├── FlowCore/            Swift package with everything that isn't UI
│   ├── Sources/FlowCore     models, the library and backup import
│   └── Tests/FlowCoreTests  unit tests, run with `swift test`
└── FlowMac/             the app itself (SwiftUI)
    ├── App/                 entry point, shared state, menu commands
    └── Views/               the screens
```

**Why two parts?** FlowCore has no UI code, so it builds and tests fast, and the
logic ported from the Android app (which is mostly plain Kotlin) maps onto it cleanly.
FlowMac only draws screens and reacts to the user.

**Why XcodeGen?** An `.xcodeproj` is a large generated file that is painful to
review and merge. `project.yml` is a short text file that describes the same thing.

## Swift and SwiftUI concepts used so far

| Where | Concept | What it does |
|---|---|---|
| `FlowMacApp.swift` | `@main`, `App`, `Scene` | Entry point; declares the main window and the Settings window |
| `AppState.swift` | `@Observable` | Shared state; views redraw when a property they read changes |
| `ContentView.swift` | `NavigationSplitView` | The standard Mac sidebar + detail layout |
| `ContentView.swift` | `@Environment`, `@Bindable` | Pass state down the view tree and bind controls to it |
| `GoCommands.swift` | `Commands`, `keyboardShortcut` | The Go menu and ⌘1–⌘4 |
| `SectionViews.swift` | `.searchable` | Native toolbar search field |
| `Settings/` | `NavigationSplitView`, `.searchable`, `@AppStorage` | The Settings window, one file per page. To add a setting, follow the note in `SettingsIndex.swift`. Backup & restore there imports from Android with `.fileImporter` and `.sheet(item:)` |
| `Video.swift` | `struct`, `Codable`, `Sendable` | Value types that can be saved and passed between threads safely |
| `InnerTube.swift` | `actor`, `async`/`await`, `URLSession` | A network client whose state is safe to use from many tasks |
| `JSON.swift` | `enum` with associated values | Reads YouTube's huge responses without a struct for every field |
| `PlayerController.swift` | `@MainActor`, `AVPlayer`, `MPRemoteCommandCenter` | Playback, media keys and the Now Playing widget |
| `PlayerSurface.swift` | `NSViewRepresentable`, `AVPlayerLayer` | Hosts AppKit views in SwiftUI; bare video with no built-in controls |
| `PlayerOverlay.swift` | `ZStack`, `.onContinuousHover`, `Menu` | Floating Apple TV style controls that fade out while you watch |
| `ContentView.swift` | `NavigationStack`, `navigationDestination` | Click a video to push its page; Back returns |
| `VideoDetailView.swift` | `.task(id:)` | Starts async work when a view appears, cancels it when it goes |
| `LibraryModel.swift` | `withTaskGroup` | Fetches many feeds at once and waits for them all |
| `JSONFileStore.swift` | Generics, `Codable` | Saves any `Codable` value to a file in one line |
| `Backup/` | `Codable`, bytes, `enum` | Reads an Android master backup, translates it and merges it in. Android settings map to Mac ones in `BackupSettings.swift`: add a line there when you add a setting both apps have |
| `VideoGrid.swift` | `LazyVGrid`, `.contextMenu` | Responsive grid; right-click menu on each video |

## How subscriptions and recommendations work

- **Subscriptions** are saved in `library.json`, with your watch history. The Subscriptions
  feed reads each channel's public RSS feed (its 15 newest uploads), like the Android app does.
- **FlowNeuro** is Android's own engine, compiled for the Mac from the Kotlin sources by
  `mac/SharedCore`. It keeps what it learns in `SharedNeuro/` in the app's Application Support
  folder, in Android's format, and never sends it anywhere. Home is Android's Home loader too.
- An earlier Swift copy of the engine kept `brain.json`. The app adds what that file knew to
  the shared engine once, then renames it to `brain.merged.json`. A copy of the shared brain from
  before is left in `brain.before-merge.json`. After a backup import of recommendations, nothing is merged.

## How playback works

1. Search uses the **WEB** client (`InnerTube.search`), the same request youtube.com makes.
2. Playing a video asks the **VISIONOS** client for stream URLs (`InnerTube.player`). It's the
   Android app's primary stream client too: no PO token and no signature decoding needed.
3. `PlayerInfo.bestSource` prefers an HLS playlist, then separate H.264 video + AAC audio at
   your Preferred quality (stitched together with `AVMutableComposition`), then the 360p file.

`make test` runs offline tests against saved responses. `make live-test` also hits YouTube.

Apple's [SwiftUI tutorials](https://developer.apple.com/tutorials/swiftui) are a
good companion: the "Creating a macOS app" chapter covers the same ideas.

## Mapping to the Android code

| Mac (planned) | Android source |
|---|---|
| `FlowCore/InnerTube` | `app/src/main/java/io/github/aedev/flow/innertube/` |
| Player (AVKit) | `.../flow/player/` |
| `SharedCore` | the Kotlin in `app/src/main/java/io/github/aedev/flow/`, compiled for the Mac |
| `FlowCore/Sync` | `.../flow/sync2/` |

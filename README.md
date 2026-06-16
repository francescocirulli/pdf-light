# PDF Light

Tiny native macOS PDF reader built with AppKit and PDFKit.

PDF Light is intentionally small: one native Swift/AppKit executable, PDF rendering from Apple's PDFKit, no package dependencies, and a generated app icon checked into the bundle at build time.

## Features

- Fast native PDF opening through PDFKit
- Full-screen-sized first window with fit-width page display
- Starts multi-page PDFs on page 1
- Find with Cmd-F or Ctrl-F, match count, next/previous, and highlights
- Page navigation, direct page entry, zoom, fit page, fit width, rotate, print, and copy
- Optional thumbnail sidebar

## Build

```sh
make build
```

The app bundle is created at `build/PDFLight.app`.
The icon is generated from `Tools/GenerateIcon.swift` into `Assets/AppIcon.icns` when needed.

## Install and Set as Default PDF Reader

```sh
make default
```

This copies the app to `~/Applications/PDFLight.app`, registers it with LaunchServices, and sets `com.francesco.PDFLight` as the default handler for `com.adobe.pdf`.

## Run

```sh
make run
```

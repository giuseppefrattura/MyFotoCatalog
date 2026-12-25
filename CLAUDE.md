# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

```bash
# Build from repo root (Xcode project, zero third-party dependencies)
xcodebuild -project MyFotoCatalog.xcodeproj -scheme MyFotoCatalog -configuration Debug build

# Run via Xcode
open MyFotoCatalog.xcodeproj
```

- **No package manager** (SPM, CocoaPods, Carthage) — zero third-party deps. Only Apple frameworks: SwiftUI, CoreImage, ImageIO, CoreData, UniformTypeIdentifiers, AppKit.
- **No test targets** exist. No tests to run.
- **CI is broken** — `.github/workflows/build.yml` uses `cd MyFotoCatalog` before `xcodebuild` but the `.xcodeproj` is at the repo root, not inside `MyFotoCatalog/`. Also lacks a shared scheme. Fix both before relying on CI.
- New files in `MyFotoCatalog/` are auto-detected by Xcode (`fileSystemSynchronizedGroups`), no need to edit `pbxproj`.

## Architecture

Single-window SwiftUI macOS app. File system is the database. All UI and comments in Italian.

```
MyFotoCatalogApp (@main)
  └─ ContentView ── owns @StateObject PhotoManager + @State AdjustmentSettings
      ├─ OnboardingView            (shown when catalogURL is nil)
      └─ HStack: LeftSidebar | CenterPreview | PhotoDetailView
```

### Key components

- **`PhotoManager`** (`ObservableObject`) — the only stateful model. Manages catalog scan (date-folders matching `^\d{4}-\d{2}-\d{2}$`), EXIF extraction via ImageIO, import (copy+dedupe), delete (Trash + prune empty folder), and export. Persists security-scoped bookmarks in `UserDefaults` (key `SelectedCatalogBookmarkData`).

- **`AdjustmentSettings`** (`Equatable` struct) — single source of truth for all 18 adjustment params. Crop stored as normalized 0…1. **Y-flip** when converting to Core Image coords: `cropPixelY = (1 - cropY - cropHeight) * H`.

- **Filter chain** (applied in order): `CIExposureAdjust` → `CIColorControls` (contrast) → `HSLShader` → `CIUnsharpMask` (radius 2.5, intensity `sharpness/100*1.5`) → crop.

- **`HSLShader`** — singleton wrapping a `CIColorKernel` (GLSL). RGB→HSV, global saturation, 8 per-hue triangular weight bands, HSV→RGB. Runs on GPU.

### Critical structural issues

1. **Filter chain duplicated** — `PhotoManager.renderFilteredImage` (full-res) and `CenterPreviewView.applyAdjustments` (1800px preview) independently apply the same 5-stage filter chain. Any filter change must be made in both or preview and output diverge.

2. **`cropAspectRatio` is stringly-typed** — a `switch` in `AdjustmentSettings.updateCropForAspectRatio`, an if/else-if ladder in `CropOverlayView.handleDrag`, and `Picker` tags in `PhotoDetailView` all repeat the same 14 cases. Adding a ratio means editing 3 files; a typo silently falls back to `1.0`. Refactor to a real enum.

3. **`Persistence.swift` / CoreData is dead code** — untouched Xcode template with one entity and one `timestamp` attribute. Container is created but no view reads `managedObjectContext` and nothing writes `Item`. Safe to delete.

4. **`saveAdjustedPhoto` overwrites the original file** in place at full res with no backup — destructive. **`renderAndSaveImage` drops all EXIF** on save (`nil` properties to `CGImageDestinationAddImage`), so edited files lose camera metadata and date, which then breaks date-folder grouping on rescan.

### Security notes

- `.claude/` is **not in `.gitignore`** — the next `git add -A` would commit any API keys in `.claude/settings.json`. Add `.claude/` to `.gitignore` or move secrets to `settings.local.json`.
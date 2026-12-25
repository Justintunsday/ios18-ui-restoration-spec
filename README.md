# antiglass — iOS 18.5 UI Restoration Spec & Tweak (Target: iOS 26.6.2)

Clean-room architecture specifications, analysis tools, and a working **roothide / ElleKit** tweak (`com.ios18spec.classicui`, **`v0.10.59-alpha.1`**, `iphoneos-arm64e`) restoring the **iOS 18.5 (`22F76`)** visual and material lifecycle on **iOS 26.6.2 (`23G90`)** research VMs (`vPhone`, `393×852 pt` @ `3×`, iPhone 16 profile).

> **Scope & Legal Compliance Notice**: This repository is strictly a clean-room UI restoration and research project targeting local virtual machines. It contains **no** jailbreak exploits, code-signing bypasses, IPSW firmware images, system binaries, extracted private frameworks, or copyrighted Apple visual assets. See [docs/05-legal-and-compliance.md](docs/05-legal-and-compliance.md) for details.

## Current Status

**Alpha 1** introduces the name **antiglass** and consolidates the Control Center code. The package ID, injection filenames and icon paths stay unchanged. The runtime checks below refer to earlier builds. See [Releases](https://github.com/Justintunsday/ios18-ui-restoration-spec/releases) for the alpha and the previous stable package.

- **Default branch**: `main` (consolidated; legacy probe and CI runner branches have been removed from the remote)
- **Tweak package**: `com.ios18spec.classicui` **`0.10.59~alpha1`** ([tweak/control](tweak/control))
- **Target environment**: iOS 26.6.2 (`23G90`) `arm64e` (`roothide` + ElleKit), tested on `vPhone` (`393×852 pt` @ `3×`)
- **Reference baseline**: iOS 18.5 (`22F76`)
- **CI build verification**: GitHub Actions (`macos-15-intel`) builds the `roothide` `.deb` and verifies the packaged `arm64e` Mach-O header CPU subtype **`0x80000002`**
- **Home Screen baseline (`v0.10.57`)**: Passed on live `vPhone` across both **Light** and **Dark** modes with high-contrast textured wallpapers — covering Edit Mode & Edit menu, 10× Spotlight open/close cycles, 10× folder open/close frame-by-frame transitions, App Library search/cancel/interactive reversals, 2×2 mini-grid backdrop removal (with tap-to-expand intact), and preserved Lock Screen / Dock / icon / app zoom behavior with zero `SpringBoard` crashes

- **Control Center verification (`v0.10.58`)** covers both appearances on the 393 × 852 pt VM. See [runtime findings and test limits](docs/control-center-58.md).

## Implemented Restoration Scope (`v0.10.59-alpha.1`)

### In-App UIKit Compatibility Rollback
- Sets `UIDesignRequiresCompatibility` for regular apps via `CFBundle` / `NSBundle` hooks.
- Explicitly excludes `SpringBoard`, `PosterBoard`, any `*Poster*` extension, and `iconservicesagent` (`kSkipCompatDesign = YES`) so live Gaussian blur and `PosterKit` editor layout remain intact.

### Home Screen & SpringBoardHome (`SpringBoardHomeClassic`)
- **Dock**: Restores the classic frosted `SBDockView` capsule with `22F76` height, `12 pt` side and bottom insets, and a `43 pt` continuous corner radius on the regular `393×852 pt` grid.
- **Edit Mode & Edit Menu**: Supplies native `SBIconView +componentBackgroundViewOfType:0` material backdrops to `SBHomeScreenMaterialView` / `SBHomeScreenButton`, restores single-layer foreground vibrancy (`plainButtonConfiguration` without duplicate `imageView` drawing) on `Edit` and `Done` pills to eliminate text ghosting, and clears `23G90`'s `_UIViewGlass` `preferredMenuMaterial` on the Edit context menu in favor of classic translucent Light/Dark blur.
- **Spotlight Search Pill & Page Dots**: Restores the native `22F76` `MTMaterialView` (`backgroundView`) lifecycle inside `SBHSearchPillView` and forwards the real platter background view in `SBFolderScrollAccessoryView`, preventing intermittent opaque white search pills across repeated transitions.
- **Folders**: Clears `_UIViewGlassGroup` on `SBFloatyFolderBackgroundClipView`, restores trait-adaptive `folderLight` / `folderDark` `MTMaterialView` (`SBFolderBackgroundViewBlurGroupName`) in `SBFolderBackgroundView`, and restores `componentBackgroundViewOfType:2` with `22F76` crossfade hooks in `SBFolderIconImageView`, eliminating black/white flash frames during open/close handoffs.
- **App Library**: Blocks `_UIViewGlass` and `SBHSearchBar` glass groups on `SBHSearchTextField` and restores a native recipe `19` `MTMaterialView` (`16 pt` continuous corner radius, adaptive border) so live blur holds through scrolling, search activation, cancel, and mid-gesture interactive reversals. Category pods use native recipe `19` `MTMaterialView` (`SBHLibraryCategoryIconBackdropView`), and independent backdrops behind the 2×2 mini-icon cluster (`SBHLibraryAdditionalItemsIndicatorIconImageView` under `SBHLibraryCategoryPodIconView`) are removed without affecting desktop folders or tap-to-expand behavior.
- **App Launch / Close & Edge Page Transitions (`ClassicAppAnimations`)**: Restores classic icon zoom modifier selection and full-screen phone wallpaper zoom behavior.

### Lock Screen, CoverSheet, Media Player, Notifications & Control Center
- **Lock Screen & PosterBoard (`CoverSheetPosterClassic`, `ClassicPicker`, `MixedPaletteOnly`, `PaletteAppearance`)**: Suppresses prominent clock glass, clamps height/alignment to `22F76` metrics, restores phone quick-action platter sizing with independent flashlight/camera optical alignment, and handles `PosterKit` glass palette entries.
- **Media Player & Notifications (`MediaPlayerClassic`)**: Restores native `PLPlatterView` / `MTMaterialView` recipe `1` (`platters` / `plattersDark`) backdrops on Lock Screen media hosts and disables glass on short-look notification platters.
- **Control Center (`ControlCenterClassic`)**: Phone module recipe 4, native media session backgrounds, expanded slider geometry, round controls, connectivity templates and the editing gallery.

### Icon Geometry & Third-Party Icon De-Glassing
- Restores the classic continuous icon corner contour across ordinary icons and the clock icon.
- Parses and renders CoreUI `.iconstack` layer trees natively via `CUICatalog` ([tweak/FlatStack.h](tweak/FlatStack.h), `IconServicesClassic`) to de-glass third-party and Dark Mode icons in `iconservicesagent` and `SpringBoard`.

### Windows vPhone Bottom-Edge Gesture Helpers
- Forwards `edge=2` across `down`, `move`, and `up` touch phases ([tools/vphone_home.py](tools/vphone_home.py), [tools/vphone_edge.pyw](tools/vphone_edge.pyw)) to trigger native interactive app-close zoom gestures on `vPhone 0.5.63`.

## Building & CI Verification

The tweak is built automatically via [.github/workflows/build-tweak.yml](.github/workflows/build-tweak.yml) on pushes to `main` touching `tweak/**` or the workflow file, and can also be triggered manually with `workflow_dispatch`:

1. Runs on `macos-15-intel` with prebuilt `ldid` and `roothide/theos` linked to the Xcode `iphoneos` SDK.
2. Packages with `make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide`.
3. Unpacks the generated `.deb`, extracts the `arm64e` slice with `lipo -thin arm64e`, and verifies the Mach-O header matches `(0xfeedfacf, 0x0100000c, 0x80000002, 6)`.
4. Uploads the result as the `IOS18ClassicUI-roothide-deb` artifact.

### Runtime Diagnostic Flags

Short-lived diagnostic flags are checked under `/private/var/tmp/` at process launch (see [docs/07-23G90.md](docs/07-23G90.md) for full details):

| Flag file | Effect |
| :--- | :--- |
| `ios18spec.disable` | Disables the entire tweak (highest priority). |
| `ios18spec.observe` | Skips compatibility, feature, and UI overrides; logs scalars and native materials in `SpringBoard` and `*Poster*`. |
| `ios18spec.metrics` | Enables extra logging for clock font parameters and replaced backdrop coordinates. |
| `ios18spec.adaptive` | Opts into adaptive UIKit ultra-thin material mode in `SpringBoard`. |
| `ios18spec.palette` | Filters `PRPosterContentGlassMaterialStyle` from mixed palettes in `*Poster*` processes. |

Logs are appended to `NSTemporaryDirectory()/ios18spec-loaded.txt` per process.

## Repository Layout

```text
ios18-ui-restoration-spec/
├── README.md
├── .gitignore
├── .github/
│   └── workflows/
│       └── build-tweak.yml          # CI build & arm64e (0x80000002) verification
├── tweak/
│   ├── README.md
│   ├── Makefile
│   ├── control                      # Package metadata (v0.10.59-alpha.1)
│   ├── IOS18ClassicUI.plist         # Process filter
│   ├── Tweak.x                      # Main Logos hooks (SpringBoard, CoverSheet, Media, CC, Icons)
│   ├── ControlCenter.h              # Control Center materials, geometry and runtime hooks
│   ├── FlatStack.h                  # CoreUI .iconstack flat renderer
│   └── layout/
├── docs/
│   ├── 01-charter-and-scope.md
│   ├── 02-subsystem-map.md
│   ├── 03-version-delta.md
│   ├── 04-restoration-spec.md
│   ├── 05-legal-and-compliance.md
│   ├── 06-code-level-targets.md
│   ├── 07-23G90.md
│   ├── coreui-stack-validation.md
│   ├── lock-screen-player-material.md
│   └── vphone-home-gesture.md
├── tools/
│   ├── README.md
│   ├── objc_header_diff.py          # Clean-room ObjC header/symbol diff tool
│   ├── test_objc_header_diff.py
│   ├── icon_stack_audit.py          # CoreUI Assets.car .iconstack auditor
│   ├── measure_icon_geometry.py     # Icon geometry measurement helper
│   ├── vphone_home.py               # Single edge=2 home-swipe helper
│   ├── test_vphone_home.py
│   └── vphone_edge.pyw              # Windows SDL bottom-edge gesture bridge
├── spec-code/
│   ├── README.md
│   ├── include/RestorationConfig.h
│   └── modules/                     # Clean-room architecture blueprints
└── prototype/
    └── README.md
```

## Documentation Index

| Path | Description |
| :--- | :--- |
| [docs/01-charter-and-scope.md](docs/01-charter-and-scope.md) | Project charter, constraints, feasibility, and roadmap |
| [docs/02-subsystem-map.md](docs/02-subsystem-map.md) | SpringBoard & PosterBoard process and framework topology |
| [docs/03-version-delta.md](docs/03-version-delta.md) | Tracked structural and UI differences between iOS 18.5 and iOS 26.6.2 |
| [docs/04-restoration-spec.md](docs/04-restoration-spec.md) | Restoration design specification for Home Screen, Lock Screen, and PosterBoard |
| [docs/05-legal-and-compliance.md](docs/05-legal-and-compliance.md) | Clean-room and GitHub compliance checklist |
| [docs/06-code-level-targets.md](docs/06-code-level-targets.md) | Class-family mapping (`MS-01`–`MS-12` / `PB-01`–`PB-06`) and static analysis workflow |
| [docs/07-23G90.md](docs/07-23G90.md) | `23G90` probe flags, measurement notes, and verification steps |
| [docs/coreui-stack-validation.md](docs/coreui-stack-validation.md) | CoreUI `.iconstack` validation and icon contour check results |
| [docs/lock-screen-player-material.md](docs/lock-screen-player-material.md) | `22F76` vs `23G90` `MTMaterialView` recipe mapping and media host observations |
| [docs/vphone-home-gesture.md](docs/vphone-home-gesture.md) | `vPhone 0.5.63` bottom-edge gesture forwarding setup and evidence |
| [tweak/README.md](tweak/README.md) | Tweak package overview and build notes |
| [tools/README.md](tools/README.md) | Python analysis and test utilities |
| [spec-code/README.md](spec-code/README.md) | Clean-room theoretical override code blueprints |
| [prototype/README.md](prototype/README.md) | Phase 4 clean-room visual comparison prototype notes |

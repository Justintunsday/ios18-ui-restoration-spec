# antiglass — iOS 18.5 UI Restoration Spec & Tweak (Target: iOS 26.6.2)

Clean-room architecture specifications, analysis tools, and a working **RootHide (`iphoneos-arm64e`) & Rootless (`iphoneos-arm64`)** tweak (`com.ios18spec.classicui`, **`v0.10.59-beta.1`**, Debian `0.10.59~beta1`) restoring the **iOS 18.5 (`22F76`)** visual, icon, symbol, and material lifecycle on **iOS 26.6.2 (`23G90`)** research VMs (`vPhone`, `393×852 pt` @ `3×`, iPhone 16 profile).

> **Scope & Legal Compliance Notice**: This repository is strictly a clean-room UI restoration and research project targeting local virtual machines. It contains **no** jailbreak exploits, code-signing bypasses, IPSW firmware images, system binaries, extracted private frameworks, or copyrighted Apple visual assets. See [docs/05-legal-and-compliance.md](docs/05-legal-and-compliance.md) for details.

## Current Status

[Beta 1 downloads](https://github.com/Justintunsday/ios18-ui-restoration-spec/releases/tag/v0.10.59-beta.1) · Open **Settings → Display & Brightness → Liquid Glass → AntiGlass** for the master switch, individual controls and respring. This build includes the Spotlight field update based on 22F76. The test VM has a known dictionary lookup crash during Spotlight searches, also reproduced before the field update. Rootless runtime testing remains pending.

**Beta 1 (`v0.10.59-beta.1`)** unifies system-wide iOS 18.5 (`22F76`) App icon, system functional icon, and SF Symbol restoration at the `IconServices` / `IconFoundation` / `CoreUI` layer via a dedicated headless dylib (`IOS18ClassicIcons.dylib`, zero `UIKit` or `libsubstrate`/`libellekit` linkage) alongside the existing `IOS18ClassicUI.dylib` shell restoration. See [docs/alpha2-icon-and-symbol-pipeline.md](docs/alpha2-icon-and-symbol-pipeline.md) for the complete architecture and verification matrix.

- **Default branch**: `main`
- **Tweak package**: `com.ios18spec.classicui` **`0.10.59~beta1`** ([tweak/control](tweak/control)) — dual builds for **RootHide (`iphoneos-arm64e`)** and **Rootless (`iphoneos-arm64`)**
- **Target environment**: iOS 26.6.2 (`23G90`) `arm64e`, tested on `vPhone` (`393×852 pt` @ `3×`)
- **Reference baseline**: iOS 18.5 (`22F76`)
- **CI build verification**: GitHub Actions (`macos-15-intel`) builds and verifies both RootHide (`arm64e` Mach-O CPU subtype **`0x80000002`**) and Rootless (`arm64`) `.deb` packages, verifying zero `UIKit` / `libsubstrate` / `libellekit` linkage on `IOS18ClassicIcons.dylib`
- **Alpha 2 system-wide icon & symbol verification**: Passed on live `vPhone` across both **Light** and **Dark** modes (including live appearance toggling without respringing and clean stock iOS 26 restoration via `ios18spec.disable`) across Home Screen, Dock, Folders, App Library, Spotlight, Settings Main & Settings → Apps, App Switcher, Share Sheet, Control Center, and Lock Screen / Notification Center.

## Implemented Restoration Scope (`v0.10.59-beta.1`)

### Unified System-Wide Icon & Symbol Pipeline (`IOS18ClassicIcons.dylib`)
- **Pure Objective-C Headless Injection**: Swizzles `IconServices`, `IconFoundation`, `CoreUI`, and `IconRendering` using `<objc/runtime.h>` with zero `UIKit`/`libsubstrate`/`libellekit` link dependencies; supports both `iconservicesagent` shared-cache mode (with `.antiglass-stamp` auto-invalidation) and transparent client-side `ISConcreteIcon` local generation fallback.
- **Classic System App Icons & Geometry**: Serves local iOS 18.5 Light & Dark system icons (from `/var/mobile/Library/IOS18Icons` mirrored into `/private/var/tmp/ios18spec-icons`) at the `IconServices` source while preserving dynamic Calendar and live SpringBoard Clock, applying exact `0.225` continuous corners (`ext 1.528665`).
- **Complete Third-Party De-Glassing (`.iconstack` + Legacy + Static Xcode 26 Exports)**:
  - Direct CoreUI `.iconstack` CSI flat rendering ([tweak/FlatStack.h](tweak/FlatStack.h)) with O(1) catalog pre-check and per-catalog caching, removing all TLV `0x3fd` specular/translucency/shadow layers, `lighting`, and `.shine` overlays.
  - Bypasses `ISMultisizedAppAssetCatalogResource` runtime Liquid Glass wrapping (`_lookupForSize:scale:`), suppresses `layerDataForSize:scale:`, unwraps `ISIconStackCompositeResource`, and clears `ISResourceProvider` option bit 3.
  - Universally detects and strips pre-baked Xcode 26 Icon Composer `0.26` directional specular bevels from static non-`.iconstack` bitmaps (`IOS18CreateDebeveledCGImageIfNeeded`) without per-app hardcoding, dimming, blurring, or cropping.
- **System Functional Icons & SF Symbols**: Restores classic flat `_CUIGraphicVariantVectorGlyph` (`0.225`) colored Settings menu icons via `IFDefaults` / `IFSymbol -_useIconStack = NO`, removes Notification Center `NCGlyphControl` glass capsules, suppresses toolbar/bar button monochromatic glass treatment without globally flattening SF Symbol weights, and keeps Spotlight isolated (`SpotlightIconGlassOff`, `kIsSpotlightProcess`).

### In-App UIKit Compatibility & Classic Stock Apps Restoration ([docs/classic-apps-ui-restoration.md](docs/classic-apps-ui-restoration.md))
- Sets `UIDesignRequiresCompatibility` via `CFBundle` / `NSBundle` hooks and suppresses `_UISolariumEnabled` for regular apps while explicitly excluding `SpringBoard`, `PosterBoard`, `*Poster*`, `Spotlight`, and `iconservicesagent` (`kSkipCompatDesign = YES`).
- **Phone (`PhoneClassic`)**: Restores Apple's built-in 5-tab classic layout (`Favorites | Recents | Contacts | Keypad | Voicemail`) via `CAUILayoutManager -current -> 0` and restores flat translucent circular keypad buttons (`PHHandsetDialerNumberPadButton` / `TPNumberPadButton` glass opt-out + dynamic `0.10`/`0.20` alpha).
- **Calculator (`CalculatorClassic`)**: Restores classic flat orange top-bar icons and flat matte 3-role circular buttons (`#5C5C5F`, `#2A2A2C`, `#FF9F0A`) with zero specular bevels using `screenBlendMode` compositing over SwiftUI's canvas with tap-flash feedback.
- **Safari (`SafariClassic`)**: Suppresses `WBSFeatureAvailability` Solarium flags (`slm`/`ctb`/`tc`), maps iOS 26 Compact Floating mode to classic Bottom Tab Bar, restores `12 pt` continuous URL card corners, and supplies a full-width frosted bottom chrome bar with hairline top separator.
- **Apple Music (`MusicClassic`)**: Re-hosts `UITabBarController` `bottomAccessory` (`BottomPlayerViewController`) as a full-width `64 pt` classic frosted docked Mini-Player above `UITabBar`, restores equal-width red-on-gray `Play`/`Shuffle` album buttons (`Music/{bilby,joe,in_with_the_new}`), and restores classic `34 pt` Library avatar sizing.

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
2. Packages both RootHide (`THEOS_PACKAGE_SCHEME=roothide`) and Rootless (`THEOS_PACKAGE_SCHEME=rootless`) `.deb` bundles.
3. Verifies the RootHide `arm64e` Mach-O CPU subtype **`0x80000002`** on both `IOS18ClassicUI.dylib` and `IOS18ClassicIcons.dylib`, confirms `IOS18ClassicIcons.dylib` has zero `UIKit` / `libsubstrate` / `libellekit` linkage, and verifies the Rootless `arm64` package layout.
4. Uploads both `IOS18ClassicUI-roothide-deb` and `IOS18ClassicUI-rootless-deb` artifacts.

### Runtime Diagnostic Flags

Runtime flags are checked once at process launch under `/private/var/tmp/` via POSIX `access()` (production runs perform zero disk log I/O unless `ios18spec.debug` is present):

| Flag file | Effect |
| :--- | :--- |
| `ios18spec.disable` | Disables the entire tweak (highest priority). |
| `ios18spec.debug` | Enables opt-in diagnostic logging (`ios18spec-loaded.txt` / `ios18spec-iconservices.log`). |
| `ios18spec.legacyblur` | Reverts SpringBoard Dock/platter backdrops to fixed-light legacy recipe 19 blur. |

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
│   ├── control                      # Package metadata (v0.10.59-beta.1 / 0.10.59~beta1)
│   ├── IOS18ClassicUI.plist         # UI process filter
│   ├── IOS18ClassicIcons.plist      # Headless IconServices/IconFoundation/CoreUI filter
│   ├── Common.h                     # Shared runtime state, fast helpers & module entry points
│   ├── Tweak.x                      # Core entry point, feature flags, bundle compat & UIVisualEffectView
│   ├── SpringBoardHome.x            # Shared IconGlassOff, Home Screen, Dock, Folders, App Library & Zoom
│   ├── CoverSheet.x                 # Lock Screen, PosterBoard, Passcode, Notifications & Media Player
│   ├── ControlCenter.x              # Control Center materials, geometry & runtime hooks
│   ├── ClassicApps.x                # Phone, Calculator, Safari & Apple Music iOS 18.5 UI restoration
│   ├── IconServicesTweak.m          # Pure-ObjC unified icon, symbol & two-stage bevel-stripping pipeline
│   ├── FlatStack.h                  # O(1)-indexed CoreUI .iconstack flat CSI renderer (zero UIKit)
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
| [docs/alpha2-icon-and-symbol-pipeline.md](docs/alpha2-icon-and-symbol-pipeline.md) | Alpha 2 unified `IconServices`/`IconFoundation`/CoreUI icon & SF Symbols architecture and live verification matrix |
| [docs/coreui-stack-validation.md](docs/coreui-stack-validation.md) | CoreUI `.iconstack` validation and icon contour check results |
| [docs/lock-screen-player-material.md](docs/lock-screen-player-material.md) | `22F76` vs `23G90` `MTMaterialView` recipe mapping and media host observations |
| [docs/vphone-home-gesture.md](docs/vphone-home-gesture.md) | `vPhone 0.5.63` bottom-edge gesture forwarding setup and evidence |
| [tweak/README.md](tweak/README.md) | Tweak package overview and build notes |
| [tools/README.md](tools/README.md) | Python analysis and test utilities |
| [spec-code/README.md](spec-code/README.md) | Clean-room theoretical override code blueprints |
| [prototype/README.md](prototype/README.md) | Phase 4 clean-room visual comparison prototype notes |

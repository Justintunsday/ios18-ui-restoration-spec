# antiglass Alpha 2 — Unified iOS 18.5 (22F76) Icon & SF Symbols Pipeline on iOS 26.6.2 (23G90)

Target configuration: **iOS 26.6.2 (23G90) → iOS 18.5 (22F76)**, `393×852 pt @ 3×`, `arm64e` (`CPU subtype 0x80000002`), RootHide (`iphoneos-arm64e`) and Rootless (`iphoneos-arm64`).

---

## 1. Root Cause Analysis: Why Alpha 1 Only Covered SpringBoard

In Alpha 1 (`v0.10.59-alpha.1`), icon restoration happened primarily at SpringBoard's display layer (`SBLeafIcon`, `SBIconImageView`, `SBHIconImageCache`), while `iconservicesagent` and `IconFoundation` still produced iOS 26 Liquid Glass / Solarium icons for all other system surfaces (Settings, Spotlight, Notification Center, Lock Screen, Multitasking, Share Sheet, Control Center, Screen Time, Battery, iPhone Storage, Permission Prompts, Shortcuts, Widgets, System Alerts).

Direct binary diffing of **22F76 vs 23G90** identified seven root causes:

1. **Master Solarium Switch in `IconServices`**:
   - `-[ISDefaults isSolariumEnabled]` (`23G90 0x1a921ebc0`) unconditionally returns `YES` (`mov w0, #1; ret`).
   - `iconStackAppIconsAllowed` tail-calls `isSolariumEnabled`; `ISImageDescriptor -continuousCornerRadius` (0.26 vs 0.225), `ISPlatformInfo -supportsRequestingIconStacksForPlatform:`, `ISRecordResourceProvider -resolveResources` / `-_determineRecipe`, `ISAssetCatalogResource -assetAppearance`, `ISGenericFolderIcon`, `ISEmbossedEffect`, `ISTextLayer`, and `ISSymbolLayer` all gate on `isSolariumEnabled`.
2. **Master Solarium Switch in `IconFoundation` (Settings Colored Menu Icons & Graphic Symbols)**:
   - `-[IFDefaults isSolariumEnabled]` (`23G90 0x1bc6e2854`) checks `_os_feature_enabled_impl("SwiftUI", "Solarium")`.
   - `-[IFSymbol _useIconStack]` (`23G90 0x1bc6dee80`) gates `-[IFSymbol imageForGraphicSymbolDescriptor:]` (`0x1bc6dd504`). When `YES`, Settings colored menu icons render through `_iconStackForGraphicSymbolDescriptor:` (Liquid Glass). When `NO`, `IFSymbol` directly restores the native iOS 18.5 `_CUIGraphicVariantVectorGlyph` flat S-curve gradient renderer (`0.225` continuous rounded rect).
3. **`iconservicesagent` Process, Seatbelt Sandbox & Dual-Mode Transport**:
   - `iconservicesagent` runs as UID `276` (`_iconservices`) under `temporary-sandbox` with NO UIKit linkage.
   - Its code-signature entitlements allow read-only access to `/private/var/containers/Bundle/Application/` (including RootHide `<jbroot>`) and read-write access to `com.apple.IconsCache`, `/private/var/tmp/`, and `/private/var/mobile/Library/Caches/com.apple.iconservicesagent/`.
   - `/var/mobile/Library/IOS18Icons/` is mirrored into `/private/var/tmp/ios18spec-icons/` (by `postinst` and unsandboxed `SpringBoard`) so `iconservicesagent` and sandboxed UI processes read identical local classic system icons.
   - `IOS18ClassicIcons.dylib` is written in pure Objective-C + `<objc/runtime.h>` swizzling with **zero** `UIKit`, `libsubstrate`, or `libellekit` link dependencies (only `Foundation`, `CoreGraphics`, `ImageIO`).
   - **Dual-mode transport**: When injected into `iconservicesagent`, it publishes `com.ios18spec.classicui.agentActive` and serves every client through the shared `com.apple.IconsCache` (with `.antiglass-stamp` automatic self-invalidation). In environments where `iconservicesagent` is not injected (such as the vPhone research VM), client-side `ISConcreteIcon` hooks transparently run the identical `ISGenerationRequest` pipeline locally with an in-process `NSCache` (`countLimit = 256`).
4. **CoreUI `.iconstack` Multi-Layer Icon Composer Rendering**:
   - High-level `CUICatalog -iconLayerStackWithName:...` misses single-stop Automatic gradients (`ARGA`/`ARGN`) and masked `fillName` references in CSI tag `0x3fc`.
   - Direct CSI parsing (`tweak/FlatStack.h`) via `[[catalog _themeStore] themeStore]` with an O(1) `_IS_possibleIconStackExistsWithName:platform:4` pre-check and per-catalog associated lookup cache renders every `.iconstack` flat (`0x3fb` root, `0x3fc` groups, `0x3fd` `ARGG`/`ARGA`/`ARGN` gradients, `0x3f1` Display P3/sRGB colors, `0x3f9`/`9` raw & LZFSE `DWAR` SVGs via `CoreSVG`, bitmap elements via `unslicedImage`) while ignoring TLV `0x3fd` (specular, translucency, shadowStyle, shadowOpacity), `lighting`, and `.shine` layers.
5. **Runtime Liquid Glass Wrapping on Legacy Multisized Icons**:
   - Disassembly of `-[ISMultisizedAppAssetCatalogResource imageForSize:scale:]` (`0x1a927d39c`) proved it bypasses `isSolariumEnabled` and unconditionally invokes `_finalizedIconForSize:scale:` → `ISIconStackComposer` → `ICRFinalizedIcon` unless `safeBoot == YES`.
   - `IOS18ClassicIcons.dylib` hooks `ISMultisizedAppAssetCatalogResource -imageForSize:scale:` to call `[self _lookupForSize:size scale:scale]` directly, suppresses `layerDataForSize:scale:` across all stack resource classes, unwraps `ISIconStackCompositeResource -wrappedResource`, clears option bit 3 (`options &= ~8ULL`) in `+[ISResourceProvider resourceWithBundleURL:iconDictionary:options:]`, and forces `ISDefaults -prepareImageBagIconsOutOfProcess` to `NO`.
6. **Xcode 26 Pre-Baked Static Icon Composer Bevels (No `.iconstack`)**:
   - Some third-party apps compiled with Xcode 26 (`DTXcodeBuild: 27A*`) ship **no `.iconstack` at all**; instead, their `Assets.car` contains static `1024×1024` bitmaps exported from Icon Composer with the iOS 26 `0.26`-squircle directional Liquid Glass specular bevel permanently baked into the pixels (both Light and Dark appearances). Because the `0.26` arc sits inward of iOS 18.5's `0.225` continuous corner, masking alone leaves the baked rim exposed.
   - `IOS18CreateDebeveledCGImageIfNeeded` detects these bitmaps universally (zero bundle-ID hardcoding) via the exact anisotropic physical signature of Icon Composer's 135°/-45° directional lighting (opaque corners + sharp bright specular ridge at `t ∈ [0.050..0.074]` on Top-Left & Bottom-Right diagonals dramatically exceeding Top-Right & Bottom-Left, plus a white-background branch checking Bottom-Right ridge and bottom straight-edge rim), and projects only the outer baked bevel ring (`inset = 2.6%`, `rc = 20.5%`) cleanly inward via bilinear sampling from the authored interior. Non-beveled icons and symmetric framed icons never match and pass through bit-for-bit untouched.
7. **System App Icons & Spotlight Isolation**:
   - `ISCustomIconManager`, `ISApplicationIdentityIcon`, and `ISRecordResourceProvider` serve `IOS18ClassicAppIconResource` (40 Light + 40 Dark system icons, compositing Dark cutouts onto the authentic `49/255 → 20/255` charcoal ramp) directly into `ISiOSAppRecipe` (`0.225` continuous rounded rect), preserving live dynamic Calendar (`com.apple.mobilecal`) and live SpringBoard Clock (`com.apple.mobiletimer`).
   - `Spotlight` is excluded from `UIDesignRequiresCompatibility`, Solarium feature-flag overrides, and opaque search-bar blur overrides (`kIsSpotlightProcess`), while `SpotlightIconGlassOff` disables `SBIcon -allowsGlass`, `SBLeafIcon -supportsIconLayers`, and `SBIconImageView` image-layer glass so Spotlight displays crisp classic icons and a clean native search bar.

---

## 2. 22F76 vs 23G90 System Functional Icons & SF Symbols Diff Summary

Binary & `Assets.car` comparison between **22F76** (`CrystalF22F76`) and **23G90**:

| Bundle / Framework | 22F76 | 23G90 | Verified Differences |
| --- | --- | --- | --- |
| `CoreGlyphs.bundle/Assets.car` | 7,699 facets | 8,306 facets (+643, -36) | 7,481 common facets keep identical geometry/alignment (`TLV 1001/1003`); 182 facets changed metrics (primarily `app`/`*.app` squircle `0.225→0.26`, `moon`/`moon.fill`, `cellularbars`, `message`/`message.fill`, `bell.badge.fill`, `arrow.clockwise`/`counterclockwise`/`up.arrow.down`, `tray.and.arrow.down`). Remaining payload diffs are SF Symbols 7 draw-on animation metadata. |
| `CoreGlyphsPrivate.bundle/Assets.car` | 1,257 facets | 1,569 facets (+356, -44) | 58 common facets changed metrics (primarily `*.app`, `app.grid.2x2.*`, `app.stack`, `apple.*`, `health.fill`, `camera.nightmode`). |
| `CoreGlyphsPrivate.bundle/container_recipes.plist` | 570 symbols | 617 symbols (+50, -3) | 11 changed recipes, notably `battery.100percent` and `battery.50percent` (`y_offset` `0.014 → 0.003105`, `pointsize_to_shape_mul` `2.028 → 1.998`). |
| `IconFoundation` (`IFDefaults`, `IFSymbol`) | Classic `_CUIGraphicVariantVectorGlyph` | Liquid Glass `_iconStackForGraphicSymbolDescriptor:` | Restored natively by returning `NO` from `IFDefaults -isSolariumEnabled` / `-iconStackAppIconsAllowed` and `IFSymbol -_useIconStack`, plus clamping `CUIVectorGlyphGraphicVariantOptions -roundedRectCornerRadius` from `0.26` back to `0.225`. |
| `UserNotificationsUIKit` (`NCGlyphControl`) | Absent | Added `_configureGlassForPresentedView` | Suppressed to remove Liquid Glass capsule around Notification Center glyph buttons. |
| `UIKitCore` (`_UIButtonBarButtonVisualProviderIOS`, `_UIContextMenuPlatformMetrics`, `_UIStatusBar*`) | Classic bars & menus | Added `_updateMonochromaticTreatment`, glass menu metrics | In-app bars/toolbars/Tab Bars use `UIDesignRequiresCompatibility = YES` + Solarium FF off + `_updateMonochromaticTreatment` suppression without globally overriding SF Symbol weights. Status Bar classes (`_UIStatusBarCellularItem`, `_UIStatusBarWifiItem`, `_UIStatusBarBatteryItem`) retained 22F76 method parity. |
| `CoverSheet` (`CSQuickActionsButton`, `CSQuickAction`) | 50 pt circles | 58 pt glass circles | Preserved 50 pt diameter + exact 22F76 3× contour scaling (`flashlight.*` `0.944`, `camera.fill` `0.897`). |
| `ControlCenterUIKit` & `MediaControls` | Classic translucent materials | Tinted glass buttons / `MRUTransportButton -iconStyle` | Preserved all CC material/punch-out/vibrancy hooks and disabled Solarium feature flags so `MRUTransportButton` stays on its classic style branch. |

---

## 3. Unified Architecture Overview

```
System / App Icon Request
        │
        ▼
ISIcon / ISBundleIdentifierIcon / ISBundleIcon / ISApplicationIdentityIcon / PKIconImageCache
        │  (iconservicesagent when injected, or client-side ISConcreteIcon local ISGenerationRequest)
        ▼
[1] Classic System App? (/var/mobile/Library/IOS18Icons -> /private/var/tmp/ios18spec-icons)
    ├─ YES (excl. dynamic Calendar) -> IOS18ClassicAppIconResource (Light / Dark + 49->20 charcoal)
    └─ NO -> ISAssetCatalogResource / ISMultisizedAppAssetCatalogResource / IFImageBag
                 ├─ Has .iconstack (O(1) pre-check + layout 0x3fb)?
                 │    └─ YES -> FlatStack.h direct CSI renderer (no 0x3fd glass, no lighting, no .shine)
                 └─ Legacy / static non-stack bitmap (_lookupForSize:scale:, bypassing ICR glass)
                      ├─ Matches Xcode 26 pre-baked 0.26 Icon Composer bevel signature?
                      │    └─ YES -> IOS18CreateDebeveledCGImageIfNeeded (inward contour projection)
                      └─ Standard flat artwork -> untouched original pixels
        │
        ▼
ISCompositor + ISiOSAppRecipe -> Exact 0.225 continuous rounded rect (ext 1.528665)
        │
        ▼
com.apple.IconsCache (.antiglass-stamp) / per-process NSCache
        │
        ▼
Reused identically across Home, Dock, Folders, App Library, Spotlight, Settings,
Notifications, Lock Screen, Switcher, Control Center, Share Sheet, Siri,
Screen Time, Battery, Storage, Permission Prompts, Shortcuts, Widgets, Alerts
```

---

## 4. Live Verification Matrix (`23G90`, `393×852 pt @ 3×`)

Verified on live `vPhone` across both **Dark** and **Light** modes (including live Control Center Dark ↔ Light switching with zero respring, `SpringBoard` restart persistence, and clean stock iOS 26 restore via `ios18spec.disable`):

| Surface | Light Mode | Dark Mode | Key Verified Apps / Items |
| --- | --- | --- | --- |
| Home Screen & Dock | Passed | Passed | 40 classic Apple icons, live `Calendar`, live `Clock`, `.iconstack` (`Feather`, `Aidoku`, `Inferno`, `ompanion`, `Games`, `Preview`), static Xcode 26 (`iGhostVT`, `Xrash`, `Fila`, `Inspector`, `Irisin` — zero bevel rim), legacy (`Sileo`) |
| Desktop Folders (Closed 3×3 & Open) | Passed | Passed | `Utilities` (`Voice Memos`, `Compass`, `Measure`, `Magnifier`, `Calculator`, `Shortcuts`, `Passwords`) |
| App Library (Pods, 2×2 Mini-Grid, List) | Passed | Passed | `Settings`, `Irisin`, `Sileo`, `Fila`, `ompanion`, `Inferno`, `Aidoku`, `Feather`, `Preview`, `Games`, `Maps`, `Mail`, `Notes`, `Safari` |
| Spotlight & Siri Suggestions | Passed | Passed | `Feather`, `Settings`, `Irisin`, `ompanion`, clean search bar & query states |
| Settings Main & Settings → Apps (`A–X`) | Passed | Passed | Flat `0.225` Settings menu icons; all third-party & system apps matching Home Screen |
| App Switcher (Multitasking) | Passed | Passed | Card header icons (`Settings`, `Safari`, `Calculator`, `App Store`) |
| Share Sheet (`SharingViewService`) | Passed | Passed | `AirDrop`, `Mail`, `Notes`, `Reminders`, `Journal` + classic action SF Symbols |
| Control Center & Lock Screen / Notification Center | Passed | Passed | Classic frosted materials, SF Symbols, Lock Screen quick actions, `Tips` notification icon |
| Disable / Re-enable Lifecycle | Passed | Passed | `ios18spec.disable` cleanly restores stock iOS 26; removing flag cleanly restores Alpha 2 |

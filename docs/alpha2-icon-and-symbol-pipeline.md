# antiglass Alpha 2 — Unified iOS 18.5 (22F76) Icon & SF Symbols Pipeline on iOS 26.6.2 (23G90)

Target configuration: **iOS 26.6.2 (23G90) → iOS 18.5 (22F76)**, `393×852 pt @ 3×`, `arm64e` (`CPU subtype 0x80000002`), RootHide (`iphoneos-arm64e`) and Rootless (`iphoneos-arm64`).

---

## 1. Root Cause Analysis: Why Alpha 1 Only Covered SpringBoard

In Alpha 1 (`v0.10.59-alpha.1`), icon restoration happened primarily at SpringBoard's display layer (`SBLeafIcon`, `SBIconImageView`, `SBHIconImageCache`), while `iconservicesagent` and `IconFoundation` still produced iOS 26 Liquid Glass / Solarium icons for all other system surfaces (Settings, Spotlight, Notification Center, Lock Screen, Multitasking, Share Sheet, Control Center, Screen Time, Battery, iPhone Storage, Permission Prompts, Shortcuts, Widgets, System Alerts).

Direct binary diffing of **22F76 vs 23G90** identified five root causes:

1. **Master Solarium Switch in `IconServices`**:
   - `-[ISDefaults isSolariumEnabled]` (`23G90 0x1a921ebc0`) unconditionally returns `YES` (`mov w0, #1; ret`).
   - `iconStackAppIconsAllowed` tail-calls `isSolariumEnabled`; `ISImageDescriptor -continuousCornerRadius` (0.26 vs 0.225), `ISPlatformInfo -supportsRequestingIconStacksForPlatform:`, `ISRecordResourceProvider -resolveResources` / `-_determineRecipe`, `ISAssetCatalogResource -assetAppearance`, `ISGenericFolderIcon`, `ISEmbossedEffect`, `ISTextLayer`, and `ISSymbolLayer` all gate on `isSolariumEnabled`.
2. **Master Solarium Switch in `IconFoundation` (Settings Colored Menu Icons & Graphic Symbols)**:
   - `-[IFDefaults isSolariumEnabled]` (`23G90 0x1bc6e2854`) checks `_os_feature_enabled_impl("SwiftUI", "Solarium")`.
   - `-[IFSymbol _useIconStack]` (`23G90 0x1bc6dee80`) gates `-[IFSymbol imageForGraphicSymbolDescriptor:]` (`0x1bc6dd504`). When `YES`, Settings colored menu icons render through `_iconStackForGraphicSymbolDescriptor:` (Liquid Glass). When `NO`, `IFSymbol` directly restores the native iOS 18.5 `_CUIGraphicVariantVectorGlyph` flat S-curve gradient renderer (`0.225` continuous rounded rect).
3. **`iconservicesagent` Process & Seatbelt Sandbox Constraints**:
   - `iconservicesagent` runs as UID `276` (`_iconservices`) under `temporary-sandbox` with NO UIKit linkage.
   - Its code-signature entitlements explicitly allow:
     - **Read-only**: `/private/var/containers/Bundle/Application/` (including RootHide `<jbroot>`), `/Applications/`, `/AppleInternal/Applications/`, `/Developer/Applications/`.
     - **Read-write**: `/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/`, `/private/var/tmp/`, `/private/var/mobile/Library/Caches/com.apple.iconservicesagent/`.
   - `/var/mobile/Library/IOS18Icons/` is NOT directly readable inside `iconservicesagent`'s Seatbelt sandbox; mirroring real files into `/private/var/tmp/ios18spec-icons/` (by `postinst` and unsandboxed `SpringBoard`) makes local classic system icons uniformly accessible to `iconservicesagent` on both RootHide and Rootless.
   - Splitting into a dedicated headless dylib (`IOS18ClassicIcons.dylib`, linking only `Foundation`, `CoreGraphics`, `ImageIO`) avoids pulling `UIKit`/`QuartzCore` into `iconservicesagent` and non-UIKit system daemons.
4. **CoreUI `.iconstack` Multi-Layer Icon Composer Rendering**:
   - High-level `CUICatalog -iconLayerStackWithName:...` misses single-stop Automatic gradients (`ARGA`/`ARGN`) and masked `fillName` references in CSI tag `0x3fc`.
   - Direct CSI parsing via `[[catalog _themeStore] themeStore]` (`enumerateKeysAndObjectsUsingBlock:`) gives full access to every `ISTC` rendition:
     - Layout `0x3fb` (`.iconstack` root, default `1024×1024`)
     - Layout `0x3fc` (group → `CGContextBeginTransparencyLayer` with authored `opacity` & `blendMode`)
     - Layout `0x3fd` (`ARGG` explicit linear gradients + `ARGA`/`ARGN` automatic 2-stop vertical gradients derived via Rec. 709 luminance `0.2126R + 0.7152G + 0.0722B` and `y = 0.10..0.90` background clamp)
     - Layout `0x3f1` (`RLOC` colors preserving Display P3, Extended sRGB, Extended Linear sRGB, sRGB)
     - Layout `0x3f9` / `9` (raw or LZFSE `0x801` `DWAR` SVG rendered via `CoreSVG` `CGSVGDocumentCreateFromData` / `CGContextDrawSVGDocument`)
     - Bitmap elements via `[[catalog _themeStore] renditionWithKey:]` → `unslicedImage`
     - TLV `0x3f4` (layer refs), TLV `0x3fc` (`fillName`, ignoring `lighting`), **TLV `0x3fd` completely ignored** (strips specular, translucency, shadowStyle, shadowOpacity), and `.shine`/`_shine`/`shine` layers excluded.
5. **System App Icon Override at `IconServices` Source**:
   - `-[ISBundleIdentifierIcon _makeResourceProviderAllowIconResourceFallback:]` (`0x1a923c24c`) and `-[ISBundleIcon _makeAppResourceProvider]` (`0x1a9253480`) both query `[[ISDefaults sharedInstance] enableAppIconOverides]` → `[[ISCustomIconManager sharedInstance] overrideResourceForBundleIdentifier:]`.
   - Returning an `IOS18ClassicAppIconResource` (dynamically conforming to `ISAssetCatalogResource`'s protocols, forwarding `appearance` in `ISResourceProvider -configureProviderFromDescriptor:`, setting `resourceType = 1`, `platform = 4`, `allowNonDefaultAppearances = YES`, `allowAlterationsToResourceArt = NO`, `isPrecomposed = NO`) serves exact Light + Dark classic system icons (compositing Dark transparent cutouts onto the iOS 18.5 `49/255 → 20/255` charcoal ramp) directly into `ISiOSAppRecipe` + `0.225` continuous rounded rect masking + `com.apple.IconsCache`.
   - Dynamic Calendar (`com.apple.mobilecal`) is excluded so live calendar date rendering remains intact; dynamic Clock (`com.apple.mobiletimer`) keeps live hands on SpringBoard (`SBHClockApplicationIconImageView` with Light & Dark classic faces) while static surfaces receive the classic iOS 18.5 Clock icon from `IconServices`.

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
ISIcon / ISBundleIdentifierIcon / ISBundleIcon / UIImage / PKIconImageCache
        │  (XPC → iconservicesagent, injected with headless IOS18ClassicIcons.dylib)
        ▼
[1] Classic System App? (/var/mobile/Library/IOS18Icons -> /private/var/tmp/ios18spec-icons)
    ├─ YES (excl. dynamic Calendar) -> IOS18ClassicAppIconResource (Light / Dark + 49->20 charcoal)
    └─ NO -> ISAssetCatalogResource / Assets.car
                 ├─ Has .iconstack (layout 0x3fb)?
                 │    └─ YES -> FlatStack.h direct CSI renderer (no 0x3fd glass, no lighting, no .shine)
                 └─ Legacy non-stack bitmap
                      └─ Standard iOS 18.5 ISiOSAppRecipe (isSolariumEnabled=NO, no ISFallbackIconFactory glare)
        │
        ▼
ISCompositor + ISiOSAppRecipe -> Exact 0.225 continuous rounded rect (ext 1.528665)
        │
        ▼
com.apple.IconsCache (auto-invalidated via .antiglass-stamp on version/icon/enable/disable change)
        │
        ▼
Reused identically across Home, Dock, Folders, App Library, Spotlight, Settings,
Notifications, Lock Screen, Switcher, Control Center, Share Sheet, Siri,
Screen Time, Battery, Storage, Permission Prompts, Shortcuts, Widgets, Alerts
```

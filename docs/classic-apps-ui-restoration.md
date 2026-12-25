# Classic Stock Apps UI Restoration (Phone, Calculator, Safari, Apple Music) & Lock Screen Passcode

Target baseline: **iOS 26.6.2 (`23G90`) → iOS 18.5 (`22F76`)** on `393×852 pt @ 3×`.
Implementation files: [tweak/ClassicApps.h](../tweak/ClassicApps.h) and [tweak/Tweak.x](../tweak/Tweak.x) (`%group PhoneClassic`, `CalculatorClassic`, `SafariClassic`, `MusicClassic`, `PasscodeClassic`).

## Global In-App Pipeline Updates
- **`_UISolariumEnabled` hook**: Returns `NO` when `!kSkipCompatDesign` (never applied to `SpringBoard`, `PosterBoard`, `*Poster*`, `Spotlight`, or `iconservicesagent`), ensuring UIKit and stock apps never take iOS 26 Solarium chrome branches.
- **`UIVisualEffectView` `tintColor` preservation**: For non-shell apps, tinted `UIGlassEffect` backgrounds preserve their solid `tintColor` cleanly (`%orig(nil)` + `backgroundColor = tint`) instead of discarding the tint into clear blur.
- **Process-scoped feature-flag gating**: `_os_feature_enabled_impl` overrides verified per-domain UI flags (`SpringBoard/SUTU` in `SpringBoard`, plus `TelephonyUtilities/PhoneClassicNewFavorites`, `Safari/{slm,ctb,tc}`, `Music/{bilby,joe,in_with_the_new}`, `MusicKit/library_pins`, `MusicUI/account_hub` in their respective apps) without touching core non-UI subsystems.

---

## 1. Phone (`com.apple.mobilephone` / `PhoneClassic`)
- **Classic 5-Tab Navigation (`Favorites | Recents | Contacts | Keypad | Voicemail`)**:
  - `23G90` `MobilePhone` requires `CallExperiencePhoneApp` to initialize `_phoneRecentsController` (`PhoneTabBarController -initWithRecentsController:`). Instead of disabling `CallExperiencePhoneApp`, `PhoneClassic` hooks `CAUILayoutManager -current` → `0`, selecting Apple's built-in 5-tab classic layout cleanly without crashing, and disables `TUFeatureFlags -phoneClassicNewFavoritesEnabled` → `NO`.
- **Classic iOS 18.5 Keypad Spacing & Proportions (`393×852 @ 3×`)**:
  - `UIScreen(TelephonyUI) -screenSizeCategory` and `PHUIConfiguration +screenSize` fall back to `0` (compact 3.5" layout: `67 pt` circles, `1.4 pt` horizontal gap, `7 pt` vertical gap) whenever a `393×852` (`2556 px`) device's MobileGestalt ProductType is absent from Apple's hardcoded switch table.
  - `PhoneClassic` restores exact verified `22F76`/`23G90` categories (`UIScreen -screenSizeCategory` → `5`, `PHUIConfiguration +screenSize` → `12` / `0xc`, with safety floors on `outerCircleDiameter`, `horizontalPadding`, and `verticalPadding`), restoring symmetric `78.0 pt` circles (matching the `78.0 pt` green Call button), `24.0 pt` horizontal gaps, and `18.0 pt` vertical gaps (`left = 55.7 pt`, `right = 55.3 pt`).
- **Classic Flat Circular Keypad Buttons**:
  - Hooks `PHHandsetDialerNumberPadButton` (`+isUsingGlass -> NO`, `+isUsingClearGlass -> NO`, `+unhighlightedCircleViewAlpha` delegating to `TPNumberPadDynamicButton` with `0.10` Light / `0.20` Dark fallback), `TPNumberPadButton` (`+isUsingGlass -> NO`, `+isUsingClearGlass -> NO`), `PHBottomBarButtonConfiguration` (`+usesGlass -> NO`), and no-ops `TPGlassHelper` sheet glass helpers.

## 2. Calculator (`com.apple.calculator` / `CalculatorClassic`)
- **Flat Matte Keypad Circles & Pills Across Basic, Scientific Portrait, and Scientific Landscape**:
  - `23G90` `CalculatorButtonStyle` unconditionally uses `SwiftUI._glassEffect(_Glass.explicit(.glass(variant)).tintColor(buttonColor), in: Capsule())`, leaving bare transparent `UIPlatformGlassInteractionView` hosts when `SwiftUI/Solarium` is disabled (which already restores classic flat orange top-bar icons via UIKit compatibility mode).
  - `CalculatorClassic` groups keypad button wrappers strictly by row (`midY` buckets) and sorts each row independently left-to-right by `midX`, so both Scientific Portrait's mixed grid (top 5 rows × 6 cols scientific + bottom 5 rows × 4 cols basic), Scientific Landscape (5 rows × 10 cols), and Basic (5 rows × 4 cols) resolve exact per-row color roles:
    - Upper scientific rows / landscape left scientific columns: `#1E1E20`
    - Basic top function row (`⌫`, `AC`, `%`): `#5C5C5F`
    - Basic digits & bottom row (`7..0`, `+/-`, `.`): `#2A2A2C`
    - Rightmost operator column (`÷`, `×`, `−`, `+`, `=`): `#FF9F0A`
  - Composited over `HostingView` via `CAFilter(type: @"screenBlendMode")` (`C_out = C_circle + C_glyph * (1 - C_circle)`), producing crisp anti-aliased white digits/math symbols with zero Liquid Glass specular rims and animated press-flash feedback.

## 3. Safari (`com.apple.mobilesafari` / `SafariClassic`)
- **Classic iOS 18.5 Status Bar, Bottom Tab Bar & Minimized Scroll Bar**:
  - Hooks `WBSFeatureAvailability` (`+isSolariumEnabled -> NO`, `+isSolariumCompactTabBarEnabled -> NO`), `Safari/{slm,ctb,tc}` → `NO`, `SFUnifiedBarMetrics -itemCornerRadius -> 10.0`, and `UIView -safari_setFlexibleGlassBackgroundEnabled: -> NO`.
  - Disables iOS 26 progressive-blur scroll pockets (`SFCapsuleCollectionView` `topScrollPocketInteraction` / `bottomScrollPocketInteraction` → `nil` and `SFThemeColorEffectView` `scrollPocketInteraction` → `nil`), eliminating both status-bar pixel bleed and the ~150 pt bottom white fog on scroll.
  - Backs top status bar `SFThemeColorEffectView` (`y = 0..54 pt`) with crisp `UIBlurEffectStyleSystemChromeMaterial` behind webpage theme fills (`_fillView`) so scrolled content never bleeds behind the clock/Dynamic Island.
  - Dynamically anchors the bottom `UIBlurEffectStyleSystemChromeMaterial` chrome tightly to the active on-screen `SFCapsuleView` (`8 pt` top padding when expanded, `4 pt` compact ~52 pt bar when minimized on scroll) with a crisp `1 px` top hairline separator, and strips the floating card fill/shadow when minimized so scrolled pages show classic iOS 18.5 bare domain text on the compact bottom bar.
  - Restores classic iOS 18.5 **System Blue** (`#007AFF` Light / `#0A84FF` Dark) bottom toolbar icons (`< > ↑ 📖 ❐`) via `_SFBarTheme` (`+controlsTintColorForStyle:`, `-controlsTintColor`) and `SFBarButtonGroupContainer` enabled button tinting, while elevating the Dark Mode URL card fill to `#3A3A3C` for crisp contrast against the dark frosted bottom bar.

## 4. Apple Music (`com.apple.Music` / `MusicClassic`)
- **Classic Full-Width Docked Mini-Player**:
  - `23G90` `Music.TabBarController` unconditionally wraps `Music.BottomPlayerViewController` inside a `UITabAccessory` passed to `-[UITabBarController setBottomAccessory:]`, which classic non-Solarium `UITabBarController` hides.
  - `MusicClassic` intercepts `-setBottomAccessory:` / `-setBottomAccessory:animated:`, hosts `accessory.contentView` in a full-width `64 pt` `UIBlurEffectStyleSystemChromeMaterial` bar flush above `UITabBar` with a `1 px` top separator, strips floating capsule chrome, and propagates `additionalSafeAreaInsets.bottom = 64.0` to child controllers so lists clear the mini-player and tapping opens Full-Screen Now Playing cleanly.
- **Classic Album Detail & Library Header**:
  - Disables `Music/{bilby,joe,in_with_the_new}`, `MusicKit/library_pins`, and `MusicUI/account_hub` to restore equal-width red-on-gray `[ ▶ Play ]  [ 🔀 Shuffle ]` album action buttons and classic navigation flow, and scales `AccountButtonWrapper` to classic `34 pt` profile avatar dimensions.

## 5. Lock Screen Passcode Background & Keypad (`SpringBoard` / `PasscodeClassic`)
- **22F76 vs 23G90 Root-Cause Findings**:
  - `CoverSheet.framework/dashBoardPasscodeBackground.materialrecipe` (`blurRadius: 20.0`, `tintAlpha: 0.15`, `white: 0`), `CSPasscodeBackgroundView` (`MTMaterialView` + `lightenSourceOver 0.25` + `plusD 0.20`), and `CSPasscodeViewController -aggregateAppearance:` (`backgroundStyle = 7`) remain identical in `23G90`.
  - What changed in `23G90` is Apple's `SpringBoard/SUTU` feature flag (tagged with iOS 26's Solarium disclosure UUID `d93266e9-085e-89fa-e56f-562531c789fe`), which switches Lock Screen Swipe-Up-To-Unlock / Passcode transition glass (`CSCoverSheetViewController -_shouldAllowGlassCoverSheet`) and swaps classic `SBPasscodeNumberPadButton` / `SBLightPasscodeNumberPadButton` for Liquid Glass `SBGlassPasscodeNumberPadButton` / `SBGlassLightPasscodeNumberPadButton` via `SBUIPasscodeLockNumberPad +canUseGlass`.
- **Restoration (`%group PasscodeClassic` in `SpringBoard`)**:
  - Overrides `("SpringBoard", "SUTU")` → `NO` in `SpringBoard`, hooks `SBUIPasscodeLockNumberPad +canUseGlass` → `NO`, `SBGlassPasscodeNumberPadButton +isUsingGlass` → `NO`, `SBGlassLightPasscodeNumberPadButton +isUsingGlass` → `NO`, strips any glass/rim subviews on `CSPasscodeBackgroundView`, and applies the same `UIScreen -screenSizeCategory` `393×852` fallback (`5`) so Passcode buttons inherit classic proportions as well.

---

## Verification Summary (Live `vPhone` `393×852 pt @ 3×`, Light & Dark Modes)
- **Phone**: 5 classic tabs (`Favorites`, `Recents`, `Contacts`, `Keypad`, `Voicemail`), symmetric `78.0 pt` flat keypad circles (`24.0 pt` hgap, `18.0 pt` vgap, matching `78.0 pt` green Call button) in Light (`0.10`) & Dark (`0.20`), zero crashes.
- **Calculator**: Flat matte buttons verified in both **Scientific Portrait** (5×6 `#1E1E20` + 5×4 `#5C5C5F / #2A2A2C / #FF9F0A`) and **Basic Portrait** (4×5), zero specular bevels, classic orange nav icons.
- **Safari**: Classic frosted Top Status Bar (`y = 0..54 pt`, zero scroll-pocket bleed), snug `8 pt` expanded Bottom Tab Bar with `12 pt` elevated URL card (`#FFFFFF` Light / `#3A3A3C` Dark), classic **System Blue** (`#007AFF` / `#0A84FF`) toolbar icons, and compact ~52 pt scrolled minimized bottom bar with bare domain text (`apple.com`) in Light & Dark modes.
- **Apple Music**: Classic docked `64 pt` Mini-Player above `Home | Radio | Library | Search`, live playback controls, smooth Full-Screen Now Playing sheet, equal-width Play/Shuffle buttons, balanced `34 pt` Library avatar in Light & Dark modes.
- **Lock Screen & Passcode**: Classic iOS 18.5 Lock Screen (`100 pt` clock, frosted notification card, `50 pt` Flashlight/Camera circles), `SpringBoard/SUTU` disabled and `SBUIPasscodeLockNumberPad +canUseGlass` → `NO` active in `SpringBoard` (note: vPhone virtualizes without physical SEP so the Settings Passcode toggle is unavailable on the VM; hooks are verified against `22F76` / `23G90` binary disassembly and loaded cleanly in `SpringBoard` with zero crashes).
- **Zero regressions & clean rollback**: Home Screen, Dock, Alpha 2 Icons, and Control Center verified intact; setting `/private/var/tmp/ios18spec.disable` cleanly restores stock iOS 26.

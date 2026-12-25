# Classic Stock Apps UI Restoration (Phone, Calculator, Safari, Apple Music)

Target baseline: **iOS 26.6.2 (`23G90`) → iOS 18.5 (`22F76`)** on `393×852 pt @ 3×`.
Implementation files: [tweak/ClassicApps.h](../tweak/ClassicApps.h) and [tweak/Tweak.x](../tweak/Tweak.x) (`%group PhoneClassic`, `CalculatorClassic`, `SafariClassic`, `MusicClassic`).

## Global In-App Pipeline Updates
- **`_UISolariumEnabled` hook**: Returns `NO` when `!kSkipCompatDesign` (never applied to `SpringBoard`, `PosterBoard`, `*Poster*`, `Spotlight`, or `iconservicesagent`), ensuring UIKit and stock apps never take iOS 26 Solarium chrome branches.
- **`UIVisualEffectView` `tintColor` preservation**: For non-shell apps, tinted `UIGlassEffect` backgrounds preserve their solid `tintColor` cleanly (`%orig(nil)` + `backgroundColor = tint`) instead of discarding the tint into clear blur.
- **Process-scoped feature-flag gating**: `_os_feature_enabled_impl` overrides only verified per-domain UI flags (`TelephonyUtilities/PhoneClassicNewFavorites`, `Safari/{slm,ctb,tc}`, `Music/{bilby,joe,in_with_the_new}`, `MusicKit/library_pins`, `MusicUI/account_hub`) without touching core non-UI subsystems.

---

## 1. Phone (`com.apple.mobilephone` / `PhoneClassic`)
- **Classic 5-Tab Navigation (`Favorites | Recents | Contacts | Keypad | Voicemail`)**:
  - `23G90` `MobilePhone` requires `CallExperiencePhoneApp` to initialize `_phoneRecentsController` (`PhoneTabBarController -initWithRecentsController:`). Instead of disabling `CallExperiencePhoneApp`, `PhoneClassic` hooks `CAUILayoutManager -current` → `0`, selecting Apple's built-in 5-tab classic layout cleanly without crashing, and disables `TUFeatureFlags -phoneClassicNewFavoritesEnabled` → `NO`.
- **Classic Flat Circular Keypad Buttons**:
  - `CallsDialer.framework` hardcodes `+PHHandsetDialerNumberPadButton isUsingGlass` → `YES` (causing `-buttonColor` to return `nil`) and `+unhighlightedCircleViewAlpha` → `1.0`.
  - `PhoneClassic` hooks `PHHandsetDialerNumberPadButton` (`+isUsingGlass -> NO`, `+isUsingClearGlass -> NO`, `+unhighlightedCircleViewAlpha` delegating to `TPNumberPadDynamicButton` with `0.10` Light / `0.20` Dark fallback), `TPNumberPadButton` (`+isUsingGlass -> NO`, `+isUsingClearGlass -> NO`), `PHBottomBarButtonConfiguration` (`+usesGlass -> NO`), and no-ops `TPGlassHelper` sheet glass helpers.

## 2. Calculator (`com.apple.calculator` / `CalculatorClassic`)
- **Flat Matte 3-Role Keypad Circles & Crisp Anti-Aliased White Glyphs**:
  - `23G90` `CalculatorButtonStyle` unconditionally uses `SwiftUI._glassEffect(_Glass.explicit(.glass(variant)).tintColor(buttonColor), in: Capsule())`, leaving bare transparent `UIPlatformGlassInteractionView` hosts when `SwiftUI/Solarium` is disabled (which already restores classic flat orange top-bar icons via UIKit compatibility mode).
  - `CalculatorClassic` dynamically resolves button grid coordinates `(col, row)` inside the SwiftUI keypad container (supporting Basic 4×5, Scientific, and Converter layouts without fixed screen coordinates) and renders flat matte iOS 18.5 circles (`#5C5C5F` top function row, `#2A2A2C` digits, `#FF9F0A` operators, `#1E1E20` scientific extras) in a transparent overlay view composited over `HostingView` with `CAFilter(type: @"screenBlendMode")`.
  - Over Calculator's pure black `#000000` canvas with white glyphs, screen blending (`C_out = C_circle + C_glyph * (1 - C_circle)`) is mathematically identical to premultiplied alpha compositing of crisp anti-aliased white text over matte circular buttons, with zero Liquid Glass specular rims and animated press-flash feedback (`touchesBegan` / `touchesEnded`).

## 3. Safari (`com.apple.mobilesafari` / `SafariClassic`)
- **Classic iOS 18.5 Bottom Tab Bar & Single Tab Top Bar**:
  - Hooks `WBSFeatureAvailability` (`+isSolariumEnabled -> NO`, `+isSolariumCompactTabBarEnabled -> NO`), `Safari/{slm,ctb,tc}` → `NO`, `SFUnifiedBarMetrics -itemCornerRadius -> 10.0`, and `UIView -safari_setFlexibleGlassBackgroundEnabled: -> NO`.
  - Maps iOS 26 Compact Floating mode (`3`) cleanly to Classic iOS 18.5 Bottom Tab Bar (`1`) via `SFFeatureManager -preferredCapsuleLayoutStyle` while preserving user selection between Bottom (`1`) and Top (`2`).
  - Clamps `SFCapsuleCollectionView -capsuleBackgroundCornerRadius` and `SFCapsuleView` background radius to `12.0 pt` continuous corners, styling the Bottom Tab Bar URL card with elevated Light/Dark card fills and attaching a full-width `UIBlurEffectStyleSystemChromeMaterial` frosted bottom chrome bar with a `1 px` top hairline separator.

## 4. Apple Music (`com.apple.Music` / `MusicClassic`)
- **Classic Full-Width Docked Mini-Player**:
  - `23G90` `Music.TabBarController` unconditionally wraps `Music.BottomPlayerViewController` inside a `UITabAccessory` passed to `-[UITabBarController setBottomAccessory:]`, which classic non-Solarium `UITabBarController` hides.
  - `MusicClassic` intercepts `-setBottomAccessory:` / `-setBottomAccessory:animated:`, hosts `accessory.contentView` in a full-width `64 pt` `UIBlurEffectStyleSystemChromeMaterial` bar flush above `UITabBar` with a `1 px` top separator, strips floating capsule chrome, and propagates `additionalSafeAreaInsets.bottom = 64.0` to child controllers so lists clear the mini-player and tapping opens Full-Screen Now Playing cleanly.
- **Classic Album Detail & Library Header**:
  - Disables `Music/{bilby,joe,in_with_the_new}`, `MusicKit/library_pins`, and `MusicUI/account_hub` to restore equal-width red-on-gray `[ ▶ Play ]  [ 🔀 Shuffle ]` album action buttons and classic navigation flow, and scales `AccountButtonWrapper` to classic `34 pt` profile avatar dimensions.

---

## Verification Summary (Live `vPhone` `393×852 pt @ 3×`, Light & Dark Modes)
- **Phone**: 5 classic tabs (`Favorites`, `Recents`, `Contacts`, `Keypad`, `Voicemail`), flat circular keypad fills in Light (`0.10`) & Dark (`0.20`), zero crashes.
- **Calculator**: Instant matte 3-role circular buttons on launch, verified live calculation (`25 × 4 = 100`), zero specular bevels, classic orange nav icons.
- **Safari**: Classic full-width frosted Bottom Tab Bar with `12 pt` elevated URL card (`google.com`) and crisp bottom toolbar icons in Light & Dark modes.
- **Apple Music**: Classic docked `64 pt` Mini-Player above `Home | Radio | Library | Search`, live playback controls, smooth Full-Screen Now Playing sheet, equal-width Play/Shuffle buttons, balanced `34 pt` Library avatar in Light & Dark modes.
- **Zero regressions & clean rollback**: Home Screen, Dock, Alpha 2 Icons, and Control Center verified intact; setting `/private/var/tmp/ios18spec.disable` cleanly restores stock iOS 26.

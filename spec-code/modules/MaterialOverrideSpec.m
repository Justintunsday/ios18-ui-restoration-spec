//
// MaterialOverrideSpec.m
// Layer: L1 — Material & Backdrop Pipeline Rollback Blueprint
// Covers: MS-02, MS-03, MS-05, MS-07, MS-08, MS-10, PB-03, §4.1 Precedence Matrix
//
// NOTE: Clean-Room architectural blueprint only (non-executable spec code).
// Target framework anchors (verify via tools/objc_header_diff.py):
//   - CoreMaterial / MaterialKit: SPEC_SYMBOL_PLACEHOLDER(MTMaterialView)
//   - UIKitCore: UIGlassEffect / UIVisualEffectView
//

#import "../include/RestorationConfig.h"

/// Computes the deterministic iOS 18.5 theoretical material recipe for a given surface,
/// enforcing the §4.1 Settings & Accessibility Precedence Matrix (P0 > P1 > P2).
IOS18MaterialRecipeTarget IOS18ResolveMaterialRecipe(
    IOS18MaterialSurface surface,
    IOS26EnvironmentPolicyState env
) {
    IOS18MaterialRecipeTarget recipe = {
        .gaussianBlurRadiusPt = 24.0,
        .saturationBoost      = env.darkModeEnabled ? 1.65 : 1.75,
        .flatTintAlpha        = env.darkModeEnabled ? 0.40 : 0.30,
        .dimOverlayAlpha      = 0.0,
        .disableRefraction    = true,
        .disableSpecularEdge  = true,
        .forceOpaqueFallback  = false
    };

    // P0 (Highest): Accessibility Reduce Transparency overrides all blur/glass aesthetics.
    if (env.reduceTransparencyEnabled) {
        recipe.gaussianBlurRadiusPt = 0.0;
        recipe.saturationBoost      = 1.0;
        recipe.flatTintAlpha        = 0.96;
        recipe.forceOpaqueFallback  = true;
        return recipe;
    }

    // Surface-specific theoretical targets (docs/04 §2.1, pending Phase 4 calibration)
    switch (surface) {
        case IOS18SurfaceDock: // MS-02
            recipe.gaussianBlurRadiusPt = 28.0; // Target: 24..32 pt
            recipe.saturationBoost      = env.darkModeEnabled ? 1.65 : 1.75;
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.42 : 0.32;
            break;

        case IOS18SurfaceFolderIcon: // MS-03 closed
            recipe.gaussianBlurRadiusPt = 22.0; // Target: 18..26 pt
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.38 : 0.28;
            break;

        case IOS18SurfaceFolderExpanded: // MS-03 open container
            recipe.gaussianBlurRadiusPt = 32.0; // Target: 28..36 pt
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.44 : 0.34;
            break;

        case IOS18SurfaceFolderBackdrop: // MS-03 fullscreen blur behind open folder
            recipe.gaussianBlurRadiusPt = 38.0; // Target: 30..45 pt
            recipe.dimOverlayAlpha      = env.darkModeEnabled ? 0.22 : 0.14;
            break;

        case IOS18SurfaceSearchPill: // MS-05
            recipe.gaussianBlurRadiusPt = 20.0; // Target: 16..24 pt
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.36 : 0.26;
            break;

        case IOS18SurfaceContextMenuBg: // MS-07 restored fullscreen blur + dim
            recipe.gaussianBlurRadiusPt = 32.0; // Target: 25..38 pt
            recipe.dimOverlayAlpha      = env.darkModeEnabled ? 0.32 : 0.20;
            break;

        case IOS18SurfaceAppLibraryCard: // MS-08 fixed frost card (suppress wallpaper bleed)
            recipe.gaussianBlurRadiusPt = 26.0; // Target: 22..30 pt
            recipe.saturationBoost      = 1.35; // Suppress aggressive wallpaper color shift
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.48 : 0.38;
            break;

        case IOS18SurfaceSpotlightBackdrop: // MS-10 iOS Home Spotlight pull-down mask
            recipe.gaussianBlurRadiusPt = 38.0; // Target: 30..45 pt peak
            recipe.dimOverlayAlpha      = env.darkModeEnabled ? 0.28 : 0.18;
            break;

        case IOS18SurfaceLockQuickAction: // PB-03 circular quick action buttons
            recipe.gaussianBlurRadiusPt = 20.0;
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.42 : 0.30;
            break;

        case IOS18SurfaceLockNotification: // PB-03 classic frosted notification stack cards
            recipe.gaussianBlurRadiusPt = 24.0;
            recipe.flatTintAlpha        = env.darkModeEnabled ? 0.50 : 0.42;
            break;
    }

    // P0: Increase Contrast boosts foreground separation and tint opacity.
    if (env.increaseContrastEnabled) {
        recipe.flatTintAlpha = (recipe.flatTintAlpha + 0.18 > 0.92) ? 0.92 : (recipe.flatTintAlpha + 0.18);
    }

    // P2: iOS 26.1 Liquid Glass Clear/Tinted preference.
    // Clear refraction is suppressed in restoration mode; Tinted may slightly raise frost legibility.
    if (env.systemLiquidGlassTintedPref) {
        recipe.flatTintAlpha = (recipe.flatTintAlpha + 0.06 > 0.85) ? 0.85 : (recipe.flatTintAlpha + 0.06);
    }

    return recipe;
}

/*
 * Theoretical Runtime Override Attachment Point (Blueprint Only):
 *
 * Target Class  : SPEC_SYMBOL_PLACEHOLDER(MTMaterialView) / UIVisualEffectView
 * Target Action : When a host view belonging to SpringBoardHome / CoverSheet / SpotlightUI
 *                 requests a Liquid Glass optical refraction effect (e.g., UIGlassEffect),
 *                 intercept visual effect configuration and substitute classic Gaussian blur
 *                 + saturation + flat tint parameters returned by IOS18ResolveMaterialRecipe().
 */

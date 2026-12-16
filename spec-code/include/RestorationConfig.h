//
// RestorationConfig.h
// Clean-Room Theoretical Override Specification Blueprint
//
// Target Device : iPhone 16 (iPhone17,3, arm64e, 393 x 852 pt @3x)
// Baseline Spec : iOS 18.5 (Build 22F76)
// Target OS     : iOS 26.6.2 (Build 23G90)
//
// Compliance: Pure theoretical parameter contract aligned 1:1 with docs/04-restoration-spec.md.
// All unverified visual tuning constants are theoretical targets pending Phase 4 calibration.
//

#ifndef IOS18_RESTORATION_CONFIG_H
#define IOS18_RESTORATION_CONFIG_H

#include <stdbool.h>
#include <stdint.h>

// Placeholder marker for private selectors / classes that MUST be verified locally
// via tools/objc_header_diff.py before any real runtime mapping.
#define SPEC_SYMBOL_PLACEHOLDER(name) /* UNVERIFIED_LOCAL_DIFF_TARGET: name */

// ============================================================================
// 1. iPhone 16 Verified Hardware & Safe Area Constants (docs/04 §2.2)
// ============================================================================
static const double kIP16ViewportWidthPt      = 393.0;
static const double kIP16ViewportHeightPt     = 852.0;
static const double kIP16ScaleFactor          = 3.0;
static const double kIP16TopSafeAreaPt        = 59.0;  // Status bar + Dynamic Island
static const double kIP16BottomSafeAreaPt     = 34.0;  // Home Indicator
static const double kIP16UsableSafeHeightPt   = 759.0; // 852 - 59 - 34

// ============================================================================
// 2. Five-Band Vertical Home Screen Budget (Theoretical Targets, Sum == 759 pt)
// ============================================================================
typedef struct {
    double band1TopBufferPt;         // Theoretical range:  8..14 pt
    double band2IconGrid4x6Pt;       // Theoretical range: 566..592 pt
    double band3SearchPagePillPt;    // Theoretical range:  38..44 pt
    double band4DockContainerPt;     // Theoretical range:  86..92 pt
    double band5BottomClearancePt;   // Theoretical range:   6..17 pt (Invariant: >= 6 pt)
} IOS18HomeScreenVerticalBudget;

static inline bool IOS18ValidateVerticalBudget(IOS18HomeScreenVerticalBudget b) {
    double total = b.band1TopBufferPt + b.band2IconGrid4x6Pt +
                   b.band3SearchPagePillPt + b.band4DockContainerPt +
                   b.band5BottomClearancePt;
    return (b.band5BottomClearancePt >= 6.0) &&
           (total <= kIP16UsableSafeHeightPt + 0.01) &&
           (total >= 704.0);
}

// ============================================================================
// 3. Icon & Dock Geometry Invariants (MS-01, MS-02)
// ============================================================================
static const double kIOS18SmallIconSizePt            = 60.0;
static const double kIOS18LargeIconTargetSizePt      = 70.0; // Target range: 68..72 pt
static const double kIOS18ContinuousSquircleRatio    = 0.223; // ~13.4 pt on 60 pt icon
static const double kIOS18MinIconToSearchGapPt       = 8.0;

typedef enum {
    IOS18HomeAppearanceLight     = 0,
    IOS18HomeAppearanceDark      = 1,
    IOS18HomeAppearanceAutomatic = 2,
    IOS18HomeAppearanceTinted    = 3
    // NOTE: iOS 26 "Clear" mode is intentionally excluded from the exposed iOS 18.5 baseline set.
} IOS18HomeAppearanceMode;

typedef enum {
    IOS18IconSizeSmall = 0, // 60 pt + visible label
    IOS18IconSizeLarge = 1  // 68..72 pt target + hidden label (iOS 18 baseline feature)
} IOS18IconSizeMode;

// ============================================================================
// 4. L1 Material / Backdrop Recipe Model (docs/04 §2.1)
// ============================================================================
typedef enum {
    IOS18SurfaceDock = 0,          // MS-02
    IOS18SurfaceFolderIcon,        // MS-03 (closed 3x3 icon container)
    IOS18SurfaceFolderExpanded,    // MS-03 (expanded folder container)
    IOS18SurfaceFolderBackdrop,    // MS-03 (fullscreen behind expanded folder)
    IOS18SurfaceSearchPill,        // MS-05
    IOS18SurfaceContextMenuBg,     // MS-07 (restored fullscreen blur + dim)
    IOS18SurfaceAppLibraryCard,    // MS-08
    IOS18SurfaceSpotlightBackdrop, // MS-10
    IOS18SurfaceLockQuickAction,   // PB-03
    IOS18SurfaceLockNotification   // PB-03
} IOS18MaterialSurface;

typedef struct {
    double gaussianBlurRadiusPt; // Theoretical target pending Phase 4 calibration
    double saturationBoost;      // Classic iOS 18 saturation multiplier
    double flatTintAlpha;        // Flat tint overlay opacity
    double dimOverlayAlpha;      // Optional fullscreen dim mask alpha
    bool   disableRefraction;    // Always true for Liquid Glass rollback
    bool   disableSpecularEdge;  // Always true for Liquid Glass rollback
    bool   forceOpaqueFallback;  // Set true under Reduce Transparency (P0)
} IOS18MaterialRecipeTarget;

// ============================================================================
// 5. Lock Screen & PosterBoard Clamping Constants (PB-01..PB-06, docs/04 §3)
// ============================================================================
static const double kIOS18LockDateStartYTargetPt     = 76.0;  // Target range: 72..80 pt
static const double kIOS18LockClockMaxBottomYPt      = 205.0; // Hard clamp invariant: y <= 205 pt
static const double kIOS18LockWidgetBarTopYPt        = 215.0; // Hard anchor: y ~ 215..295 pt
static const double kIOS18LockWidgetBarBottomYPt     = 295.0;
static const double kIOS18LockClockWidgetMinGapPt    = 10.0;  // widgetTop - clockBottom >= 10 pt
static const double kIOS18QuickActionDiameterTargetPt = 50.0;

// ============================================================================
// 6. Settings & Accessibility Precedence Matrix Input (docs/04 §4.1)
// ============================================================================
typedef struct {
    // P0 (Highest - Accessibility always wins)
    bool reduceTransparencyEnabled;
    bool increaseContrastEnabled;
    bool reduceMotionEnabled;

    // P1 (Appearance)
    bool darkModeEnabled;

    // P2 (iOS 26.1+ System Preferences)
    bool systemLiquidGlassTintedPref;      // Clear (false) vs Tinted (true)
    bool systemSwipeToOpenCameraEnabled;   // iOS 26.1 Settings > Camera switch
} IOS26EnvironmentPolicyState;

#endif // IOS18_RESTORATION_CONFIG_H

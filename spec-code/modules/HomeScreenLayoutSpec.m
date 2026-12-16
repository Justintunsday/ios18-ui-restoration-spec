//
// HomeScreenLayoutSpec.m
// Layer: L2 / L3 — Main Screen Geometry, Extension Fallback & Chrome Blueprint
// Covers: MS-01, MS-02, MS-03, MS-04, MS-06, MS-12
//
// NOTE: Clean-Room architectural blueprint only (non-executable spec code).
// Target framework anchors (verify via tools/objc_header_diff.py):
//   - SpringBoardHome : SPEC_SYMBOL_PLACEHOLDER(SBIconListGridLayoutConfiguration),
//                       SPEC_SYMBOL_PLACEHOLDER(SBIconView),
//                       SPEC_SYMBOL_PLACEHOLDER(SBDockView),
//                       SPEC_SYMBOL_PLACEHOLDER(SBHWidgetWrapperViewController),
//                       SPEC_SYMBOL_PLACEHOLDER(SBHHomeScreenCustomizationSheet)
//   - ChronoServices  : SPEC_SYMBOL_PLACEHOLDER(CHSWidgetRenderScheme)
//

#import "../include/RestorationConfig.h"

// ============================================================================
// 1. iPhone 16 Vertical Budget & Icon Geometry (MS-01, MS-02)
// ============================================================================

typedef struct {
    double iconSidePt;
    double continuousCornerRadiusPt;
    bool   showIconLabel;
    double labelFontSizePt;
    double labelLineHeightPt;
} IOS18IconMetricsSpec;

IOS18IconMetricsSpec IOS18ResolveIconMetrics(IOS18IconSizeMode sizeMode) {
    IOS18IconMetricsSpec spec;
    if (sizeMode == IOS18IconSizeLarge) {
        spec.iconSidePt               = kIOS18LargeIconTargetSizePt; // 68..72 pt target
        spec.continuousCornerRadiusPt = spec.iconSidePt * kIOS18ContinuousSquircleRatio;
        spec.showIconLabel            = false;
        spec.labelFontSizePt          = 0.0;
        spec.labelLineHeightPt        = 0.0;
    } else {
        spec.iconSidePt               = kIOS18SmallIconSizePt; // 60 pt verified baseline
        spec.continuousCornerRadiusPt = spec.iconSidePt * kIOS18ContinuousSquircleRatio; // ~13.4 pt
        spec.showIconLabel            = true;
        spec.labelFontSizePt          = 11.5; // Target: 11..12 pt
        spec.labelLineHeightPt        = 15.0; // Target: 14..16 pt
    }
    return spec;
}

IOS18HomeScreenVerticalBudget IOS18DefaultIPhone16VerticalBudget(void) {
    IOS18HomeScreenVerticalBudget b = {
        .band1TopBufferPt       = 12.0,  // Safe buffer below 59 pt Dynamic Island
        .band2IconGrid4x6Pt     = 580.0, // 4x6 free grid budget
        .band3SearchPagePillPt  = 42.0,  // Search pill / page dots slot
        .band4DockContainerPt   = 90.0,  // 60 pt icon row + classic frosted capsule
        .band5BottomClearancePt = 12.0   // >= 6 pt invariant above 34 pt Home Indicator
    };
    // Total = 736 pt <= 759 pt usable height (remaining 23 pt absorbed flexibly by row spacing)
    return b;
}

// ============================================================================
// 2. Icon Composer (.icon) & WidgetKit Rendering Fallback Contract (MS-01, MS-04)
// ============================================================================

typedef enum {
    IOS18IconFallbackFlattenSolid = 0,     // Light/Dark: flatten .icon layers, strip specular/glass
    IOS18IconFallbackTwoLayerTinted = 1    // Tinted: dark base + silhouette tinted foreground
} IOS18IconFallbackAction;

IOS18IconFallbackAction IOS18ResolveIconComposerFallback(IOS18HomeAppearanceMode mode) {
    if (mode == IOS18HomeAppearanceTinted) {
        return IOS18IconFallbackTwoLayerTinted;
    }
    return IOS18IconFallbackFlattenSolid;
}

typedef struct {
    bool forceFullColorRenderingMode; // Override WidgetRenderingMode -> .fullColor in Light/Dark
    bool injectFallbackBlurBackdrop;  // Protect .accented/.desaturated widgets in Tinted mode
    bool preserveCornerResizeHandle;  // Keep iOS 18 drag-to-resize widget handle parity
    bool preserveIconToWidgetRow;     // Keep iOS 18 Haptic Touch icon<->widget size switcher
} IOS18WidgetHostContract;

IOS18WidgetHostContract IOS18ResolveWidgetHostContract(IOS18HomeAppearanceMode mode) {
    IOS18WidgetHostContract c = {
        .forceFullColorRenderingMode = (mode != IOS18HomeAppearanceTinted),
        .injectFallbackBlurBackdrop  = (mode == IOS18HomeAppearanceTinted),
        .preserveCornerResizeHandle  = true,
        .preserveIconToWidgetRow     = true
    };
    return c;
}

// ============================================================================
// 3. Edit Menu & Customize Sheet Filtering Contract (MS-06)
// ============================================================================

typedef struct {
    bool showAddWidgetAction;       // iOS 18 baseline: true
    bool showCustomizeAction;       // iOS 18 baseline: true
    bool showEditPagesAction;       // iOS 18 baseline: true
    bool suppressEditWallpaperItem; // Strict iOS 18.5 parity: hide iOS 26 incremental entry
    bool suppressClearGlassMode;    // Always remove iOS 26 "Clear" option from Customize sheet
} IOS18EditCustomizationContract;

IOS18EditCustomizationContract IOS18ResolveEditContract(bool strictParity) {
    IOS18EditCustomizationContract c = {
        .showAddWidgetAction       = true,
        .showCustomizeAction       = true,
        .showEditPagesAction       = true,
        .suppressEditWallpaperItem = strictParity,
        .suppressClearGlassMode    = true
    };
    return c;
}

// ============================================================================
// 4. Transition Spring Curve Contract (MS-12 & §4.1 Reduce Motion P0)
// ============================================================================

typedef struct {
    bool   useCrossDissolveOnly; // Enforced when Reduce Motion (P0) is ON
    double responseSeconds;      // Theoretical target pending Phase 4 calibration
    double dampingRatio;
    bool   disableGlassMorphing;
} IOS18TransitionCurveSpec;

IOS18TransitionCurveSpec IOS18ResolveHomeTransitionCurve(
    bool isFolderTransition,
    IOS26EnvironmentPolicyState env
) {
    if (env.reduceMotionEnabled) {
        IOS18TransitionCurveSpec reduced = {
            .useCrossDissolveOnly = true,
            .responseSeconds      = 0.25,
            .dampingRatio         = 1.0,
            .disableGlassMorphing = true
        };
        return reduced;
    }

    IOS18TransitionCurveSpec spring = {
        .useCrossDissolveOnly = false,
        .responseSeconds      = isFolderTransition ? 0.36 : 0.42,
        .dampingRatio         = isFolderTransition ? 0.92 : 0.90,
        .disableGlassMorphing = true
    };
    return spring;
}

//
// PosterBoardOverrideSpec.m
// Layer: L2 / L3 — PosterBoard, PaperBoardUI & CoverSheet Blueprint
// Covers: PB-01, PB-02, PB-03, PB-04, PB-05, PB-06, §1.3 Cross-Process Alignment
//
// NOTE: Clean-Room architectural blueprint only (non-executable spec code).
// Target framework anchors (verify via tools/objc_header_diff.py):
//   - CoverSheet          : SPEC_SYMBOL_PLACEHOLDER(CSProminentTimeView),
//                           SPEC_SYMBOL_PLACEHOLDER(CSProminentLayoutController),
//                           SPEC_SYMBOL_PLACEHOLDER(CSQuickActionsView)
//   - PosterKit           : SPEC_SYMBOL_PLACEHOLDER(PRPosterTitleStyleConfiguration),
//                           SPEC_SYMBOL_PLACEHOLDER(PREditorRootViewController)
//   - PaperBoardUI        : SPEC_SYMBOL_PLACEHOLDER(PBUIPosterViewController),
//                           SPEC_SYMBOL_PLACEHOLDER(PBUIWallpaperParallaxSettings)
//   - PosterBoardServices : Non-destructive read-only presentation mapping (Schema Retained)
//

#import "../include/RestorationConfig.h"

// ============================================================================
// 1. Lock Screen Clock Bounding-Box Clamping & Style Mapping (PB-01)
// ============================================================================

typedef struct {
    double dateOriginYPt;
    double clockTopYPt;
    double clockBottomYPt;       // Invariant: <= kIOS18LockClockMaxBottomYPt (205 pt)
    bool   hideStretchHandle;    // Suppress iOS 26 Adaptive Time bottom-right drag handle
    bool   mapGlassToClassic;    // Map iOS 26 Glass + 26.2 opacity slider -> Solid/classic translucent
    bool   preserveStoredSchema; // Never mutate persisted PosterBoardServices Adaptive Time value
} IOS18LockClockSpec;

IOS18LockClockSpec IOS18ResolveClampedLockClock(double requestedAdaptiveBottomY) {
    double clampedBottom = requestedAdaptiveBottomY;
    if (clampedBottom > kIOS18LockClockMaxBottomYPt) {
        clampedBottom = kIOS18LockClockMaxBottomYPt;
    }
    if (clampedBottom < 180.0) {
        clampedBottom = 180.0;
    }

    IOS18LockClockSpec spec = {
        .dateOriginYPt        = kIOS18LockDateStartYTargetPt,
        .clockTopYPt          = 98.0,
        .clockBottomYPt       = clampedBottom,
        .hideStretchHandle    = true,
        .mapGlassToClassic    = true,
        .preserveStoredSchema = true
    };
    return spec;
}

// ============================================================================
// 2. Spatial Scenes Tilt-Parallax Freeze & Classic Depth Mask (PB-02)
// ============================================================================

typedef struct {
    double tiltParallaxGainX;      // 0.0 -> freezes Spatial Scenes gyro/accel tilt parallax
    double tiltParallaxGainY;      // 0.0 -> freezes Spatial Scenes gyro/accel tilt parallax
    bool   keepStaticSubjectMask;  // Retain foreground subject cutout behind fixed clock
    bool   yieldDepthWhenWidgets;  // iOS 18 rule: yield depth overlap when lock widgets exist
} IOS18DepthEffectSpec;

IOS18DepthEffectSpec IOS18ResolveDepthEffect(bool hasLockScreenWidgets) {
    IOS18DepthEffectSpec spec = {
        .tiltParallaxGainX     = 0.0,
        .tiltParallaxGainY     = 0.0,
        .keepStaticSubjectMask = !hasLockScreenWidgets,
        .yieldDepthWhenWidgets = true
    };
    return spec;
}

// ============================================================================
// 3. Anti-Bottom-Docking Widget Anchoring & Swipe-to-Camera Policy (PB-03)
// ============================================================================

typedef struct {
    double widgetBarTopYPt;           // Rigidly anchored at y = 215 pt (gap >= 10 pt below clock)
    double widgetBarBottomYPt;        // y = 295 pt
    bool   blockBottomDockedWidgets;  // Prevent iOS 26 push-down above quick actions
    bool   preserveCustomQuickSlots;  // Retain iOS 18 customizable bottom quick action slots
    bool   allowSwipeToOpenCamera;    // Respects iOS 26.1 Settings > Camera switch
} IOS18LockWidgetsAndActionsSpec;

IOS18LockWidgetsAndActionsSpec IOS18ResolveLockWidgetsAndActions(
    IOS18LockClockSpec clockSpec,
    IOS26EnvironmentPolicyState env
) {
    double anchoredTop = kIOS18LockWidgetBarTopYPt;
    if (anchoredTop - clockSpec.clockBottomYPt < kIOS18LockClockWidgetMinGapPt) {
        anchoredTop = clockSpec.clockBottomYPt + kIOS18LockClockWidgetMinGapPt;
    }

    IOS18LockWidgetsAndActionsSpec spec = {
        .widgetBarTopYPt          = anchoredTop,
        .widgetBarBottomYPt       = anchoredTop + (kIOS18LockWidgetBarBottomYPt - kIOS18LockWidgetBarTopYPt),
        .blockBottomDockedWidgets = true,
        .preserveCustomQuickSlots = true,
        .allowSwipeToOpenCamera   = env.systemSwipeToOpenCameraEnabled
    };
    return spec;
}

// ============================================================================
// 4. Poster Gallery, Editor Mapping & Unlock Transition (PB-04, PB-05, PB-06)
// ============================================================================

typedef struct {
    bool disableGalleryTiltPreview;      // PB-04: static depth card preview in switcher
    bool hideClockOpacitySlider;         // PB-05: hide iOS 26.2 clock glass opacity slider
    bool mapSpatialToggleToDepthEffect;  // PB-05: expose classic Depth Effect control only
    bool preservePosterBoardServicesIO;  // §1.3: read-only presentation mapping, zero schema loss
    bool settleParallaxOnFirstUnlockFrame; // PB-06: zero residual offset before icon fly-in
    bool propagateHomeLegibilityOnUnlock;  // PB-06: sync SpringBoardFoundation legibility channel
} IOS18PosterLifecycleSpec;

IOS18PosterLifecycleSpec IOS18ResolvePosterLifecycle(IOS26EnvironmentPolicyState env) {
    (void)env;
    IOS18PosterLifecycleSpec spec = {
        .disableGalleryTiltPreview        = true,
        .hideClockOpacitySlider           = true,
        .mapSpatialToggleToDepthEffect    = true,
        .preservePosterBoardServicesIO    = true,
        .settleParallaxOnFirstUnlockFrame = true,
        .propagateHomeLegibilityOnUnlock  = true
    };
    return spec;
}

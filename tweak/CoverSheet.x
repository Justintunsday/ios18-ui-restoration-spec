//
// CoverSheet.x — Lock Screen, PosterBoard, Passcode, Notifications & Media Player
//   - Deduplicated CSCoverSheetViewController & CSCoverSheetTransitionSettings hooks
//   - Classic iOS 18.5 Clock size/position & disable Adaptive stretch
//   - Classic 50pt Flashlight/Camera quick actions
//   - Classic Passcode frosted blur background & keypad (bit 0x2 cleared, dimming off)
//   - Classic Notifications, Media Player platter & PosterBoard editor picker
//

#import "Common.h"

@interface PREditorRootViewController : UIViewController
- (UIView *)titleResizeHandle;
@end

@interface PREditingContentStylePickerComponentViewController : UIViewController
- (id)itemStyleControl;
- (id)frostLevelSliderView;
@end

@interface MRUCoverSheetViewController : UIViewController
@end

@interface MRUNowPlayingContainerView : UIView
- (UIView *)backgroundView;
@end

@protocol IOS18QuickActionNames <NSObject>
- (NSString *)symbolName;
- (NSString *)actionIdentifier;
@end

@protocol IOS18ActivityInfo <NSObject>
- (id)activityDescriptorForContentView:(UIView *)view;
- (NSString *)platterTargetBundleIdentifier;
@end

@protocol IOS18PlayerPlatter <NSObject>
- (UIView *)_newDefaultBackgroundView;
- (void)_configureBackgroundView:(UIView *)background;
- (BOOL)supportsGlass;
- (void)setSupportsGlass:(BOOL)value;
@end

// ============================================================================
// Lock Screen Clock & Quick Action Helpers
// ============================================================================
static char kIOS18ScaledFontKey;

static CGFloat IOS18TargetPortraitClockFontSize(void) {
    if (![NSThread isMainThread]) return 0.0;
    CGSize size = UIScreen.mainScreen.bounds.size;
    if (CGSizeEqualToSize(size, CGSizeMake(393, 852)) && UIScreen.mainScreen.scale == 3.0) return 100.0;
    if (CGSizeEqualToSize(size, CGSizeMake(430, 932))) return 108.0;
    return 0.0;
}

static UIFont *IOS18CalibrateClockFont(UIFont *font) {
    if (!font || font.pointSize < 64.0) return font;
    if (objc_getAssociatedObject(font, &kIOS18ScaledFontKey)) return font;
    CGFloat target = IOS18TargetPortraitClockFontSize();
    if (target > 0.0 && font.pointSize >= 100.0) {
        UIFont *scaled = [font fontWithSize:target];
        if (scaled) {
            objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return scaled;
        }
        return font;
    }
    UIFont *scaled = [font fontWithSize:round(font.pointSize * 0.90)];
    if (scaled) {
        objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return scaled;
    }
    return font;
}

static const CGFloat IOS18TorchScale = 0.944;

static CGFloat IOS18ActionFactor(id item) {
    if (!item || !IOS18FeatOn(IOS18FeatLockClockActions) || IOS18TargetPortraitClockFontSize() != 100.0) return 1.0;
    id<IOS18QuickActionNames> action = item;
    const char *cname = class_getName(object_getClass(item));
    NSString *symbol = [action respondsToSelector:@selector(symbolName)] ? [action symbolName] : nil;
    NSString *identifier = [action respondsToSelector:@selector(actionIdentifier)] ? [action actionIdentifier] : nil;
    BOOL torch = (cname && strstr(cname, "Flashlight") != NULL) ||
                 [symbol hasPrefix:@"flashlight."] ||
                 ([identifier isKindOfClass:[NSString class]] &&
                  [identifier localizedCaseInsensitiveContainsString:@"flashlight"]);
    if (torch) return IOS18TorchScale;
    BOOL camera = (cname && strstr(cname, "Camera") != NULL) ||
                  [symbol isEqualToString:@"camera.fill"] ||
                  ([identifier isKindOfClass:[NSString class]] &&
                   [identifier localizedCaseInsensitiveContainsString:@"camera"]);
    if (camera) return 0.897;
    return 1.0;
}

// ============================================================================
// Media Player Activity Platter Helper (SpringBoard)
// ============================================================================
static char IOS18PlayerMarker, IOS18PlayerOriginal, IOS18PlayerHidden, IOS18PlayerMaterial;

static BOOL IOS18IsPlayerHost(UIView *content) {
    for (UIView *child in content.subviews) {
        if (objc_getAssociatedObject(child, &IOS18PlayerMarker)) return YES;
    }
    return NO;
}

static void IOS18StyleMediaActivity(UIView *content) {
    static Class sCustomContentCls = Nil, sPlatterCls = Nil, sMTCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sCustomContentCls = NSClassFromString(@"PLPlatterCustomContentView");
        sPlatterCls = NSClassFromString(@"NCPlatterView");
        sMTCls = NSClassFromString(@"MTMaterialView");
    });
    if (!content || !sCustomContentCls || ![content isKindOfClass:sCustomContentCls] ||
        !IOS18IsPlayerHost(content)) return;
    UIView *platter = content.superview;
    if (!sPlatterCls || ![platter isKindOfClass:sPlatterCls]) return;

    id<IOS18PlayerPlatter> host = (id)platter;
    MTMaterialView *material = objc_getAssociatedObject(content, &IOS18PlayerMaterial);
    if (!material) {
        if (![host respondsToSelector:@selector(supportsGlass)] ||
            ![host respondsToSelector:@selector(setSupportsGlass:)] ||
            ![host respondsToSelector:@selector(_newDefaultBackgroundView)] ||
            ![host respondsToSelector:@selector(_configureBackgroundView:)]) return;
        UIView *background = [host _newDefaultBackgroundView];
        if (!sMTCls || ![background isKindOfClass:sMTCls]) return;
        material = (MTMaterialView *)background;
        NSArray *saved = @[content.backgroundColor ?: NSNull.null, @(content.opaque), @([host supportsGlass])];
        objc_setAssociatedObject(content, &IOS18PlayerOriginal, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(content, &IOS18PlayerMaterial, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host _configureBackgroundView:material];
    }
    if ([host supportsGlass]) [host setSupportsGlass:NO];
    if (content.opaque) content.opaque = NO;
    if (content.backgroundColor != UIColor.clearColor) content.backgroundColor = UIColor.clearColor;
    for (UIView *item in platter.subviews) {
        if (item != material && !item.hidden && [item isKindOfClass:[UIVisualEffectView class]]) {
            objc_setAssociatedObject(item, &IOS18PlayerHidden, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            item.hidden = YES;
        }
    }
    if (!CGRectEqualToRect(material.frame, platter.bounds)) material.frame = platter.bounds;
}

// ============================================================================
// 1. Shared CoverSheet & PosterBoard Restoration (SpringBoard + PosterBoard)
// ============================================================================
%group CoverSheetPosterClassic

%hook CSAdaptiveFontProvider
+ (double)minimumFontSizeWithPortrait:(BOOL)portrait deviceCategory:(unsigned long long)category {
    double origVal = %orig(portrait, category);
    if (IOS18FeatOn(IOS18FeatLockClockActions) && portrait) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)maximumFontSizeWithPortrait:(BOOL)portrait deviceCategory:(unsigned long long)category {
    double origVal = %orig(portrait, category);
    if (IOS18FeatOn(IOS18FeatLockClockActions) && portrait) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
%end

%hook CSProminentLayoutController
+ (double)_timeElementFontSize {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions)) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_minimumTimeElementFontSize {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions)) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_maximumTimeElementFontSize {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions)) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)fontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (IOS18FeatOn(IOS18FeatLockClockActions) && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)minimumAdaptiveFontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (IOS18FeatOn(IOS18FeatLockClockActions) && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)maximumAdaptiveFontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (IOS18FeatOn(IOS18FeatLockClockActions) && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_subtitleElementBoundingTopY {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions) && IOS18TargetPortraitClockFontSize() == 100.0) return 71.0;
    return origVal;
}
+ (double)_timeElementBoundingTopY {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions) && IOS18TargetPortraitClockFontSize() == 100.0) return 95.666666;
    return origVal;
}
+ (double)complicationElementBoundingTopY {
    double origVal = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions) && IOS18TargetPortraitClockFontSize() == 100.0) return 211.0;
    return origVal;
}
%end

%hook CSProminentTimeView
- (void)layoutSubviews {
    %orig;
    UIView *clock = (UIView *)self;
    static CATransform3D sShift;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sShift = CATransform3DScale(CATransform3DMakeTranslation(0, 7 + 0.5 / 3.0, 0), 521.0 / 515.0, 215.0 / 214.0, 1);
    });
    static char adjustedClock;
    BOOL adjusted = objc_getAssociatedObject(clock, &adjustedClock) != nil;
    BOOL portrait = IOS18FeatOn(IOS18FeatLockClockActions) && IOS18TargetPortraitClockFontSize() == 100.0;
    if (portrait && !adjusted) {
        if (CATransform3DIsIdentity(clock.layer.sublayerTransform)) {
            clock.layer.sublayerTransform = sShift;
            objc_setAssociatedObject(clock, &adjustedClock, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if (!portrait && adjusted) {
        if (CATransform3DEqualToTransform(clock.layer.sublayerTransform, sShift)) {
            clock.layer.sublayerTransform = CATransform3DIdentity;
        }
        objc_setAssociatedObject(clock, &adjustedClock, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
- (id)initWithDate:(id)date baseFont:(UIFont *)baseFont textColor:(id)color {
    if (IOS18FeatOn(IOS18FeatLockClockActions) && baseFont) {
        return %orig(date, IOS18CalibrateClockFont(baseFont), color);
    }
    return %orig;
}
- (void)setBaseFont:(UIFont *)baseFont {
    if (IOS18FeatOn(IOS18FeatLockClockActions) && baseFont) {
        %orig(IOS18CalibrateClockFont(baseFont));
        return;
    }
    %orig(baseFont);
}
- (BOOL)usesGlassMaterial { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? NO : uses); }
- (BOOL)supportsAdaptiveTextHeight { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setAdaptiveTextHeight:(double)height {
    %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? 0.0 : height);
}
%end

%hook CSProminentTextElementView
- (void)setPrimaryFont:(UIFont *)font {
    if (IOS18FeatOn(IOS18FeatLockClockActions) && font) {
        static Class sTimeViewCls = Nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ sTimeViewCls = NSClassFromString(@"CSProminentTimeView"); });
        if (sTimeViewCls && [(id)self isKindOfClass:sTimeViewCls]) {
            CGFloat target = IOS18TargetPortraitClockFontSize();
            if (target > 0.0 && font.pointSize >= 105.0 &&
                !objc_getAssociatedObject(font, &kIOS18ScaledFontKey)) {
                UIFont *scaled = [font fontWithSize:target];
                if (scaled) {
                    objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    %orig(scaled);
                    return;
                }
            }
        }
    }
    %orig(font);
}
- (BOOL)usesGlassMaterial { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? NO : uses); }
%end

%hook CSProminentDisplayViewController
- (BOOL)_allowsGlassAppearance { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (BOOL)_shouldAllowGlassMaterials { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (BOOL)supportsAdaptiveTimeTextHeight { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (double)adaptiveTimeTextHeight { return IOS18FeatOn(IOS18FeatLockClockActions) ? 0.0 : %orig; }
%end

%hook PRPosterEnvironmentImpl
- (BOOL)isAdaptiveTimeDisabled { return IOS18FeatOn(IOS18FeatPosterEditor) ? YES : %orig; }
- (unsigned long long)effectiveMotionEffectsMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
%end

%hook _PRPosterEnvironmentSnapshot
- (unsigned long long)effectiveMotionEffectsMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
%end

%hook PRImmutablePosterRenderingConfiguration
- (BOOL)areMotionEffectsDisabled { return IOS18FeatOn(IOS18FeatPosterEditor) ? YES : %orig; }
%end

%hook PRMutablePosterRenderingConfiguration
- (BOOL)areMotionEffectsDisabled { return IOS18FeatOn(IOS18FeatPosterEditor) ? YES : %orig; }
- (void)setMotionEffectsDisabled:(BOOL)disabled { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? YES : disabled); }
%end

%hook PRPosterPreferencesImpl
- (long long)adaptiveTimeMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
- (void)setAdaptiveTimeMode:(long long)mode { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : mode); }
- (double)maximumAdaptiveTimeHeight { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0.0 : %orig; }
- (void)setMaximumAdaptiveTimeHeight:(double)h { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? 0.0 : h); }
- (unsigned long long)supportedMotionEffectsMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
- (void)setSupportedMotionEffectsMode:(unsigned long long)mode { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : mode); }
- (BOOL)areMotionEffectsEnabled { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)setMotionEffectsEnabled:(BOOL)enabled { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : enabled); }
- (void)updateMotionEffectsEnabled:(BOOL)enabled { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : enabled); }
%end

%hook PREditor
- (BOOL)isAdaptiveTimeHeightUserConfigured { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)setAdaptiveTimeHeightUserConfigured:(BOOL)v { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : v); }
- (BOOL)isComplicationRowAtBottom { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)setComplicationRowAtBottom:(BOOL)bottom { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : bottom); }
- (unsigned long long)supportedMotionEffectsMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
- (unsigned long long)effectiveMotionEffectsMode { return IOS18FeatOn(IOS18FeatPosterEditor) ? 0 : %orig; }
- (BOOL)areMotionEffectsDisabled { return IOS18FeatOn(IOS18FeatPosterEditor) ? YES : %orig; }
- (void)_toggleMotionEffects { if (!IOS18FeatOn(IOS18FeatPosterEditor)) %orig; }
%end

%hook PREditorRootViewController
- (BOOL)isComplicationRowAtBottom { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)setComplicationRowAtBottom:(BOOL)bottom { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : bottom); }
- (void)setTimeResizeGestureActive:(BOOL)active { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : active); }
- (void)_titleViewResizeGestureDidUpdate:(id)gesture {
    if (IOS18FeatOn(IOS18FeatPosterEditor)) return;
    %orig;
}
- (void)setTitleResizeHandle:(UIView *)handle {
    %orig(handle);
    if (IOS18FeatOn(IOS18FeatPosterEditor) && handle) {
        if (!handle.hidden) handle.hidden = YES;
        if (handle.alpha != 0.0) handle.alpha = 0.0;
        if (handle.userInteractionEnabled) handle.userInteractionEnabled = NO;
    }
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatPosterEditor)) return;
    if ([self respondsToSelector:@selector(titleResizeHandle)]) {
        UIView *handle = [self titleResizeHandle];
        if (handle) {
            if (!handle.hidden) handle.hidden = YES;
            if (handle.alpha != 0.0) handle.alpha = 0.0;
            if (handle.userInteractionEnabled) handle.userInteractionEnabled = NO;
        }
    }
}
%end

%hook PRPosterComplicationLayout
- (BOOL)complicationsUseBottomLayout { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)setComplicationsUseBottomLayout:(BOOL)bottom { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : bottom); }
%end

%hook CSQuickAction
- (CGFloat)symbolScaleValue {
    return %orig * IOS18ActionFactor(self);
}
%end

%hook CSQuickActionsButton
- (UIView *)_createButtonGlyphForAction:(id)action {
    UIView *glyph = %orig;
    CGFloat factor = IOS18ActionFactor(action);
    if ([glyph isKindOfClass:[UIView class]] && factor != 1.0 &&
        CATransform3DIsIdentity(glyph.layer.sublayerTransform)) {
        glyph.layer.sublayerTransform = CATransform3DMakeTranslation(0, factor == IOS18TorchScale ? -0.5 : -1.0 / 3.0, 0);
    }
    return glyph;
}
+ (CGFloat)buttonDiameter {
    CGFloat diameter = %orig;
    if (IOS18FeatOn(IOS18FeatLockClockActions) && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        (diameter == 58.0 || diameter == 63.0)) return diameter - 8.0;
    return diameter;
}
%end

%hook CSProminentButtonControl
- (BOOL)usesGlassMaterial { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? NO : uses); }
%end

%hook CSProminentButtonsView
+ (CGFloat)_buttonDiameter {
    CGFloat diameter = %orig;
    if (!IOS18FeatOn(IOS18FeatLockClockActions) || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) {
        return diameter;
    }
    if (diameter == 58.0) return 50.0;
    if (diameter == 64.0) return 55.0;
    return diameter;
}
- (BOOL)_glassAppearanceEnabled { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (BOOL)isUsingGlassAppearance { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setIsUsingGlassAppearance:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? NO : uses); }
%end

// Deduplicated CoverSheet glass hooks (installed ONCE per process)
%hook CSCoverSheetViewController
- (BOOL)_shouldAllowGlassCoverSheet { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)_updateBackgroundGlassView { if (!IOS18FeatOn(IOS18FeatLockClockActions)) %orig; }
%end

%hook CSCoverSheetTransitionSettings
- (BOOL)supportsGlassEffects { return IOS18FeatOn(IOS18FeatLockClockActions) ? NO : %orig; }
- (void)setSupportsGlassEffects:(BOOL)supports { %orig(IOS18FeatOn(IOS18FeatLockClockActions) ? NO : supports); }
%end

// PosterBoard style palette glass suppression
%hook PREditorContentStylePalette
- (BOOL)displayingGlassStyles { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentCustomStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentDiscreteColorsStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentGradientStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentVibrantMaterialStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentGlassMaterialStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentVibrantMonochromeStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%hook PRPosterContentLUTStyle
- (BOOL)supportsGlassAppearance { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
%end

%end // CoverSheetPosterClassic

// ============================================================================
// 2. PosterKit Style Picker (Glass/Solid Toggle & Frost Slider Suppression)
// ============================================================================
%group ClassicPicker

%hook PREditingContentStylePickerComponentViewController
- (BOOL)_showsFrostLevelSliderForSelectedStyle { return IOS18FeatOn(IOS18FeatPosterEditor) ? NO : %orig; }
- (void)updateFrostLevelSliderVisibility:(BOOL)visibility { %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : visibility); }
- (void)viewDidLayoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatPosterEditor)) return;
    if ([self respondsToSelector:@selector(itemStyleControl)]) {
        id control = [self itemStyleControl];
        static Class sSegCls = Nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ sSegCls = NSClassFromString(@"PUIStylePickerSegmentedControl"); });
        if (sSegCls && [control isKindOfClass:sSegCls]) {
            UISegmentedControl *v = (UISegmentedControl *)control;
            if (v.numberOfSegments == 2 && !v.hidden) v.hidden = YES;
        }
    }
    if ([self respondsToSelector:@selector(frostLevelSliderView)]) {
        id slider = [self frostLevelSliderView];
        if ([slider isKindOfClass:[UIView class]]) {
            UIView *sv = (UIView *)slider;
            if (!sv.hidden) sv.hidden = YES;
            if (sv.alpha != 0.0) sv.alpha = 0.0;
        }
    }
}
- (void)updateEditingContentStyleItemsWithGlassSelectionEnabled:(BOOL)enabled {
    %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : enabled);
}
%end

%hook PREditingPosterContentStyleCoordinator
- (id)itemViewWithGlassStyleApplied:(BOOL)applied {
    return %orig(IOS18FeatOn(IOS18FeatPosterEditor) ? NO : applied);
}
- (void)setVariation:(double)variation glassStyleApplied:(BOOL)applied {
    %orig(variation, IOS18FeatOn(IOS18FeatPosterEditor) ? NO : applied);
}
%end

%end // ClassicPicker

// ============================================================================
// 3. SpringBoard-Only Passcode, Notifications & Lock Screen Media Player
// ============================================================================
%group SpringBoardCoverSheetClassic

%hook CSCoverSheetViewController
- (void)setPasscodeLockVisible:(BOOL)visible animated:(BOOL)animated showBackground:(BOOL)showBackground completion:(id)completion {
    if (IOS18FeatOn(IOS18FeatLockPasscode) && visible) showBackground = YES;
    %orig(visible, animated, showBackground, completion);
}
- (void)setPasscodeLockVisible:(BOOL)visible animated:(BOOL)animated showBackground:(BOOL)showBackground forceBiometricPresentation:(BOOL)forceBiometric completion:(id)completion {
    if (IOS18FeatOn(IOS18FeatLockPasscode) && visible) showBackground = YES;
    %orig(visible, animated, showBackground, forceBiometric, completion);
}
%end

%hook CSPasscodeViewController
- (instancetype)initWithOptions:(NSUInteger)options {
    if (IOS18FeatOn(IOS18FeatLockPasscode)) {
        // Bit 1 (0x2) in 23G90 skips creating CSPasscodeBackgroundView (dashBoardPasscodeBackground blur).
        options &= ~(NSUInteger)2;
    }
    return %orig(options);
}
%end

%hook SBUIPasscodeLockViewWithKeypad
+ (BOOL)providesDimmingByDefault { return IOS18FeatOn(IOS18FeatLockPasscode) ? NO : %orig; }
- (instancetype)initWithLightStyle:(BOOL)light providesDimming:(BOOL)dimming {
    return %orig(light, IOS18FeatOn(IOS18FeatLockPasscode) ? NO : dimming);
}
%end

%hook SBUIPasscodeLockNumberPad
+ (BOOL)canUseGlass { return IOS18FeatOn(IOS18FeatLockPasscode) ? NO : %orig; }
%end

%hook SBGlassPasscodeNumberPadButton
+ (BOOL)isUsingGlass { return IOS18FeatOn(IOS18FeatLockPasscode) ? NO : %orig; }
%end

%hook SBGlassLightPasscodeNumberPadButton
+ (BOOL)isUsingGlass { return IOS18FeatOn(IOS18FeatLockPasscode) ? NO : %orig; }
%end

%hook CSPasscodeBackgroundView
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatLockPasscode)) return;
    UIView *v = (UIView *)self;
    IOS18ClearViewGlass(v);
    IOS18HideGlassSubviews(v);
}
%end

%hook UIScreen
- (NSInteger)screenSizeCategory {
    NSInteger orig = %orig;
    return IOS18FeatOn(IOS18FeatLockPasscode) ? IOS18FixScreenSizeCategory((UIScreen *)self, orig) : orig;
}
%end

%hook UIView
- (void)mru_setGlassBackground {
    if (IOS18FeatOn(IOS18FeatNotifPlayer)) return;
    %orig;
}
%end

%hook NCNotificationShortLookView
- (BOOL)supportsGlass { return IOS18FeatOn(IOS18FeatNotifPlayer) ? NO : %orig; }
- (void)setSupportsGlass:(BOOL)value { %orig(IOS18FeatOn(IOS18FeatNotifPlayer) ? NO : value); }
%end

%hook CSActivityViewController
- (void)viewWillLayoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatNotifPlayer) || ![(id)self respondsToSelector:@selector(activityDescriptorForContentView:)]) return;
    UIView *view = ((UIViewController *)self).view;
    id<IOS18ActivityInfo> descriptor = [(id<IOS18ActivityInfo>)self activityDescriptorForContentView:view];
    if (![descriptor respondsToSelector:@selector(platterTargetBundleIdentifier)]) return;
    NSString *bid = [descriptor platterTargetBundleIdentifier];
    if (![bid isEqualToString:@"com.apple.MediaRemoteUI"]) return;
    objc_setAssociatedObject(view, &IOS18PlayerMarker, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IOS18StyleMediaActivity(view.superview);
}
%end

%hook PLPlatterCustomContentView
- (void)layoutSubviews {
    %orig;
    UIView *host = (UIView *)self;
    if (IOS18FeatOn(IOS18FeatNotifPlayer) && IOS18IsPlayerHost(host)) {
        IOS18StyleMediaActivity(host);
        return;
    }
    NSArray *saved = objc_getAssociatedObject(host, &IOS18PlayerOriginal);
    if (!saved) return;
    objc_setAssociatedObject(host, &IOS18PlayerOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *material = objc_getAssociatedObject(host, &IOS18PlayerMaterial);
    [material removeFromSuperview];
    objc_setAssociatedObject(host, &IOS18PlayerMaterial, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([host.superview respondsToSelector:@selector(setSupportsGlass:)]) {
        [(id<IOS18PlayerPlatter>)host.superview setSupportsGlass:[saved[2] boolValue]];
    }
    for (UIView *sub in host.superview.subviews) {
        if (!objc_getAssociatedObject(sub, &IOS18PlayerHidden)) continue;
        sub.hidden = NO;
        objc_setAssociatedObject(sub, &IOS18PlayerHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    host.opaque = [saved[1] boolValue];
    host.backgroundColor = saved[0] == NSNull.null ? nil : saved[0];
}
- (void)setBackgroundColor:(UIColor *)color {
    if (objc_getAssociatedObject(self, &IOS18PlayerMaterial)) color = UIColor.clearColor;
    %orig(color);
}
%end

%hook NCGlyphControl
- (void)_configureGlassForPresentedView {
    if (IOS18FeatOn(IOS18FeatNotifPlayer)) return;
    %orig;
}
%end

%hook _UIButtonBarButtonVisualProviderIOS
- (void)_updateMonochromaticTreatment {
    if (IOS18FeatOn(IOS18FeatNotifPlayer)) return;
    %orig;
}
%end

%hook PLPlatterView
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatNotifPlayer)) IOS18HideGlassSubviews((UIView *)self);
}
%end

%hook MRUCoverSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatNotifPlayer) || !self.isViewLoaded || !self.view) return;
    UIView *v = self.view;
    if (v.backgroundColor != [UIColor clearColor]) v.backgroundColor = [UIColor clearColor];
    IOS18HideGlassSubviews(v);
    CGFloat radius = v.layer.cornerRadius > 8.0 ? v.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(v, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%hook MRUNowPlayingContainerView
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatNotifPlayer) || IOS18InCC((UIView *)self)) return;
    UIView *bg = [self respondsToSelector:@selector(backgroundView)] ? [self backgroundView] : nil;
    UIView *target = bg ?: (UIView *)self;
    IOS18HideGlassSubviews(target);
    CGFloat radius = target.layer.cornerRadius > 8.0 ? target.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(target, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%hook MediaControlsMaterialView
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatNotifPlayer) || IOS18InCC((UIView *)self)) return;
    UIView *v = (UIView *)self;
    if (v.backgroundColor != [UIColor clearColor]) v.backgroundColor = [UIColor clearColor];
    IOS18HideGlassSubviews(v);
    CGFloat radius = v.layer.cornerRadius > 8.0 ? v.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(v, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%end // SpringBoardCoverSheetClassic

void IOS18InitCoverSheetPoster(void) {
    if (IOS18FeatOn(IOS18FeatPosterEditor)) {
        Class pickerClass = NSClassFromString(@"PREditingContentStylePickerComponentViewController");
        if (pickerClass) {
            Method update = class_getInstanceMethod(pickerClass,
                NSSelectorFromString(@"updateEditingContentStyleItemsWithGlassSelectionEnabled:"));
            if (update && method_getNumberOfArguments(update) == 3) {
                char ret[32], arg[32];
                method_getReturnType(update, ret, sizeof(ret));
                method_getArgumentType(update, 2, arg, sizeof(arg));
                if (!strcmp(ret, @encode(void)) && !strcmp(arg, @encode(BOOL))) {
                    %init(ClassicPicker);
                }
            }
        }
    }
    %init(CoverSheetPosterClassic);
}

void IOS18InitSpringBoardCoverSheet(void) {
    %init(SpringBoardCoverSheetClassic);
}

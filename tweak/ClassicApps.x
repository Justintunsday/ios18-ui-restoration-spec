//
// ClassicApps.x — Classic iOS 18.5 (22F76) UI Restoration for:
//   - Phone (MobilePhone): classic 5-tab layout & 75pt/13.6pt/7.5pt keypad metrics
//   - Calculator (Calculator): flat matte circles/pills (Basic & Scientific), coalesced relayout & layout fingerprint
//   - Safari (MobileSafari): classic status bar, bottom bar, compact scrolled bar & System Blue tint (cached classes & state-guarded)
//   - Apple Music (Music): docked full-width mini-player, flat album buttons & classic avatar (geometry-prefiltered)
//

#import "Common.h"
#import <string.h>

@protocol IOS18NumberPadButtonProto <NSObject>
@optional
+ (double)unhighlightedCircleViewAlpha;
@end

@protocol IOS18TabAccessoryProto <NSObject>
@optional
- (UIView *)contentView;
@end

@protocol IOS18CAFilterProto <NSObject>
@optional
+ (id)filterWithType:(NSString *)type;
@end

@protocol IOS18SFBarThemeProto <NSObject>
@optional
- (NSInteger)tintStyle;
- (BOOL)backdropIsTinted;
@end

// ============================================================================
// 1. Phone (MobilePhone)
// ============================================================================
static NSUInteger IOS18FixPHScreenSize(NSUInteger orig) {
    if (orig != 0) return orig;
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return orig;
    UIScreen *scr = UIScreen.mainScreen;
    if (!scr) return orig;
    CGFloat maxPx = MAX(scr.nativeBounds.size.width, scr.nativeBounds.size.height);
    CGFloat maxPt = MAX(scr.bounds.size.width, scr.bounds.size.height);
    if (fabs(maxPx - 2556.0) < 16.0 || fabs(maxPx - 2622.0) < 16.0 ||
        (maxPt >= 850.0 && maxPt <= 880.0)) {
        return 12;
    }
    if (fabs(maxPx - 2796.0) < 16.0 || fabs(maxPx - 2868.0) < 16.0 ||
        (maxPt >= 920.0 && maxPt <= 970.0)) {
        return 14;
    }
    return orig;
}

%group PhoneClassic

%hook CAUILayoutManager
- (NSInteger)current { return IOS18FeatOn(IOS18FeatAppPhone) ? 0 : %orig; }
%end

%hook TUFeatureFlags
- (BOOL)phoneClassicNewFavoritesEnabled { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
%end

%hook PHUIConfiguration
+ (NSUInteger)screenSize {
    NSUInteger orig = %orig;
    return IOS18FeatOn(IOS18FeatAppPhone) ? IOS18FixPHScreenSize(orig) : orig;
}
%end

%hook UIScreen
- (NSInteger)screenSizeCategory {
    NSInteger orig = %orig;
    return IOS18FeatOn(IOS18FeatAppPhone) ? IOS18FixScreenSizeCategory((UIScreen *)self, orig) : orig;
}
%end

%hook PHHandsetDialerNumberPadButton
+ (BOOL)isUsingGlass { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
+ (BOOL)isUsingClearGlass { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
+ (double)outerCircleDiameter {
    double orig = %orig;
    if (IOS18FeatOn(IOS18FeatAppPhone) && orig < 70.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 75.0;
    }
    return orig;
}
+ (double)verticalPadding {
    double orig = %orig;
    if (IOS18FeatOn(IOS18FeatAppPhone) && orig < 5.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 7.5;
    }
    return orig;
}
+ (double)unhighlightedCircleViewAlpha {
    if (IOS18FeatOn(IOS18FeatAppPhone)) {
        static Class sDynCls = Nil;
        static BOOL sHasAlpha = NO;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            sDynCls = NSClassFromString(@"TPNumberPadDynamicButton");
            sHasAlpha = sDynCls && [sDynCls respondsToSelector:@selector(unhighlightedCircleViewAlpha)];
        });
        if (sHasAlpha) {
            double a = [(id<IOS18NumberPadButtonProto>)sDynCls unhighlightedCircleViewAlpha];
            if (a > 0.01 && a < 0.9) return a;
        }
        UIUserInterfaceStyle style = UITraitCollection.currentTraitCollection.userInterfaceStyle;
        if (style == UIUserInterfaceStyleUnspecified) {
            style = UIScreen.mainScreen.traitCollection.userInterfaceStyle;
        }
        return (style == UIUserInterfaceStyleDark) ? 0.20 : 0.10;
    }
    return %orig;
}
%end

%hook TPNumberPadButton
+ (BOOL)isUsingGlass { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
+ (BOOL)isUsingClearGlass { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
+ (double)horizontalPadding {
    double orig = %orig;
    if (IOS18FeatOn(IOS18FeatAppPhone) && orig < 5.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 13.6;
    }
    return orig;
}
%end

%hook PHBottomBarButtonConfiguration
+ (BOOL)usesGlass { return IOS18FeatOn(IOS18FeatAppPhone) ? NO : %orig; }
%end

%hook TPGlassHelper
+ (void)applyClearGlassToSheet:(id)sheet { if (!IOS18FeatOn(IOS18FeatAppPhone)) %orig(sheet); }
+ (void)applyRegularGlassToSheet:(id)sheet { if (!IOS18FeatOn(IOS18FeatAppPhone)) %orig(sheet); }
%end

%end // PhoneClassic

// ============================================================================
// 2. Calculator (Calculator) — Cached Classes, Coalesced Timers & Layout Fingerprint
// ============================================================================
static char kIOS18CalcBackdropViewKey;
static char kIOS18CalcLayerMapKey;
static char kIOS18CalcBaseColorKey;
static char kIOS18CalcRelayoutPendingKey;
static char kIOS18CalcRelayoutGenKey;
static char kIOS18CalcLayoutSigKey;

static Class sCalcGlassCls = Nil;
static Class sSwiftUIInheritedCls = Nil;

static id IOS18CreateScreenBlendFilter(void) {
    Class cls = NSClassFromString(@"CAFilter");
    if (cls && [cls respondsToSelector:@selector(filterWithType:)]) {
        id f = [(id<IOS18CAFilterProto>)cls filterWithType:@"screenBlendMode"];
        if (f) return f;
    }
    return @"screenBlendMode";
}

static inline BOOL IOS18IsCalcGlassInteractionView(UIView *v) {
    if (!v) return NO;
    Class cls = object_getClass(v);
    if (sCalcGlassCls) return (cls == sCalcGlassCls);
    const char *cname = class_getName(cls);
    if (!cname) return NO;
    size_t len = strlen(cname);
    if (len >= 30 && strcmp(cname + len - 30, "UIPlatformGlassInteractionView") == 0) {
        sCalcGlassCls = cls;
        return YES;
    }
    return NO;
}

static inline BOOL IOS18IsSwiftUIInheritedView(UIView *v) {
    Class cls = object_getClass(v);
    if (sSwiftUIInheritedCls) return (cls == sSwiftUIInheritedCls);
    const char *cname = class_getName(cls);
    if (cname && strcmp(cname, "SwiftUI._UIInheritedView") == 0) {
        sSwiftUIInheritedCls = cls;
        return YES;
    }
    return NO;
}

static BOOL IOS18ViewHasCalcGlassChild(UIView *wrapper) {
    for (UIView *sub in wrapper.subviews) {
        if (IOS18IsCalcGlassInteractionView(sub)) return YES;
    }
    return NO;
}

static void IOS18InsertUniqueCoord(NSMutableArray<NSNumber *> *arr, CGFloat val) {
    for (NSNumber *n in arr) {
        if (fabs(n.doubleValue - val) < 12.0) return;
    }
    [arr addObject:@(val)];
}

static NSInteger IOS18IndexForCoord(NSArray<NSNumber *> *sorted, CGFloat val) {
    NSInteger best = 0;
    CGFloat bestDist = 1e9;
    for (NSInteger i = 0; i < (NSInteger)sorted.count; i++) {
        CGFloat d = fabs(sorted[i].doubleValue - val);
        if (d < bestDist) {
            bestDist = d;
            best = i;
        }
    }
    return best;
}

static UIColor *IOS18CalcButtonColorForRowRole(NSInteger colInRow, NSInteger rowIdx, NSInteger rowCols, NSInteger totalRows) {
    static UIColor *sSciColor = nil, *sOpColor = nil, *sFuncColor = nil, *sDigitColor = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sSciColor   = [UIColor colorWithRed:(30.0 / 255.0) green:(30.0 / 255.0) blue:(32.0 / 255.0) alpha:1.0];
        sOpColor    = [UIColor colorWithRed:1.0 green:(159.0 / 255.0) blue:(10.0 / 255.0) alpha:1.0];
        sFuncColor  = [UIColor colorWithRed:(92.0 / 255.0) green:(92.0 / 255.0) blue:(95.0 / 255.0) alpha:1.0];
        sDigitColor = [UIColor colorWithRed:(42.0 / 255.0) green:(42.0 / 255.0) blue:(44.0 / 255.0) alpha:1.0];
    });
    NSInteger basicTopRow = (totalRows >= 5) ? (totalRows - 5) : 0;
    if (rowIdx < basicTopRow) return sSciColor;
    if (rowCols >= 4) {
        NSInteger basicLeftCol = rowCols - 4;
        if (colInRow == rowCols - 1) return sOpColor;
        if (rowIdx == basicTopRow && colInRow >= basicLeftCol && colInRow < rowCols - 1) return sFuncColor;
        if (rowIdx > basicTopRow && colInRow >= basicLeftCol) return sDigitColor;
        return sSciColor;
    }
    return sDigitColor;
}

static UIColor *IOS18CalcHighlightColor(UIColor *base) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if ([base getRed:&r green:&g blue:&b alpha:&a]) {
        return [UIColor colorWithRed:MIN(1.0, r + (1.0 - r) * 0.38)
                               green:MIN(1.0, g + (1.0 - g) * 0.38)
                                blue:MIN(1.0, b + (1.0 - b) * 0.38)
                               alpha:a];
    }
    return base;
}

static void IOS18CalcRebuildBackdropForContainer(UIView *container) {
    if (!container || !container.window) return;
    UIView *host = container.superview;
    if (!host) return;

    // Lightweight FNV-1a geometry fingerprint: skip all allocations & CALayer commits when unchanged
    uint64_t sig = 1469598103934665603ULL;
    CGRect hb = host.bounds;
    CGRect cf = container.frame;
    uint64_t hdr[6] = {
        (uint64_t)llround(hb.size.width * 2.0),
        (uint64_t)llround(hb.size.height * 2.0),
        (uint64_t)llround(cf.origin.x * 2.0),
        (uint64_t)llround(cf.origin.y * 2.0),
        (uint64_t)llround(cf.size.width * 2.0),
        (uint64_t)llround(cf.size.height * 2.0)
    };
    for (int i = 0; i < 6; i++) { sig ^= hdr[i]; sig *= 1099511628211ULL; }

    NSMutableArray<UIView *> *wrappers = [NSMutableArray arrayWithCapacity:52];
    NSMutableArray<NSNumber *> *ys = [NSMutableArray arrayWithCapacity:12];
    for (UIView *sib in container.subviews) {
        if (sib.hidden || sib.alpha < 0.05) continue;
        CGRect f = sib.frame;
        if (f.size.width < 20.0 || f.size.height < 20.0) continue;
        if (!IOS18ViewHasCalcGlassChild(sib)) continue;
        [wrappers addObject:sib];
        IOS18InsertUniqueCoord(ys, CGRectGetMidY(f));
        uint64_t k = ((uint64_t)llround(f.origin.x * 2.0) << 48) ^
                     ((uint64_t)llround(f.origin.y * 2.0) << 32) ^
                     ((uint64_t)llround(f.size.width * 2.0) << 16) ^
                     (uint64_t)llround(f.size.height * 2.0);
        sig ^= k;
        sig *= 1099511628211ULL;
    }

    UIView *backdrop = objc_getAssociatedObject(host, &kIOS18CalcBackdropViewKey);
    if (wrappers.count < 4 || ys.count < 2) {
        if (backdrop && !backdrop.hidden) backdrop.hidden = YES;
        objc_setAssociatedObject(container, &kIOS18CalcLayoutSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    NSNumber *prevSig = objc_getAssociatedObject(container, &kIOS18CalcLayoutSigKey);
    if (backdrop && backdrop.superview == host && !backdrop.hidden &&
        host.subviews.lastObject == backdrop &&
        prevSig && prevSig.unsignedLongLongValue == sig) {
        return;
    }
    objc_setAssociatedObject(container, &kIOS18CalcLayoutSigKey, @(sig), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [ys sortUsingSelector:@selector(compare:)];

    NSInteger totalRows = (NSInteger)ys.count;
    NSMutableArray<NSMutableArray<UIView *> *> *rows = [NSMutableArray arrayWithCapacity:(NSUInteger)totalRows];
    for (NSInteger r = 0; r < totalRows; r++) [rows addObject:[NSMutableArray arrayWithCapacity:6]];
    for (UIView *w in wrappers) {
        NSInteger r = IOS18IndexForCoord(ys, CGRectGetMidY(w.frame));
        if (r >= 0 && r < totalRows) [rows[(NSUInteger)r] addObject:w];
    }
    for (NSMutableArray<UIView *> *rowArr in rows) {
        [rowArr sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            CGFloat xa = CGRectGetMidX(a.frame);
            CGFloat xb = CGRectGetMidX(b.frame);
            return (xa < xb) ? NSOrderedAscending : ((xa > xb) ? NSOrderedDescending : NSOrderedSame);
        }];
    }

    if (!backdrop) {
        backdrop = [[UIView alloc] initWithFrame:hb];
        backdrop.userInteractionEnabled = NO;
        backdrop.backgroundColor = [UIColor clearColor];
        backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        backdrop.layer.compositingFilter = IOS18CreateScreenBlendFilter();
        [host addSubview:backdrop];
        objc_setAssociatedObject(host, &kIOS18CalcBackdropViewKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (backdrop.superview != host) {
        [host addSubview:backdrop];
    } else if (host.subviews.lastObject != backdrop) {
        [host bringSubviewToFront:backdrop];
    }
    if (backdrop.hidden) backdrop.hidden = NO;
    if (!CGRectEqualToRect(backdrop.frame, hb)) backdrop.frame = hb;

    NSMapTable<UIView *, CALayer *> *layerMap = objc_getAssociatedObject(backdrop, &kIOS18CalcLayerMapKey);
    if (!layerMap) {
        layerMap = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(backdrop, &kIOS18CalcLayerMapKey, layerMap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    static NSDictionary *sNoActions = nil;
    static dispatch_once_t onceAct;
    dispatch_once(&onceAct, ^{
        sNoActions = @{
            @"bounds": [NSNull null],
            @"position": [NSNull null],
            @"frame": [NSNull null],
            @"cornerRadius": [NSNull null],
            @"backgroundColor": [NSNull null]
        };
    });

    NSMutableSet<CALayer *> *activeLayers = [NSMutableSet setWithCapacity:wrappers.count];
    for (NSInteger rowIdx = 0; rowIdx < totalRows; rowIdx++) {
        NSArray<UIView *> *rowWrappers = rows[(NSUInteger)rowIdx];
        NSInteger rowCols = (NSInteger)rowWrappers.count;
        for (NSInteger colInRow = 0; colInRow < rowCols; colInRow++) {
            UIView *w = rowWrappers[(NSUInteger)colInRow];
            UIColor *fillColor = IOS18CalcButtonColorForRowRole(colInRow, rowIdx, rowCols, totalRows);
            CGRect rectInHost = [container convertRect:w.frame toView:backdrop];

            CALayer *circle = [layerMap objectForKey:w];
            if (!circle) {
                circle = [CALayer layer];
                circle.actions = sNoActions;
                circle.cornerCurve = kCACornerCurveCircular;
                circle.masksToBounds = YES;
                circle.borderWidth = 0.0;
                [backdrop.layer addSublayer:circle];
                [layerMap setObject:circle forKey:w];
            } else if (circle.superlayer != backdrop.layer) {
                [backdrop.layer addSublayer:circle];
            }

            CGFloat radius = MIN(rectInHost.size.width, rectInHost.size.height) * 0.5;
            if (!CGRectEqualToRect(circle.frame, rectInHost)) circle.frame = rectInHost;
            if (fabs(circle.cornerRadius - radius) >= 0.01) circle.cornerRadius = radius;
            CGColorRef targetCG = fillColor.CGColor;
            if (!circle.backgroundColor || !CGColorEqualToColor(circle.backgroundColor, targetCG)) {
                circle.backgroundColor = targetCG;
            }
            [activeLayers addObject:circle];

            for (UIView *sub in w.subviews) {
                if (IOS18IsCalcGlassInteractionView(sub)) {
                    objc_setAssociatedObject(sub, &kIOS18CalcBaseColorKey, fillColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
    }

    NSArray<CALayer *> *subs = backdrop.layer.sublayers;
    if (subs.count > activeLayers.count) {
        for (CALayer *sub in [subs copy]) {
            if (![activeLayers containsObject:sub]) [sub removeFromSuperlayer];
        }
    }
}

static void IOS18CalcScheduleRelayout(UIView *glassView) {
    UIView *container = glassView.superview.superview;
    if (!container) return;
    if ([objc_getAssociatedObject(container, &kIOS18CalcRelayoutPendingKey) boolValue]) return;
    objc_setAssociatedObject(container, &kIOS18CalcRelayoutPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    NSUInteger gen = [objc_getAssociatedObject(container, &kIOS18CalcRelayoutGenKey) unsignedIntegerValue] + 1;
    objc_setAssociatedObject(container, &kIOS18CalcRelayoutGenKey, @(gen), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak UIView *weakContainer = container;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *c = weakContainer;
        if (!c) return;
        objc_setAssociatedObject(c, &kIOS18CalcRelayoutPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        IOS18CalcRebuildBackdropForContainer(c);
        // Coalesced deferred checks (stale generations exit immediately; unchanged layouts exit via fingerprint)
        const double delays[] = {0.06, 0.25, 0.65};
        for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *c2 = weakContainer;
                if (!c2) return;
                if ([objc_getAssociatedObject(c2, &kIOS18CalcRelayoutGenKey) unsignedIntegerValue] != gen) return;
                IOS18CalcRebuildBackdropForContainer(c2);
            });
        }
    });
}

static void IOS18CalcSetPressed(UIView *glassView, BOOL pressed) {
    UIView *wrapper = glassView.superview;
    UIView *host = wrapper.superview.superview;
    if (!wrapper || !host) return;
    UIView *backdrop = objc_getAssociatedObject(host, &kIOS18CalcBackdropViewKey);
    if (!backdrop) return;
    NSMapTable<UIView *, CALayer *> *layerMap = objc_getAssociatedObject(backdrop, &kIOS18CalcLayerMapKey);
    CALayer *circle = [layerMap objectForKey:wrapper];
    UIColor *base = objc_getAssociatedObject(glassView, &kIOS18CalcBaseColorKey);
    if (!circle || !base) return;
    UIColor *target = pressed ? IOS18CalcHighlightColor(base) : base;
    [CATransaction begin];
    [CATransaction setAnimationDuration:(pressed ? 0.04 : 0.20)];
    circle.backgroundColor = target.CGColor;
    [CATransaction commit];
}

%group CalculatorClassic

%hook UIView
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppCalculator)) {
        UIView *v = (UIView *)self;
        if (IOS18IsCalcGlassInteractionView(v)) {
            IOS18CalcScheduleRelayout(v);
        } else if (v.subviews.count >= 12 && IOS18IsSwiftUIInheritedView(v)) {
            IOS18CalcRebuildBackdropForContainer(v);
        }
    }
}
- (void)didMoveToWindow {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppCalculator) && ((UIView *)self).window && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcScheduleRelayout((UIView *)self);
    }
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (IOS18FeatOn(IOS18FeatAppCalculator) && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, YES);
    }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (IOS18FeatOn(IOS18FeatAppCalculator) && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, NO);
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (IOS18FeatOn(IOS18FeatAppCalculator) && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, NO);
    }
}
%end

%end // CalculatorClassic

// ============================================================================
// 3. Safari (MobileSafari) — Cached Classes, Single-Pass & Shadow/Tint Guards
// ============================================================================
static char kIOS18SafariBottomChromeKey;
static char kIOS18SafariBottomSepKey;
static char kIOS18SafariTopStatusBlurKey;
static char kIOS18SafariCapsuleStateKey;

static Class sSFCapsuleColCls = Nil;
static Class sSFCapsuleViewCls = Nil;
static Class sSFPassthroughCls = Nil;
static Class sSFButtonGroupCls = Nil;

static void IOS18SafariInitClasses(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sSFCapsuleColCls  = NSClassFromString(@"SFCapsuleCollectionView");
        sSFCapsuleViewCls = NSClassFromString(@"SFCapsuleView");
        sSFPassthroughCls = NSClassFromString(@"SFTouchPassthroughView");
        sSFButtonGroupCls = NSClassFromString(@"SFBarButtonGroupContainer");
    });
}

static inline BOOL IOS18SafariIsMinimizedCapsule(UIView *capsuleView) {
    if (!capsuleView) return NO;
    CGFloat w = capsuleView.bounds.size.width;
    CGFloat h = capsuleView.bounds.size.height;
    if (h < 36.0) return YES;
    if (capsuleView.window && capsuleView.window.bounds.size.width > 200.0 &&
        w < capsuleView.window.bounds.size.width * 0.62) {
        return YES;
    }
    return NO;
}

static BOOL IOS18ColorIsGrayscaleOrNil(UIColor *c) {
    if (!c) return YES;
    CGFloat h = 0, s = 0, b = 0, a = 0;
    if ([c getHue:&h saturation:&s brightness:&b alpha:&a]) return (s < 0.08);
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) return YES;
    return NO;
}

static void IOS18SafariTintToolbarView(UIView *v, UIColor *blue, int depth) {
    if (!v || depth > 5) return;
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)v;
        if (btn.enabled) {
            if (btn.tintColor != blue && IOS18ColorIsGrayscaleOrNil(btn.tintColor)) {
                btn.tintColor = blue;
            }
            UIButtonConfiguration *cfg = btn.configuration;
            if (cfg && cfg.baseForegroundColor != blue && IOS18ColorIsGrayscaleOrNil(cfg.baseForegroundColor)) {
                UIButtonConfiguration *patched = [cfg copy];
                patched.baseForegroundColor = blue;
                btn.configuration = patched;
            }
        }
    } else if (sSFButtonGroupCls && [v isKindOfClass:sSFButtonGroupCls]) {
        if (v.tintColor != blue && IOS18ColorIsGrayscaleOrNil(v.tintColor)) {
            v.tintColor = blue;
        }
    }
    for (UIView *sub in v.subviews) {
        IOS18SafariTintToolbarView(sub, blue, depth + 1);
    }
}

static UIView *IOS18SafariFindVisibleCapsuleInView(UIView *root, UIView *coordView, int depth) {
    if (!root || depth > 6) return nil;
    if (sSFCapsuleViewCls && [root isKindOfClass:sSFCapsuleViewCls]) {
        if (!root.hidden && root.alpha > 0.05 &&
            root.bounds.size.width >= 40.0 && root.bounds.size.height >= 16.0) {
            if (!coordView) return root;
            CGRect r = [root convertRect:root.bounds toView:coordView];
            if (CGRectGetMaxX(r) > 8.0 && CGRectGetMinX(r) < coordView.bounds.size.width - 8.0) {
                return root;
            }
        }
    }
    for (UIView *sub in root.subviews) {
        UIView *hit = IOS18SafariFindVisibleCapsuleInView(sub, coordView, depth + 1);
        if (hit) return hit;
    }
    return nil;
}

static void IOS18SafariHideScrollPocketViews(UIView *root, int depth) {
    if (!root || depth > 3 || root.hidden) return;
    const char *cname = class_getName(object_getClass(root));
    if (cname && (strstr(cname, "ScrollPocket") != NULL || strstr(cname, "PocketBackdrop") != NULL)) {
        root.hidden = YES;
        root.alpha = 0.0;
        return;
    }
    for (UIView *sub in root.subviews) {
        IOS18SafariHideScrollPocketViews(sub, depth + 1);
    }
}

static void IOS18SafariStyleStatusBarBackdrop(UIView *view) {
    if (!view || !view.window) return;
    CGFloat winW = view.window.bounds.size.width;
    if (winW < 200.0) return;
    CGRect inWin = [view convertRect:view.bounds toView:view.window];
    if (inWin.origin.y > 4.0 || inWin.size.height < 28.0 || inWin.size.height > 88.0 ||
        inWin.size.width < winW - 4.0) {
        return;
    }
    if (!view.clipsToBounds) view.clipsToBounds = YES;
    if (view.layer.mask != nil) view.layer.mask = nil;
    IOS18SafariHideScrollPocketViews(view, 0);

    UIVisualEffectView *blur = objc_getAssociatedObject(view, &kIOS18SafariTopStatusBlurKey);
    if (!blur) {
        blur = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
        blur.userInteractionEnabled = NO;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [view insertSubview:blur atIndex:0];
        objc_setAssociatedObject(view, &kIOS18SafariTopStatusBlurKey, blur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (blur.superview != view) {
        [view insertSubview:blur atIndex:0];
    } else if (view.subviews.firstObject != blur) {
        [view sendSubviewToBack:blur];
    }
    if (!CGRectEqualToRect(blur.frame, view.bounds)) blur.frame = view.bounds;
    if (blur.hidden) blur.hidden = NO;
}

static void IOS18SafariStyleCapsuleView(UIView *capsuleView) {
    if (!capsuleView || capsuleView.bounds.size.height < 16.0) return;
    BOOL isTopBar = NO;
    if (capsuleView.window && capsuleView.window.bounds.size.height > 200.0) {
        CGRect inWin = [capsuleView convertRect:capsuleView.bounds toView:capsuleView.window];
        isTopBar = (CGRectGetMidY(inWin) < capsuleView.window.bounds.size.height * 0.45);
    }
    BOOL isMinimized = !isTopBar && IOS18SafariIsMinimizedCapsule(capsuleView);
    BOOL dark = (capsuleView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSInteger stateKey = (isTopBar ? 4 : 0) | (isMinimized ? 2 : 0) | (dark ? 1 : 0);

    for (UIView *sub in capsuleView.subviews) {
        if (sub.bounds.size.width >= capsuleView.bounds.size.width - 4.0 &&
            sub.bounds.size.height >= capsuleView.bounds.size.height - 4.0) {
            NSNumber *prev = objc_getAssociatedObject(sub, &kIOS18SafariCapsuleStateKey);
            BOOL radiusOK = isMinimized ? (sub.layer.cornerRadius == 0.0)
                                        : (sub.layer.cornerRadius > 0.0 && sub.layer.cornerRadius <= 13.0);
            if (prev && prev.integerValue == stateKey && radiusOK) {
                return; // Zero CoreAnimation shadow/color re-rasterization on steady-state scroll frames!
            }
            objc_setAssociatedObject(sub, &kIOS18SafariCapsuleStateKey, @(stateKey), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            if (isMinimized) {
                sub.backgroundColor = [UIColor clearColor];
                sub.layer.shadowOpacity = 0.0f;
                sub.layer.borderWidth = 0.0;
                sub.layer.cornerRadius = 0.0;
                break;
            }
            if (sub.layer.cornerRadius > 13.0 || sub.layer.cornerRadius == 0.0) {
                sub.layer.cornerRadius = 12.0;
                sub.layer.cornerCurve = kCACornerCurveContinuous;
            }
            if (isTopBar) {
                sub.backgroundColor = [UIColor tertiarySystemFillColor];
                sub.layer.shadowOpacity = 0.0f;
                sub.layer.borderWidth = 0.0;
            } else {
                static UIColor *sDarkCard = nil, *sLightCard = nil;
                static dispatch_once_t onceCol;
                dispatch_once(&onceCol, ^{
                    sDarkCard  = [UIColor colorWithRed:(58.0 / 255.0) green:(58.0 / 255.0) blue:(60.0 / 255.0) alpha:0.95];
                    sLightCard = [UIColor colorWithWhite:1.0 alpha:0.97];
                });
                sub.backgroundColor = dark ? sDarkCard : sLightCard;
                sub.layer.shadowColor = [UIColor blackColor].CGColor;
                sub.layer.shadowOpacity = dark ? 0.28f : 0.11f;
                sub.layer.shadowRadius = 7.0;
                sub.layer.shadowOffset = CGSizeMake(0.0, 2.0);
                sub.layer.borderWidth = 0.0;
            }
            break;
        }
    }
}

static void IOS18SafariStyleBottomBarInCollection(UIView *collectionView, UIView *knownCapsule) {
    if (!collectionView) return;
    CGFloat winH = collectionView.bounds.size.height;
    if (winH < 400.0) return;

    IOS18SafariInitClasses();
    IOS18SafariHideScrollPocketViews(collectionView, 0);
    if (collectionView.superview) {
        IOS18SafariHideScrollPocketViews(collectionView.superview, 0);
    }

    UIView *capsule = knownCapsule ?: IOS18SafariFindVisibleCapsuleInView(collectionView, collectionView, 0);
    if (capsule && !knownCapsule) {
        IOS18SafariStyleCapsuleView(capsule);
    }

    UIColor *blue = [UIColor systemBlueColor];
    CGFloat px = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);

    for (UIView *child in collectionView.subviews) {
        if (!sSFPassthroughCls || ![child isKindOfClass:sSFPassthroughCls]) continue;
        if (child.frame.origin.y < winH * 0.55 || child.bounds.size.height < 40.0) continue;

        BOOL hasButtonGroup = NO;
        for (UIView *s1 in child.subviews) {
            if (s1.layer.cornerRadius > 14.0) {
                s1.layer.cornerRadius = 0.0;
                s1.backgroundColor = [UIColor clearColor];
                s1.layer.shadowOpacity = 0.0f;
            }
            for (UIView *s2 in s1.subviews) {
                for (UIView *s3 in s2.subviews) {
                    if (sSFButtonGroupCls && [s3 isKindOfClass:sSFButtonGroupCls]) {
                        hasButtonGroup = YES;
                        IOS18SafariTintToolbarView(s3, blue, 0);
                    }
                }
            }
        }
        if (!hasButtonGroup) continue;

        UIVisualEffectView *chrome = objc_getAssociatedObject(child, &kIOS18SafariBottomChromeKey);
        UIView *sep = objc_getAssociatedObject(child, &kIOS18SafariBottomSepKey);
        if (!chrome) {
            chrome = [[UIVisualEffectView alloc] initWithEffect:
                [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
            chrome.userInteractionEnabled = NO;
            [child insertSubview:chrome atIndex:0];
            objc_setAssociatedObject(child, &kIOS18SafariBottomChromeKey, chrome, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            sep = [[UIView alloc] initWithFrame:CGRectZero];
            sep.backgroundColor = [UIColor separatorColor];
            sep.userInteractionEnabled = NO;
            [chrome.contentView addSubview:sep];
            objc_setAssociatedObject(child, &kIOS18SafariBottomSepKey, sep, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (chrome.superview != child) {
            [child insertSubview:chrome atIndex:0];
        } else if (child.subviews.firstObject != chrome) {
            [child sendSubviewToBack:chrome];
        }

        CGFloat topY = MAX(0.0, child.bounds.size.height - 130.0);
        BOOL shouldShow = YES;
        if (capsule && capsule.window) {
            CGRect capInChild = [capsule convertRect:capsule.bounds toView:child];
            if (CGRectGetMidY(capInChild) > -20.0 && CGRectGetMinY(capInChild) < child.bounds.size.height) {
                BOOL minimized = IOS18SafariIsMinimizedCapsule(capsule);
                CGFloat padAbove = minimized ? 4.0 : 8.0;
                topY = MAX(0.0, MIN(child.bounds.size.height - 44.0, CGRectGetMinY(capInChild) - padAbove));
            } else {
                topY = MAX(0.0, child.bounds.size.height - 82.0);
            }
        } else {
            shouldShow = (child.alpha > 0.05 && !child.hidden);
        }
        if (chrome.hidden != !shouldShow) chrome.hidden = !shouldShow;
        CGRect f = CGRectMake(0.0, topY, child.bounds.size.width, MAX(0.0, child.bounds.size.height - topY));
        if (!CGRectEqualToRect(chrome.frame, f)) chrome.frame = f;
        if (sep) {
            CGRect sf = CGRectMake(0.0, 0.0, f.size.width, px);
            if (!CGRectEqualToRect(sep.frame, sf)) sep.frame = sf;
        }
    }
}

%group SafariClassic

%hook WBSFeatureAvailability
+ (BOOL)isSolariumEnabled { return IOS18FeatOn(IOS18FeatAppSafari) ? NO : %orig; }
+ (BOOL)isSolariumCompactTabBarEnabled { return IOS18FeatOn(IOS18FeatAppSafari) ? NO : %orig; }
%end

%hook SFFeatureManager
- (NSInteger)preferredCapsuleLayoutStyle {
    NSInteger orig = %orig;
    if (IOS18FeatOn(IOS18FeatAppSafari) && (orig == 3 || orig == 0)) return 1;
    return orig;
}
%end

%hook SFUnifiedBarMetrics
- (double)itemCornerRadius { return IOS18FeatOn(IOS18FeatAppSafari) ? 10.0 : %orig; }
%end

%hook SFCapsuleCollectionView
- (double)capsuleBackgroundCornerRadius { return IOS18FeatOn(IOS18FeatAppSafari) ? 12.0 : %orig; }
- (id)topScrollPocketInteraction { return IOS18FeatOn(IOS18FeatAppSafari) ? nil : %orig; }
- (id)bottomScrollPocketInteraction { return IOS18FeatOn(IOS18FeatAppSafari) ? nil : %orig; }
- (void)setTopScrollPocketInteraction:(id)interaction { %orig(IOS18FeatOn(IOS18FeatAppSafari) ? nil : interaction); }
- (void)setBottomScrollPocketInteraction:(id)interaction { %orig(IOS18FeatOn(IOS18FeatAppSafari) ? nil : interaction); }
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppSafari)) IOS18SafariStyleBottomBarInCollection((UIView *)self, nil);
}
%end

%hook SFThemeColorEffectView
- (id)scrollPocketInteraction { return IOS18FeatOn(IOS18FeatAppSafari) ? nil : %orig; }
- (void)setScrollPocketInteraction:(id)interaction { %orig(IOS18FeatOn(IOS18FeatAppSafari) ? nil : interaction); }
- (void)_applyTheme {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppSafari)) IOS18SafariStyleStatusBarBackdrop((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppSafari)) IOS18SafariStyleStatusBarBackdrop((UIView *)self);
}
%end

%hook _SFBarTheme
+ (UIColor *)controlsTintColorForStyle:(NSInteger)style {
    if (IOS18FeatOn(IOS18FeatAppSafari) && (style == 0 || style == 1 || style == 2)) {
        return [UIColor systemBlueColor];
    }
    return %orig(style);
}
- (UIColor *)controlsTintColor {
    if (IOS18FeatOn(IOS18FeatAppSafari)) {
        id<IOS18SFBarThemeProto> theme = (id<IOS18SFBarThemeProto>)self;
        BOOL tinted = [theme respondsToSelector:@selector(backdropIsTinted)] && [theme backdropIsTinted];
        NSInteger style = [theme respondsToSelector:@selector(tintStyle)] ? [theme tintStyle] : 0;
        if (!tinted && (style == 0 || style == 1 || style == 2)) {
            return [UIColor systemBlueColor];
        }
    }
    return %orig;
}
%end

%hook SFCapsuleView
- (void)setBackgroundCornerRadius:(double)radius {
    if (IOS18FeatOn(IOS18FeatAppSafari) && radius > 13.0) radius = 12.0;
    %orig(radius);
}
- (double)backgroundCornerRadius {
    double r = %orig;
    return (IOS18FeatOn(IOS18FeatAppSafari) && r > 13.0) ? 12.0 : r;
}
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppSafari)) {
        UIView *v = (UIView *)self;
        IOS18SafariStyleCapsuleView(v);
        IOS18SafariInitClasses();
        if (sSFCapsuleColCls) {
            for (UIView *p = v.superview; p; p = p.superview) {
                if ([p isKindOfClass:sSFCapsuleColCls]) {
                    IOS18SafariStyleBottomBarInCollection(p, v);
                    break;
                }
            }
        }
    }
}
%end

%hook UIView
- (void)safari_setFlexibleGlassBackgroundEnabled:(BOOL)enabled {
    %orig(IOS18FeatOn(IOS18FeatAppSafari) ? NO : enabled);
}
%end

%end // SafariClassic

// ============================================================================
// 4. Apple Music (Music) — Docked Mini-Player & Geometry-Prefiltered Controls
// ============================================================================
static char kIOS18MusicMiniBarKey;
static char kIOS18MusicMiniContentKey;
static char kIOS18MusicMiniTopSepKey;
static char kIOS18MusicMiniInsetAppliedKey;
static char kIOS18MusicStrippedCountKey;

static const CGFloat kIOS18MusicMiniPlayerHeight = 64.0;
static Class sMusicAvatarCls = Nil;

static void IOS18MusicStripFloatingChrome(UIView *v, int depth) {
    if (!v || depth > 4) return;
    const char *cname = class_getName(object_getClass(v));
    if (cname && (strstr(cname, "Platter") != NULL ||
                  strstr(cname, "Capsule") != NULL ||
                  strstr(cname, "Glass") != NULL ||
                  strstr(cname, "BottomAccessory") != NULL)) {
        if (v.layer.cornerRadius != 0.0) v.layer.cornerRadius = 0.0;
        if (v.layer.shadowOpacity != 0.0f) v.layer.shadowOpacity = 0.0f;
        if (v.backgroundColor != [UIColor clearColor]) v.backgroundColor = [UIColor clearColor];
    }
    if (depth <= 1) {
        if (v.layer.cornerRadius != 0.0) v.layer.cornerRadius = 0.0;
        if (v.layer.shadowOpacity != 0.0f) v.layer.shadowOpacity = 0.0f;
    }
    for (UIView *sub in v.subviews) {
        IOS18MusicStripFloatingChrome(sub, depth + 1);
    }
}

static UIView *IOS18MusicEnsureMiniBar(UITabBarController *tbc) {
    UIView *bar = objc_getAssociatedObject(tbc, &kIOS18MusicMiniBarKey);
    if (!bar) {
        bar = [[UIView alloc] initWithFrame:CGRectZero];
        bar.clipsToBounds = YES;
        bar.backgroundColor = [UIColor clearColor];

        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
        blur.frame = bar.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.userInteractionEnabled = NO;
        [bar addSubview:blur];

        UIView *topSep = [[UIView alloc] initWithFrame:CGRectZero];
        topSep.backgroundColor = [UIColor separatorColor];
        topSep.userInteractionEnabled = NO;
        [bar addSubview:topSep];

        objc_setAssociatedObject(tbc, &kIOS18MusicMiniBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tbc, &kIOS18MusicMiniTopSepKey, topSep, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return bar;
}

static void IOS18MusicSetChildBottomInset(UITabBarController *tbc, CGFloat inset) {
    NSArray<UIViewController *> *list = tbc.viewControllers;
    UIViewController *sel = tbc.selectedViewController;
    for (UIViewController *vc in list) {
        NSNumber *prev = objc_getAssociatedObject(vc, &kIOS18MusicMiniInsetAppliedKey);
        CGFloat prevVal = prev ? prev.doubleValue : 0.0;
        if (fabs(prevVal - inset) < 0.5) continue;
        UIEdgeInsets cur = vc.additionalSafeAreaInsets;
        cur.bottom = MAX(0.0, cur.bottom - prevVal + inset);
        vc.additionalSafeAreaInsets = cur;
        objc_setAssociatedObject(vc, &kIOS18MusicMiniInsetAppliedKey, @(inset), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (sel && ![list containsObject:sel]) {
        NSNumber *prev = objc_getAssociatedObject(sel, &kIOS18MusicMiniInsetAppliedKey);
        CGFloat prevVal = prev ? prev.doubleValue : 0.0;
        if (fabs(prevVal - inset) >= 0.5) {
            UIEdgeInsets cur = sel.additionalSafeAreaInsets;
            cur.bottom = MAX(0.0, cur.bottom - prevVal + inset);
            sel.additionalSafeAreaInsets = cur;
            objc_setAssociatedObject(sel, &kIOS18MusicMiniInsetAppliedKey, @(inset), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void IOS18MusicUpdateMiniPlayerHost(UITabBarController *tbc) {
    if (!tbc || !tbc.isViewLoaded || !tbc.view) return;
    UIView *content = objc_getAssociatedObject(tbc, &kIOS18MusicMiniContentKey);
    UIView *bar = objc_getAssociatedObject(tbc, &kIOS18MusicMiniBarKey);
    UITabBar *tb = tbc.tabBar;

    BOOL canShow = (content != nil) && (tb != nil) && (!tb.hidden) && (tb.alpha > 0.05) && (tb.superview != nil);
    CGRect tbRect = CGRectZero;
    if (canShow) {
        tbRect = [tb convertRect:tb.bounds toView:tbc.view];
        if (tbRect.size.height < 10.0 || CGRectGetMinY(tbRect) >= tbc.view.bounds.size.height - 1.0) {
            canShow = NO;
        }
    }

    if (!canShow) {
        if (bar && !bar.hidden) bar.hidden = YES;
        IOS18MusicSetChildBottomInset(tbc, 0.0);
        return;
    }

    bar = IOS18MusicEnsureMiniBar(tbc);
    CGFloat w = tbc.view.bounds.size.width;
    CGFloat h = kIOS18MusicMiniPlayerHeight;
    CGRect targetFrame = CGRectMake(0.0, CGRectGetMinY(tbRect) - h, w, h);
    if (bar.superview != tbc.view) {
        if (tb.superview == tbc.view) {
            [tbc.view insertSubview:bar belowSubview:tb];
        } else {
            [tbc.view addSubview:bar];
        }
    }
    if (!CGRectEqualToRect(bar.frame, targetFrame)) bar.frame = targetFrame;
    if (bar.hidden) bar.hidden = NO;
    if (bar.alpha < 0.999) bar.alpha = 1.0;

    BOOL attachedNow = NO;
    if (content.superview != bar) {
        [content removeFromSuperview];
        content.translatesAutoresizingMaskIntoConstraints = YES;
        content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [bar addSubview:content];
        attachedNow = YES;
    }
    if (!CGRectEqualToRect(content.frame, bar.bounds)) content.frame = bar.bounds;

    NSUInteger subCount = content.subviews.count;
    NSNumber *prevSubCount = objc_getAssociatedObject(content, &kIOS18MusicStrippedCountKey);
    if (attachedNow || !prevSubCount || prevSubCount.unsignedIntegerValue != subCount) {
        IOS18MusicStripFloatingChrome(content, 0);
        objc_setAssociatedObject(content, &kIOS18MusicStrippedCountKey, @(subCount), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIView *topSep = objc_getAssociatedObject(tbc, &kIOS18MusicMiniTopSepKey);
    if (topSep) {
        CGFloat px = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);
        CGRect sf = CGRectMake(0.0, 0.0, w, px);
        if (!CGRectEqualToRect(topSep.frame, sf)) topSep.frame = sf;
        if (bar.subviews.lastObject != topSep) [bar bringSubviewToFront:topSep];
    }

    IOS18MusicSetChildBottomInset(tbc, h);
}

static void IOS18MusicSetBottomAccessory(UITabBarController *tbc, id accessory) {
    UIView *oldContent = objc_getAssociatedObject(tbc, &kIOS18MusicMiniContentKey);
    UIView *newContent = (accessory && [accessory respondsToSelector:@selector(contentView)])
        ? [(id<IOS18TabAccessoryProto>)accessory contentView] : nil;
    if (oldContent && oldContent != newContent) [oldContent removeFromSuperview];
    objc_setAssociatedObject(tbc, &kIOS18MusicMiniContentKey, newContent, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IOS18MusicUpdateMiniPlayerHost(tbc);
}

static UIButtonConfiguration *IOS18MusicClassicActionButtonConfig(UIButtonConfiguration *config) {
    if (!config) return config;
    BOOL hasTitle = (config.title.length > 0) || (config.attributedTitle.length > 0);
    if (!hasTitle) return config;
    BOOL hasFill = (config.background.backgroundColor != nil &&
                    CGColorGetAlpha(config.background.backgroundColor.CGColor) > 0.01) ||
                   (config.baseBackgroundColor != nil &&
                    CGColorGetAlpha(config.baseBackgroundColor.CGColor) > 0.01);
    if (config.cornerStyle == UIButtonConfigurationCornerStyleCapsule ||
        (hasFill && (config.cornerStyle == UIButtonConfigurationCornerStyleLarge ||
                     config.cornerStyle == UIButtonConfigurationCornerStyleDynamic ||
                     config.background.cornerRadius >= 16.0))) {
        if (config.cornerStyle == UIButtonConfigurationCornerStyleFixed &&
            fabs(config.background.cornerRadius - 10.0) < 0.5) {
            return config;
        }
        UIButtonConfiguration *patched = [config copy];
        patched.cornerStyle = UIButtonConfigurationCornerStyleFixed;
        patched.background.cornerRadius = 10.0;
        return patched;
    }
    return config;
}

static void IOS18MusicClampPillRadius(UIView *v, CGFloat refW, CGFloat refH, int depth) {
    if (!v || depth > 3) return;
    if (v.layer.cornerRadius >= 18.0 &&
        v.bounds.size.width >= refW - 8.0 &&
        v.bounds.size.height >= refH - 8.0) {
        v.layer.cornerRadius = 10.0;
        v.layer.cornerCurve = kCACornerCurveContinuous;
    }
    for (CALayer *sl in v.layer.sublayers) {
        if (sl.cornerRadius >= 18.0 &&
            sl.bounds.size.width >= refW - 8.0 &&
            sl.bounds.size.height >= refH - 8.0) {
            sl.cornerRadius = 10.0;
            sl.cornerCurve = kCACornerCurveContinuous;
        }
    }
    for (UIView *sub in v.subviews) {
        IOS18MusicClampPillRadius(sub, refW, refH, depth + 1);
    }
}

%group MusicClassic

%hook UITabBarController
- (void)setBottomAccessory:(id)accessory {
    if (IOS18FeatOn(IOS18FeatAppMusic)) {
        %orig(nil);
        IOS18MusicSetBottomAccessory((UITabBarController *)self, accessory);
        return;
    }
    %orig(accessory);
}
- (void)setBottomAccessory:(id)accessory animated:(BOOL)animated {
    if (IOS18FeatOn(IOS18FeatAppMusic)) {
        %orig(nil, NO);
        IOS18MusicSetBottomAccessory((UITabBarController *)self, accessory);
        return;
    }
    %orig(accessory, animated);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatAppMusic)) IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
}
- (void)setSelectedViewController:(UIViewController *)vc {
    %orig(vc);
    if (IOS18FeatOn(IOS18FeatAppMusic)) IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
}
- (void)setViewControllers:(NSArray<__kindof UIViewController *> *)vcs animated:(BOOL)animated {
    %orig(vcs, animated);
    if (IOS18FeatOn(IOS18FeatAppMusic)) IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
}
%end

%hook UIButton
+ (instancetype)buttonWithConfiguration:(UIButtonConfiguration *)configuration primaryAction:(UIAction *)primaryAction {
    if (IOS18FeatOn(IOS18FeatAppMusic) && configuration) {
        configuration = IOS18MusicClassicActionButtonConfig(configuration);
    }
    return %orig(configuration, primaryAction);
}
- (void)setConfiguration:(UIButtonConfiguration *)configuration {
    if (IOS18FeatOn(IOS18FeatAppMusic) && configuration) {
        configuration = IOS18MusicClassicActionButtonConfig(configuration);
    }
    %orig(configuration);
}
- (void)updateConfiguration {
    %orig;
    if (!IOS18FeatOn(IOS18FeatAppMusic)) return;
    UIButton *btn = (UIButton *)self;
    UIButtonConfiguration *cur = btn.configuration;
    UIButtonConfiguration *patched = IOS18MusicClassicActionButtonConfig(cur);
    if (patched && patched != cur) btn.configuration = patched;
}
%end

%hook UIView
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatAppMusic)) return;
    UIView *v = (UIView *)self;
    CGSize sz = v.bounds.size;
    // Fast geometry pre-filter before any class check (rejects 99%+ of Music views in 2 float compares!)
    if (sz.width >= 110.0 && sz.width <= 360.0 && sz.height >= 36.0 && sz.height <= 58.0) {
        if ([v isKindOfClass:[UIControl class]]) {
            IOS18MusicClampPillRadius(v, sz.width, sz.height, 0);
        }
    } else if (sz.width > 38.0 && sz.width < 60.0 && CGAffineTransformIsIdentity(v.transform)) {
        Class cls = object_getClass(v);
        BOOL isAvatar = (sMusicAvatarCls != Nil) ? (cls == sMusicAvatarCls) : NO;
        if (!isAvatar && !sMusicAvatarCls) {
            const char *cname = class_getName(cls);
            if (cname && strstr(cname, "AccountButtonWrapper") != NULL) {
                sMusicAvatarCls = cls;
                isAvatar = YES;
            }
        }
        if (isAvatar) {
            v.transform = CGAffineTransformMakeScale(0.78, 0.78);
        }
    }
}
%end

%end // MusicClassic

void IOS18InitPhoneClassic(void) {
    %init(PhoneClassic);
}

void IOS18InitCalculatorClassic(void) {
    %init(CalculatorClassic);
}

void IOS18InitSafariClassic(void) {
    IOS18SafariInitClasses();
    %init(SafariClassic);
}

void IOS18InitMusicClassic(void) {
    %init(MusicClassic);
}

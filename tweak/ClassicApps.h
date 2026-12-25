#pragma once

// ClassicApps.h
// Clean-room iOS 18.5 (22F76) in-app UI restoration helpers for:
//   - Phone (com.apple.mobilephone / MobilePhone)
//   - Calculator (com.apple.calculator / Calculator)
//   - Safari (com.apple.mobilesafari / MobileSafari)
//   - Apple Music (com.apple.Music / Music)
//
// Imported by Tweak.x; Logos %group / %hook blocks live in Tweak.x.

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@protocol IOS18GlassEffectTintProto <NSObject>
@optional
- (UIColor *)tintColor;
@end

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

@protocol IOS18SFThemeEffectViewProto <NSObject>
@optional
- (UIVisualEffect *)effect;
- (void)setEffect:(UIVisualEffect *)effect;
- (BOOL)_needsBlur;
@end

// Exact 22F76 / 23G90 screen-size fallback for 393x852 @3x (2556 px) when
// MobileGestalt ProductType is not in Apple's hardcoded hash table (which
// otherwise causes UIScreen.screenSizeCategory & PHUIConfiguration.screenSize
// to return 0 -> cramped 67pt / 1.4pt-gap dialer buttons).
static NSInteger IOS18FixScreenSizeCategory(UIScreen *screen, NSInteger orig) {
    if (orig != 0 || !screen) return orig;
    if (screen.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return orig;
    CGFloat maxPt = MAX(screen.bounds.size.width, screen.bounds.size.height);
    if (maxPt >= 850.0 && maxPt <= 880.0) return 5;  // 393x852 / 402x874 -> 75pt / 13.6 / 7.5
    if (maxPt >= 920.0 && maxPt <= 970.0) return 10; // Pro Max
    return orig;
}

static NSUInteger IOS18FixPHScreenSize(NSUInteger orig) {
    if (orig != 0) return orig;
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return orig;
    UIScreen *scr = UIScreen.mainScreen;
    if (!scr) return orig;
    CGFloat maxPx = MAX(scr.nativeBounds.size.width, scr.nativeBounds.size.height);
    CGFloat maxPt = MAX(scr.bounds.size.width, scr.bounds.size.height);
    if (fabs(maxPx - 2556.0) < 16.0 || fabs(maxPx - 2622.0) < 16.0 ||
        (maxPt >= 850.0 && maxPt <= 880.0)) {
        return 12; // 0xc -> handsetDialerSpacing=5, shouldUseExplicitLayoutDimensions=YES
    }
    if (fabs(maxPx - 2796.0) < 16.0 || fabs(maxPx - 2868.0) < 16.0 ||
        (maxPt >= 920.0 && maxPt <= 970.0)) {
        return 14;
    }
    return orig;
}

static id IOS18CreateScreenBlendFilter(void) {
    Class cls = NSClassFromString(@"CAFilter");
    if (cls && [cls respondsToSelector:@selector(filterWithType:)]) {
        id f = [(id<IOS18CAFilterProto>)cls filterWithType:@"screenBlendMode"];
        if (f) return f;
    }
    return @"screenBlendMode";
}

static UIColor *IOS18GlassEffectTintColor(UIVisualEffect *effect) {
    if (!effect) return nil;
    if ([effect respondsToSelector:@selector(tintColor)]) {
        UIColor *tint = [(id<IOS18GlassEffectTintProto>)effect tintColor];
        if ([tint isKindOfClass:[UIColor class]]) {
            CGFloat r = 0, g = 0, b = 0, a = 0;
            BOOL ok = [tint getRed:&r green:&g blue:&b alpha:&a];
            CGFloat ca = ok ? a : CGColorGetAlpha(tint.CGColor);
            if (ca > 0.01) {
                return tint;
            }
        }
    }
    return nil;
}

// ============================================================================
// Calculator Classic iOS 18.5 Flat Circular Keypad Buttons
// ============================================================================
// On iOS 26 (23G90), CalculatorButtonStyle unconditionally uses SwiftUI
// ._glassEffect(_Glass.explicit(.glass(variant)).tintColor(buttonColor), in: Capsule()).
// With SwiftUI/Solarium disabled (eliminating Liquid Glass specular rims and
// restoring flat orange nav-bar icons), SwiftUI skips the Metal glass backdrop
// while still hosting one UIPlatformGlassInteractionView per keypad button.
//
// Rendering all flat solid circles/pills inside a single transparent backdrop
// UIView inserted at index 0 of the HostingView (strictly BEHIND the keypad
// container and all SwiftUI CGDrawingLayer glyph layers) guarantees crisp white
// digits/operators on top of flat matte iOS 18.5 colors across Basic,
// Scientific, and Converter layouts with press-flash feedback.

static char kIOS18CalcBackdropViewKey;
static char kIOS18CalcLayerMapKey;
static char kIOS18CalcBaseColorKey;
static char kIOS18CalcRelayoutPendingKey;

static BOOL IOS18IsCalcGlassInteractionView(UIView *v) {
    if (!v) return NO;
    return [NSStringFromClass([v class]) hasSuffix:@"UIPlatformGlassInteractionView"];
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
    // Authentic iOS 18.5 Calculator palette (flat matte circles/pills, zero specular rim):
    //   Scientific Portrait (10 rows: top 5 rows x 6 cols, bottom 5 rows x 4 cols)
    //   Scientific Landscape (5 rows x 10 cols: left 6 cols scientific, right 4 cols basic)
    //   Basic Portrait (5 rows x 4 cols)
    //   - Upper scientific rows (rowIdx < totalRows - 5) & landscape left cols: #1E1E20
    //   - Operator column (rightmost col of bottom 5 rows: ÷, ×, −, +, =): #FF9F0A
    //   - Top function row of Basic 4-col block (⌫, AC, %): #5C5C5F
    //   - Digit & bottom Basic buttons (7..0, +/-, .): #2A2A2C
    NSInteger basicTopRow = (totalRows >= 5) ? (totalRows - 5) : 0;
    if (rowIdx < basicTopRow) {
        return [UIColor colorWithRed:(30.0 / 255.0) green:(30.0 / 255.0) blue:(32.0 / 255.0) alpha:1.0];
    }
    if (rowCols >= 4) {
        NSInteger basicLeftCol = rowCols - 4;
        if (colInRow == rowCols - 1) {
            return [UIColor colorWithRed:1.0 green:(159.0 / 255.0) blue:(10.0 / 255.0) alpha:1.0];
        }
        if (rowIdx == basicTopRow && colInRow >= basicLeftCol && colInRow < rowCols - 1) {
            return [UIColor colorWithRed:(92.0 / 255.0) green:(92.0 / 255.0) blue:(95.0 / 255.0) alpha:1.0];
        }
        if (rowIdx > basicTopRow && colInRow >= basicLeftCol) {
            return [UIColor colorWithRed:(42.0 / 255.0) green:(42.0 / 255.0) blue:(44.0 / 255.0) alpha:1.0];
        }
        return [UIColor colorWithRed:(30.0 / 255.0) green:(30.0 / 255.0) blue:(32.0 / 255.0) alpha:1.0];
    }
    return [UIColor colorWithRed:(42.0 / 255.0) green:(42.0 / 255.0) blue:(44.0 / 255.0) alpha:1.0];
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

    NSMutableArray<UIView *> *wrappers = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ys = [NSMutableArray array];
    for (UIView *sib in container.subviews) {
        if (sib.hidden || sib.alpha < 0.05) continue;
        if (sib.bounds.size.width < 20.0 || sib.bounds.size.height < 20.0) continue;
        if (!IOS18ViewHasCalcGlassChild(sib)) continue;
        [wrappers addObject:sib];
        IOS18InsertUniqueCoord(ys, CGRectGetMidY(sib.frame));
    }

    UIView *backdrop = objc_getAssociatedObject(host, &kIOS18CalcBackdropViewKey);
    if (wrappers.count < 4 || ys.count < 2) {
        if (backdrop) backdrop.hidden = YES;
        return;
    }

    [ys sortUsingSelector:@selector(compare:)];

    // Group wrappers strictly by row so Scientific Portrait's 6-column upper rows
    // and 4-column lower rows each get accurate per-row column indices.
    NSInteger totalRows = (NSInteger)ys.count;
    NSMutableArray<NSMutableArray<UIView *> *> *rows = [NSMutableArray arrayWithCapacity:(NSUInteger)totalRows];
    for (NSInteger r = 0; r < totalRows; r++) {
        [rows addObject:[NSMutableArray array]];
    }
    for (UIView *w in wrappers) {
        NSInteger r = IOS18IndexForCoord(ys, CGRectGetMidY(w.frame));
        if (r >= 0 && r < totalRows) {
            [rows[(NSUInteger)r] addObject:w];
        }
    }
    for (NSMutableArray<UIView *> *rowArr in rows) {
        [rowArr sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            CGFloat xa = CGRectGetMidX(a.frame);
            CGFloat xb = CGRectGetMidX(b.frame);
            if (xa < xb) return NSOrderedAscending;
            if (xa > xb) return NSOrderedDescending;
            return NSOrderedSame;
        }];
    }

    if (!backdrop) {
        backdrop = [[UIView alloc] initWithFrame:host.bounds];
        backdrop.userInteractionEnabled = NO;
        backdrop.backgroundColor = [UIColor clearColor];
        backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        // Screen blend: C_out = C_circle + C_glyph * (1 - C_circle).
        // Over SwiftUI's opaque black HostingView with white glyphs, screen blend is
        // mathematically identical to alpha-compositing crisp anti-aliased white text
        // over flat matte #5C5C5F / #2A2A2C / #FF9F0A / #1E1E20 circles & pills.
        backdrop.layer.compositingFilter = IOS18CreateScreenBlendFilter();
        [host addSubview:backdrop];
        objc_setAssociatedObject(host, &kIOS18CalcBackdropViewKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (backdrop.superview != host) {
        [host addSubview:backdrop];
    } else if (host.subviews.lastObject != backdrop) {
        [host bringSubviewToFront:backdrop];
    }
    backdrop.hidden = NO;
    if (!CGRectEqualToRect(backdrop.frame, host.bounds)) {
        backdrop.frame = host.bounds;
    }

    NSMapTable<UIView *, CALayer *> *layerMap = objc_getAssociatedObject(backdrop, &kIOS18CalcLayerMapKey);
    if (!layerMap) {
        layerMap = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(backdrop, &kIOS18CalcLayerMapKey, layerMap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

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
                circle.actions = @{
                    @"bounds": [NSNull null],
                    @"position": [NSNull null],
                    @"frame": [NSNull null],
                    @"cornerRadius": [NSNull null],
                    @"backgroundColor": [NSNull null]
                };
                [backdrop.layer addSublayer:circle];
                [layerMap setObject:circle forKey:w];
            } else if (circle.superlayer != backdrop.layer) {
                [backdrop.layer addSublayer:circle];
            }

            CGFloat radius = MIN(rectInHost.size.width, rectInHost.size.height) * 0.5;
            circle.frame = rectInHost;
            circle.cornerRadius = radius;
            circle.cornerCurve = kCACornerCurveCircular;
            circle.masksToBounds = YES;
            circle.borderWidth = 0.0;
            circle.backgroundColor = fillColor.CGColor;
            [activeLayers addObject:circle];

            for (UIView *sub in w.subviews) {
                if (IOS18IsCalcGlassInteractionView(sub)) {
                    objc_setAssociatedObject(sub, &kIOS18CalcBaseColorKey, fillColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
    }

    for (CALayer *sub in [backdrop.layer.sublayers copy]) {
        if (![activeLayers containsObject:sub]) {
            [sub removeFromSuperlayer];
        }
    }
}

static void IOS18CalcScheduleRelayout(UIView *glassView) {
    UIView *wrapper = glassView.superview;
    UIView *container = wrapper.superview;
    if (!container) return;
    if ([objc_getAssociatedObject(container, &kIOS18CalcRelayoutPendingKey) boolValue]) return;
    objc_setAssociatedObject(container, &kIOS18CalcRelayoutPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak UIView *weakContainer = container;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *c = weakContainer;
        if (!c) return;
        objc_setAssociatedObject(c, &kIOS18CalcRelayoutPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        IOS18CalcRebuildBackdropForContainer(c);
        // Catch deferred SwiftUI frame updates during cold boot, mode switch, or rotation
        const double delays[] = {0.06, 0.25, 0.80};
        for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *c2 = weakContainer;
                if (c2) IOS18CalcRebuildBackdropForContainer(c2);
            });
        }
    });
}

static void IOS18CalcSetPressed(UIView *glassView, BOOL pressed) {
    UIView *wrapper = glassView.superview;
    UIView *container = wrapper.superview;
    UIView *host = container.superview;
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

// ============================================================================
// Safari Classic iOS 18.5 Capsule, Status Bar & Bottom Toolbar Restoration
// ============================================================================
static char kIOS18SafariBottomChromeKey;
static char kIOS18SafariBottomSepKey;
static char kIOS18SafariTopStatusBlurKey;

static BOOL IOS18SafariIsMinimizedCapsule(UIView *capsuleView) {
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
    if ([c getHue:&h saturation:&s brightness:&b alpha:&a]) {
        return (s < 0.08);
    }
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) return YES;
    return NO;
}

static void IOS18SafariTintToolbarView(UIView *v, int depth) {
    if (!v || depth > 5) return;
    UIColor *blue = [UIColor systemBlueColor];
    if ([v isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)v;
        if (btn.enabled) {
            if (IOS18ColorIsGrayscaleOrNil(btn.tintColor)) {
                btn.tintColor = blue;
            }
            UIButtonConfiguration *cfg = btn.configuration;
            if (cfg && IOS18ColorIsGrayscaleOrNil(cfg.baseForegroundColor)) {
                UIButtonConfiguration *patched = [cfg copy];
                patched.baseForegroundColor = blue;
                btn.configuration = patched;
            }
        }
    } else if ([NSStringFromClass([v class]) isEqualToString:@"SFBarButtonGroupContainer"]) {
        if (IOS18ColorIsGrayscaleOrNil(v.tintColor)) {
            v.tintColor = blue;
        }
    }
    for (UIView *sub in v.subviews) {
        IOS18SafariTintToolbarView(sub, depth + 1);
    }
}

static UIView *IOS18SafariFindVisibleCapsuleInView(UIView *root, UIView *coordView, int depth) {
    if (!root || depth > 6) return nil;
    if ([NSStringFromClass([root class]) isEqualToString:@"SFCapsuleView"]) {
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
    if (!root || depth > 3) return;
    NSString *cls = NSStringFromClass([root class]);
    if ([cls containsString:@"ScrollPocket"] || [cls containsString:@"PocketBackdrop"]) {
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
    // Target strictly the top status bar SFThemeColorEffectView (y=0..safeAreaTop ~59pt)
    if (inWin.origin.y > 4.0 || inWin.size.height < 28.0 || inWin.size.height > 88.0 ||
        inWin.size.width < winW - 4.0) {
        return;
    }
    view.clipsToBounds = YES;
    view.layer.mask = nil;
    IOS18SafariHideScrollPocketViews(view, 0);

    // Preserve webpage theme color if SFThemeColorEffectView already painted a non-clear tint;
    // ensure a crisp iOS 18.5 frosted status bar backdrop sits behind so scrolled content never
    // bleeds raw pixels under the clock/battery icons (iOS 26 scroll-pocket regression).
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
    if (!CGRectEqualToRect(blur.frame, view.bounds)) {
        blur.frame = view.bounds;
    }
    blur.hidden = NO;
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
    for (UIView *sub in capsuleView.subviews) {
        if (sub.bounds.size.width >= capsuleView.bounds.size.width - 4.0 &&
            sub.bounds.size.height >= capsuleView.bounds.size.height - 4.0) {
            if (isMinimized) {
                // Classic iOS 18.5 minimized bar: bare domain text over the compact frosted
                // bottom bar — no iOS 26 floating Liquid Glass pill card or drop shadow.
                sub.backgroundColor = [UIColor clearColor];
                sub.layer.shadowOpacity = 0.0;
                sub.layer.borderWidth = 0.0;
                sub.layer.cornerRadius = 0.0;
                break;
            }
            if (sub.layer.cornerRadius > 13.0 || sub.layer.cornerRadius == 0.0) {
                sub.layer.cornerRadius = 12.0;
                sub.layer.cornerCurve = kCACornerCurveContinuous;
            }
            if (isTopBar) {
                // Classic iOS 18.5 Single Tab (Top) translucent field fill
                sub.backgroundColor = [UIColor tertiarySystemFillColor];
                sub.layer.shadowOpacity = 0.0;
                sub.layer.borderWidth = 0.0;
            } else {
                // Classic iOS 18.5 Bottom Tab Bar elevated rounded-rect URL card
                sub.backgroundColor = dark
                    ? [UIColor colorWithRed:(58.0 / 255.0) green:(58.0 / 255.0) blue:(60.0 / 255.0) alpha:0.95]
                    : [UIColor colorWithWhite:1.0 alpha:0.97];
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

static void IOS18SafariStyleBottomBarInCollection(UIView *collectionView) {
    if (!collectionView) return;
    CGFloat winH = collectionView.bounds.size.height;
    if (winH < 400.0) return;

    IOS18SafariHideScrollPocketViews(collectionView, 0);
    if (collectionView.superview) {
        IOS18SafariHideScrollPocketViews(collectionView.superview, 0);
    }

    UIView *capsule = IOS18SafariFindVisibleCapsuleInView(collectionView, collectionView, 0);
    if (capsule) {
        IOS18SafariStyleCapsuleView(capsule);
    }

    for (UIView *child in collectionView.subviews) {
        if (![NSStringFromClass([child class]) isEqualToString:@"SFTouchPassthroughView"]) continue;
        if (child.frame.origin.y < winH * 0.55 || child.bounds.size.height < 40.0) continue;

        BOOL hasButtonGroup = NO;
        for (UIView *s1 in child.subviews) {
            if (s1.layer.cornerRadius > 14.0) {
                s1.layer.cornerRadius = 0.0;
                s1.backgroundColor = [UIColor clearColor];
                s1.layer.shadowOpacity = 0.0;
            }
            for (UIView *s2 in s1.subviews) {
                for (UIView *s3 in s2.subviews) {
                    if ([NSStringFromClass([s3 class]) isEqualToString:@"SFBarButtonGroupContainer"]) {
                        hasButtonGroup = YES;
                        IOS18SafariTintToolbarView(s3, 0);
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

        // Anchor the frosted bottom chrome tightly above SFCapsuleView (8pt expanded, 4pt minimized)
        // instead of filling SFTouchPassthroughView's full ~155pt hit-test height.
        CGFloat topY = MAX(0.0, child.bounds.size.height - 130.0);
        BOOL shouldShow = YES;
        if (capsule && capsule.window) {
            CGRect capInChild = [capsule convertRect:capsule.bounds toView:child];
            if (CGRectGetMidY(capInChild) > -20.0 && CGRectGetMinY(capInChild) < child.bounds.size.height) {
                BOOL minimized = IOS18SafariIsMinimizedCapsule(capsule);
                CGFloat padAbove = minimized ? 4.0 : 8.0;
                topY = MAX(0.0, MIN(child.bounds.size.height - 44.0, CGRectGetMinY(capInChild) - padAbove));
            } else {
                // Capsule is in Top Bar mode — keep bottom bar compact for toolbar row only
                topY = MAX(0.0, child.bounds.size.height - 82.0);
            }
        } else {
            shouldShow = (child.alpha > 0.05 && !child.hidden);
        }
        chrome.hidden = !shouldShow;
        CGRect f = CGRectMake(0.0, topY, child.bounds.size.width, MAX(0.0, child.bounds.size.height - topY));
        if (!CGRectEqualToRect(chrome.frame, f)) {
            chrome.frame = f;
        }
        CGFloat px = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);
        if (sep) {
            sep.frame = CGRectMake(0.0, 0.0, f.size.width, px);
        }
    }
}

// ============================================================================
// Apple Music Classic iOS 18.5 Docked Mini-Player Host & Classic Controls
// ============================================================================
static char kIOS18MusicMiniBarKey;
static char kIOS18MusicMiniContentKey;
static char kIOS18MusicMiniTopSepKey;
static char kIOS18MusicMiniInsetAppliedKey;

static const CGFloat kIOS18MusicMiniPlayerHeight = 64.0;

static void IOS18MusicStripFloatingChrome(UIView *v, int depth) {
    if (!v || depth > 4) return;
    NSString *cls = NSStringFromClass([v class]);
    if ([cls containsString:@"Platter"] ||
        [cls containsString:@"Capsule"] ||
        [cls containsString:@"Glass"] ||
        [cls containsString:@"BottomAccessory"]) {
        v.layer.cornerRadius = 0.0;
        v.layer.shadowOpacity = 0.0;
        v.backgroundColor = [UIColor clearColor];
    }
    if (depth <= 1) {
        v.layer.cornerRadius = 0.0;
        v.layer.shadowOpacity = 0.0;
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
    NSMutableArray<UIViewController *> *vcs = [NSMutableArray array];
    if (tbc.viewControllers.count) [vcs addObjectsFromArray:tbc.viewControllers];
    if (tbc.selectedViewController && ![vcs containsObject:tbc.selectedViewController]) {
        [vcs addObject:tbc.selectedViewController];
    }
    for (UIViewController *vc in vcs) {
        NSNumber *prev = objc_getAssociatedObject(vc, &kIOS18MusicMiniInsetAppliedKey);
        CGFloat prevVal = prev ? prev.doubleValue : 0.0;
        if (fabs(prevVal - inset) < 0.5) continue;
        UIEdgeInsets cur = vc.additionalSafeAreaInsets;
        cur.bottom = MAX(0.0, cur.bottom - prevVal + inset);
        vc.additionalSafeAreaInsets = cur;
        objc_setAssociatedObject(vc, &kIOS18MusicMiniInsetAppliedKey, @(inset), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void IOS18MusicUpdateMiniPlayerHost(UITabBarController *tbc) {
    if (!tbc || !tbc.isViewLoaded || !tbc.view) return;
    UIView *content = objc_getAssociatedObject(tbc, &kIOS18MusicMiniContentKey);
    UIView *bar = objc_getAssociatedObject(tbc, &kIOS18MusicMiniBarKey);
    UITabBar *tb = tbc.tabBar;

    BOOL canShow = (content != nil) &&
                   (tb != nil) &&
                   (!tb.hidden) &&
                   (tb.alpha > 0.05) &&
                   (tb.superview != nil);
    CGRect tbRect = CGRectZero;
    if (canShow) {
        tbRect = [tb convertRect:tb.bounds toView:tbc.view];
        if (tbRect.size.height < 10.0 || CGRectGetMinY(tbRect) >= tbc.view.bounds.size.height - 1.0) {
            canShow = NO;
        }
    }

    if (!canShow) {
        if (bar) bar.hidden = YES;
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
    if (!CGRectEqualToRect(bar.frame, targetFrame)) {
        bar.frame = targetFrame;
    }
    bar.hidden = NO;
    bar.alpha = 1.0;

    if (content.superview != bar) {
        [content removeFromSuperview];
        content.translatesAutoresizingMaskIntoConstraints = YES;
        content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [bar addSubview:content];
    }
    if (!CGRectEqualToRect(content.frame, bar.bounds)) {
        content.frame = bar.bounds;
    }
    IOS18MusicStripFloatingChrome(content, 0);

    CGFloat px = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);
    UIView *topSep = objc_getAssociatedObject(tbc, &kIOS18MusicMiniTopSepKey);
    if (topSep) {
        topSep.frame = CGRectMake(0.0, 0.0, w, px);
        [bar bringSubviewToFront:topSep];
    }

    IOS18MusicSetChildBottomInset(tbc, h);
}

static void IOS18MusicSetBottomAccessory(UITabBarController *tbc, id accessory) {
    UIView *oldContent = objc_getAssociatedObject(tbc, &kIOS18MusicMiniContentKey);
    UIView *newContent = (accessory && [accessory respondsToSelector:@selector(contentView)])
        ? [(id<IOS18TabAccessoryProto>)accessory contentView]
        : nil;
    if (oldContent && oldContent != newContent) {
        [oldContent removeFromSuperview];
    }
    objc_setAssociatedObject(tbc, &kIOS18MusicMiniContentKey, newContent, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IOS18MusicUpdateMiniPlayerHost(tbc);
}

static UIButtonConfiguration *IOS18MusicClassicActionButtonConfig(UIButtonConfiguration *config) {
    if (!config) return config;
    BOOL hasTitle = (config.title.length > 0) || (config.attributedTitle.length > 0);
    BOOL hasFill = (config.background.backgroundColor != nil &&
                    CGColorGetAlpha(config.background.backgroundColor.CGColor) > 0.01) ||
                   (config.baseBackgroundColor != nil &&
                    CGColorGetAlpha(config.baseBackgroundColor.CGColor) > 0.01);
    if (hasTitle &&
        (config.cornerStyle == UIButtonConfigurationCornerStyleCapsule ||
         (hasFill && (config.cornerStyle == UIButtonConfigurationCornerStyleLarge ||
                      config.cornerStyle == UIButtonConfigurationCornerStyleDynamic ||
                      config.background.cornerRadius >= 16.0)))) {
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

static void IOS18MusicStyleActionControl(UIControl *ctrl) {
    if (!ctrl) return;
    CGFloat w = ctrl.bounds.size.width;
    CGFloat h = ctrl.bounds.size.height;
    // Match wide Album/Playlist primary action pills (Play / Shuffle: ~165 x 48 pt)
    if (w >= 110.0 && w <= 360.0 && h >= 36.0 && h <= 58.0) {
        IOS18MusicClampPillRadius(ctrl, w, h, 0);
    }
}

static void IOS18MusicStyleAccountAvatarIfNeeded(UIView *view) {
    if (!view) return;
    NSString *cls = NSStringFromClass([view class]);
    if (![cls containsString:@"AccountButtonWrapper"]) return;
    // Classic iOS 18.5 Library header profile avatar is ~34pt rather than iOS 26's 44pt circle
    if (view.bounds.size.width > 38.0 && view.bounds.size.width < 60.0 &&
        CGAffineTransformIsIdentity(view.transform)) {
        view.transform = CGAffineTransformMakeScale(0.78, 0.78);
    }
}

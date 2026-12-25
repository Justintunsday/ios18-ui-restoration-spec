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

static BOOL kIOS18DumpUIEnabled = NO;

static void IOS18DumpUILog(NSString *line) {
    if (!kIOS18DumpUIEnabled || !line.length) return;
    static NSString *sPath = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ios18spec-dumpui.txt"];
    });
    FILE *fp = fopen(sPath.UTF8String, "a");
    if (fp) {
        fprintf(fp, "%s\n", line.UTF8String);
        fclose(fp);
    }
}

static NSString *IOS18DumpViewHierarchy(UIView *v, int depth, int maxDepth) {
    if (!v || depth > maxDepth) return @"";
    NSMutableString *indent = [NSMutableString string];
    for (int i = 0; i < depth; i++) [indent appendString:@"  "];
    NSString *bgDesc = @"nil";
    if (v.backgroundColor) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if ([v.backgroundColor getRed:&r green:&g blue:&b alpha:&a]) {
            bgDesc = [NSString stringWithFormat:@"rgba(%.2f,%.2f,%.2f,%.2f)", r, g, b, a];
        } else {
            bgDesc = [NSString stringWithFormat:@"a=%.2f", CGColorGetAlpha(v.backgroundColor.CGColor)];
        }
    }
    NSString *extra = @"";
    if ([v isKindOfClass:[UILabel class]]) {
        extra = [NSString stringWithFormat:@" text=\"%@\"", ((UILabel *)v).text ?: @""];
    } else if ([v isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)v;
        extra = [NSString stringWithFormat:@" title=\"%@\"", btn.currentTitle ?: @""];
    } else if ([v isKindOfClass:[UIVisualEffectView class]]) {
        UIVisualEffect *eff = ((UIVisualEffectView *)v).effect;
        extra = [NSString stringWithFormat:@" eff=%@", eff ? NSStringFromClass([eff class]) : @"nil"];
    }
    NSMutableString *out = [NSMutableString stringWithFormat:@"%@%@ f=(%.1f,%.1f,%.1f,%.1f) r=%.1f a=%.2f h=%d bg=%@%@\n",
                            indent, NSStringFromClass([v class]),
                            v.frame.origin.x, v.frame.origin.y,
                            v.frame.size.width, v.frame.size.height,
                            v.layer.cornerRadius, v.alpha, (int)v.hidden, bgDesc, extra];
    for (UIView *sub in v.subviews) {
        [out appendString:IOS18DumpViewHierarchy(sub, depth + 1, maxDepth)];
    }
    return out;
}

static void IOS18ScheduleWindowDumpIfEnabled(NSString *tag) {
    if (!kIOS18DumpUIEnabled) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.hidden || w.alpha < 0.05) continue;
                IOS18DumpUILog([NSString stringWithFormat:@"=== WINDOW DUMP [%@] %@ ===", tag, NSStringFromClass([w class])]);
                IOS18DumpUILog(IOS18DumpViewHierarchy(w, 0, 12));
            }
        }
    });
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
// Styling a flat solid CALayer at sublayer index 0 of each button wrapper
// restores authentic flat iOS 18.5 circles/pills across Basic, Scientific, and
// Converter layouts with zero glass bevels and crisp press highlight feedback.

static char kIOS18CalcCircleLayerKey;
static char kIOS18CalcBaseColorKey;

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

static UIColor *IOS18CalcButtonColorForRole(NSInteger col, NSInteger row, NSInteger nCols, NSInteger nRows) {
    // Classic iOS 18.5 Calculator palette (dark background, flat matte circles):
    //   Operator column (rightmost, bottom 5 rows): #FF9F0A (systemOrange)
    //   Top function row of Basic 4-col block (⌫, AC, %): #5C5C5F
    //   Digit & bottom Basic buttons (7..0, +/-, .): #2A2A2C
    //   Scientific / extra rows & columns: #1E1E20
    if (nCols >= 4 && nRows >= 5) {
        NSInteger basicTopRow = nRows - 5;
        NSInteger basicLeftCol = nCols - 4;
        if (col == nCols - 1 && row >= basicTopRow) {
            return [UIColor colorWithRed:1.0 green:(159.0 / 255.0) blue:(10.0 / 255.0) alpha:1.0];
        }
        if (row == basicTopRow && col >= basicLeftCol && col < nCols - 1) {
            return [UIColor colorWithRed:(92.0 / 255.0) green:(92.0 / 255.0) blue:(95.0 / 255.0) alpha:1.0];
        }
        if (row > basicTopRow && col >= basicLeftCol) {
            return [UIColor colorWithRed:(42.0 / 255.0) green:(42.0 / 255.0) blue:(44.0 / 255.0) alpha:1.0];
        }
        return [UIColor colorWithRed:(30.0 / 255.0) green:(30.0 / 255.0) blue:(32.0 / 255.0) alpha:1.0];
    }
    // Small secondary/popover keypad fallback
    return [UIColor colorWithRed:(42.0 / 255.0) green:(42.0 / 255.0) blue:(44.0 / 255.0) alpha:1.0];
}

static UIColor *IOS18CalcHighlightColor(UIColor *base) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if ([base getRed:&r green:&g blue:&b alpha:&a]) {
        // Blend 35% toward white for classic iOS 18.5 Calculator tap flash
        return [UIColor colorWithRed:MIN(1.0, r + (1.0 - r) * 0.38)
                               green:MIN(1.0, g + (1.0 - g) * 0.38)
                                blue:MIN(1.0, b + (1.0 - b) * 0.38)
                               alpha:a];
    }
    return base;
}

static void IOS18CalcStyleGlassInteractionView(UIView *glassView) {
    if (!glassView || glassView.bounds.size.width < 24.0 || glassView.bounds.size.height < 24.0) return;
    UIView *wrapper = glassView.superview;
    UIView *container = wrapper.superview;
    if (!wrapper || !container) return;

    NSMutableArray<UIView *> *wrappers = [NSMutableArray array];
    NSMutableArray<NSNumber *> *xs = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ys = [NSMutableArray array];
    for (UIView *sib in container.subviews) {
        if (sib.hidden || sib.bounds.size.width < 24.0 || sib.bounds.size.height < 24.0) continue;
        if (!IOS18ViewHasCalcGlassChild(sib)) continue;
        [wrappers addObject:sib];
        IOS18InsertUniqueCoord(xs, CGRectGetMidX(sib.frame));
        IOS18InsertUniqueCoord(ys, CGRectGetMidY(sib.frame));
    }
    if (xs.count < 2 || ys.count < 2) return;
    [xs sortUsingSelector:@selector(compare:)];
    [ys sortUsingSelector:@selector(compare:)];

    for (UIView *w in wrappers) {
        NSInteger col = IOS18IndexForCoord(xs, CGRectGetMidX(w.frame));
        NSInteger row = IOS18IndexForCoord(ys, CGRectGetMidY(w.frame));
        UIColor *fillColor = IOS18CalcButtonColorForRole(col, row, (NSInteger)xs.count, (NSInteger)ys.count);

        CALayer *circle = objc_getAssociatedObject(w, &kIOS18CalcCircleLayerKey);
        if (!circle) {
            circle = [CALayer layer];
            circle.actions = @{
                @"bounds": [NSNull null],
                @"position": [NSNull null],
                @"frame": [NSNull null],
                @"cornerRadius": [NSNull null]
            };
            [w.layer insertSublayer:circle atIndex:0];
            objc_setAssociatedObject(w, &kIOS18CalcCircleLayerKey, circle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (circle.superlayer != w.layer) {
            [w.layer insertSublayer:circle atIndex:0];
        } else if (w.layer.sublayers.firstObject != circle) {
            [circle removeFromSuperlayer];
            [w.layer insertSublayer:circle atIndex:0];
        }

        CGRect b = w.bounds;
        CGFloat radius = MIN(b.size.width, b.size.height) * 0.5;
        circle.frame = b;
        circle.cornerRadius = radius;
        circle.cornerCurve = kCACornerCurveCircular;
        circle.masksToBounds = YES;
        circle.borderWidth = 0.0;
        circle.backgroundColor = fillColor.CGColor;
        for (UIView *sub in w.subviews) {
            if (IOS18IsCalcGlassInteractionView(sub)) {
                objc_setAssociatedObject(sub, &kIOS18CalcBaseColorKey, fillColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
}

static void IOS18CalcSetPressed(UIView *glassView, BOOL pressed) {
    UIView *wrapper = glassView.superview;
    if (!wrapper) return;
    CALayer *circle = objc_getAssociatedObject(wrapper, &kIOS18CalcCircleLayerKey);
    UIColor *base = objc_getAssociatedObject(glassView, &kIOS18CalcBaseColorKey);
    if (!circle || !base) return;
    UIColor *target = pressed ? IOS18CalcHighlightColor(base) : base;
    [CATransaction begin];
    [CATransaction setAnimationDuration:(pressed ? 0.04 : 0.22)];
    circle.backgroundColor = target.CGColor;
    [CATransaction commit];
}

// ============================================================================
// Safari Classic iOS 18.5 Capsule & Bottom Toolbar Restoration
// ============================================================================
static char kIOS18SafariBottomChromeKey;
static char kIOS18SafariBottomSepKey;

static void IOS18SafariStyleCapsuleView(UIView *capsuleView) {
    if (!capsuleView || capsuleView.bounds.size.height < 20.0) return;
    BOOL isTopBar = (capsuleView.frame.origin.y < 220.0);
    BOOL dark = (capsuleView.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    for (UIView *sub in capsuleView.subviews) {
        if (sub.bounds.size.width >= capsuleView.bounds.size.width - 4.0 &&
            sub.bounds.size.height >= capsuleView.bounds.size.height - 4.0) {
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
                // Classic iOS 18.5 Bottom Tab Bar capsule card
                sub.backgroundColor = dark
                    ? [UIColor colorWithWhite:0.17 alpha:0.92]
                    : [UIColor colorWithWhite:1.0 alpha:0.92];
                sub.layer.shadowColor = [UIColor blackColor].CGColor;
                sub.layer.shadowOpacity = dark ? 0.22f : 0.10f;
                sub.layer.shadowRadius = 8.0;
                sub.layer.shadowOffset = CGSizeMake(0.0, 2.0);
            }
            break;
        }
    }
}

static void IOS18SafariStyleBottomBarInCollection(UIView *collectionView) {
    if (!collectionView) return;
    CGFloat winH = collectionView.bounds.size.height;
    if (winH < 400.0) return;

    for (UIView *child in collectionView.subviews) {
        if (![NSStringFromClass([child class]) isEqualToString:@"SFTouchPassthroughView"]) continue;
        if (child.frame.origin.y < winH * 0.55 || child.bounds.size.height < 40.0) continue;

        // Check if this bottom passthrough container holds the toolbar button group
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
        // Align flush with bottom edge, starting just above the 48pt button row
        CGFloat topInset = (child.bounds.size.height > 86.0 && child.bounds.size.height < 110.0) ? 8.0 : 0.0;
        CGRect f = CGRectMake(0.0, topInset, child.bounds.size.width, child.bounds.size.height - topInset);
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
    if (hasTitle && config.cornerStyle == UIButtonConfigurationCornerStyleCapsule) {
        UIButtonConfiguration *patched = [config copy];
        patched.cornerStyle = UIButtonConfigurationCornerStyleFixed;
        patched.background.cornerRadius = 10.0;
        return patched;
    }
    return config;
}

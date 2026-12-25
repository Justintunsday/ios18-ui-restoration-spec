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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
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
            if (kIOS18DumpUIEnabled) {
                IOS18DumpUILog([NSString stringWithFormat:@"GlassEffect %@ tint=rgba(%.2f,%.2f,%.2f,%.2f) ca=%.2f",
                    NSStringFromClass([effect class]), r, g, b, a, ca]);
            }
            if (ca > 0.01) {
                return tint;
            }
        }
    } else if (kIOS18DumpUIEnabled) {
        IOS18DumpUILog([NSString stringWithFormat:@"GlassEffect %@ (no tintColor)", NSStringFromClass([effect class])]);
    }
    return nil;
}

// ============================================================================
// Apple Music Classic iOS 18.5 Docked Mini-Player Host
// ============================================================================
// On iOS 26 (23G90), Music.TabBarController unconditionally wraps
// Music.BottomPlayerViewController in UITabAccessory and passes it to
// -[UITabBarController setBottomAccessory:], which classic (non-Solarium)
// UITabBarController does not display. Hosting accessory.contentView in a
// full-width 64pt frosted dock bar directly above UITabBar restores the exact
// iOS 18.5 Apple Music mini-player experience (including live playback controls,
// artwork, tap-to-open Now Playing, and safe-area insets for scrolling content).

static char kIOS18MusicMiniBarKey;
static char kIOS18MusicMiniContentKey;
static char kIOS18MusicMiniTopSepKey;
static char kIOS18MusicMiniBotSepKey;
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

        UIView *botSep = [[UIView alloc] initWithFrame:CGRectZero];
        botSep.backgroundColor = [UIColor separatorColor];
        botSep.userInteractionEnabled = NO;
        [bar addSubview:botSep];

        objc_setAssociatedObject(tbc, &kIOS18MusicMiniBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tbc, &kIOS18MusicMiniTopSepKey, topSep, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tbc, &kIOS18MusicMiniBotSepKey, botSep, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    UIView *botSep = objc_getAssociatedObject(tbc, &kIOS18MusicMiniBotSepKey);
    if (topSep) {
        topSep.frame = CGRectMake(0.0, 0.0, w, px);
        [bar bringSubviewToFront:topSep];
    }
    if (botSep) {
        botSep.frame = CGRectMake(0.0, h - px, w, px);
        [bar bringSubviewToFront:botSep];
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

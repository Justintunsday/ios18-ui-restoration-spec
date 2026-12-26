//
// SpringBoardHome.x — Main Screen (SpringBoardHome) & Spotlight Icon Glass Suppression
//   - Dock (SBDockView) classic material, height, insets & corner radius (22F76 60pt grid)
//   - Search Pill & Home Buttons (SBHSearchPillView / SBHomeScreenMaterialView / SBHomeScreenButton)
//   - Folders (SBFolderBackgroundView / SBFolderIconImageView / SBFolderView / SBFolderController)
//   - App Library (SBHLibraryCategoryIconViewController / SBHSearchTextField / Pods)
//   - App Icons & Widgets glass suppression + Live Clock classic face
//   - App Launch & Close Classic iOS 18.5 Zoom Animation (disable iOS 26 Genie)
//

#import "Common.h"

@interface SBIconView : UIView
+ (UIView *)componentBackgroundView;
+ (UIView *)componentBackgroundViewOfType:(long long)type
              compatibleWithTraitCollection:(UITraitCollection *)traitCollection
                           initialWeighting:(double)weighting;
@end

@interface SBHomeScreenMaterialView : UIView
- (UIView *)backgroundView;
- (void)setLegibilitySettings:(id)settings;
- (void)setLegibilityStyle:(long long)style;
@end

@interface SBHomeScreenButton : UIButton
- (UIView *)materialView;
- (UIView *)backgroundView;
- (id)legibilitySettings;
@end

@interface UIPageControl (IOS18Platter)
- (void)_setPlatterBackgroundView:(UIView *)view;
@end

@interface SBFolderScrollAccessoryView : UIView
- (UIView *)backgroundView;
- (id)pageControl;
@end

@interface SBFolderIconImageView : UIView
- (struct IOS18IconImageInfo)iconImageInfo;
- (BOOL)isAnimating;
@end

@interface _UIContextMenuStyle : NSObject
- (void)setPreferredMenuMaterial:(id)material;
@end

@interface SBDockView : UIView
- (UIView *)backgroundView;
@end

@interface SBHSearchPillView : UIView
- (UIView *)backgroundView;
- (void)_updateBackgroundViewUserInterfaceStyle;
- (BOOL)appliesSearchAffordanceCornerRadius;
- (CGFloat)searchAffordanceCornerRadius;
@end

@interface SBHLibraryCategoryIconViewController : UIViewController
- (double)continuousCornerRadius;
@end

@protocol IOS18LegibilityStyle <NSObject>
- (long long)style;
@end

@protocol IOS18DisplayGeometry <NSObject>
- (CGFloat)_displayCornerRadius;
@end

@protocol IOS18DockVisualConfig <NSObject>
@optional
- (double)dockViewHeight;
- (void)setDockViewHeight:(double)height;
- (double)dockBackgroundViewCornerRadius;
- (void)setDockBackgroundViewCornerRadius:(double)radius;
- (UIEdgeInsets)dockBackgroundViewInsets;
@end

@protocol IOS18ListLayoutConfig <NSObject>
@optional
- (id)layoutConfiguration;
- (UIEdgeInsets)portraitLayoutInsets;
- (void)setPortraitLayoutInsets:(UIEdgeInsets)insets;
- (struct IOS18IconImageInfo)iconImageInfo;
- (unsigned long long)screenType;
@end

@protocol IOS18IconTraits <NSObject>
@optional
- (BOOL)isDark;
- (id)effectiveIconImageAppearance;
@end

@protocol IOS18ClassicZoomOptions <NSObject>
- (void)setGenieDisabled:(BOOL)disabled;
@end

// ============================================================================
// Cached SpringBoardHome Helpers
// ============================================================================
static NSBundle *IOS18SpringBoardHomeBundle(void) {
    static NSBundle *sBundle = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = NSClassFromString(@"SBIconView");
        if (cls) sBundle = [NSBundle bundleForClass:cls];
        if (!sBundle) {
            sBundle = [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/SpringBoardHome.framework"];
        }
    });
    return sBundle;
}

static UIView *IOS18NewFolderMaterialView(UITraitCollection *traits, NSString *groupName) {
    static Class sMTCls = Nil;
    static BOOL sHasFactory = NO;
    static BOOL sHasRecipe = NO;
    static NSDictionary *sFolderRecipes = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sMTCls = NSClassFromString(@"MTMaterialView");
        SEL factory = @selector(materialViewWithRecipeNamesByTraitCollection:inBundle:options:initialWeighting:scaleAdjustment:compatibleWithTraitCollection:);
        sHasFactory = sMTCls && [sMTCls respondsToSelector:factory];
        sHasRecipe = sMTCls && [sMTCls respondsToSelector:@selector(materialViewWithRecipe:)];
        sFolderRecipes = @{
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified]: @"folderLight",
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]: @"folderLight",
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]: @"folderDark",
        };
    });
    if (!sMTCls) return nil;
    UIView *mt = nil;
    NSBundle *bundle = IOS18SpringBoardHomeBundle();
    if (bundle && sHasFactory) {
        UITraitCollection *compat = traits ?: [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified];
        mt = [sMTCls materialViewWithRecipeNamesByTraitCollection:sFolderRecipes
                                                         inBundle:bundle
                                                          options:0
                                                 initialWeighting:1.0
                                                  scaleAdjustment:nil
                                    compatibleWithTraitCollection:compat];
    }
    if (!mt && sHasRecipe) {
        mt = [sMTCls materialViewWithRecipe:19];
    }
    if (mt) {
        mt.userInteractionEnabled = NO;
        if (groupName.length && [mt respondsToSelector:@selector(setGroupName:)]) {
            [(MTMaterialView *)mt setGroupName:groupName];
        }
    }
    return mt;
}

static UIView *IOS18NewComponentBackgroundView(long long type, UITraitCollection *traits) {
    static Class sIconCls = Nil;
    static BOOL sHasFactory = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sIconCls = NSClassFromString(@"SBIconView");
        sHasFactory = sIconCls && [sIconCls respondsToSelector:@selector(componentBackgroundViewOfType:compatibleWithTraitCollection:initialWeighting:)];
    });
    UITraitCollection *compat = traits ?: [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified];
    if (sHasFactory) {
        UIView *v = [sIconCls componentBackgroundViewOfType:type compatibleWithTraitCollection:compat initialWeighting:1.0];
        if (v) {
            v.userInteractionEnabled = NO;
            return v;
        }
    }
    return IOS18NewFolderMaterialView(compat, nil);
}

static BOOL IOS18IsAppLibraryMiniFolderIconImageView(UIView *view) {
    if (!view) return NO;
    static Class sIndicatorCls = Nil;
    static Class sPodIconCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sIndicatorCls = NSClassFromString(@"SBHLibraryAdditionalItemsIndicatorIconImageView");
        sPodIconCls = NSClassFromString(@"SBHLibraryCategoryPodIconView");
    });
    if (sIndicatorCls && [view isKindOfClass:sIndicatorCls]) return YES;
    if (!sPodIconCls) return NO;
    for (UIView *cur = view.superview; cur != nil; cur = cur.superview) {
        if ([cur isKindOfClass:sPodIconCls]) return YES;
    }
    return NO;
}

static char kIOS18FolderBgMaterialKey;
static char kIOS18FolderIconBgKey;
static char kIOS18SearchTextFieldBgKey;
static char kIOS18LibraryPodBgKey;

static UIView *IOS18EnsureFolderBackgroundMaterial(UIView *host) {
    if (!host) return nil;
    UIView *mt = objc_getAssociatedObject(host, &kIOS18FolderBgMaterialKey);
    if (!mt) {
        mt = IOS18NewFolderMaterialView(host.traitCollection, @"SBFolderBackgroundViewBlurGroupName");
        if (!mt) return nil;
        mt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        mt.frame = host.bounds;
        CGFloat r = [host respondsToSelector:@selector(_continuousCornerRadius)] ? [host _continuousCornerRadius] : host.layer.cornerRadius;
        IOS18SetContinuousCornerRadius(mt, r > 0.0 ? r : 38.0);
        mt.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(host);
        [host insertSubview:mt atIndex:0];
        objc_setAssociatedObject(host, &kIOS18FolderBgMaterialKey, mt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (mt.superview != host) {
        [host insertSubview:mt atIndex:0];
    }
    return mt;
}

static void IOS18RemoveFolderIconBg(UIView *host) {
    if (!host) return;
    UIView *bg = objc_getAssociatedObject(host, &kIOS18FolderIconBgKey);
    if (bg) {
        [bg removeFromSuperview];
        objc_setAssociatedObject(host, &kIOS18FolderIconBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (NSInteger i = (NSInteger)host.subviews.count - 1; i >= 0; i--) {
        UIView *sub = host.subviews[(NSUInteger)i];
        if (sub.tag == kIOS18ClassicBlurTag) [sub removeFromSuperview];
    }
}

static UIView *IOS18EnsureFolderIconBg(UIView *host) {
    if (!host) return nil;
    if (IOS18IsAppLibraryMiniFolderIconImageView(host)) {
        IOS18RemoveFolderIconBg(host);
        return nil;
    }
    UIView *bg = objc_getAssociatedObject(host, &kIOS18FolderIconBgKey);
    if (!bg) {
        bg = IOS18NewComponentBackgroundView(2, host.traitCollection);
        if (!bg) return nil;
        bg.frame = host.bounds;
        bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(host);
        CGFloat r = (host.bounds.size.width > 10.0) ? (host.bounds.size.width * 0.225) : 14.0;
        if ([host respondsToSelector:@selector(iconImageInfo)]) {
            struct IOS18IconImageInfo info = [(SBFolderIconImageView *)host iconImageInfo];
            if (info.continuousCornerRadius > 0.0) r = info.continuousCornerRadius;
        }
        IOS18SetContinuousCornerRadius(bg, r);
        [host insertSubview:bg atIndex:0];
        objc_setAssociatedObject(host, &kIOS18FolderIconBgKey, bg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (bg.superview != host) {
        [host insertSubview:bg atIndex:0];
    }
    return bg;
}

static void IOS18UpdateSearchFieldBorder(UIView *mt, UITraitCollection *traits) {
    if (!mt) return;
    BOOL dark = (traits && traits.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (fabs(mt.layer.borderWidth - 0.3) >= 0.01) mt.layer.borderWidth = 0.3;
    mt.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:(dark ? 0.12 : 0.25)].CGColor;
}

static UIView *IOS18EnsureSearchFieldMaterial(UITextField *tf) {
    if (!tf) return nil;
    UIView *mt = objc_getAssociatedObject(tf, &kIOS18SearchTextFieldBgKey);
    if (!mt) {
        static Class sMTCls = Nil;
        static BOOL sHasRecipe = NO;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            sMTCls = NSClassFromString(@"MTMaterialView");
            sHasRecipe = sMTCls && [sMTCls respondsToSelector:@selector(materialViewWithRecipe:)];
        });
        if (sHasRecipe) mt = [sMTCls materialViewWithRecipe:19];
        if (!mt) return nil;
        mt.userInteractionEnabled = NO;
        mt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        mt.frame = tf.bounds;
        IOS18SetContinuousCornerRadius(mt, 16.0);
        IOS18UpdateSearchFieldBorder(mt, tf.traitCollection);
        [tf insertSubview:mt atIndex:0];
        objc_setAssociatedObject(tf, &kIOS18SearchTextFieldBgKey, mt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (mt.superview != tf) {
        [tf insertSubview:mt atIndex:0];
    }
    return mt;
}

static UIButtonConfiguration *IOS18PlainButtonConfigFrom(UIButtonConfiguration *src) {
    UIButtonConfiguration *plain = [UIButtonConfiguration plainButtonConfiguration];
    if (src) plain.contentInsets = src.contentInsets;
    plain.image = nil;
    plain.title = nil;
    plain.attributedTitle = nil;
    plain.background.backgroundColor = [UIColor clearColor];
    plain.background.visualEffect = nil;
    return plain;
}

static CGFloat IOS18DockRadius(UIView *bg) {
    UIWindow *window = bg.window;
    UIScreen *screen = window.windowScene.screen;
    CGFloat original = bg.layer.cornerRadius;
    CGFloat maxHalf = (bg.bounds.size.height > 2.0) ? (bg.bounds.size.height * 0.5) : 49.0;
    CGFloat radius = (isfinite(original) && original > 8.0) ? MIN(maxHalf, original) : 0.0;
    if (radius <= 0.0 && window && screen &&
        bg.bounds.size.width >= 2.0 * bg.bounds.size.height &&
        bg.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        [screen respondsToSelector:@selector(_displayCornerRadius)]) {
        CGRect display = screen.coordinateSpace.bounds;
        CGRect rect = [bg convertRect:bg.bounds toCoordinateSpace:screen.coordinateSpace];
        CGFloat left = CGRectGetMinX(rect) - CGRectGetMinX(display);
        CGFloat right = CGRectGetMaxX(display) - CGRectGetMaxX(rect);
        CGFloat bottom = CGRectGetMaxY(display) - CGRectGetMaxY(rect);
        CGFloat outer = [(id<IOS18DisplayGeometry>)screen _displayCornerRadius];
        if (display.size.width < display.size.height && isfinite(outer) && outer > 0.0 &&
            left >= 0.0 && right >= 0.0 && bottom >= 0.0 && fabs(left - right) <= 1.0 &&
            left <= 40.0 && outer > bottom) {
            CGFloat inset = ((left + right) * 0.5 + bottom) * 0.5;
            CGFloat optAdj = (outer >= 44.0) ? -2.0 : 0.0;
            radius = MIN(maxHalf, round((outer - inset + optAdj) * screen.scale) / screen.scale);
        }
    }
    if (!isfinite(radius) || radius <= 0.0) radius = MIN(maxHalf, 41.0);
    return radius;
}

static void IOS18ApplyClassicFrostedContainer(UIView *bgView, BOOL isPill) {
    if (!bgView) return;
    IOS18HideGlassSubviews(bgView);
    if (bgView.backgroundColor != [UIColor clearColor] &&
        ![bgView.backgroundColor isEqual:[UIColor clearColor]]) {
        bgView.backgroundColor = [UIColor clearColor];
    }
    if (bgView.layer.borderWidth != 0.0) bgView.layer.borderWidth = 0.0;
    if (bgView.layer.borderColor != NULL) bgView.layer.borderColor = NULL;

    CGFloat radius = isPill
        ? (bgView.bounds.size.height > 0.0 ? bgView.bounds.size.height * 0.5 : 15.0)
        : IOS18DockRadius(bgView);
    if (fabs(bgView.layer.cornerRadius - radius) >= 0.01) bgView.layer.cornerRadius = radius;
    if (bgView.layer.cornerCurve != kCACornerCurveContinuous) bgView.layer.cornerCurve = kCACornerCurveContinuous;
    if (!bgView.clipsToBounds) bgView.clipsToBounds = YES;

    IOS18EnsureFrostedBackdrop(bgView,
                               radius,
                               isPill ? 0.16 : 0.12,
                               isPill ? UIBlurEffectStyleSystemThinMaterial : UIBlurEffectStyleSystemUltraThinMaterial);
}

static void IOS18StyleAppLibraryPodView(UIView *v, CGFloat radius) {
    if (!v) return;
    if (v.backgroundColor != [UIColor clearColor]) v.backgroundColor = [UIColor clearColor];
    CGColorRef clearCG = [UIColor clearColor].CGColor;
    if (v.layer.backgroundColor && !CGColorEqualToColor(v.layer.backgroundColor, clearCG)) {
        v.layer.backgroundColor = clearCG;
    }
    if (v.opaque) v.opaque = NO;
    if (v.layer.borderWidth != 0.0) v.layer.borderWidth = 0.0;
    if (v.layer.borderColor != NULL) v.layer.borderColor = NULL;
    for (NSInteger i = (NSInteger)v.subviews.count - 1; i >= 0; i--) {
        UIView *sub = v.subviews[(NSUInteger)i];
        if (sub.tag == kIOS18ClassicBlurTag) [sub removeFromSuperview];
    }
    UIView *mt = objc_getAssociatedObject(v, &kIOS18LibraryPodBgKey);
    if (!mt) {
        static Class sMTCls = Nil;
        static BOOL sHasRecipe = NO;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            sMTCls = NSClassFromString(@"MTMaterialView");
            sHasRecipe = sMTCls && [sMTCls respondsToSelector:@selector(materialViewWithRecipe:)];
        });
        if (sHasRecipe) {
            MTMaterialView *mat = [sMTCls materialViewWithRecipe:19];
            if ([mat respondsToSelector:@selector(setGroupNameBase:)]) {
                mat.groupNameBase = @"SBHLibraryCategoryIconBackdropView";
            }
            if ([mat respondsToSelector:@selector(setUseBuiltInAlphaTransformerAndBackdropScaleAdjustmentIfNecessary:)]) {
                mat.useBuiltInAlphaTransformerAndBackdropScaleAdjustmentIfNecessary = YES;
            }
            mt = mat;
        }
        if (mt) {
            mt.userInteractionEnabled = NO;
            mt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [v insertSubview:mt atIndex:0];
            objc_setAssociatedObject(v, &kIOS18LibraryPodBgKey, mt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if (mt.superview != v) {
        [v insertSubview:mt atIndex:0];
    }
    if (mt) {
        if (!CGRectEqualToRect(mt.frame, v.bounds)) mt.frame = v.bounds;
        IOS18SetContinuousCornerRadius(mt, radius > 8.0 ? radius : 28.0);
        UIUserInterfaceStyle targetStyle = IOS18MaterialUserInterfaceStyleForView(v);
        if (mt.overrideUserInterfaceStyle != targetStyle) mt.overrideUserInterfaceStyle = targetStyle;
        if (v.subviews.firstObject != mt) [v sendSubviewToBack:mt];
    }
}

// ============================================================================
// Exact iOS 18.5 Live Clock Face (SBHClockApplicationIconImageView)
// ============================================================================
static BOOL IOS18WantsDark(id traits) {
    if ([traits respondsToSelector:@selector(isDark)]) return [(id<IOS18IconTraits>)traits isDark];
    if ([traits isKindOfClass:[UITraitCollection class]]) {
        return [(UITraitCollection *)traits userInterfaceStyle] == UIUserInterfaceStyleDark;
    }
    return NO;
}

static UIBezierPath *IOS18IconContour(CGRect bounds) {
    CGFloat radius = MIN(bounds.size.width, bounds.size.height) * 0.225;
    static const CGPoint points[] = {
        {0.000000, 1.528665},
        {0.000000, 1.088493}, {0.000000, 0.868407}, {0.074911, 0.631494},
        {0.169060, 0.372824}, {0.372824, 0.169060}, {0.631494, 0.074911},
        {0.868407, 0.000000}, {1.088493, 0.000000}, {1.528665, 0.000000}
    };
    CGFloat x = CGRectGetMinX(bounds), y = CGRectGetMinY(bounds);
    CGFloat X = CGRectGetMaxX(bounds), Y = CGRectGetMaxY(bounds);
    CGAffineTransform corners[] = {
        CGAffineTransformMake(radius, 0, 0, radius, x, y),
        CGAffineTransformMake(0, radius, -radius, 0, X, y),
        CGAffineTransformMake(-radius, 0, 0, -radius, X, Y),
        CGAffineTransformMake(0, -radius, radius, 0, x, Y)
    };
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (int i = 0; i < 4; ++i) {
        CGAffineTransform t = corners[i];
        CGPoint start = CGPointApplyAffineTransform(points[0], t);
        if (i == 0) [path moveToPoint:start];
        else [path addLineToPoint:start];
        for (int j = 1; j <= 7; j += 3) {
            [path addCurveToPoint:CGPointApplyAffineTransform(points[j + 2], t)
                    controlPoint1:CGPointApplyAffineTransform(points[j], t)
                    controlPoint2:CGPointApplyAffineTransform(points[j + 1], t)];
        }
    }
    [path closePath];
    return path;
}

static UIImage *IOS18ClassicClockFaceImage(CGSize size, CGFloat scale, BOOL dark) {
    if (size.width < 16.0 || size.height < 16.0) size = CGSizeMake(60.0, 60.0);
    if (scale < 1.0) scale = 3.0;
    static NSMutableDictionary<NSString *, UIImage *> *sClockCache = nil;
    static dispatch_once_t onceClock;
    dispatch_once(&onceClock, ^{ sClockCache = [NSMutableDictionary dictionary]; });
    NSString *key = [NSString stringWithFormat:@"%.0fx%.0f_%.0f_%d", size.width, size.height, scale, (int)dark];
    @synchronized(sClockCache) {
        UIImage *cached = sClockCache[key];
        if (cached) return cached;
    }
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = scale;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGRect rect = CGRectMake(0.0, 0.0, size.width, size.height);
        CGFloat side = MIN(size.width, size.height);
        [IOS18IconContour(rect) addClip];

        static CGGradientRef sDarkClockGrad = NULL, sLightClockGrad = NULL;
        static dispatch_once_t onceGrad;
        dispatch_once(&onceGrad, ^{
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
            if (cs) {
                const CGFloat darkComps[4]  = {49.0 / 255.0, 1.0, 20.0 / 255.0, 1.0};
                const CGFloat lightComps[4] = {0.15, 1.0, 0.04, 1.0};
                sDarkClockGrad  = CGGradientCreateWithColorComponents(cs, darkComps, NULL, 2);
                sLightClockGrad = CGGradientCreateWithColorComponents(cs, lightComps, NULL, 2);
                CGColorSpaceRelease(cs);
            }
        });
        CGGradientRef grad = dark ? sDarkClockGrad : sLightClockGrad;
        if (grad) {
            CGContextDrawLinearGradient(ctx.CGContext, grad, CGPointMake(0, 0), CGPointMake(0, size.height), 0);
        }

        CGFloat dialInset = side * 0.065;
        CGRect dialRect = CGRectInset(rect, dialInset, dialInset);
        [(dark ? [UIColor colorWithWhite:0.08 alpha:1.0] : [UIColor whiteColor]) setFill];
        [[UIBezierPath bezierPathWithOvalInRect:dialRect] fill];

        CGPoint center = CGPointMake(size.width * 0.5, size.height * 0.5);
        CGFloat numRadius = (dialRect.size.width * 0.5) * 0.77;
        UIFont *numFont = [UIFont systemFontOfSize:side * 0.145 weight:UIFontWeightRegular];
        NSDictionary *attrs = @{
            NSFontAttributeName: numFont,
            NSForegroundColorAttributeName: dark ? [UIColor whiteColor] : [UIColor blackColor]
        };
        for (int i = 1; i <= 12; i++) {
            NSString *num = [NSString stringWithFormat:@"%d", i];
            CGSize ts = [num sizeWithAttributes:attrs];
            double angle = (i * 30.0 - 90.0) * M_PI / 180.0;
            CGFloat x = center.x + (CGFloat)(cos(angle) * numRadius) - ts.width * 0.5;
            CGFloat y = center.y + (CGFloat)(sin(angle) * numRadius) - ts.height * 0.5;
            [num drawAtPoint:CGPointMake(x, y) withAttributes:attrs];
        }
    }];
    if (img) {
        @synchronized(sClockCache) { sClockCache[key] = img; }
    }
    return img;
}

// ============================================================================
// 22F76 60pt Regular Grid & Dock Layout Geometry (393x852 @3x)
// ============================================================================
static BOOL IOS18RegularGrid21 = NO;
static const CGFloat IOS18GridIconSide = 60.0;
static const CGFloat IOS18GridInset = 31.0;

static BOOL IOS18ScreenHas26DockBloat(unsigned long long screenType) {
    return (screenType <= 30) && (((1ULL << screenType) & 0x7e651400ULL) != 0);
}

static CGFloat IOS18Compute26ExtraDockPad(CGFloat iconHeight, CGFloat scale) {
    if (iconHeight < 48.0 || iconHeight > 90.0) return 0.0;
    if (scale < 1.0) scale = 3.0;
    return round(iconHeight * 0.1 * scale) / scale;
}

static struct IOS18IconImageInfo IOS18NormalizeIconImageInfo(struct IOS18IconImageInfo info) {
    if (IOS18FeatOn(IOS18FeatHomeDock | IOS18FeatClassicIconGeom) &&
        info.size.width >= 40.0 && info.size.width <= 90.0 &&
        fabs(info.size.width - info.size.height) < 0.5) {
        if (IOS18FeatOn(IOS18FeatHomeDock) && IOS18RegularGrid21 && fabs(info.size.width - 64.0) < 0.01) {
            info.size = CGSizeMake(IOS18GridIconSide, IOS18GridIconSide);
        }
        if (IOS18FeatOn(IOS18FeatClassicIconGeom)) {
            info.continuousCornerRadius = info.size.width * 0.225;
        }
    }
    return info;
}

static UIEdgeInsets IOS18RegularPortraitInsets(UIEdgeInsets insets) {
    if (IOS18FeatOn(IOS18FeatHomeDock) && IOS18RegularGrid21 &&
        fabs(insets.left * 3.0 - 85.0) < 0.01 &&
        fabs(insets.right * 3.0 - 85.0) < 0.01) {
        insets.left = insets.right = IOS18GridInset;
    }
    return insets;
}

// ============================================================================
// Shared Icon Glass Suppression Group (SpringBoard + Spotlight)
// ============================================================================
%group IconGlassOff

%hook SBIcon
- (BOOL)allowsGlass { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
%end

%hook SBLeafIcon
- (BOOL)supportsIconLayers { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
%end

%hook SBIconImageView
+ (BOOL)allowsImageLayer { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (BOOL)shouldDisplayImageLayer { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (BOOL)prefersFlatImageLayers { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? YES : %orig; }
- (void)setPrefersFlatImageLayers:(BOOL)prefers { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? YES : prefers); }
- (BOOL)isGlassHidden { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? YES : %orig; }
- (void)setGlassHidden:(BOOL)hidden { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? YES : hidden); }
- (void)applyOrRemoveGlassIfNecessary { if (!IOS18FeatOn(IOS18FeatIconPipelineMask)) %orig; }
- (BOOL)shouldBoostGlassWhitePoint { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (BOOL)shouldHaveGlass { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : allows); }
- (void)applyGlass { if (!IOS18FeatOn(IOS18FeatIconPipelineMask)) %orig; }
%end

%end // IconGlassOff

// ============================================================================
// SpringBoardHome Classic Restoration Group (SpringBoard Only)
// ============================================================================
%group SpringBoardHomeClassic

%hook SBHomeScreenController
- (BOOL)_isCoplanarHomeScreenEnabled {
    BOOL original = %orig;
    if (!original || !IOS18FeatOn(IOS18FeatHomeDock) ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return original;
    return NO;
}
%end

%hook UIView
- (void)sbh_applyAppLibraryPodGlass {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    %orig;
}
- (void)sbh_applyAppLibraryPodGlassWithGrouping:(BOOL)grouping {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    %orig(grouping);
}
- (void)sbh_applySearchPillGlassWithUserInterfaceStyle:(long long)style grouping:(BOOL)grouping {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    %orig(style, grouping);
}
- (void)sbh_applyFolderGlass {
    if (IOS18FeatOn(IOS18FeatHomeFolders)) return;
    %orig;
}
- (void)sbh_applyFolderGlassWithGrouping:(BOOL)grouping {
    if (IOS18FeatOn(IOS18FeatHomeFolders)) return;
    %orig(grouping);
}
- (void)sbh_applyFolderGlassWithGrouping:(BOOL)grouping userInterfaceStyle:(long long)style {
    if (IOS18FeatOn(IOS18FeatHomeFolders)) return;
    %orig(grouping, style);
}
- (void)sbh_createGlassGroupInForeground:(BOOL)foreground {
    if (kIOS18RollbackEnabled) {
        static Class sSB = Nil, sSTF = Nil, sClip = Nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            sSB = NSClassFromString(@"SBHSearchBar");
            sSTF = NSClassFromString(@"SBHSearchTextField");
            sClip = NSClassFromString(@"SBFloatyFolderBackgroundClipView");
        });
        if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) &&
            ((sSB && [self isKindOfClass:sSB]) || (sSTF && [self isKindOfClass:sSTF]))) {
            return;
        }
        if (IOS18FeatOn(IOS18FeatHomeFolders) && sClip && [self isKindOfClass:sClip]) {
            return;
        }
    }
    %orig(foreground);
}
%end

%hook SBHLibraryCategoryIconViewController
- (void)viewDidLoad {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || !self.isViewLoaded) return;
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || !self.isViewLoaded) return;
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || !self.isViewLoaded) return;
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
%end

%hook SBHSearchTextField
- (void)_setBackground:(id)background {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && IOS18IsViewGlassObject(background)) {
        %orig(nil);
        return;
    }
    %orig(background);
}
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && obj) {
        IOS18ClearViewGlass((UIView *)obj);
        IOS18EnsureSearchFieldMaterial((UITextField *)obj);
    }
    return obj;
}
- (void)updateVisualStyling {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    UITextField *tf = (UITextField *)self;
    IOS18ClearViewGlass(tf);
    if (tf.backgroundColor != [UIColor clearColor]) tf.backgroundColor = [UIColor clearColor];
    IOS18SetContinuousCornerRadius(tf, 16.0);
    UIView *mt = IOS18EnsureSearchFieldMaterial(tf);
    if (mt) {
        IOS18SetContinuousCornerRadius(mt, 16.0);
        IOS18UpdateSearchFieldBorder(mt, tf.traitCollection);
        if (mt.overrideUserInterfaceStyle != UIUserInterfaceStyleUnspecified) {
            mt.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
        }
        if (tf.subviews.firstObject != mt) [tf sendSubviewToBack:mt];
    }
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    UITextField *tf = (UITextField *)self;
    IOS18ClearViewGlass(tf);
    UIView *mt = IOS18EnsureSearchFieldMaterial(tf);
    if (mt) {
        if (!CGRectEqualToRect(mt.frame, tf.bounds)) mt.frame = tf.bounds;
        IOS18SetContinuousCornerRadius(mt, 16.0);
        if (tf.subviews.firstObject != mt) [tf sendSubviewToBack:mt];
    }
}
%end

%hook SBHDefaultIconListLayoutProvider
- (void)configureRootFolderConfiguration:(id)config forScreenType:(unsigned long long)screenType layoutOptions:(unsigned long long)options {
    if (IOS18FeatOn(IOS18FeatHomeDock) && screenType == 21) {
        IOS18RegularGrid21 = (options & 0x18) == 0;
    }
    %orig(config, screenType, options);
    if (!IOS18FeatOn(IOS18FeatHomeDock) || !config || !IOS18ScreenHas26DockBloat(screenType)) return;
    id<IOS18DockVisualConfig> cfg = (id<IOS18DockVisualConfig>)config;
    if (![cfg respondsToSelector:@selector(dockViewHeight)] ||
        ![cfg respondsToSelector:@selector(setDockViewHeight:)]) return;
    double origH = [cfg dockViewHeight];
    UIEdgeInsets bgIns = [cfg respondsToSelector:@selector(dockBackgroundViewInsets)]
        ? [cfg dockBackgroundViewInsets] : UIEdgeInsetsZero;
    CGFloat iconH = 64.0;
    if ((options & 0x18) != 0) {
        iconH = (screenType == 21 || screenType == 20 || screenType == 24 || screenType == 25) ? 75.0 : 76.0;
    }
    CGFloat scale = [NSThread isMainThread] ? UIScreen.mainScreen.scale : 3.0;
    CGFloat extra = IOS18Compute26ExtraDockPad(iconH, scale);
    double targetH = origH - 2.0 * extra;
    if (screenType == 21 && !(options & 0x18)) {
        targetH = IOS18GridIconSide + 2.0 * (IOS18GridInset - 12.0) + 12.0;
    }
    if (extra > 1.0 && targetH >= iconH + bgIns.bottom + 24.0) {
        [cfg setDockViewHeight:targetH];
    }
}
- (id)makeLayoutForIconLocation:(NSString *)location {
    id layout = %orig(location);
    if (!IOS18FeatOn(IOS18FeatHomeDock) || !layout) return layout;
    BOOL dock = [location isEqualToString:@"SBIconLocationDock"];
    BOOL root = [location isEqualToString:@"SBIconLocationRootFolder"];
    unsigned long long st = [(id)self respondsToSelector:@selector(screenType)]
        ? [(id<IOS18ListLayoutConfig>)self screenType] : 0;
    if (!IOS18ScreenHas26DockBloat(st) || (!dock && !(root && st == 21))) return layout;
    if (![layout respondsToSelector:@selector(layoutConfiguration)]) return layout;
    id<IOS18ListLayoutConfig> cfg = [(id<IOS18ListLayoutConfig>)layout layoutConfiguration];
    if (!cfg || ![cfg respondsToSelector:@selector(portraitLayoutInsets)] ||
        ![cfg respondsToSelector:@selector(setPortraitLayoutInsets:)] ||
        ![cfg respondsToSelector:@selector(iconImageInfo)]) return layout;
    struct IOS18IconImageInfo info = [cfg iconImageInfo];
    CGFloat extra = IOS18Compute26ExtraDockPad(info.size.height, info.scale);
    UIEdgeInsets ins = [cfg portraitLayoutInsets];
    if (st == 21 && IOS18RegularGrid21 && fabs(info.size.width - IOS18GridIconSide) < 0.01) {
        ins.left = ins.right = IOS18GridInset;
        [cfg setPortraitLayoutInsets:ins];
        return layout;
    }
    if (!dock) return layout;
    if (extra > 1.0 && ins.left > extra + 12.0 && ins.right > extra + 12.0) {
        ins.left -= extra;
        ins.right -= extra;
        [cfg setPortraitLayoutInsets:ins];
    }
    return layout;
}
%end

%hook SBHIconGridSizeClassIconImageInfoMap
- (struct IOS18IconImageInfo)iconImageInfoForGridSizeClass:(id)sizeClass {
    return IOS18NormalizeIconImageInfo(%orig(sizeClass));
}
%end

%hook SBIconListGridLayoutConfiguration
- (UIEdgeInsets)portraitLayoutInsets {
    return IOS18RegularPortraitInsets(%orig);
}
- (void)setPortraitLayoutInsets:(UIEdgeInsets)insets {
    %orig(IOS18RegularPortraitInsets(insets));
}
- (struct IOS18IconImageInfo)iconImageInfo {
    return IOS18NormalizeIconImageInfo(%orig);
}
- (void)setIconImageInfo:(struct IOS18IconImageInfo)info {
    %orig(IOS18NormalizeIconImageInfo(info));
}
%end

%hook SBDockView
- (void)_applyGlass {
    if (IOS18FeatOn(IOS18FeatHomeDock)) return;
    %orig;
}
- (void)_updateCornerRadii {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeDock)) return;
    UIView *bg = [self backgroundView];
    if (bg) IOS18ApplyClassicFrostedContainer(bg, NO);
}
- (void)_updateBackgroundUserInterfaceStyle {
    if (IOS18FeatOn(IOS18FeatHomeDock)) {
        UIView *bg = [self backgroundView];
        if (bg) {
            UIUserInterfaceStyle style = kIOS18AdaptiveBlur ? UIUserInterfaceStyleUnspecified : UIUserInterfaceStyleLight;
            if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
            IOS18ApplyClassicFrostedContainer(bg, NO);
        }
        return;
    }
    %orig;
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeDock)) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        UIUserInterfaceStyle style = kIOS18AdaptiveBlur ? UIUserInterfaceStyleUnspecified : UIUserInterfaceStyleLight;
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
        IOS18ApplyClassicFrostedContainer(bg, NO);
    }
}
%end

%hook SBHSearchPillView
- (void)setBackgroundView:(UIView *)bg {
    %orig(bg);
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    IOS18ClearViewGlass(self);
    if (bg) {
        bg.userInteractionEnabled = NO;
        if (bg.superview != self) {
            bg.hidden = NO;
            bg.alpha = 1.0;
            [self insertSubview:bg atIndex:0];
        } else if (self.subviews.firstObject != bg) {
            [self sendSubviewToBack:bg];
        }
        if ([self respondsToSelector:@selector(_updateBackgroundViewUserInterfaceStyle)]) {
            [self _updateBackgroundViewUserInterfaceStyle];
        }
    }
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    IOS18ClearViewGlass(self);
    UIView *bg = [self backgroundView];
    if (bg) {
        if (bg.superview != self) {
            bg.userInteractionEnabled = NO;
            bg.hidden = NO;
            bg.alpha = 1.0;
            [self insertSubview:bg atIndex:0];
        } else if (self.subviews.firstObject != bg) {
            [self sendSubviewToBack:bg];
        }
        if (!CGRectEqualToRect(bg.frame, self.bounds)) bg.frame = self.bounds;
        CGFloat radius = ([self respondsToSelector:@selector(appliesSearchAffordanceCornerRadius)] &&
                          [self appliesSearchAffordanceCornerRadius])
            ? [self searchAffordanceCornerRadius]
            : (self.bounds.size.height > 0.0 ? self.bounds.size.height * 0.5 : 15.0);
        IOS18SetContinuousCornerRadius(bg, radius);
    }
}
- (void)didMoveToWindow {
    %orig;
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && [self respondsToSelector:@selector(_updateBackgroundViewUserInterfaceStyle)]) {
        [self _updateBackgroundViewUserInterfaceStyle];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && [self respondsToSelector:@selector(_updateBackgroundViewUserInterfaceStyle)]) {
        [self _updateBackgroundViewUserInterfaceStyle];
    }
}
%end

%hook SBFolderScrollAccessoryView
- (void)setBackgroundView:(UIView *)bg {
    %orig(bg);
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || !bg) return;
    id pc = [self respondsToSelector:@selector(pageControl)] ? [self pageControl] : nil;
    if (pc && [pc respondsToSelector:@selector(_setPlatterBackgroundView:)]) {
        [(UIPageControl *)pc _setPlatterBackgroundView:bg];
    }
}
- (void)_updateGlassBackground {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    %orig;
}
- (void)_updateGlassBackgroundAllowingGrouping:(BOOL)allowing {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    %orig(allowing);
}
%end

%hook SBHomeScreenMaterialView
- (id)_initWithFrame:(CGRect)frame
      backgroundView:(id)bgView
            material:(long long)material
          wantsGlass:(BOOL)wantsGlass
     foregroundImage:(id)fgImage
   wantsRimHighlight:(BOOL)wantsRimHighlight {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        if (!bgView) bgView = IOS18NewComponentBackgroundView(0, nil);
        return %orig(frame, bgView, material, NO, fgImage, NO);
    }
    return %orig;
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(self);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)didMoveToWindow {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(self);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(self);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
%end

%hook SBHomeScreenButton
- (id)_initWithFrame:(CGRect)frame
      backgroundView:(id)bgView
            material:(long long)material
          wantsGlass:(BOOL)wantsGlass
   wantsRimHighlight:(BOOL)wantsRimHighlight {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        if (!bgView) bgView = IOS18NewComponentBackgroundView(0, nil);
        return %orig(frame, bgView, material, NO, NO);
    }
    return %orig;
}
- (BOOL)wantsGlass { return IOS18FeatOn(IOS18FeatHomeSearchLibrary) ? NO : %orig; }
- (BOOL)wantsRimHighlight { return IOS18FeatOn(IOS18FeatHomeSearchLibrary) ? NO : %orig; }
%end

%hook SBTitledHomeScreenButton
- (id)initWithFrame:(CGRect)frame material:(long long)material type:(long long)type content:(id)content {
    id obj = %orig(frame, material, type, content);
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && obj) {
        UIButton *btn = (UIButton *)obj;
        btn.configuration = IOS18PlainButtonConfigFrom(btn.configuration);
        [btn setImage:nil forState:UIControlStateNormal];
    }
    return obj;
}
- (id)initWithFrame:(CGRect)frame backgroundView:(id)bgView type:(long long)type content:(id)content {
    id obj = %orig(frame, bgView, type, content);
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && obj) {
        UIButton *btn = (UIButton *)obj;
        btn.configuration = IOS18PlainButtonConfigFrom(btn.configuration);
        [btn setImage:nil forState:UIControlStateNormal];
    }
    return obj;
}
- (void)setConfiguration:(UIButtonConfiguration *)config {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && config) {
        %orig(IOS18PlainButtonConfigFrom(config));
        return;
    }
    %orig(config);
}
- (void)setImage:(UIImage *)image forState:(UIControlState)state {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        %orig(nil, state);
        return;
    }
    %orig(image, state);
}
- (void)setLegibilitySettings:(id)settings {
    %orig(settings);
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary)) return;
    [(UIButton *)self setImage:nil forState:UIControlStateNormal];
    UIView *mv = [(SBHomeScreenButton *)self materialView];
    if (mv) {
        if ([mv respondsToSelector:@selector(setLegibilitySettings:)]) {
            [(SBHomeScreenMaterialView *)mv setLegibilitySettings:settings];
        }
        if (settings && [settings respondsToSelector:@selector(style)] &&
            [mv respondsToSelector:@selector(setLegibilityStyle:)]) {
            long long style = [(id<IOS18LegibilityStyle>)settings style];
            [(SBHomeScreenMaterialView *)mv setLegibilityStyle:style];
        }
    }
}
%end

%hook SBHEditButton
- (id)_contextMenuInteraction:(id)interaction styleForMenuWithConfiguration:(id)config {
    id style = %orig(interaction, config);
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && style && [style respondsToSelector:@selector(setPreferredMenuMaterial:)]) {
        [(_UIContextMenuStyle *)style setPreferredMenuMaterial:nil];
    }
    return style;
}
%end

%hook _UIContextMenuPlatformMetrics
- (BOOL)prefersGlassAppearance { return IOS18FeatOn(IOS18FeatHomeSearchLibrary) ? NO : %orig; }
- (id)menuBackgroundEffect {
    id eff = %orig;
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && (!eff || IOS18ClassifyGlassEffect(eff) != 0)) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
    }
    return eff;
}
%end

%hook _UIContextMenuListView
- (void)_updateGlassBackgroundIfNeeded {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        IOS18ClearViewGlass((UIView *)self);
        return;
    }
    %orig;
}
- (void)setPreferredMenuMaterial:(id)material {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        %orig(nil);
        return;
    }
    %orig(material);
}
%end

%hook SBFloatyFolderBackgroundClipView
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (IOS18FeatOn(IOS18FeatHomeFolders) && obj) IOS18ClearViewGlass((UIView *)obj);
    return obj;
}
%end

%hook SBFolderBackgroundView
- (BOOL)usesGlass { return IOS18FeatOn(IOS18FeatHomeFolders) ? NO : %orig; }
- (void)setUsesGlass:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NO : uses); }
- (void)updateGlass {
    if (IOS18FeatOn(IOS18FeatHomeFolders)) {
        IOS18ClearViewGlass((UIView *)self);
        return;
    }
    %orig;
}
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (IOS18FeatOn(IOS18FeatHomeFolders) && obj) {
        IOS18ClearViewGlass((UIView *)obj);
        IOS18EnsureFolderBackgroundMaterial((UIView *)obj);
    }
    return obj;
}
- (void)_setContinuousCornerRadius:(CGFloat)radius {
    %orig(radius);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) IOS18SetContinuousCornerRadius(mt, radius);
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (v.layer.borderWidth != 0.0) v.layer.borderWidth = 0.0;
    if (v.layer.borderColor != NULL) v.layer.borderColor = NULL;
    UIView *mt = IOS18EnsureFolderBackgroundMaterial(v);
    if (mt) {
        if (!CGRectEqualToRect(mt.frame, v.bounds)) mt.frame = v.bounds;
        CGFloat r = [v respondsToSelector:@selector(_continuousCornerRadius)] ? [v _continuousCornerRadius] : v.layer.cornerRadius;
        if (r > 0.0) IOS18SetContinuousCornerRadius(mt, r);
        if (v.subviews.firstObject != mt) [v sendSubviewToBack:mt];
    }
}
- (void)didMoveToWindow {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView((UIView *)self);
        if (mt.overrideUserInterfaceStyle != style) mt.overrideUserInterfaceStyle = style;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView((UIView *)self);
        if (mt.overrideUserInterfaceStyle != style) mt.overrideUserInterfaceStyle = style;
    }
}
%end

%hook SBFolderTitleTextField
- (void)setTextAlignment:(NSTextAlignment)alignment {
    %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NSTextAlignmentCenter : alignment);
}
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatHomeFolders)) {
        UITextField *tf = (UITextField *)self;
        if (tf.textAlignment != NSTextAlignmentCenter) tf.textAlignment = NSTextAlignmentCenter;
    }
}
%end

%hook SBFolderIconImageView
- (BOOL)shouldHaveGlass { return IOS18FeatOn(IOS18FeatHomeFolders) ? NO : %orig; }
- (void)applyGlass { if (!IOS18FeatOn(IOS18FeatHomeFolders)) %orig; }
- (void)setAllowsGlassGroupingOnMiniGridViews:(BOOL)allows {
    %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NO : allows);
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = IOS18EnsureFolderIconBg(v);
    if (!bg) return;
    if (!CGRectEqualToRect(bg.frame, v.bounds)) bg.frame = v.bounds;
    BOOL anim = [v respondsToSelector:@selector(isAnimating)] && [(SBFolderIconImageView *)v isAnimating];
    if (!anim) {
        CGFloat r = (v.bounds.size.width > 10.0) ? (v.bounds.size.width * 0.225) : 14.0;
        if ([v respondsToSelector:@selector(iconImageInfo)]) {
            struct IOS18IconImageInfo info = [(SBFolderIconImageView *)v iconImageInfo];
            if (info.continuousCornerRadius > 0.0) r = info.continuousCornerRadius;
        }
        IOS18SetContinuousCornerRadius(bg, r);
    }
    if (v.subviews.firstObject != bg) [v sendSubviewToBack:bg];
}
- (void)didMoveToSuperview {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(v);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)didMoveToWindow {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(v);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(v);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)updateBackgroundAppearance {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) {
        UIUserInterfaceStyle style = IOS18MaterialUserInterfaceStyleForView(v);
        if (bg.overrideUserInterfaceStyle != style) bg.overrideUserInterfaceStyle = style;
    }
}
- (void)prepareForReuse {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg && bg.alpha != 1.0) bg.alpha = 1.0;
}
- (void)prepareToCrossfadeWithFloatyFolderView:(id)fv allowFolderInteraction:(BOOL)allow {
    %orig(fv, allow);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = IOS18EnsureFolderIconBg(v);
    if (bg) {
        bg.alpha = 1.0;
        if (v.subviews.firstObject != bg) [v sendSubviewToBack:bg];
    }
}
- (void)setFloatyFolderCrossfadeFraction:(CGFloat)fraction {
    %orig(fraction);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) bg.alpha = 1.0 - fraction;
}
- (void)setPageGridCornerRadius:(CGFloat)radius {
    %orig(radius);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) IOS18SetContinuousCornerRadius(bg, radius);
}
- (void)cleanupAfterFloatyFolderCrossfade {
    %orig;
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *v = (UIView *)self;
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) {
        bg.alpha = 1.0;
        CGFloat r = (v.bounds.size.width > 10.0) ? (v.bounds.size.width * 0.225) : 14.0;
        if ([v respondsToSelector:@selector(iconImageInfo)]) {
            struct IOS18IconImageInfo info = [(SBFolderIconImageView *)v iconImageInfo];
            if (info.continuousCornerRadius > 0.0) r = info.continuousCornerRadius;
        }
        IOS18SetContinuousCornerRadius(bg, r);
        if (v.subviews.firstObject != bg) [v sendSubviewToBack:bg];
    }
}
- (void)setBackgroundAndIconGridImageAlpha:(CGFloat)alpha {
    %orig(alpha);
    if (!IOS18FeatOn(IOS18FeatHomeFolders)) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) bg.alpha = alpha;
}
%end

%hook SBHVisualStylingView
- (void)_updateVisualStyling {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        static Class sPodBgCls = Nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ sPodBgCls = NSClassFromString(@"SBHLibraryCategoryPodBackgroundView"); });
        if (sPodBgCls && object_getClass(self) == sPodBgCls) {
            UIView *v = (UIView *)self;
            if (v.backgroundColor != UIColor.clearColor) v.backgroundColor = UIColor.clearColor;
            if (v.opaque) v.opaque = NO;
            return;
        }
    }
    %orig;
}
%end

%hook SBHLibraryPodCrossfadeView
- (id)initWithBackgroundView:(UIView *)bgView podIconView:(UIView *)podIconView {
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary) && bgView) {
        bgView.backgroundColor = [UIColor clearColor];
        if (!kIOS18AdaptiveBlur) bgView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    }
    return %orig(bgView, podIconView);
}
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatHomeSearchLibrary)) {
        UIView *v = (UIView *)self;
        if (v.backgroundColor != [UIColor clearColor]) v.backgroundColor = [UIColor clearColor];
    }
}
%end

%hook SBHLibraryCategoryPodBackgroundView
+ (id)visualStyleSetNameForUserInterfaceStyle:(long long)style {
    return %orig(IOS18FeatOn(IOS18FeatHomeSearchLibrary) && !kIOS18AdaptiveBlur ? 1 : style);
}
%end

%hook SBFolderView
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatHomeFolders) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NO : uses); }
%end

%hook SBFolderController
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatHomeFolders) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NO : uses); }
%end

%hook SBFolderControllerConfiguration
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatHomeFolders) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatHomeFolders) ? NO : uses); }
%end

%hook SBIconImageView
- (void)setIconImageInfo:(struct IOS18IconImageInfo)info {
    %orig(IOS18NormalizeIconImageInfo(info));
}
%end

// Hook ONLY the live Clock icon subclass (zero overhead on other 80+ Home Screen icons)
%hook SBHClockApplicationIconImageView
+ (id)hoursMinutesHandColorWithImageAppearance:(id)appearance {
    if (IOS18FeatOn(IOS18FeatHomeWidgetsClock)) {
        return IOS18WantsDark(appearance) ? [UIColor whiteColor] : [UIColor blackColor];
    }
    return %orig(appearance);
}
- (id)contentsImage {
    UIImage *orig = %orig;
    if (!IOS18FeatOn(IOS18FeatHomeWidgetsClock)) return orig;
    CGSize sz = (orig && orig.size.width >= 16.0) ? orig.size : ((UIView *)self).bounds.size;
    CGFloat sc = (orig && orig.scale >= 1.0) ? orig.scale : 3.0;
    id app = [(id<IOS18IconTraits>)self respondsToSelector:@selector(effectiveIconImageAppearance)]
        ? [(id<IOS18IconTraits>)self effectiveIconImageAppearance] : nil;
    return IOS18ClassicClockFaceImage(sz, sc, IOS18WantsDark(app)) ?: orig;
}
- (void)setDisplayedImage:(UIImage *)image {
    if (IOS18FeatOn(IOS18FeatHomeWidgetsClock) && image) {
        id app = [(id<IOS18IconTraits>)self respondsToSelector:@selector(effectiveIconImageAppearance)]
            ? [(id<IOS18IconTraits>)self effectiveIconImageAppearance] : nil;
        UIImage *face = IOS18ClassicClockFaceImage(image.size, image.scale, IOS18WantsDark(app));
        if (face) { %orig(face); return; }
    }
    %orig(image);
}
- (void)updateImageContentsWithImage:(UIImage *)image imageAppearance:(id)appearance animated:(BOOL)animated shouldClearDisplayedLayer:(BOOL)layer {
    if (IOS18FeatOn(IOS18FeatHomeWidgetsClock) && image) {
        UIImage *face = IOS18ClassicClockFaceImage(image.size, image.scale, IOS18WantsDark(appearance));
        if (face) { %orig(face, appearance, animated, YES); return; }
    }
    %orig(image, appearance, animated, layer);
}
%end

%hook SBHIconImageAppearance
- (BOOL)hasGlass { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
%end

%hook SBHIconImageStyleConfiguration
- (BOOL)hasGlass { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
%end

%hook SBIconListView
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : uses); }
%end

%hook SBHomeScreenView
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : uses); }
%end

%hook SBHomeScreenViewController
- (BOOL)usesGlassGroup { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : uses); }
%end

%hook SBHMultiplexingWrapperGlassBackgroundView
- (BOOL)hasVisibleGlass { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setHasVisibleGlass:(BOOL)has { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : has); }
- (void)updateGlassVisibility:(BOOL)visible { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : visible); }
- (void)_updateGlassAppearance {
    if (IOS18FeatOn(IOS18FeatHomeWidgetsClock)) {
        UIView *v = (UIView *)self;
        if (!v.hidden) v.hidden = YES;
        if (v.alpha != 0.0) v.alpha = 0.0;
        return;
    }
    %orig;
}
%end

%hook SBIconView
- (BOOL)isIconImageGlassHidden { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? YES : %orig; }
- (BOOL)iconImageAllowsGlassGrouping { return IOS18FeatOn(IOS18FeatIconPipelineMask) ? NO : %orig; }
- (void)_applyGlassGroupingEnabledState { if (!IOS18FeatOn(IOS18FeatIconPipelineMask)) %orig; }
%end

%hook SBHWidgetContainerViewController
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : allows); }
%end

%hook SBHWidgetStackViewController
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : allows); }
%end

%hook SBHAddWidgetSheetConfiguration
- (BOOL)wantsGlassGroupAppliedToGalleryContents { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setWantsGlassGroupAppliedToGalleryContents:(BOOL)wants { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : wants); }
%end

%hook SBHWidgetStyleManager
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : allows); }
%end

%hook SBHPageManagementCellViewController
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : allows); }
%end

%hook SBHMultiplexingWrapperViewController
- (BOOL)allowsGlassGrouping { return IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(IOS18FeatOn(IOS18FeatHomeWidgetsClock) ? NO : allows); }
%end

// App Launch & Close Classic iOS 18.5 Zoom Animation (Disable iOS 26 Genie)
%hook SBFluidSwitcherAnimationSettings
- (double)wallpaperScaleInApplication {
    double current = %orig;
    if (!IOS18FeatOn(IOS18FeatClassicAppZoom) || current != 1.0 ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        UIAccessibilityIsReduceMotionEnabled()) return current;
    return 1.2;
}
%end

%hook SBFullScreenToHomeIconZoomSwitcherModifier
- (void)didMoveToParentModifier:(id)parent {
    if (parent && IOS18FeatOn(IOS18FeatClassicAppZoom) && [(id)self respondsToSelector:@selector(setGenieDisabled:)]) {
        [(id<IOS18ClassicZoomOptions>)self setGenieDisabled:YES];
    }
    %orig;
}
- (void)setGenieDisabled:(BOOL)disabled { %orig(IOS18FeatOn(IOS18FeatClassicAppZoom) ? YES : disabled); }
- (BOOL)supportsGlassHighlight { return IOS18FeatOn(IOS18FeatClassicAppZoom) ? NO : %orig; }
- (void)setSupportsGlassHighlight:(BOOL)highlight { %orig(IOS18FeatOn(IOS18FeatClassicAppZoom) ? NO : highlight); }
%end

%hook SBDockToStageZoomWindowingModifier
- (id)genieAttributesForAppLayout:(id)layout { return IOS18FeatOn(IOS18FeatClassicAppZoom) ? nil : %orig(layout); }
- (BOOL)wantsSpaceAccessoryViewGenieForAppLayout:(id)layout { return IOS18FeatOn(IOS18FeatClassicAppZoom) ? NO : %orig(layout); }
%end

%hook SBHomePeekToFullScreenTransitionModifier
- (BOOL)wantsSpaceAccessoryViewGenieForAppLayout:(id)layout { return IOS18FeatOn(IOS18FeatClassicAppZoom) ? NO : %orig(layout); }
%end

%end // SpringBoardHomeClassic

void IOS18InitIconGlassOff(void) {
    %init(IconGlassOff);
}

void IOS18InitSpringBoardHome(void) {
    %init(SpringBoardHomeClassic);
}

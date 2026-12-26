//
// Tweak.x — antiglass (v0.10.59-alpha.2 Clean-Room)
// Target: iOS 26.6.2 (arm64e, roothide + ElleKit) on local vphone research VM
// Scope :
//   1. In-App iOS 18 UI Restoration (CFBundle + NSBundle UIDesignRequiresCompatibility = YES)
//   2. Main Screen (SpringBoardHome) iOS 18.5 Classic Material & Chrome Restoration:
//      - Dock (SBDockView), Search Pill & Home Buttons (SBHomeScreenMaterialView / SBHomeScreenButton)
//      - Folders (SBFolderBackgroundView / SBFolderIconImageView / SBFolderView / SBFolderController)
//      - App Icons & Widgets (SBIcon / SBIconImageView / SBHIconImageAppearance / SBHWidget*)
//   3. Lock Screen & PosterBoard (CoverSheet + PosterKit) iOS 18.5 Restoration:
//      - Clock glass disable & adaptive height clamp (CSProminentTimeView / CSProminentDisplayViewController)
//      - Bottom quick action buttons (CSProminentButtonControl / CSProminentButtonsView)
//      - CoverSheet glass disable & Poster Editor glass palette suppression
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <dlfcn.h>
#import <math.h>
#import <string.h>
#import <substrate.h>
#import <notify.h>
#import <sys/stat.h>
#import <unistd.h>
#import "ClassicSymbols.h"
#import "ClassicApps.h"

static BOOL kIOS18RollbackEnabled = YES;
static BOOL kIsSystemShellProcess = NO;
static BOOL kIsPosterProcess = NO;
static BOOL kIsSpotlightProcess = NO;
static BOOL kSkipCompatDesign = NO;
static os_log_t kIOS18Log = nil;

static void IOS18AppendLog(NSString *line) {
    if (!line.length) return;
    NSString *tmpFile = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ios18spec-loaded.txt"];
    FILE *fp = fopen(tmpFile.UTF8String, "a");
    if (fp) {
        fprintf(fp, "%s\n", line.UTF8String);
        fclose(fp);
    }
}

static NSString *IOS18DescribeViewTree(UIView *v, int depth) {
    if (!v || depth > 2) return @"";
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@%@ (%.0fx%.0f r=%.1f)",
                          [@"" stringByPaddingToLength:(NSUInteger)(depth * 2) withString:@" " startingAtIndex:0],
                          NSStringFromClass([v class]),
                          v.bounds.size.width, v.bounds.size.height, v.layer.cornerRadius];
    for (UIView *sub in v.subviews) {
        [s appendFormat:@"\n%@", IOS18DescribeViewTree(sub, depth + 1)];
    }
    return s;
}


static BOOL adaptiveBlur, traceMetrics, filterPalette, libraryExperiment, clockExperiment, geometryExperiment;
static BOOL IOS18Flag(NSString *key) {
    return [[NSFileManager defaultManager] fileExistsAtPath:
        [@"/private/var/tmp/ios18spec." stringByAppendingString:key]];
}

// Install only for observed zero-argument double getters.
static void IOS18Measure(Class owner, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    Method m = owner ? class_getInstanceMethod(owner, sel) : NULL;
    char type[64] = {0};
    if (m) method_getReturnType(m, type, sizeof(type));
    if (!m || method_getNumberOfArguments(m) != 2 || strcmp(type, @encode(double))) {
        IOS18AppendLog([NSString stringWithFormat:@"skip %@ %s", name, type]);
        return;
    }
    __block IMP original = NULL;
    __block NSUInteger remaining = 8;
    IMP replacement = imp_implementationWithBlock(^double(id obj) {
        double value = ((double (*)(id, SEL))original)(obj, sel);
        if (traceMetrics && [NSThread isMainThread] && remaining) {
            remaining--;
            IOS18AppendLog([NSString stringWithFormat:@"metric %@ %@ %.6f",
                NSStringFromClass([obj class]), name, value]);
        }
        return value;
    });
    MSHookMessageEx(owner, sel, replacement, &original);
}


// Read the layer only after MaterialKit has completed its own configuration.
static IMP originalConfigure;
static void IOS18Configured(CALayer *layer, SEL cmd, id interpolator) {
    ((void (*)(id, SEL, id))originalConfigure)(layer, cmd, interpolator);
    static NSUInteger count;
    static BOOL sampling;
    if (![NSThread isMainThread] || sampling || count >= 160) return;
    sampling = YES;
    count++;
    @try {
        NSMutableArray *owners = [NSMutableArray array];
        for (CALayer *l = layer; l && owners.count < 8; l = l.superlayer) {
            [owners addObject:NSStringFromClass(object_getClass(l.delegate) ?: object_getClass(l))];
        }
        id recipe = [layer valueForKey:@"recipeName"];
        IOS18AppendLog([NSString stringWithFormat:@"material %@ %@ %@ opaque=%d opacity=%.3f",
            [owners componentsJoinedByString:@"/"], NSStringFromCGRect(layer.bounds),
            [recipe isKindOfClass:NSString.class] ? recipe : @"?", layer.opaque, layer.opacity]);
    } @catch (__unused NSException *exception) {
        IOS18AppendLog(@"material sample unavailable");
    } @finally { sampling = NO; }
}

static void IOS18ObserveMaterial(void) {
    Class cls = NSClassFromString(@"MTMaterialLayer");
    if (!cls) return;
    SEL sel = NSSelectorFromString(@"_configureIfNecessaryWithSettingsInterpolator:");
    Method m = class_getInstanceMethod(cls, sel);
    Method getter = class_getInstanceMethod(cls, NSSelectorFromString(@"recipeName"));
    if (!m || !getter || method_getNumberOfArguments(m) != 3 ||
        method_getNumberOfArguments(getter) != 2) return;
    char ret[32], arg[64], result[64];
    method_getReturnType(m, ret, sizeof(ret));
    method_getArgumentType(m, 2, arg, sizeof(arg));
    method_getReturnType(getter, result, sizeof(result));
    if (ret[0] == 'v' && arg[0] == '@' && result[0] == '@')
        MSHookMessageEx(cls, sel, (IMP)IOS18Configured, &originalConfigure);
}

static void IOS18StartMetrics(void) {
    if (!geometryExperiment || traceMetrics) IOS18ObserveMaterial();
    Class layout = objc_getMetaClass("CSProminentLayoutController");
    for (NSString *key in @[@"_timeElementFontSize", @"_timeElementBoundingTopY",
          @"timeElementBoundingHeight", @"_timeAscenderTopYAdjustment",
          @"_subtitleElementFontSize", @"_subtitleElementBoundingTopY",
          @"subtitleElementBoundingHeight", @"complicationElementBoundingTopY",
          @"complicationElementBoundingHeight"]) IOS18Measure(layout, key);
    if (kIsSystemShellProcess) {
        Class dock = NSClassFromString(@"SBHRootFolderVisualConfiguration");
        IOS18Measure(dock, @"dockViewHeight");
        IOS18Measure(dock, @"dockBackgroundViewCornerRadius");
    }
}

static const NSInteger kIOS18ClassicBlurTag = 0x181818;

@interface MTMaterialView : UIView
+ (instancetype)materialViewWithRecipe:(long long)recipe;
+ (instancetype)materialViewWithRecipeNamesByTraitCollection:(NSDictionary *)recipes
                                                    inBundle:(NSBundle *)bundle
                                                     options:(NSUInteger)options
                                            initialWeighting:(double)weighting
                                             scaleAdjustment:(id)scaleAdjustment
                               compatibleWithTraitCollection:(UITraitCollection *)traitCollection;
@property (nonatomic, assign) double weighting;
@property (nonatomic, copy) NSString *groupName;
@property (nonatomic, copy) NSString *groupNameBase;
@property (nonatomic, assign) BOOL useBuiltInAlphaTransformerAndBackdropScaleAdjustmentIfNecessary;
- (void)setBlurEnabled:(BOOL)enabled;
@end

@interface UIView (IOS18PrivateMaterial)
- (void)_setBackground:(id)background;
- (id)_background;
- (void)_setContinuousCornerRadius:(CGFloat)radius;
- (CGFloat)_continuousCornerRadius;
@end

@interface UITraitCollection (IOS18SBHMaterial)
+ (UIUserInterfaceStyle)sbh_materialUserInterfaceStyleFromTraitCollection:(UITraitCollection *)traitCollection;
@end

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

struct IOS18IconImageInfo {
    CGSize size;
    double scale;
    double continuousCornerRadius;
};

@protocol IOS18LegibilityStyle <NSObject>
- (long long)style;
@end

@interface SBFolderIconImageView : UIView
- (struct IOS18IconImageInfo)iconImageInfo;
- (BOOL)isAnimating;
@end

@interface _UIContextMenuStyle : NSObject
- (void)setPreferredMenuMaterial:(id)material;
@end

static BOOL IOS18IsViewGlassObject(id obj) {
    if (!obj) return NO;
    Class cls = NSClassFromString(@"_UIViewGlass");
    if (cls && [obj isKindOfClass:cls]) return YES;
    NSString *name = NSStringFromClass([obj class]);
    return [name containsString:@"ViewGlass"] || [name containsString:@"GlassGroup"];
}

static UIUserInterfaceStyle IOS18MaterialUserInterfaceStyleForView(UIView *view) {
    UITraitCollection *traits = view.traitCollection;
    if (traits && [UITraitCollection respondsToSelector:@selector(sbh_materialUserInterfaceStyleFromTraitCollection:)]) {
        return [UITraitCollection sbh_materialUserInterfaceStyleFromTraitCollection:traits];
    }
    return traits ? traits.userInterfaceStyle : UIUserInterfaceStyleUnspecified;
}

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
    Class mtCls = NSClassFromString(@"MTMaterialView");
    if (!mtCls) return nil;
    UIView *mt = nil;
    NSBundle *bundle = IOS18SpringBoardHomeBundle();
    SEL factory = @selector(materialViewWithRecipeNamesByTraitCollection:inBundle:options:initialWeighting:scaleAdjustment:compatibleWithTraitCollection:);
    if (bundle && [mtCls respondsToSelector:factory]) {
        NSDictionary *recipes = @{
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified]: @"folderLight",
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]: @"folderLight",
            [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]: @"folderDark",
        };
        UITraitCollection *compat = traits ?: [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified];
        mt = [mtCls materialViewWithRecipeNamesByTraitCollection:recipes
                                                        inBundle:bundle
                                                         options:0
                                                initialWeighting:1.0
                                                 scaleAdjustment:nil
                                   compatibleWithTraitCollection:compat];
    }
    if (!mt && [mtCls respondsToSelector:@selector(materialViewWithRecipe:)]) {
        mt = [mtCls materialViewWithRecipe:19];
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
    Class iconCls = NSClassFromString(@"SBIconView");
    UITraitCollection *compat = traits ?: [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleUnspecified];
    if (iconCls && [iconCls respondsToSelector:@selector(componentBackgroundViewOfType:compatibleWithTraitCollection:initialWeighting:)]) {
        UIView *v = [iconCls componentBackgroundViewOfType:type compatibleWithTraitCollection:compat initialWeighting:1.0];
        if (v) {
            v.userInteractionEnabled = NO;
            return v;
        }
    }
    return IOS18NewFolderMaterialView(compat, nil);
}

static BOOL IOS18IsAppLibraryMiniFolderIconImageView(UIView *view) {
    if (!view) return NO;
    Class indicatorCls = NSClassFromString(@"SBHLibraryAdditionalItemsIndicatorIconImageView");
    if (indicatorCls && [view isKindOfClass:indicatorCls]) return YES;
    Class podIconCls = NSClassFromString(@"SBHLibraryCategoryPodIconView");
    if (!podIconCls) return NO;
    for (UIView *cur = view.superview; cur != nil; cur = cur.superview) {
        if ([cur isKindOfClass:podIconCls]) return YES;
    }
    return NO;
}

static void IOS18SetContinuousCornerRadius(UIView *v, CGFloat radius) {
    if (!v) return;
    if ([v respondsToSelector:@selector(_setContinuousCornerRadius:)]) {
        [v _setContinuousCornerRadius:radius];
    } else {
        v.layer.cornerRadius = radius;
        v.layer.cornerCurve = kCACornerCurveContinuous;
        v.clipsToBounds = YES;
    }
}

static void IOS18ClearViewGlass(UIView *v) {
    if (!v || ![v respondsToSelector:@selector(_setBackground:)]) return;
    if (![v respondsToSelector:@selector(_background)] || IOS18IsViewGlassObject([v _background])) {
        [v _setBackground:nil];
    }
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
    for (UIView *sub in [host.subviews copy]) {
        if (sub.tag == kIOS18ClassicBlurTag) {
            [sub removeFromSuperview];
        }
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
    mt.layer.borderWidth = 0.3;
    mt.layer.borderColor = [UIColor colorWithWhite:(dark ? 1.0 : 1.0) alpha:(dark ? 0.12 : 0.25)].CGColor;
}

static UIView *IOS18EnsureSearchFieldMaterial(UITextField *tf) {
    if (!tf) return nil;
    UIView *mt = objc_getAssociatedObject(tf, &kIOS18SearchTextFieldBgKey);
    if (!mt) {
        Class mtCls = NSClassFromString(@"MTMaterialView");
        if (mtCls && [mtCls respondsToSelector:@selector(materialViewWithRecipe:)]) {
            mt = [mtCls materialViewWithRecipe:19];
        }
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
    if (src) {
        plain.contentInsets = src.contentInsets;
    }
    plain.image = nil;
    plain.title = nil;
    plain.attributedTitle = nil;
    plain.background.backgroundColor = [UIColor clearColor];
    plain.background.visualEffect = nil;
    return plain;
}

static void IOS18FrostedBackdropInRect(UIView *hostView, CGRect frame, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style) {
    if (!hostView) return;
    if (hostView.bounds.size.width < 1.0 || hostView.bounds.size.height < 1.0) return;

    UIView *classicBlur = nil;
    for (UIView *child in hostView.subviews) {
        if (child.tag == kIOS18ClassicBlurTag) { classicBlur = child; break; }
    }
    if (!classicBlur) {
        Class mtCls = NSClassFromString(@"MTMaterialView");
        if (!adaptiveBlur && mtCls && [mtCls respondsToSelector:@selector(materialViewWithRecipe:)]) {
            // Legacy candidate. Recipe identity is build-dependent.
            MTMaterialView *mt = [mtCls materialViewWithRecipe:19];
            if ([mt respondsToSelector:@selector(setBlurEnabled:)]) {
                [mt setBlurEnabled:YES];
            }
            if ([mt respondsToSelector:@selector(setWeighting:)]) {
                mt.weighting = 1.0;
            }
            // Keep Dock/Folder/Pill/Pod frosted blur translucent rather than dark-charcoal opaque
            mt.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            classicBlur = mt;
        }
        if (!classicBlur) {
            UIBlurEffect *blur = [UIBlurEffect effectWithStyle:style];
            UIVisualEffectView *vev = [[UIVisualEffectView alloc] initWithEffect:blur];
            if (!adaptiveBlur) vev.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:whiteAlpha];
            classicBlur = vev;
        }
        classicBlur.tag = kIOS18ClassicBlurTag;
        classicBlur.userInteractionEnabled = NO;
        classicBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [hostView insertSubview:classicBlur atIndex:0];
    }
    classicBlur.frame = frame;
    classicBlur.layer.cornerRadius = cornerRadius;
    classicBlur.layer.cornerCurve = kCACornerCurveContinuous;
    classicBlur.clipsToBounds = YES;
    classicBlur.hidden = NO;
    classicBlur.alpha = 1.0;
    if (hostView.subviews.firstObject != classicBlur) [hostView sendSubviewToBack:classicBlur];
    if (traceMetrics && hostView.window && [NSThread isMainThread]) {
        static char lastSample;
        static NSUInteger samples;
        if (samples >= 180) return;
        NSString *sample = [NSString stringWithFormat:@"blur %@ %@ %@ style=%ld radius=%.3f reduce=%d",
            NSStringFromClass(hostView.class), NSStringFromClass(classicBlur.class),
            NSStringFromCGRect([hostView convertRect:hostView.bounds toView:hostView.window]),
            (long)classicBlur.traitCollection.userInterfaceStyle, cornerRadius,
            UIAccessibilityIsReduceTransparencyEnabled()];
        if (![sample isEqual:objc_getAssociatedObject(classicBlur, &lastSample)]) {
            samples++;
            objc_setAssociatedObject(classicBlur, &lastSample, sample, OBJC_ASSOCIATION_COPY_NONATOMIC);
            IOS18AppendLog(sample);
        }
    }
}

static void IOS18EnsureFrostedBackdrop(UIView *hostView, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style) {
    IOS18FrostedBackdropInRect(hostView, hostView.bounds, cornerRadius, whiteAlpha, style);
}

static char kIOS18ScaledFontKey;
static CGFloat IOS18TargetPortraitClockFontSize(void) {
    if (![NSThread isMainThread]) return 0.0;
    CGSize size = UIScreen.mainScreen.bounds.size;
    if (CGSizeEqualToSize(size, CGSizeMake(393, 852)) && UIScreen.mainScreen.scale == 3.0) return 100.0;
    if (CGSizeEqualToSize(size, CGSizeMake(430, 932))) return 108.0;
    return 0.0;
}

static UIFont *IOS18CalibrateClockFont(UIFont *font) {
    if (!font) return nil;
    if (traceMetrics && [NSThread isMainThread]) {
        static NSUInteger count;
        if (count < 24) {
            count++;
            IOS18AppendLog([NSString stringWithFormat:@"font %@ %.4f asc=%.4f desc=%.4f traits=%@",
                font.fontName, font.pointSize, font.ascender, font.descender,
                [font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute]]);
        }
    }
    if (font.pointSize < 64.0) return font;
    if (objc_getAssociatedObject(font, &kIOS18ScaledFontKey)) return font;
    // 22F76 category candidates (portrait phone only).
    CGFloat target = IOS18TargetPortraitClockFontSize();
    if (target > 0.0 && font.pointSize >= 100.0) {
        UIFont *scaled = [font fontWithSize:target];
        if (scaled) {
            objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return scaled;
        }
        return font;
    }
    // Legacy calibration
    CGFloat targetSize = round(font.pointSize * 0.90);
    UIFont *scaled = [font fontWithSize:targetSize];
    if (scaled) {
        objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return scaled;
    }
    return font;
}

@protocol IOS18DisplayGeometry <NSObject>
- (CGFloat)_displayCornerRadius;
@end

static CGFloat IOS18DockRadius(UIView *bg) {
    UIWindow *window = bg.window;
    UIScreen *screen = window.windowScene.screen;
    CGFloat original = bg.layer.cornerRadius;
    CGFloat maxHalf = (bg.bounds.size.height > 2.0) ? (bg.bounds.size.height * 0.5) : 49.0;
    // Verified on iOS 18.5 (22F76 0x1d83acba0..0x1d83acbe0) and iOS 26.6.2 (23G90 0x1c18036b4..0x1c18036e0):
    // SBHRootFolderVisualConfiguration sets dockBackgroundViewCornerRadius = max(screenR - leftInset, iconR + innerPad) + adj
    // (on 393x852 @ 3x: max(55 - 12, 13.5 + 19) - 2 = 41.0 pt). Preserve Apple's native value rather than forcing 55 - 12 = 43 pt.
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
    if (window && screen && bg.bounds.size.width >= 2.0 * bg.bounds.size.height) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            CGRect display = screen.coordinateSpace.bounds;
            CGRect rect = [bg convertRect:bg.bounds toCoordinateSpace:screen.coordinateSpace];
            CGFloat outer = [screen respondsToSelector:@selector(_displayCornerRadius)]
                ? [(id<IOS18DisplayGeometry>)screen _displayCornerRadius] : 0.0;
            IOS18AppendLog([NSString stringWithFormat:@"DockGeometry outer=%.2f left=%.2f bottom=%.2f h=%.2f native=%.2f radius=%.2f",
                outer,
                CGRectGetMinX(rect) - CGRectGetMinX(display),
                CGRectGetMaxY(display) - CGRectGetMaxY(rect),
                bg.bounds.size.height, original, radius]);
        });
    }
    return radius;
}

static void IOS18ApplyClassicFrostedContainer(UIView *bgView, BOOL isPill) {
    if (!bgView) return;
    // Only hide iOS 26 glass/rim/specular subviews; NEVER hide SBDockIconListView or content views!
    for (UIView *sub in bgView.subviews) {
        if (sub.tag == kIOS18ClassicBlurTag) continue;
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName containsString:@"Glass"] ||
            [clsName containsString:@"Rim"] ||
            [clsName containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
    bgView.backgroundColor = [UIColor clearColor];
    bgView.layer.borderWidth = 0.0;
    bgView.layer.borderColor = NULL;

    CGFloat radius = isPill
        ? (bgView.bounds.size.height > 0.0 ? bgView.bounds.size.height * 0.5 : 15.0)
        : IOS18DockRadius(bgView);
    bgView.layer.cornerRadius = radius;
    bgView.layer.cornerCurve = kCACornerCurveContinuous;
    bgView.clipsToBounds = YES;

    IOS18EnsureFrostedBackdrop(bgView,
                               radius,
                               isPill ? 0.16 : 0.12,
                               isPill ? UIBlurEffectStyleSystemThinMaterial : UIBlurEffectStyleSystemUltraThinMaterial);
}

@interface SBDockView : UIView
- (UIView *)backgroundView;
@end

@interface SBHSearchPillView : UIView
- (UIView *)backgroundView;
- (void)_updateBackgroundViewUserInterfaceStyle;
- (BOOL)appliesSearchAffordanceCornerRadius;
- (CGFloat)searchAffordanceCornerRadius;
@end

// ============================================================================
// 1. System-Wide Liquid Glass Opt-Out:
//    (a) CFBundle + NSBundle UIDesignRequiresCompatibility = YES (non-shell apps)
//    (b) _os_feature_enabled_impl FeatureFlags override (Solarium + 4 classic apps)
//    (c) _UISolariumEnabled override for non-shell apps
// ============================================================================
static BOOL (*orig_UISolariumEnabled)(void);
static BOOL hook_UISolariumEnabled(void) {
    if (kIOS18RollbackEnabled && !kSkipCompatDesign) {
        return NO;
    }
    return orig_UISolariumEnabled ? orig_UISolariumEnabled() : NO;
}

static BOOL (*orig_os_feature_enabled_impl)(const char *domain, const char *feature);
static BOOL hook_os_feature_enabled_impl(const char *domain, const char *feature) {
    BOOL forceNo = NO;
    if (kIOS18RollbackEnabled && !kIsSpotlightProcess && feature) {
        if (strstr(feature, "Solarium") != NULL ||
            strstr(feature, "solarium") != NULL ||
            strstr(feature, "LiquidGlass") != NULL ||
            strstr(feature, "EnhancedGlass") != NULL) {
            forceNo = YES;
        } else if ((kIsSystemShellProcess || kIsPosterProcess) && domain &&
                   strcmp(domain, "SpringBoard") == 0 &&
                   (strcmp(feature, "SUTU") == 0 || strcmp(feature, "Prism") == 0)) {
            // 23G90 SpringBoard/SUTU and SpringBoard/Prism (both Solarium UUID d93266e9...)
            // control iOS 26 Liquid Glass CoverSheet backdrop, PaperBoardUI blur transitions,
            // showBackground:NO inline passcode presentation, and Glass passcode buttons.
            forceNo = YES;
        } else if (!kIsSystemShellProcess && domain) {
            if (strcmp(domain, "TelephonyUtilities") == 0) {
                // Keep CallExperiencePhoneApp enabled so 23G90 MobilePhone initializes
                // _phoneRecentsController; CAUILayoutManager -current -> 0 natively selects
                // Apple's built-in classic 5-tab layout (Favorites/Recents/Contacts/Keypad/Voicemail).
                if (strcmp(feature, "PhoneClassicNewFavorites") == 0) {
                    forceNo = YES;
                }
            } else if (strcmp(domain, "Safari") == 0) {
                if (strcmp(feature, "slm") == 0 ||
                    strcmp(feature, "ctb") == 0 ||
                    strcmp(feature, "tc") == 0) {
                    forceNo = YES;
                }
            } else if (strcmp(domain, "Music") == 0) {
                if (strcmp(feature, "bilby") == 0 ||
                    strcmp(feature, "joe") == 0 ||
                    strcmp(feature, "in_with_the_new") == 0) {
                    forceNo = YES;
                }
            } else if (strcmp(domain, "MusicKit") == 0) {
                if (strcmp(feature, "library_pins") == 0) {
                    forceNo = YES;
                }
            } else if (strcmp(domain, "MusicUI") == 0) {
                if (strcmp(feature, "account_hub") == 0) {
                    forceNo = YES;
                }
            }
        }
    }
    return forceNo ? NO : orig_os_feature_enabled_impl(domain, feature);
}

static CFTypeRef (*orig_CFBundleGetValueForInfoDictionaryKey)(CFBundleRef bundle, CFStringRef key);
static CFTypeRef hook_CFBundleGetValueForInfoDictionaryKey(CFBundleRef bundle, CFStringRef key) {
    if (kIOS18RollbackEnabled && !kSkipCompatDesign &&
        bundle && key && bundle == CFBundleGetMainBundle() &&
        CFEqual(key, CFSTR("UIDesignRequiresCompatibility"))) {
        return kCFBooleanTrue;
    }
    return orig_CFBundleGetValueForInfoDictionaryKey(bundle, key);
}

static CFDictionaryRef (*orig_CFBundleGetInfoDictionary)(CFBundleRef bundle);
static CFDictionaryRef hook_CFBundleGetInfoDictionary(CFBundleRef bundle) {
    CFDictionaryRef orig = orig_CFBundleGetInfoDictionary(bundle);
    if (kIOS18RollbackEnabled && !kSkipCompatDesign &&
        bundle && orig && bundle == CFBundleGetMainBundle()) {
        CFTypeRef val = CFDictionaryGetValue(orig, CFSTR("UIDesignRequiresCompatibility"));
        if (val != kCFBooleanTrue) {
            static CFDictionaryRef sPatchedDict = NULL;
            static dispatch_once_t onceToken;
            dispatch_once(&onceToken, ^{
                CFMutableDictionaryRef mut = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, orig);
                if (mut) {
                    CFDictionarySetValue(mut, CFSTR("UIDesignRequiresCompatibility"), kCFBooleanTrue);
                    sPatchedDict = mut;
                }
            });
            if (sPatchedDict) return sPatchedDict;
        }
    }
    return orig;
}

%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (kIOS18RollbackEnabled && !kSkipCompatDesign &&
        self == [NSBundle mainBundle] &&
        [key isEqualToString:@"UIDesignRequiresCompatibility"]) {
        return @YES;
    }
    return %orig(key);
}

- (NSDictionary<NSString *, id> *)infoDictionary {
    NSDictionary<NSString *, id> *orig = %orig;
    if (kIOS18RollbackEnabled && !kSkipCompatDesign &&
        self == [NSBundle mainBundle] && orig) {
        if (![orig[@"UIDesignRequiresCompatibility"] boolValue]) {
            NSMutableDictionary *mut = [orig mutableCopy];
            mut[@"UIDesignRequiresCompatibility"] = @YES;
            return [mut copy];
        }
    }
    return orig;
}

%end

// ============================================================================
// 2. Public UIVisualEffectView L1 Rollback (UIGlassEffect -> UIBlurEffect)
// ============================================================================
static BOOL IOS18IsLiquidGlassContainerEffect(UIVisualEffect *effect) {
    if (!effect) return NO;
    Class cls = NSClassFromString(@"UIGlassContainerEffect");
    return (cls && [effect isKindOfClass:cls]) ||
           [NSStringFromClass([effect class]) containsString:@"GlassContainerEffect"];
}

static BOOL IOS18IsLiquidGlassEffect(UIVisualEffect *effect) {
    if (!effect || IOS18IsLiquidGlassContainerEffect(effect)) return NO;
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    return (glassCls && [effect isKindOfClass:glassCls]) ||
           [NSStringFromClass([effect class]) containsString:@"GlassEffect"];
}

static UIVisualEffect *IOS18ClassicBlurForGlass(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    UIBlurEffectStyle style = UIAccessibilityDarkerSystemColorsEnabled()
        ? UIBlurEffectStyleSystemThinMaterial
        : UIBlurEffectStyleSystemUltraThinMaterial;
    return [UIBlurEffect effectWithStyle:style];
}

%hook UIVisualEffectView

- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && !kIsSpotlightProcess && IOS18IsLiquidGlassContainerEffect(effect)) {
        return %orig(nil);
    }
    if (kIOS18RollbackEnabled && !kIsSpotlightProcess && IOS18IsLiquidGlassEffect(effect)) {
        if (!kIsSystemShellProcess) {
            UIColor *tint = IOS18GlassEffectTintColor(effect);
            if (tint) {
                UIVisualEffectView *v = %orig(nil);
                if (v) v.backgroundColor = tint;
                return v;
            }
        }
        UIVisualEffectView *v = %orig(IOS18ClassicBlurForGlass());
        if (v) v.backgroundColor = [UIColor clearColor];
        return v;
    }
    return %orig(effect);
}

- (void)setEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && !kIsSpotlightProcess && IOS18IsLiquidGlassContainerEffect(effect)) {
        %orig(nil);
        return;
    }
    if (kIOS18RollbackEnabled && !kIsSpotlightProcess && IOS18IsLiquidGlassEffect(effect)) {
        if (!kIsSystemShellProcess) {
            UIColor *tint = IOS18GlassEffectTintColor(effect);
            if (tint) {
                %orig(nil);
                ((UIView *)self).backgroundColor = tint;
                return;
            }
        }
        %orig(IOS18ClassicBlurForGlass());
        ((UIView *)self).backgroundColor = [UIColor clearColor];
        return;
    }
    %orig(effect);
}

%end

@interface SBHLibraryCategoryIconViewController : UIViewController
- (double)continuousCornerRadius;
@end

@protocol IOS18IconIdentity
- (NSString *)applicationBundleID;
- (NSString *)leafIdentifier;
- (id)icon;
@end

static NSString *IOS18IconsDirectory(void) {
    static NSString *sDir = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *cands = [NSMutableArray array];
        Dl_info info;
        if (dladdr((const void *)IOS18AppendLog, &info) && info.dli_fname) {
            NSString *dylibPath = [NSString stringWithUTF8String:info.dli_fname];
            // .../usr/lib/TweakInject/IOS18ClassicUI.dylib -> <jbroot>/Library/Application Support/IOS18ClassicUI/Icons
            NSString *root = [[[[dylibPath stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent];
            if (root.length) {
                [cands addObject:[root stringByAppendingPathComponent:@"Library/Application Support/IOS18ClassicUI/Icons"]];
            }
        }
        [cands addObject:@"/private/var/tmp/ios18spec-icons"];
        [cands addObject:@"/var/jb/Library/Application Support/IOS18ClassicUI/Icons"];
        [cands addObject:@"/Library/Application Support/IOS18ClassicUI/Icons"];
        [cands addObject:@"/var/mobile/Library/IOS18Icons"];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *p in cands) {
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir) {
                sDir = p;
                break;
            }
        }
    });
    return sDir;
}

static BOOL IOS18SyncOneIconFile(NSString *src, NSString *dst) {
    struct stat sst, dstSt;
    if (stat(src.fileSystemRepresentation, &sst) != 0) return NO;
    if (stat(dst.fileSystemRepresentation, &dstSt) == 0 &&
        dstSt.st_size == sst.st_size &&
        dstSt.st_mtime >= sst.st_mtime) {
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfFile:src];
    if (!data.length) return NO;
    if ([data writeToFile:dst atomically:YES]) {
        chmod(dst.fileSystemRepresentation, 0644);
        return YES;
    }
    return NO;
}

static void IOS18SyncClassicIconsToSandboxMirror(void) {
    // SpringBoard runs unsandboxed as mobile and can read /var/mobile/Library/IOS18Icons.
    // Mirror PNGs as real files into /private/var/tmp/ios18spec-icons so Seatbelt-sandboxed
    // iconservicesagent (which has /private/var/tmp/ read-write entitlement) can read them
    // identically on both RootHide and Rootless.
    NSString *srcDir = @"/var/mobile/Library/IOS18Icons";
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:srcDir isDirectory:&isDir] || !isDir) return;

    NSString *dstDir = @"/private/var/tmp/ios18spec-icons";
    NSString *dstDark = [dstDir stringByAppendingPathComponent:@"dark"];
    [fm createDirectoryAtPath:dstDark withIntermediateDirectories:YES attributes:nil error:nil];
    chmod(dstDir.fileSystemRepresentation, 0755);
    chmod(dstDark.fileSystemRepresentation, 0755);

    NSUInteger updated = 0;
    for (NSString *f in [fm contentsOfDirectoryAtPath:srcDir error:nil]) {
        if (![f hasSuffix:@".png"]) continue;
        if (IOS18SyncOneIconFile([srcDir stringByAppendingPathComponent:f],
                                 [dstDir stringByAppendingPathComponent:f])) {
            updated++;
        }
    }
    NSString *srcDark = [srcDir stringByAppendingPathComponent:@"dark"];
    for (NSString *f in [fm contentsOfDirectoryAtPath:srcDark error:nil]) {
        if (![f hasSuffix:@".png"]) continue;
        if (IOS18SyncOneIconFile([srcDark stringByAppendingPathComponent:f],
                                 [dstDark stringByAppendingPathComponent:f])) {
            updated++;
        }
    }
    if (updated > 0) {
        IOS18AppendLog([NSString stringWithFormat:@"Mirrored %lu classic system icons -> %@", (unsigned long)updated, dstDir]);
        notify_post("com.ios18spec.classicui.purgeIcons");
    }
}

@protocol IOS18SBIconRefreshProto <NSObject>
@optional
+ (id)sharedInstanceIfExists;
+ (id)sharedInstance;
- (id)iconManager;
- (id)iconImageCache;
- (id)folderIconImageCache;
- (void)purgeAllCachedImages;
- (void)purgeAllCachedFolderImages;
@end

static void IOS18PurgeSpringBoardIconCaches(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class ctrlCls = NSClassFromString(@"SBIconController");
            if (!ctrlCls) return;
            id ctrl = [ctrlCls respondsToSelector:@selector(sharedInstanceIfExists)]
                ? [(id<IOS18SBIconRefreshProto>)ctrlCls sharedInstanceIfExists]
                : ([ctrlCls respondsToSelector:@selector(sharedInstance)]
                    ? [(id<IOS18SBIconRefreshProto>)ctrlCls sharedInstance] : nil);
            id mgr = (ctrl && [ctrl respondsToSelector:@selector(iconManager)])
                ? [(id<IOS18SBIconRefreshProto>)ctrl iconManager] : nil;
            id imgCache = (mgr && [mgr respondsToSelector:@selector(iconImageCache)])
                ? [(id<IOS18SBIconRefreshProto>)mgr iconImageCache] : nil;
            id fldCache = (mgr && [mgr respondsToSelector:@selector(folderIconImageCache)])
                ? [(id<IOS18SBIconRefreshProto>)mgr folderIconImageCache] : nil;
            if (imgCache && [imgCache respondsToSelector:@selector(purgeAllCachedImages)]) {
                [(id<IOS18SBIconRefreshProto>)imgCache purgeAllCachedImages];
            }
            if (fldCache && [fldCache respondsToSelector:@selector(purgeAllCachedFolderImages)]) {
                [(id<IOS18SBIconRefreshProto>)fldCache purgeAllCachedFolderImages];
            }
        } @catch (__unused NSException *e) {}
    });
}

@protocol IOS18BundleLookup
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSURL *)bundleURL;
@end

@protocol IOS18IconTraits <NSObject>
@optional
- (BOOL)isDark;
- (id)effectiveIconImageAppearance;
@end
static BOOL IOS18WantsDark(id traits) {
    if ([traits respondsToSelector:@selector(isDark)]) return [(id<IOS18IconTraits>)traits isDark];
    if ([traits isKindOfClass:UITraitCollection.class])
        return [(UITraitCollection *)traits userInterfaceStyle] == UIUserInterfaceStyleDark;
    return NO;
}

@protocol IOS18Catalog
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (id)iconImageWithName:(NSString *)name scaleFactor:(double)scale displayGamut:(NSUInteger)gamut layoutDirection:(NSInteger)direction desiredSize:(CGSize)size appearanceName:(NSString *)appearance;
@end
@protocol IOS18CatalogImage
- (CGImageRef)image;
@end

// Classic dark icons use a neutral 49 -> 20 ramp. Universally detect baked
// specular bevels on all 4 edges (both light white-bg and dark icons) and
// baked top-edge dark-mode sheen before masking. Keep artwork at 1:1 scale.
static __attribute__((unused)) UIImage *IOS18FlatRaster(UIImage *src, BOOL dark, BOOL fallback) {
    if (!src.CGImage) return src;
    const int n = 256;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL,n,n,8,n*4,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return src;
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGContextDrawImage(ctx,CGRectMake(0,0,n,n),src.CGImage);
    unsigned char *data = CGBitmapContextGetData(ctx);
    int topHits=0, botHits=0, leftHits=0, rightHits=0, colorful=0, white=0;
    int darkNeutralSamples=0;
    double accent[3]={0}, topNeutralSum=0, botNeutralSum=0;
    int topNeutralCount=0, botNeutralCount=0;
    for (int i=48; i<208; i++) {
        // Check peak luminance within the outer 0..5 px rim vs interior d=13 on all 4 edges
        int tPeak=0, bPeak=0, lPeak=0, rPeak=0;
        for (int d=0; d<=5; d++) {
            unsigned char *tp = data + 4*(d*n + i);
            unsigned char *bp = data + 4*((n-1-d)*n + i);
            unsigned char *lp = data + 4*(i*n + d);
            unsigned char *rp = data + 4*(i*n + (n-1-d));
            if (tp[3]>240) { int s=tp[0]+tp[1]+tp[2]; if (s>tPeak) tPeak=s; }
            if (bp[3]>240) { int s=bp[0]+bp[1]+bp[2]; if (s>bPeak) bPeak=s; }
            if (lp[3]>240) { int s=lp[0]+lp[1]+lp[2]; if (s>lPeak) lPeak=s; }
            if (rp[3]>240) { int s=rp[0]+rp[1]+rp[2]; if (s>rPeak) rPeak=s; }
        }
        unsigned char *tIn = data + 4*(13*n + i);
        unsigned char *bIn = data + 4*((n-14)*n + i);
        unsigned char *lIn = data + 4*(i*n + 13);
        unsigned char *rIn = data + 4*(i*n + (n-14));
        int tRef = tIn[0]+tIn[1]+tIn[2];
        int bRef = bIn[0]+bIn[1]+bIn[2];
        int lRef = lIn[0]+lIn[1]+lIn[2];
        int rRef = rIn[0]+rIn[1]+rIn[2];
        int thresh = dark ? 24 : 15;
        if (tIn[3]>240 && tPeak > tRef + thresh) topHits++;
        if (bIn[3]>240 && bPeak > bRef + thresh) botHits++;
        if (lIn[3]>240 && lPeak > lRef + thresh) leftHits++;
        if (rIn[3]>240 && rPeak > rRef + thresh) rightHits++;

        if (MAX(tIn[0],MAX(tIn[1],tIn[2]))-MIN(tIn[0],MIN(tIn[1],tIn[2]))>75) colorful++;
        for (int c=0;c<3;c++) accent[c]+=tIn[c]/160.;

        if (dark) {
            unsigned char *samps[4] = { tIn, bIn, lIn, rIn };
            for (int k=0; k<4; k++) {
                unsigned char *p = samps[k];
                int mx = MAX(p[0], MAX(p[1], p[2])), mn = MIN(p[0], MIN(p[1], p[2]));
                if (p[3]>240 && (mx - mn) <= 18 && mx < 110) {
                    darkNeutralSamples++;
                    if (k == 0) { topNeutralSum += (p[0]+p[1]+p[2])/3.0; topNeutralCount++; }
                    if (k == 1) { botNeutralSum += (p[0]+p[1]+p[2])/3.0; botNeutralCount++; }
                }
            }
        }
    }
    for (int y=56;y<200;y++) for (int x=56;x<200;x++) {
        unsigned char *v=data+4*(y*n+x);
        if (MIN(v[0],MIN(v[1],v[2]))>235) white++;
    }
    BOOL invert = dark && fallback && colorful>145 && white>900 && white<18000;
    int rimEdges = (topHits>=55) + (botHits>=55) + (leftHits>=55) + (rightHits>=55);
    BOOL hasRim = (topHits>=65) || (rimEdges>=2) || (topHits+botHits+leftHits+rightHits >= 150);
    double topNeutralAvg = topNeutralCount > 80 ? (topNeutralSum / topNeutralCount) : 0.0;
    double botNeutralAvg = botNeutralCount > 80 ? (botNeutralSum / botNeutralCount) : 0.0;
    // Detect precomposed dark-mode Liquid Glass top sheen pushing neutral dark background above iOS 18's 49->20 ramp
    BOOL hasTopGlare = dark && !invert && darkNeutralSamples > 480 &&
                       topNeutralCount > 110 && botNeutralCount > 110 &&
                       topNeutralAvg > 58.0 && topNeutralAvg < 105.0 &&
                       botNeutralAvg < 42.0 && (topNeutralAvg - botNeutralAvg) > 34.0;
    if (!invert && !hasRim && !hasTopGlare) { CGContextRelease(ctx); return src; }
    double low=MIN(accent[0],MIN(accent[1],accent[2]));
    double glareExcess = hasTopGlare ? (topNeutralAvg - 49.0) : 0.0;

    // Pass 1: invert light-only glyph icons or remove dark-mode top-edge glare on neutral background pixels
    if (invert || hasTopGlare) {
        for (int y=0;y<n;y++) for(int x=0;x<n;x++) {
            unsigned char *v=data+4*(y*n+x);
            int dx=abs(x-128),dy=abs(y-128);
            double base=49.-29.*y/255.;
            if (invert) {
                double coverage=(MIN(v[0],MIN(v[1],v[2]))-low)/MAX(1.,255.-low);
                coverage=MIN(1.,MAX(0.,(coverage-.08)/.87));
                if (hypot(MAX(0,dx-70),MAX(0,dy-70))>45) coverage=0;
                for(int c=0;c<3;c++) v[c]=lrint(base+(accent[c]-base)*coverage);
                v[3]=255;
            } else if (hasTopGlare) {
                int mx = MAX(v[0], MAX(v[1], v[2])), mn = MIN(v[0], MIN(v[1], v[2]));
                double chroma = (double)(mx - mn);
                double lum = (v[0] + v[1] + v[2]) / 3.0;
                double expectedBg = base + glareExcess * exp(-(double)y / 52.0);
                // Smooth weight: 1.0 on neutral dark background matching expected glare ramp, 0.0 on foreground glyphs
                double chromaW = MIN(1.0, MAX(0.0, (24.0 - chroma) / 14.0));
                double lumaDiff = fabs(lum - expectedBg);
                double lumaW = MIN(1.0, MAX(0.0, (26.0 - lumaDiff) / 14.0));
                double w = chromaW * lumaW;
                if (w > 0.001) {
                    double delta = (expectedBg - base) * w;
                    for (int c=0; c<3; c++) {
                        double nv = (double)v[c] - delta;
                        if (nv < 0.0) nv = 0.0;
                        if (nv > 255.0) nv = 255.0;
                        v[c] = (unsigned char)lrint(nv);
                    }
                }
            }
        }
    }
    // Pass 2: extend clean interior background outward over baked specular/bevel rim (never cropping glyph)
    if (!invert && (hasRim || hasTopGlare)) {
        // Align rim radius to Apple's 0.225 continuous rounded-rect geometry (r=57.6 at 256px, inset=10px -> 47.6)
        const double center = 70.4, innerR = 47.6;
        unsigned char *copy = (unsigned char *)malloc((size_t)n * (size_t)n * 4);
        if (copy) {
            memcpy(copy, data, (size_t)n * (size_t)n * 4);
            for (int y=0;y<n;y++) for(int x=0;x<n;x++) {
                double dx=fabs((double)x - 127.5), dy=fabs((double)y - 127.5);
                double qx=fmax(0.0, dx - center), qy=fmax(0.0, dy - center);
                double extent=hypot(qx, qy);
                if (extent > innerR) {
                    double scale = (innerR - 1.0) / extent;
                    int sx = (int)lrint(127.5 + (x < 128 ? -1.0 : 1.0) * (fmin(dx, center) + qx * scale));
                    int sy = (int)lrint(127.5 + (y < 128 ? -1.0 : 1.0) * (fmin(dy, center) + qy * scale));
                    if (sx < 0) sx = 0; else if (sx >= n) sx = n - 1;
                    if (sy < 0) sy = 0; else if (sy >= n) sy = n - 1;
                    memcpy(data + 4*(y*n+x), copy + 4*(sy*n+sx), 4);
                }
            }
            free(copy);
        }
    }
    CGImageRef cg=CGBitmapContextCreateImage(ctx);
    UIImage *result=cg?[UIImage imageWithCGImage:cg]:src;
    if (cg) CGImageRelease(cg);
    CGContextRelease(ctx);
    return result;
}

// Some modern catalogs expose only the light compatibility image through
// iconImageWithName:. Accept only a named, square JPEG rendition with a
// bounded raw payload. Unknown CSI layouts stay on the CoreUI path.
static __attribute__((unused)) UIImage *IOS18CatalogJPEG(NSURL *bundle, NSString *name, BOOL dark) {
    NSURL *url = [bundle URLByAppendingPathComponent:@"Assets.car"];
    NSNumber *length = nil;
    if (![url getResourceValue:&length forKey:NSURLFileSizeKey error:nil] ||
        length.unsignedLongLongValue > 32ULL*1024*1024) return nil;
    NSData *car = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil];
    if (car.length < 200 || memcmp(car.bytes,"BOMStore",8)) return nil;
    NSData *key = [[name stringByAppendingString:(dark ? @"-dark.jpg" : @".jpg")] dataUsingEncoding:NSUTF8StringEncoding];
    if (!key.length || key.length >= 128) return nil;
    NSRange hit = [car rangeOfData:key options:0 range:NSMakeRange(0,car.length)];
    if (hit.location == NSNotFound || hit.location < 40) return nil;
    NSUInteger offset = hit.location - 40, available = car.length - offset;
    const uint8_t *h = (const uint8_t *)car.bytes + offset;
    if (available < 196 || memcmp(h,"ISTC",4) || memcmp(h+24,"GEPJ",4) || h[40+key.length]) return nil;
    uint32_t meta, payload, size;
    memcpy(&meta,h+168,4);
    memcpy(&payload,h+180,4);
    if (meta > available-196 || payload<16 || payload>available-184-meta) return nil;
    const uint8_t *raw = h+184+meta;
    if (memcmp(raw,"DWAR",4)) return nil;
    memcpy(&size,raw+8,4);
    if (size != payload-12 || size>4194304 || raw[12]!=255 || raw[13]!=216) return nil;
    UIImage *img=[UIImage imageWithData:[NSData dataWithBytes:raw+12 length:size]];
    if (!img.CGImage || img.size.width!=img.size.height || img.size.width>2048 || img.size.width<120) return nil;
    return img;
}

#import "FlatStack.h"

static __attribute__((unused)) UIImage *IOS18DarkCatalog(NSURL *bundle, NSString *name) {
    Class cls=NSClassFromString(@"CUICatalog");
    if (![cls instancesRespondToSelector:@selector(iconImageWithName:scaleFactor:displayGamut:layoutDirection:desiredSize:appearanceName:)]) return nil;
    @try {
        id<IOS18Catalog> catalog=[(id<IOS18Catalog>)[cls alloc] initWithURL:[bundle URLByAppendingPathComponent:@"Assets.car"] error:NULL];
        id item=[catalog iconImageWithName:name scaleFactor:3 displayGamut:1 layoutDirection:0 desiredSize:CGSizeMake(60,60) appearanceName:@"UIAppearanceDark"];
        if (![item isKindOfClass:NSClassFromString(@"CUINamedImage")]) return nil;
        CGImageRef cg=[(id<IOS18CatalogImage>)item image];
        if (cg && CGImageGetWidth(cg)==CGImageGetHeight(cg)) return [UIImage imageWithCGImage:cg];
    } @catch (__unused NSException *e) {}
    return nil;
}

// Read the pre-composition compatibility asset. Do not load executable code
// from the app, scan its data container, or modify the installed bundle.
static UIImage *IOS18BundleArtwork(NSString *bid, BOOL dark) {
    Class<IOS18BundleLookup> proxy = (Class<IOS18BundleLookup>)NSClassFromString(@"LSApplicationProxy");
    if (![(id)proxy respondsToSelector:@selector(applicationProxyForIdentifier:)]) return nil;
    id app = [proxy applicationProxyForIdentifier:bid];
    if (![app respondsToSelector:@selector(bundleURL)]) return nil;
    NSURL *url = [(id<IOS18BundleLookup>)app bundleURL];
    if (!url.isFileURL || ![url.pathExtension isEqualToString:@"app"]) return nil;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[url URLByAppendingPathComponent:@"Info.plist"]];
    if (![info[@"CFBundleIdentifier"] isEqual:bid]) return nil;
    NSDictionary *icons = info[@"CFBundleIcons"];
    NSDictionary *primary = [icons isKindOfClass:NSDictionary.class] ? icons[@"CFBundlePrimaryIcon"] : nil;
    if ([primary isKindOfClass:NSDictionary.class]) {
        NSString *name = primary[@"CFBundleIconName"];
        if (![name isKindOfClass:NSString.class]) name = @"AppIcon";
        @try {
            UIImage *stack = IOS18RenderFlatStack(url, name, dark);
            if (stack) {
                IOS18AppendLog([NSString stringWithFormat:@"FlatStack %@ dark=%d", bid, dark]);
                return stack;
            }
        } @catch (NSException *e) { IOS18AppendLog([NSString stringWithFormat:@"StackError %@ %@", bid, e.reason]); }
    }
    // Legacy non-stack icons are rendered uniformly at the IconServices source (ISiOSAppRecipe + 0.225 mask,
    // zero Liquid Glass) so SpringBoard, Spotlight, App Library, Settings, Switcher, Notifications, and Share Sheet
    // display the exact same pixels without per-surface raster heuristics.
    return nil;
}

// The same local-space clip is used before either Home Screen or Dock placement.
@interface UIBezierPath (IOS18ContinuousIcon)
+ (instancetype)_continuousRoundedRectBezierPath:(CGRect)rect cornerRadius:(CGFloat)radius;
@end

static UIBezierPath *IOS18IconContour(CGRect bounds) {
    // Exact iOS 18.5 (22F76) ISContinuousRoundedRect geometry:
    //   _cornerRadiusForSize: 0x1af014570 -> min(w, h) * 0.225
    //   path builder 0x1af01482c / 0x1af015098 -> extension factor 1.528665, 3 cubic segments per corner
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
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        IOS18AppendLog(@"IconContour source=22F76-exact ratio=0.225 ext=1.528665");
    });
    return path;
}

static UIImage *IOS18IconOverrideForIcon(id icon, UIImage *origImg, BOOL masked, id appearance) {
    if (!kIOS18RollbackEnabled || !icon) return origImg;
    NSString *bid = nil;
    if ([icon respondsToSelector:@selector(applicationBundleID)]) {
        bid = [(id<IOS18IconIdentity>)icon applicationBundleID];
    }
    if (!bid.length && [icon respondsToSelector:@selector(leafIdentifier)]) {
        bid = [(id<IOS18IconIdentity>)icon leafIdentifier];
    }
    if (!bid.length) return origImg;
    // Keep live Calendar & live Clock rendering dynamically
    if ([bid isEqualToString:@"com.apple.mobilecal"] ||
        [bid isEqualToString:@"com.apple.mobiletimer"]) {
        return origImg;
    }

    static NSMutableDictionary<NSString *, id> *sRawCache = nil;
    static NSMutableDictionary<NSString *, UIImage *> *sRenderedCache = nil;
    static dispatch_once_t onceInit;
    dispatch_once(&onceInit, ^{
        sRawCache = [NSMutableDictionary dictionary];
        sRenderedCache = [NSMutableDictionary dictionary];
    });

    BOOL dark = IOS18WantsDark(appearance);
    NSString *variantKey = dark ? [@"dark/" stringByAppendingString:bid] : bid;
    id rawObj = nil;
    @synchronized(sRawCache) {
        rawObj = sRawCache[variantKey];
        if (!rawObj) {
            NSString *dir = IOS18IconsDirectory();
            UIImage *loaded = nil;
            if (dir.length) {
                if (dark) {
                    NSString *darkPath = [dir stringByAppendingPathComponent:[variantKey stringByAppendingString:@".png"]];
                    loaded = [UIImage imageWithContentsOfFile:darkPath];
                }
                NSString *path = [dir stringByAppendingPathComponent:[bid stringByAppendingString:@".png"]];
                if (!loaded && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
                    loaded = [UIImage imageWithContentsOfFile:path];
                }
            }
            if (!loaded) loaded = IOS18BundleArtwork(bid, dark);
            rawObj = loaded ?: [NSNull null];
            sRawCache[variantKey] = rawObj;
        }
    }
    if (![rawObj isKindOfClass:[UIImage class]]) return origImg;
    UIImage *srcImg = (UIImage *)rawObj;

    CGSize targetSize = (origImg && origImg.size.width >= 16.0 && origImg.size.height >= 16.0)
        ? origImg.size : CGSizeMake(60.0, 60.0);
    CGFloat targetScale = (origImg && origImg.scale >= 1.0)
        ? origImg.scale : ([NSThread isMainThread] ? UIScreen.mainScreen.scale : 3.0);

    NSString *key = [NSString stringWithFormat:@"%@_%.0fx%.0f_%.0f_%d",
        variantKey, targetSize.width, targetSize.height, targetScale, (int)masked];
    @synchronized(sRenderedCache) {
        UIImage *cached = sRenderedCache[key];
        if (cached) return cached;
    }

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = targetScale;
    fmt.opaque = !masked;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:targetSize format:fmt];
    UIImage *outImg = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        CGRect rect = CGRectMake(0.0, 0.0, targetSize.width, targetSize.height);
        if (masked) {
            [IOS18IconContour(rect) addClip];
        }
        if (dark) {
            // The 22F76 camera, App Store and Safari renditions contain
            // transparent pixels where the system supplies its charcoal tile.
            CGColorSpaceRef space=CGColorSpaceCreateDeviceGray();
            CGFloat stops[]={49./255.,1.,20./255.,1.};
            CGGradientRef ramp=CGGradientCreateWithColorComponents(space,stops,NULL,2);
            CGContextDrawLinearGradient(ctx.CGContext,ramp,CGPointZero,CGPointMake(0,rect.size.height),0);
            CGGradientRelease(ramp);
            CGColorSpaceRelease(space);
        }
        [srcImg drawInRect:rect];
    }];
    if (outImg) {
        @synchronized(sRenderedCache) {
            sRenderedCache[key] = outImg;
        }
        return outImg;
    }
    return origImg;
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
        (void)ctx;
        CGRect rect = CGRectMake(0.0, 0.0, size.width, size.height);
        CGFloat side = MIN(size.width, size.height);
        [IOS18IconContour(rect) addClip];

        // Classic iOS 18.5 dark charcoal-to-black square tile
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = dark
            ? @[ (id)[UIColor colorWithWhite:49.0/255.0 alpha:1.0].CGColor,
                 (id)[UIColor colorWithWhite:20.0/255.0 alpha:1.0].CGColor ]
            : @[ (id)[UIColor colorWithWhite:0.15 alpha:1.0].CGColor,
                 (id)[UIColor colorWithWhite:0.04 alpha:1.0].CGColor ];
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(ctx.CGContext, grad, CGPointMake(0, 0), CGPointMake(0, size.height), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);

        // Circular dial: crisp white in Light Mode, deep matte black in Dark Mode (authentic iOS 18.5)
        CGFloat dialInset = side * 0.065;
        CGRect dialRect = CGRectInset(rect, dialInset, dialInset);
        [(dark ? [UIColor colorWithWhite:0.08 alpha:1.0] : [UIColor whiteColor]) setFill];
        [[UIBezierPath bezierPathWithOvalInRect:dialRect] fill];

        // Numerals 1..12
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

static void IOS18StyleAppLibraryPodView(UIView *v, CGFloat radius) {
    if (!v) return;
    v.backgroundColor = [UIColor clearColor];
    v.layer.backgroundColor = [UIColor clearColor].CGColor;
    v.opaque = NO;
    v.layer.borderWidth = 0.0;
    v.layer.borderColor = NULL;
    for (UIView *sub in [v.subviews copy]) {
        if (sub.tag == kIOS18ClassicBlurTag) [sub removeFromSuperview];
    }
    UIView *mt = objc_getAssociatedObject(v, &kIOS18LibraryPodBgKey);
    if (!mt) {
        Class mtCls = NSClassFromString(@"MTMaterialView");
        if (mtCls && [mtCls respondsToSelector:@selector(materialViewWithRecipe:)]) {
            MTMaterialView *mat = [mtCls materialViewWithRecipe:19];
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
        mt.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(v);
        if (v.subviews.firstObject != mt) [v sendSubviewToBack:mt];
    }
}

// ============================================================================
// 3. Main Screen (SpringBoardHome) iOS 18.5 Classic Restoration Group
// ============================================================================
%group SpringBoardHomeClassic

// 23G90 SBHomeScreenController 0x22430e0b4 selects same-plane pages
// on phones. Let the system own overlay motion, backdrop and reversal.
%hook SBHomeScreenController
- (BOOL)_isCoplanarHomeScreenEnabled {
    BOOL original = %orig;
    if (!original || !kIOS18RollbackEnabled ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return original;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        IOS18AppendLog(@"EdgePage native overlay enabled on phone");
    });
    return NO;
}
%end
%hook UIView
- (void)sbh_applyAppLibraryPodGlass {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
- (void)sbh_applyAppLibraryPodGlassWithGrouping:(BOOL)grouping {
    if (kIOS18RollbackEnabled) return;
    %orig(grouping);
}
- (void)sbh_applySearchPillGlassWithUserInterfaceStyle:(long long)style grouping:(BOOL)grouping {
    if (kIOS18RollbackEnabled) return;
    %orig(style, grouping);
}
- (void)sbh_applyFolderGlass {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
- (void)sbh_applyFolderGlassWithGrouping:(BOOL)grouping {
    if (kIOS18RollbackEnabled) return;
    %orig(grouping);
}
- (void)sbh_applyFolderGlassWithGrouping:(BOOL)grouping userInterfaceStyle:(long long)style {
    if (kIOS18RollbackEnabled) return;
    %orig(grouping, style);
}
- (void)sbh_createGlassGroupInForeground:(BOOL)foreground {
    if (kIOS18RollbackEnabled) {
        Class sb = NSClassFromString(@"SBHSearchBar");
        Class stf = NSClassFromString(@"SBHSearchTextField");
        Class clip = NSClassFromString(@"SBFloatyFolderBackgroundClipView");
        if ((sb && [self isKindOfClass:sb]) ||
            (stf && [self isKindOfClass:stf]) ||
            (clip && [self isKindOfClass:clip])) {
            return;
        }
    }
    %orig(foreground);
}
%end

%hook SBHLibraryCategoryIconViewController
- (void)viewDidLoad {
    %orig;
    if (!kIOS18RollbackEnabled || !self.isViewLoaded) return;
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    if (!kIOS18RollbackEnabled || !self.isViewLoaded) return;
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled || !self.isViewLoaded) return;
    if (traceMetrics && self.view.window) {
        static dispatch_once_t oncePod;
        dispatch_once(&oncePod, ^{
            IOS18AppendLog([NSString stringWithFormat:@"[AppLibPod]\n%@", IOS18DescribeViewTree(self.view, 0)]);
            if (self.view.superview) {
                IOS18AppendLog([NSString stringWithFormat:@"[AppLibPodSuper]\n%@", IOS18DescribeViewTree(self.view.superview, 0)]);
            }
        });
    }
    CGFloat radius = [self respondsToSelector:@selector(continuousCornerRadius)] ? [self continuousCornerRadius] : 28.0;
    IOS18StyleAppLibraryPodView(self.view, radius);
}
%end

%hook SBHSearchTextField
- (void)_setBackground:(id)background {
    if (kIOS18RollbackEnabled && IOS18IsViewGlassObject(background)) {
        %orig(nil);
        return;
    }
    %orig(background);
}
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (kIOS18RollbackEnabled && obj) {
        IOS18ClearViewGlass((UIView *)obj);
        IOS18EnsureSearchFieldMaterial((UITextField *)obj);
    }
    return obj;
}
- (void)updateVisualStyling {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UITextField *tf = (UITextField *)self;
    IOS18ClearViewGlass(tf);
    tf.backgroundColor = [UIColor clearColor];
    IOS18SetContinuousCornerRadius(tf, 16.0);
    UIView *mt = IOS18EnsureSearchFieldMaterial(tf);
    if (mt) {
        IOS18SetContinuousCornerRadius(mt, 16.0);
        IOS18UpdateSearchFieldBorder(mt, tf.traitCollection);
        mt.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
        if (tf.subviews.firstObject != mt) [tf sendSubviewToBack:mt];
    }
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UITextField *tf = (UITextField *)self;
    IOS18ClearViewGlass(tf);
    UIView *mt = IOS18EnsureSearchFieldMaterial(tf);
    if (mt) {
        if (!CGRectEqualToRect(mt.frame, tf.bounds)) mt.frame = tf.bounds;
        IOS18SetContinuousCornerRadius(mt, 16.0);
        if (tf.subviews.firstObject != mt) [tf sendSubviewToBack:mt];
    }
    if (traceMetrics && tf.window) {
        static dispatch_once_t onceSearch;
        dispatch_once(&onceSearch, ^{
            IOS18AppendLog([NSString stringWithFormat:@"[AppLibSearch]\n%@", IOS18DescribeViewTree(tf, 0)]);
        });
    }
}
%end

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

static BOOL IOS18ScreenHas26DockBloat(unsigned long long screenType) {
    // Exact bitmask from 23G90 SpringBoardHome 0x1c19e4c28 (extra = round(iconH * 0.1 * scale) / scale)
    return (screenType <= 30) && (((1ULL << screenType) & 0x7e651400ULL) != 0);
}

static CGFloat IOS18Compute26ExtraDockPad(CGFloat iconHeight, CGFloat scale) {
    if (iconHeight < 48.0 || iconHeight > 90.0) return 0.0;
    if (scale < 1.0) scale = 3.0;
    return round(iconHeight * 0.1 * scale) / scale;
}

// Regular 22F76 grid for screen type 21. Large icon layouts keep their own metrics.
static BOOL IOS18RegularGrid21 = NO;
static const CGFloat IOS18GridIconSide = 60.0;
static const CGFloat IOS18GridInset = 31.0;

static struct IOS18IconImageInfo IOS18NormalizeIconImageInfo(struct IOS18IconImageInfo info) {
    if (kIOS18RollbackEnabled &&
        info.size.width >= 40.0 && info.size.width <= 90.0 &&
        fabs(info.size.width - info.size.height) < 0.5) {
        if (IOS18RegularGrid21 && fabs(info.size.width - 64.0) < 0.01)
            info.size = CGSizeMake(IOS18GridIconSide, IOS18GridIconSide);
        info.continuousCornerRadius = info.size.width * 0.225;
    }
    return info;
}

// MS-02: Dock classic frosted capsule + authentic 22F76 Dock height, insets & corner radius
%hook SBHDefaultIconListLayoutProvider
- (void)configureRootFolderConfiguration:(id)config forScreenType:(unsigned long long)screenType layoutOptions:(unsigned long long)options {
    if (kIOS18RollbackEnabled && screenType == 21)
        IOS18RegularGrid21 = (options & 0x18) == 0;
    %orig(config, screenType, options);
    if (!kIOS18RollbackEnabled || !config || !IOS18ScreenHas26DockBloat(screenType)) return;
    id<IOS18DockVisualConfig> cfg = (id<IOS18DockVisualConfig>)config;
    if (![cfg respondsToSelector:@selector(dockViewHeight)] ||
        ![cfg respondsToSelector:@selector(setDockViewHeight:)]) return;
    double origH = [cfg dockViewHeight];
    UIEdgeInsets bgIns = [cfg respondsToSelector:@selector(dockBackgroundViewInsets)]
        ? [cfg dockBackgroundViewInsets] : UIEdgeInsetsZero;
    // Remove 23G90's extraDockPad (0x1c19e4c28: +0.1*iconH top & bottom) which does not exist in 22F76.
    // Determine exact regular/large icon height for this screenType (23G90 0x1c18050b4 + 0x1c18077b4).
    CGFloat iconH = 64.0;
    if ((options & 0x18) != 0) {
        iconH = (screenType == 21 || screenType == 20 || screenType == 24 || screenType == 25) ? 75.0 : 76.0;
    }
    CGFloat scale = [NSThread isMainThread] ? UIScreen.mainScreen.scale : 3.0;
    CGFloat extra = IOS18Compute26ExtraDockPad(iconH, scale);
    double targetH = origH - 2.0 * extra;
    if (screenType == 21 && !(options & 0x18)) {
        // 60 + 2 * (31 - 12) + 12 = 110, including the bottom margin.
        targetH = IOS18GridIconSide + 2.0 * (IOS18GridInset - 12.0) + 12.0;
    }
    if (extra > 1.0 && targetH >= iconH + bgIns.bottom + 24.0) {
        [cfg setDockViewHeight:targetH];
        static dispatch_once_t onceDockCfg;
        dispatch_once(&onceDockCfg, ^{
            double r = [cfg respondsToSelector:@selector(dockBackgroundViewCornerRadius)]
                ? [cfg dockBackgroundViewCornerRadius] : 0.0;
            IOS18AppendLog([NSString stringWithFormat:@"DockConfig22F76 st=%llu opt=0x%llx h=%.2f->%.2f extra=%.2f r=%.2f",
                screenType, options, origH, targetH, extra, r]);
        });
    }
}
- (id)makeLayoutForIconLocation:(NSString *)location {
    id layout = %orig(location);
    if (!kIOS18RollbackEnabled || !layout) return layout;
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
        static dispatch_once_t rootOnce, dockOnce;
        dispatch_once(dock ? &dockOnce : &rootOnce, ^{
            IOS18AppendLog([NSString stringWithFormat:@"Grid22F76 %@ icon=%.2f radius=%.2f inset=%.2f", location, info.size.width, info.continuousCornerRadius, ins.left]);
        });
        return layout;
    }
    if (!dock) return layout;
    // Remove 23G90's horizontal extraDockPad (0x1c1803bb8) so Dock icons align vertically with Home Screen columns
    if (extra > 1.0 && ins.left > extra + 12.0 && ins.right > extra + 12.0) {
        ins.left -= extra;
        ins.right -= extra;
        [cfg setPortraitLayoutInsets:ins];
        static dispatch_once_t onceDockIns;
        dispatch_once(&onceDockIns, ^{
            IOS18AppendLog([NSString stringWithFormat:@"DockListInsets22F76 st=%llu left=%.2f right=%.2f extra=%.2f",
                st, ins.left, ins.right, extra]);
        });
    }
    return layout;
}
%end

%hook SBHIconGridSizeClassIconImageInfoMap
- (struct IOS18IconImageInfo)iconImageInfoForGridSizeClass:(id)sizeClass {
    return IOS18NormalizeIconImageInfo(%orig(sizeClass));
}
%end

// Root grid creation can bypass makeLayoutForIconLocation:. Match the stock
// symmetric 85 px margins only, including configurations copied before display.
static UIEdgeInsets IOS18RegularPortraitInsets(UIEdgeInsets insets) {
    if (kIOS18RollbackEnabled && IOS18RegularGrid21 &&
        fabs(insets.left * 3.0 - 85.0) < 0.01 &&
        fabs(insets.right * 3.0 - 85.0) < 0.01) {
        insets.left = insets.right = IOS18GridInset;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            IOS18AppendLog(@"RootGrid22F76 portrait margin 85px -> 93px");
        });
    }
    return insets;
}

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
    if (kIOS18RollbackEnabled) return;
    %orig;
}
- (void)_updateCornerRadii {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        IOS18ApplyClassicFrostedContainer(bg, NO);
    }
}
- (void)_updateBackgroundUserInterfaceStyle {
    if (kIOS18RollbackEnabled) {
        UIView *bg = [self backgroundView];
        if (bg) {
            bg.overrideUserInterfaceStyle = adaptiveBlur ? UIUserInterfaceStyleUnspecified : UIUserInterfaceStyleLight;
            IOS18ApplyClassicFrostedContainer(bg, NO);
        }
        return;
    }
    %orig;
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = [self backgroundView];
    if (bg) {
        static dispatch_once_t onceDock;
        dispatch_once(&onceDock, ^{
            IOS18AppendLog([NSString stringWithFormat:@"[DockBG]\n%@", IOS18DescribeViewTree(bg, 0)]);
        });
        bg.overrideUserInterfaceStyle = adaptiveBlur ? UIUserInterfaceStyleUnspecified : UIUserInterfaceStyleLight;
        IOS18ApplyClassicFrostedContainer(bg, NO);
    }
}
%end

// MS-05: Home Screen Search Pill — restore 22F76 native MTMaterialView backgroundView lifecycle
%hook SBHSearchPillView
- (void)setBackgroundView:(UIView *)bg {
    %orig(bg);
    if (!kIOS18RollbackEnabled) return;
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
    if (!kIOS18RollbackEnabled) return;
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
    if (kIOS18RollbackEnabled && [self respondsToSelector:@selector(_updateBackgroundViewUserInterfaceStyle)]) {
        [self _updateBackgroundViewUserInterfaceStyle];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (kIOS18RollbackEnabled && [self respondsToSelector:@selector(_updateBackgroundViewUserInterfaceStyle)]) {
        [self _updateBackgroundViewUserInterfaceStyle];
    }
}
%end

%hook SBFolderScrollAccessoryView
- (void)setBackgroundView:(UIView *)bg {
    %orig(bg);
    if (!kIOS18RollbackEnabled || !bg) return;
    id pc = [self respondsToSelector:@selector(pageControl)] ? [self pageControl] : nil;
    if (pc && [pc respondsToSelector:@selector(_setPlatterBackgroundView:)]) {
        [(UIPageControl *)pc _setPlatterBackgroundView:bg];
    }
}
- (void)_updateGlassBackground {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
- (void)_updateGlassBackgroundAllowingGrouping:(BOOL)allowing {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
%end

// MS-05 / MS-06 / MS-08: Home screen material pills & buttons (Edit/Done buttons + classic Edit menu)
%hook SBHomeScreenMaterialView
- (id)_initWithFrame:(CGRect)frame
      backgroundView:(id)bgView
            material:(long long)material
          wantsGlass:(BOOL)wantsGlass
     foregroundImage:(id)fgImage
   wantsRimHighlight:(BOOL)wantsRimHighlight {
    if (kIOS18RollbackEnabled) {
        if (!bgView) bgView = IOS18NewComponentBackgroundView(0, nil);
        return %orig(frame, bgView, material, NO, fgImage, NO);
    }
    return %orig;
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = [self backgroundView];
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(self);
}
- (void)didMoveToWindow {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = [self backgroundView];
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(self);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = [self backgroundView];
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(self);
}
%end

%hook SBHomeScreenButton
- (id)_initWithFrame:(CGRect)frame
      backgroundView:(id)bgView
            material:(long long)material
          wantsGlass:(BOOL)wantsGlass
   wantsRimHighlight:(BOOL)wantsRimHighlight {
    if (kIOS18RollbackEnabled) {
        if (!bgView) bgView = IOS18NewComponentBackgroundView(0, nil);
        return %orig(frame, bgView, material, NO, NO);
    }
    return %orig;
}
- (BOOL)wantsGlass {
    return kIOS18RollbackEnabled ? NO : %orig;
}
- (BOOL)wantsRimHighlight {
    return kIOS18RollbackEnabled ? NO : %orig;
}
%end

%hook SBTitledHomeScreenButton
- (id)initWithFrame:(CGRect)frame material:(long long)material type:(long long)type content:(id)content {
    id obj = %orig(frame, material, type, content);
    if (kIOS18RollbackEnabled && obj) {
        UIButton *btn = (UIButton *)obj;
        btn.configuration = IOS18PlainButtonConfigFrom(btn.configuration);
        [btn setImage:nil forState:UIControlStateNormal];
    }
    return obj;
}
- (id)initWithFrame:(CGRect)frame backgroundView:(id)bgView type:(long long)type content:(id)content {
    id obj = %orig(frame, bgView, type, content);
    if (kIOS18RollbackEnabled && obj) {
        UIButton *btn = (UIButton *)obj;
        btn.configuration = IOS18PlainButtonConfigFrom(btn.configuration);
        [btn setImage:nil forState:UIControlStateNormal];
    }
    return obj;
}
- (void)setConfiguration:(UIButtonConfiguration *)config {
    if (kIOS18RollbackEnabled && config) {
        %orig(IOS18PlainButtonConfigFrom(config));
        return;
    }
    %orig(config);
}
- (void)setImage:(UIImage *)image forState:(UIControlState)state {
    if (kIOS18RollbackEnabled) {
        %orig(nil, state);
        return;
    }
    %orig(image, state);
}
- (void)setLegibilitySettings:(id)settings {
    %orig(settings);
    if (!kIOS18RollbackEnabled) return;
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
    if (kIOS18RollbackEnabled && style && [style respondsToSelector:@selector(setPreferredMenuMaterial:)]) {
        [(_UIContextMenuStyle *)style setPreferredMenuMaterial:nil];
    }
    return style;
}
%end

%hook _UIContextMenuPlatformMetrics
- (BOOL)prefersGlassAppearance {
    return kIOS18RollbackEnabled ? NO : %orig;
}
- (id)menuBackgroundEffect {
    id eff = %orig;
    if (kIOS18RollbackEnabled && (!eff || IOS18IsLiquidGlassEffect(eff))) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
    }
    return eff;
}
%end

%hook _UIContextMenuListView
- (void)_updateGlassBackgroundIfNeeded {
    if (kIOS18RollbackEnabled) {
        IOS18ClearViewGlass((UIView *)self);
        return;
    }
    %orig;
}
- (void)setPreferredMenuMaterial:(id)material {
    if (kIOS18RollbackEnabled) {
        %orig(nil);
        return;
    }
    %orig(material);
}
%end

// MS-03: Folders — restore native 22F76 MTMaterialView crossfade (closed 3x3 icon <-> expanded folder)
%hook SBFloatyFolderBackgroundClipView
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (kIOS18RollbackEnabled && obj) {
        IOS18ClearViewGlass((UIView *)obj);
    }
    return obj;
}
%end

%hook SBFolderBackgroundView
- (BOOL)usesGlass { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlass:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
- (void)updateGlass {
    if (kIOS18RollbackEnabled) {
        IOS18ClearViewGlass((UIView *)self);
        return;
    }
    %orig;
}
- (instancetype)initWithFrame:(CGRect)frame {
    id obj = %orig(frame);
    if (kIOS18RollbackEnabled && obj) {
        IOS18ClearViewGlass((UIView *)obj);
        IOS18EnsureFolderBackgroundMaterial((UIView *)obj);
    }
    return obj;
}
- (void)_setContinuousCornerRadius:(CGFloat)radius {
    %orig(radius);
    if (!kIOS18RollbackEnabled) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) IOS18SetContinuousCornerRadius(mt, radius);
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    v.layer.borderWidth = 0.0;
    v.layer.borderColor = NULL;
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
    if (!kIOS18RollbackEnabled) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) mt.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView((UIView *)self);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!kIOS18RollbackEnabled) return;
    UIView *mt = objc_getAssociatedObject(self, &kIOS18FolderBgMaterialKey);
    if (mt) mt.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView((UIView *)self);
}
%end

%hook SBFolderTitleTextField
- (void)setTextAlignment:(NSTextAlignment)alignment {
    if (kIOS18RollbackEnabled) {
        %orig(NSTextAlignmentCenter);
        return;
    }
    %orig(alignment);
}
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        ((UITextField *)self).textAlignment = NSTextAlignmentCenter;
    }
}
%end

%hook SBFolderIconImageView
- (BOOL)shouldHaveGlass { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)applyGlass { if (!kIOS18RollbackEnabled) %orig; }
- (void)setAllowsGlassGroupingOnMiniGridViews:(BOOL)allows {
    %orig(kIOS18RollbackEnabled ? NO : allows);
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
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
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(v);
}
- (void)didMoveToWindow {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(v);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    %orig(previousTraitCollection);
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(v);
}
- (void)updateBackgroundAppearance {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) bg.overrideUserInterfaceStyle = IOS18MaterialUserInterfaceStyleForView(v);
}
- (void)prepareForReuse {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = objc_getAssociatedObject(v, &kIOS18FolderIconBgKey);
    if (bg) bg.alpha = 1.0;
}
- (void)prepareToCrossfadeWithFloatyFolderView:(id)fv allowFolderInteraction:(BOOL)allow {
    %orig(fv, allow);
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    if (IOS18IsAppLibraryMiniFolderIconImageView(v)) {
        IOS18RemoveFolderIconBg(v);
        return;
    }
    UIView *bg = IOS18EnsureFolderIconBg(v);
    if (bg) {
        bg.alpha = 1.0;
        [v sendSubviewToBack:bg];
    }
}
- (void)setFloatyFolderCrossfadeFraction:(CGFloat)fraction {
    %orig(fraction);
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) bg.alpha = 1.0 - fraction;
}
- (void)setPageGridCornerRadius:(CGFloat)radius {
    %orig(radius);
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) IOS18SetContinuousCornerRadius(bg, radius);
}
- (void)cleanupAfterFloatyFolderCrossfade {
    %orig;
    if (!kIOS18RollbackEnabled) return;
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
        [v sendSubviewToBack:bg];
    }
}
- (void)setBackgroundAndIconGridImageAlpha:(CGFloat)alpha {
    %orig(alpha);
    if (!kIOS18RollbackEnabled) return;
    UIView *bg = objc_getAssociatedObject(self, &kIOS18FolderIconBgKey);
    if (bg) bg.alpha = alpha;
}
%end

// MS-07: App Library 2x2 category pods — keep pod background native, no duplicate crossfade blur
%hook SBHVisualStylingView
- (void)_updateVisualStyling {
    if (kIOS18RollbackEnabled && libraryExperiment) {
        UIView *v = (UIView *)self;
        NSString *name = NSStringFromClass(v.class);
        if ([name isEqualToString:@"SBHLibraryCategoryPodBackgroundView"]) {
            v.backgroundColor = UIColor.clearColor;
            v.opaque = NO;
            return;
        }
    }
    %orig;
}
%end

%hook SBHLibraryPodCrossfadeView
- (id)initWithBackgroundView:(UIView *)bgView podIconView:(UIView *)podIconView {
    if (kIOS18RollbackEnabled && bgView) {
        bgView.backgroundColor = [UIColor clearColor];
        if (!adaptiveBlur) bgView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    }
    return %orig(bgView, podIconView);
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    v.backgroundColor = [UIColor clearColor];
}
%end

%hook SBHLibraryCategoryPodBackgroundView
+ (id)visualStyleSetNameForUserInterfaceStyle:(long long)style {
    return %orig(kIOS18RollbackEnabled && !adaptiveBlur ? 1 : style);
}
%end

%hook SBFolderView
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook SBFolderController
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook SBFolderControllerConfiguration
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

// MS-01: App Icons & Home Screen Glass Group suppression + authentic iOS 18.5 icon artwork
%hook SBIcon
- (BOOL)allowsGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBLeafIcon
- (BOOL)supportsIconLayers { return kIOS18RollbackEnabled ? NO : %orig; }
- (id)makeIconImageWithInfo:(struct IOS18IconImageInfo)info traitCollection:(id)collection context:(id)context options:(unsigned long long)options {
    UIImage *img = %orig(info, collection, context, options);
    return IOS18IconOverrideForIcon(self, img, YES, collection);
}
%end

%hook SBIconImageView
+ (BOOL)allowsImageLayer { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setIconImageInfo:(struct IOS18IconImageInfo)info {
    %orig(IOS18NormalizeIconImageInfo(info));
}
- (BOOL)shouldDisplayImageLayer { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)prefersFlatImageLayers { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)setPrefersFlatImageLayers:(BOOL)prefers { %orig(kIOS18RollbackEnabled ? YES : prefers); }
- (BOOL)isGlassHidden { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)setGlassHidden:(BOOL)hidden { %orig(kIOS18RollbackEnabled ? YES : hidden); }
- (void)applyOrRemoveGlassIfNecessary { if (!kIOS18RollbackEnabled) %orig; }
- (BOOL)shouldBoostGlassWhitePoint { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)shouldHaveGlass { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
- (void)applyGlass { if (!kIOS18RollbackEnabled) %orig; }
- (void)setDisplayedImage:(UIImage *)image {
    if (kIOS18RollbackEnabled && image) {
        id app = [(id<IOS18IconTraits>)self respondsToSelector:@selector(effectiveIconImageAppearance)]
            ? [(id<IOS18IconTraits>)self effectiveIconImageAppearance] : nil;
        if ([(id)self isKindOfClass:NSClassFromString(@"SBHClockApplicationIconImageView")]) {
            UIImage *face = IOS18ClassicClockFaceImage(image.size, image.scale, IOS18WantsDark(app));
            if (face) { %orig(face); return; }
        } else if ([(id)self respondsToSelector:@selector(icon)]) {
            id icon = [(id<IOS18IconIdentity>)self icon];
            UIImage *over = IOS18IconOverrideForIcon(icon, image, YES, app);
            if (over) { %orig(over); return; }
        }
    }
    %orig(image);
}
- (void)updateImageContentsWithImage:(UIImage *)image imageAppearance:(id)appearance animated:(BOOL)animated shouldClearDisplayedLayer:(BOOL)layer {
    if (kIOS18RollbackEnabled && image) {
        if ([(id)self isKindOfClass:NSClassFromString(@"SBHClockApplicationIconImageView")]) {
            UIImage *face = IOS18ClassicClockFaceImage(image.size, image.scale, IOS18WantsDark(appearance));
            if (face) { %orig(face, appearance, animated, YES); return; }
        } else if ([(id)self respondsToSelector:@selector(icon)]) {
            id icon = [(id<IOS18IconIdentity>)self icon];
            UIImage *over = IOS18IconOverrideForIcon(icon, image, YES, appearance);
            if (over) { %orig(over, appearance, animated, YES); return; }
        }
    }
    %orig(image, appearance, animated, layer);
}
%end

%hook SBHIconImageCache
- (id)imageForIcon:(id)icon imageAppearance:(id)appearance options:(unsigned long long)options {
    UIImage *img = %orig(icon, appearance, options);
    return IOS18IconOverrideForIcon(icon, img, YES, appearance);
}
- (id)realImageForIcon:(id)icon imageAppearance:(id)appearance options:(unsigned long long)options {
    UIImage *img = %orig(icon, appearance, options);
    return IOS18IconOverrideForIcon(icon, img, YES, appearance);
}
- (id)cachedImageForIcon:(id)icon imageAppearance:(id)appearance options:(unsigned long long)options {
    UIImage *img = %orig(icon, appearance, options);
    return IOS18IconOverrideForIcon(icon, img, YES, appearance);
}
- (id)imageForIcon:(id)icon compatibleWithTraitCollection:(id)collection options:(unsigned long long)options {
    UIImage *img = %orig(icon, collection, options);
    return IOS18IconOverrideForIcon(icon, img, YES, collection);
}
- (id)realImageForIcon:(id)icon compatibleWithTraitCollection:(id)collection options:(unsigned long long)options {
    UIImage *img = %orig(icon, collection, options);
    return IOS18IconOverrideForIcon(icon, img, YES, collection);
}
- (id)cachedImageForIcon:(id)icon compatibleWithTraitCollection:(id)collection options:(unsigned long long)options {
    UIImage *img = %orig(icon, collection, options);
    return IOS18IconOverrideForIcon(icon, img, YES, collection);
}
- (id)unmaskedImageForIcon:(id)icon options:(unsigned long long)options {
    UIImage *img = %orig(icon, options);
    return IOS18IconOverrideForIcon(icon, img, NO, nil);
}
- (id)cachedUnmaskedImageForIcon:(id)icon {
    UIImage *img = %orig(icon);
    return IOS18IconOverrideForIcon(icon, img, NO, nil);
}
%end

%hook SBHClockApplicationIconImageView
+ (id)hoursMinutesHandColorWithImageAppearance:(id)appearance {
    if (kIOS18RollbackEnabled) {
        return IOS18WantsDark(appearance) ? [UIColor whiteColor] : [UIColor blackColor];
    }
    return %orig(appearance);
}
- (id)contentsImage {
    UIImage *orig = %orig;
    if (!kIOS18RollbackEnabled) return orig;
    CGSize sz = (orig && orig.size.width >= 16.0) ? orig.size : ((UIView *)self).bounds.size;
    CGFloat sc = (orig && orig.scale >= 1.0) ? orig.scale : 3.0;
    id app = [(id<IOS18IconTraits>)self respondsToSelector:@selector(effectiveIconImageAppearance)]
        ? [(id<IOS18IconTraits>)self effectiveIconImageAppearance] : nil;
    return IOS18ClassicClockFaceImage(sz, sc, IOS18WantsDark(app)) ?: orig;
}
%end

%hook SBHIconImageAppearance
- (BOOL)hasGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBHIconImageStyleConfiguration
- (BOOL)hasGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBIconListView
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook SBHomeScreenView
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook SBHomeScreenViewController
- (BOOL)usesGlassGroup { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassGroup:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

// MS-04 / MS-11: Widgets & Widget Gallery glass grouping + border suppression
%hook SBHMultiplexingWrapperGlassBackgroundView
- (BOOL)hasVisibleGlass { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setHasVisibleGlass:(BOOL)has { %orig(kIOS18RollbackEnabled ? NO : has); }
- (void)updateGlassVisibility:(BOOL)visible { %orig(kIOS18RollbackEnabled ? NO : visible); }
- (void)_updateGlassAppearance {
    if (kIOS18RollbackEnabled) {
        ((UIView *)self).hidden = YES;
        ((UIView *)self).alpha = 0.0;
        return;
    }
    %orig;
}
%end

%hook SBIconView
- (BOOL)isIconImageGlassHidden { return kIOS18RollbackEnabled ? YES : %orig; }
- (BOOL)iconImageAllowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)_applyGlassGroupingEnabledState { if (!kIOS18RollbackEnabled) %orig; }
%end

%hook SBHWidgetContainerViewController
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
%end

%hook SBHWidgetStackViewController
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
%end

%hook SBHAddWidgetSheetConfiguration
- (BOOL)wantsGlassGroupAppliedToGalleryContents { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setWantsGlassGroupAppliedToGalleryContents:(BOOL)wants { %orig(kIOS18RollbackEnabled ? NO : wants); }
%end

%hook SBHWidgetStyleManager
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
%end

%hook SBHPageManagementCellViewController
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
%end

%hook SBHMultiplexingWrapperViewController
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
%end

%end // SpringBoardHomeClassic

@interface PREditorRootViewController : UIViewController
- (UIView *)titleResizeHandle;
@end

// ============================================================================
// 4. Lock Screen & PosterBoard (CoverSheet + PosterKit) iOS 18.5 Restoration
// ============================================================================
@protocol IOS18ClockFonts
- (UIFont *)baseFont;
- (UIFont *)primaryFont;
@end
%group CoverSheetPosterClassic

// PB-01: Lock Screen Clock (classic Solid/translucent style + disable Adaptive stretch + iOS 18.5 font size)
%hook CSAdaptiveFontProvider
+ (double)minimumFontSizeWithPortrait:(BOOL)portrait deviceCategory:(unsigned long long)category {
    double origVal = %orig(portrait, category);
    if (kIOS18RollbackEnabled && portrait) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)maximumFontSizeWithPortrait:(BOOL)portrait deviceCategory:(unsigned long long)category {
    double origVal = %orig(portrait, category);
    if (kIOS18RollbackEnabled && portrait) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
%end

%hook CSProminentLayoutController
+ (double)_timeElementFontSize {
    double origVal = %orig;
    if (kIOS18RollbackEnabled) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_minimumTimeElementFontSize {
    double origVal = %orig;
    if (kIOS18RollbackEnabled) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_maximumTimeElementFontSize {
    double origVal = %orig;
    if (kIOS18RollbackEnabled) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)fontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (kIOS18RollbackEnabled && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)minimumAdaptiveFontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (kIOS18RollbackEnabled && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)maximumAdaptiveFontSizeForElementType:(unsigned long long)type isLandscapeVariant:(BOOL)variant {
    double origVal = %orig(type, variant);
    if (kIOS18RollbackEnabled && !variant && origVal >= 100.0) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0) return target;
    }
    return origVal;
}
+ (double)_subtitleElementBoundingTopY {
    double origVal = %orig;
    if (kIOS18RollbackEnabled && IOS18TargetPortraitClockFontSize() == 100.0) return 71.0;
    return origVal;
}
+ (double)_timeElementBoundingTopY {
    double origVal = %orig;
    if (kIOS18RollbackEnabled && IOS18TargetPortraitClockFontSize() == 100.0) return 95.666666;
    return origVal;
}
+ (double)complicationElementBoundingTopY {
    double origVal = %orig;
    if (kIOS18RollbackEnabled && IOS18TargetPortraitClockFontSize() == 100.0) return 211.0;
    return origVal;
}
%end

%hook CSProminentTimeView
- (void)layoutSubviews {
    %orig;
    // Keep the system frame for widgets and transitions. The reference clock
    // starts at row 361 vs 340 on the 393 x 852 @3x non-adaptive layout.
    UIView *clock = (UIView *)self;
    CATransform3D shift = CATransform3DScale(CATransform3DMakeTranslation(0, 7 + 0.5/3, 0), 521.0/515, 215.0/214, 1);
    CATransform3D current = clock.layer.sublayerTransform;
    static char adjustedClock;
    BOOL adjusted = objc_getAssociatedObject(clock, &adjustedClock) != nil;
    BOOL portrait = kIOS18RollbackEnabled && IOS18TargetPortraitClockFontSize() == 100.0;
    if (portrait && CATransform3DIsIdentity(current)) {
        clock.layer.sublayerTransform = shift;
        objc_setAssociatedObject(clock, &adjustedClock, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (!portrait && adjusted) {
        if (CATransform3DEqualToTransform(current, shift))
            clock.layer.sublayerTransform = CATransform3DIdentity;
        objc_setAssociatedObject(clock, &adjustedClock, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!traceMetrics || ![NSThread isMainThread]) return;
    UIView *v = (UIView *)self;
    if (!v.window) return;
    static NSUInteger remaining = 24;
    if (!remaining) return;
    remaining--;
    UIFont *base = [(id<IOS18ClockFonts>)self baseFont];
    UIFont *primary = [(id<IOS18ClockFonts>)self primaryFont];
    IOS18AppendLog([NSString stringWithFormat:@"clock frame=%@ screen=%@ scale=%.1f base=%.3f primary=%.3f",
        NSStringFromCGRect([v convertRect:v.bounds toView:v.window]),
        NSStringFromCGSize(v.window.bounds.size), v.window.screen.scale, base.pointSize, primary.pointSize]);
}
- (id)initWithDate:(id)date baseFont:(UIFont *)baseFont textColor:(id)color {
    if (kIOS18RollbackEnabled && baseFont) {
        return %orig(date, IOS18CalibrateClockFont(baseFont), color);
    }
    return %orig;
}
- (void)setBaseFont:(UIFont *)baseFont {
    if (kIOS18RollbackEnabled && baseFont) {
        %orig(IOS18CalibrateClockFont(baseFont));
        return;
    }
    %orig(baseFont);
}
- (BOOL)usesGlassMaterial { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
- (BOOL)supportsAdaptiveTextHeight { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAdaptiveTextHeight:(double)height {
    if (kIOS18RollbackEnabled) {
        %orig(0.0);
        return;
    }
    %orig(height);
}
%end

%hook CSProminentTextElementView
- (void)setPrimaryFont:(UIFont *)font {
    if (kIOS18RollbackEnabled && font &&
        [(id)self isKindOfClass:NSClassFromString(@"CSProminentTimeView")]) {
        CGFloat target = IOS18TargetPortraitClockFontSize();
        if (target > 0.0 && font.pointSize >= 105.0 &&
            !objc_getAssociatedObject(font, &kIOS18ScaledFontKey)) {
            UIFont *scaled = [font fontWithSize:target];
            if (scaled) {
                objc_setAssociatedObject(scaled, &kIOS18ScaledFontKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (traceMetrics) {
                    static NSUInteger clamped = 0;
                    if (clamped < 12) {
                        clamped++;
                        IOS18AppendLog([NSString stringWithFormat:@"primaryFont clamped %.3f -> %.3f (%@)",
                            font.pointSize, scaled.pointSize, scaled.fontName]);
                    }
                }
                %orig(scaled);
                return;
            }
        }
    }
    %orig(font);
}
- (BOOL)usesGlassMaterial { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook CSProminentDisplayViewController
- (BOOL)_allowsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)_shouldAllowGlassMaterials { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)supportsAdaptiveTimeTextHeight { return kIOS18RollbackEnabled ? NO : %orig; }
- (double)adaptiveTimeTextHeight { return kIOS18RollbackEnabled ? 0.0 : %orig; }
%end

// PB-01 / PB-02: PosterBoard & Poster Extensions — disable Adaptive Time resize handle
// and restore classic iOS 18 top widget row placement (below clock instead of bottom)
%hook PRPosterEnvironmentImpl
- (BOOL)isAdaptiveTimeDisabled { return kIOS18RollbackEnabled ? YES : %orig; }
- (unsigned long long)effectiveMotionEffectsMode { return kIOS18RollbackEnabled ? 0 : %orig; }
%end

%hook _PRPosterEnvironmentSnapshot
- (unsigned long long)effectiveMotionEffectsMode { return kIOS18RollbackEnabled ? 0 : %orig; }
%end

%hook PRImmutablePosterRenderingConfiguration
- (BOOL)areMotionEffectsDisabled { return kIOS18RollbackEnabled ? YES : %orig; }
%end

%hook PRMutablePosterRenderingConfiguration
- (BOOL)areMotionEffectsDisabled { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)setMotionEffectsDisabled:(BOOL)disabled { %orig(kIOS18RollbackEnabled ? YES : disabled); }
%end

%hook PRPosterPreferencesImpl
- (long long)adaptiveTimeMode { return kIOS18RollbackEnabled ? 0 : %orig; }
- (void)setAdaptiveTimeMode:(long long)mode { %orig(kIOS18RollbackEnabled ? 0 : mode); }
- (double)maximumAdaptiveTimeHeight { return kIOS18RollbackEnabled ? 0.0 : %orig; }
- (void)setMaximumAdaptiveTimeHeight:(double)h { %orig(kIOS18RollbackEnabled ? 0.0 : h); }
- (unsigned long long)supportedMotionEffectsMode { return kIOS18RollbackEnabled ? 0 : %orig; }
- (void)setSupportedMotionEffectsMode:(unsigned long long)mode { %orig(kIOS18RollbackEnabled ? 0 : mode); }
- (BOOL)areMotionEffectsEnabled { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setMotionEffectsEnabled:(BOOL)enabled { %orig(kIOS18RollbackEnabled ? NO : enabled); }
- (void)updateMotionEffectsEnabled:(BOOL)enabled { %orig(kIOS18RollbackEnabled ? NO : enabled); }
%end

%hook PREditor
- (BOOL)isAdaptiveTimeHeightUserConfigured { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAdaptiveTimeHeightUserConfigured:(BOOL)v { %orig(kIOS18RollbackEnabled ? NO : v); }
- (BOOL)isComplicationRowAtBottom { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setComplicationRowAtBottom:(BOOL)bottom { %orig(kIOS18RollbackEnabled ? NO : bottom); }
- (unsigned long long)supportedMotionEffectsMode { return kIOS18RollbackEnabled ? 0 : %orig; }
- (unsigned long long)effectiveMotionEffectsMode { return kIOS18RollbackEnabled ? 0 : %orig; }
- (BOOL)areMotionEffectsDisabled { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)_toggleMotionEffects { if (!kIOS18RollbackEnabled) %orig; }
%end

%hook PREditorRootViewController
- (BOOL)isComplicationRowAtBottom { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setComplicationRowAtBottom:(BOOL)bottom { %orig(kIOS18RollbackEnabled ? NO : bottom); }
- (void)setTimeResizeGestureActive:(BOOL)active { %orig(kIOS18RollbackEnabled ? NO : active); }
- (void)_titleViewResizeGestureDidUpdate:(id)gesture {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
- (void)setTitleResizeHandle:(UIView *)handle {
    %orig(handle);
    if (kIOS18RollbackEnabled && handle) {
        handle.hidden = YES;
        handle.alpha = 0.0;
        handle.userInteractionEnabled = NO;
    }
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    if ([self respondsToSelector:@selector(titleResizeHandle)]) {
        UIView *handle = [self titleResizeHandle];
        if (handle) {
            handle.hidden = YES;
            handle.alpha = 0.0;
            handle.userInteractionEnabled = NO;
        }
    }
}
%end

%hook PRPosterComplicationLayout
- (BOOL)complicationsUseBottomLayout { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setComplicationsUseBottomLayout:(BOOL)bottom { %orig(kIOS18RollbackEnabled ? NO : bottom); }
%end

// PB-03: Lock Screen Bottom Quick Action Buttons (Flashlight / Camera classic frosted circles)
// Keep the edge insets and separate touch outsets computed by CSQuickActionsView.
// 23G90 adds 8 pt to the 22F76 phone diameters. Leave unknown sizes alone.
@protocol IOS18QuickActionNames <NSObject>
- (NSString *)symbolName;
- (NSString *)actionIdentifier;
@end

static const CGFloat IOS18TorchScale = 0.944;
static CGFloat IOS18ActionFactor(id item) {
    CGFloat scale = 1;
    if (!kIOS18RollbackEnabled || IOS18TargetPortraitClockFontSize() != 100.0) return scale;
    id<IOS18QuickActionNames> action = item;
    NSString *name = NSStringFromClass([item class]);
    NSString *symbol = [action respondsToSelector:@selector(symbolName)] ? [action symbolName] : nil;
    NSString *identifier = [action respondsToSelector:@selector(actionIdentifier)] ? [action actionIdentifier] : nil;
    BOOL torch = [name containsString:@"Flashlight"] || [symbol hasPrefix:@"flashlight."] ||
        ([identifier isKindOfClass:NSString.class] && [identifier localizedCaseInsensitiveContainsString:@"flashlight"]);
    BOOL camera = [name containsString:@"Camera"] || [symbol isEqualToString:@"camera.fill"] ||
        ([identifier isKindOfClass:NSString.class] && [identifier localizedCaseInsensitiveContainsString:@"camera"]);
    // Ratios measured against the visible SF Symbol contours at 3x.
    if (torch) return scale * IOS18TorchScale;
    if (camera) return scale * 0.897;
    return scale;
}

%hook CSQuickAction
- (CGFloat)symbolScaleValue {
    return %orig * IOS18ActionFactor(self);
}
%end

%hook CSQuickActionsButton
- (UIView *)_createButtonGlyphForAction:(id)action {
    UIView *glyph = %orig;
    CGFloat factor = IOS18ActionFactor(action);
    if ([glyph isKindOfClass:UIView.class] && factor != 1 &&
        CATransform3DIsIdentity(glyph.layer.sublayerTransform))
        glyph.layer.sublayerTransform = CATransform3DMakeTranslation(0, factor == IOS18TorchScale ? -0.5 : -1.0/3, 0);
    return glyph;
}
+ (CGFloat)buttonDiameter {
    CGFloat diameter = %orig;
    if (kIOS18RollbackEnabled && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        (diameter == 58.0 || diameter == 63.0)) return diameter - 8.0;
    return diameter;
}
%end

%hook CSProminentButtonControl
- (BOOL)usesGlassMaterial { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUsesGlassMaterial:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

%hook CSProminentButtonsView
// CoverSheetKit lays out the circular backgrounds independently of the glyphs.
// The category-specific edge insets match 22F76. Let _layoutButtons position
// both controls from those edges, including in mirrored layouts.
+ (CGFloat)_buttonDiameter {
    CGFloat diameter = %orig;
    if (!kIOS18RollbackEnabled || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone)
        return diameter;
    if (diameter == 58.0) return 50.0;
    if (diameter == 64.0) return 55.0;
    return diameter;
}
- (BOOL)_glassAppearanceEnabled { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)isUsingGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setIsUsingGlassAppearance:(BOOL)uses { %orig(kIOS18RollbackEnabled ? NO : uses); }
%end

// PB-03 / PB-06: CoverSheet glass backdrop & transition rollback
%hook CSCoverSheetViewController
- (BOOL)_shouldAllowGlassCoverSheet { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook CSCoverSheetTransitionSettings
- (BOOL)supportsGlassEffects { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setSupportsGlassEffects:(BOOL)supports { %orig(kIOS18RollbackEnabled ? NO : supports); }
%end

// PB-04 / PB-05: PosterBoard Editor glass style palette suppression (non-destructive)
%end // CoverSheetPosterClassic

// PB-07: Lock Screen Passcode Background & Number Pad (SpringBoard only)
%group PasscodeClassic

%hook CSCoverSheetViewController
- (void)setPasscodeLockVisible:(BOOL)visible animated:(BOOL)animated showBackground:(BOOL)showBackground completion:(id)completion {
    if (kIOS18RollbackEnabled && visible) {
        showBackground = YES;
    }
    %orig(visible, animated, showBackground, completion);
}
- (void)setPasscodeLockVisible:(BOOL)visible animated:(BOOL)animated showBackground:(BOOL)showBackground forceBiometricPresentation:(BOOL)forceBiometric completion:(id)completion {
    if (kIOS18RollbackEnabled && visible) {
        showBackground = YES;
    }
    %orig(visible, animated, showBackground, forceBiometric, completion);
}
%end

%hook CSPasscodeViewController
- (instancetype)initWithOptions:(NSUInteger)options {
    if (kIOS18RollbackEnabled) {
        // Bit 1 (0x2) in 23G90 CSPasscodeViewController -loadView skips creating
        // CSPasscodeBackgroundView (dashBoardPasscodeBackground blur). Clear it so
        // the classic iOS 18.5 frosted blur background is always created.
        options &= ~(NSUInteger)2;
    }
    return %orig(options);
}
%end

%hook SBUIPasscodeLockViewWithKeypad
+ (BOOL)providesDimmingByDefault { return kIOS18RollbackEnabled ? NO : %orig; }
- (instancetype)initWithLightStyle:(BOOL)light providesDimming:(BOOL)dimming {
    return %orig(light, kIOS18RollbackEnabled ? NO : dimming);
}
%end

%hook SBUIPasscodeLockNumberPad
+ (BOOL)canUseGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBGlassPasscodeNumberPadButton
+ (BOOL)isUsingGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBGlassLightPasscodeNumberPadButton
+ (BOOL)isUsingGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook CSPasscodeBackgroundView
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    IOS18ClearViewGlass(v);
    for (UIView *sub in v.subviews) {
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Glass"] || [cls containsString:@"Rim"] || [cls containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
}
%end

%hook UIScreen
- (NSInteger)screenSizeCategory {
    NSInteger orig = %orig;
    return kIOS18RollbackEnabled ? IOS18FixScreenSizeCategory((UIScreen *)self, orig) : orig;
}
%end

%end // PasscodeClassic
// PosterKit 23G90. Keep the source palette and selection indices intact.
@interface PREditingContentStylePickerComponentViewController : UIViewController
- (id)itemStyleControl;
- (id)frostLevelSliderView;
@end
%group ClassicPicker
%hook PREditingContentStylePickerComponentViewController
- (BOOL)_showsFrostLevelSliderForSelectedStyle { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)updateFrostLevelSliderVisibility:(BOOL)visibility { %orig(kIOS18RollbackEnabled ? NO : visibility); }
- (void)viewDidLayoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    if ([self respondsToSelector:@selector(itemStyleControl)]) {
        id control = [self itemStyleControl];
        Class segment = NSClassFromString(@"PUIStylePickerSegmentedControl");
        if (segment && [control isKindOfClass:segment]) {
            UISegmentedControl *v = (UISegmentedControl *)control;
            if (v.numberOfSegments == 2) {
                if (!v.hidden) v.hidden = YES;
                if (traceMetrics) {
                    static dispatch_once_t once;
                    dispatch_once(&once, ^{ IOS18AppendLog(@"picker hidden itemStyleControl segments=2"); });
                }
            }
        }
    }
    if ([self respondsToSelector:@selector(frostLevelSliderView)]) {
        id slider = [self frostLevelSliderView];
        if ([slider isKindOfClass:[UIView class]]) {
            UIView *sv = (UIView *)slider;
            if (!sv.hidden) sv.hidden = YES;
            sv.alpha = 0.0;
            if (traceMetrics) {
                static dispatch_once_t onceFrost;
                dispatch_once(&onceFrost, ^{ IOS18AppendLog(@"picker hidden frostLevelSliderView"); });
            }
        }
    }
}
- (void)updateEditingContentStyleItemsWithGlassSelectionEnabled:(BOOL)enabled {
    %orig(kIOS18RollbackEnabled ? NO : enabled);
}
%end

%hook PREditingPosterContentStyleCoordinator
- (id)itemViewWithGlassStyleApplied:(BOOL)applied {
    return %orig(kIOS18RollbackEnabled ? NO : applied);
}
- (void)setVariation:(double)variation glassStyleApplied:(BOOL)applied {
    %orig(variation, kIOS18RollbackEnabled ? NO : applied);
}
%end
%end

%group MixedPaletteOnly
%hook PREditorContentStylePalette
- (id)styles {
    id source = %orig;
    if (!filterPalette || ![source isKindOfClass:NSArray.class]) return source;
    Class glass = NSClassFromString(@"PRPosterContentGlassMaterialStyle");
    if (!glass) return source;
    NSMutableArray *keep = [NSMutableArray array];
    for (id item in source) {
        if (![item isKindOfClass:glass]) [keep addObject:item];
    }
    if (!keep.count || keep.count == [(NSArray *)source count]) return source;
    return [keep copy];
}
%end
%end
%group PaletteAppearance
%hook PREditorContentStylePalette
- (BOOL)displayingGlassStyles { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentCustomStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentDiscreteColorsStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentGradientStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentVibrantMaterialStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentGlassMaterialStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentVibrantMonochromeStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PRPosterContentLUTStyle
- (BOOL)supportsGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%end // PaletteAppearance

@interface MRUCoverSheetViewController : UIViewController
@end

@interface MRUNowPlayingContainerView : UIView
- (UIView *)backgroundView;
@end

#import "ControlCenter.h"

%group ControlCenterClassic

// Keep the overlay's presentation weighting, geometry and accessibility handling.
%hook CCUIOverlayBackgroundView
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    MTMaterialView *backdrop = [self materialView];
    if ([backdrop.recipeName isEqualToString:@"overlayBackground"]) {
        Class factory = NSClassFromString(@"CCUIControlCenterMaterialView");
        if ([factory respondsToSelector:@selector(_controlCenterBackgroundRecipe)])
            backdrop.recipe = [factory _controlCenterBackgroundRecipe];
    }
}
%end

// 22F76 modulesBackground. Change only the known 23G90 filter pair.
%hook MTRecipeMaterialSettings
- (id)initWithRecipeName:(id)name andDescription:(id)desc descendantDescriptions:(id)children bundle:(id)bundle {
    if (kIOS18RollbackEnabled && [name isEqual:@"modulesBackground"] && [desc isKindOfClass:NSDictionary.class]) {
        NSDictionary *base = ((NSDictionary *)desc)[@"baseMaterial"];
        NSDictionary *filter = [base isKindOfClass:NSDictionary.class] ? base[@"materialFiltering"] : nil;
        if ([filter isKindOfClass:NSDictionary.class] && [filter[@"blurRadius"] isEqual:@25] &&
            [filter[@"zoom"] isKindOfClass:NSNumber.class] && fabs([filter[@"zoom"] doubleValue] - 0.04) < 0.00001) {
            NSMutableDictionary *settings = [filter mutableCopy];
            settings[@"blurRadius"] = @30;
            settings[@"zoom"] = @0.05;
            NSMutableDictionary *material = [base mutableCopy];
            material[@"materialFiltering"] = settings;
            NSMutableDictionary *recipe = [desc mutableCopy];
            recipe[@"baseMaterial"] = material;
            static dispatch_once_t once;
            dispatch_once(&once, ^{ IOS18AppendLog(@"CC58 modulesBackground: blur 30, zoom 0.05"); });
            return %orig(name, recipe, children, bundle);
        }
    }
    return %orig;
}
%end

// Only the two changed filters, before CoreMaterial resolves the style set.
%hook MTVisualStyleSet
- (id)initWithName:(id)name visualStyleSetDescription:(id)desc andDescendantDescriptions:(id)children {
    if (kIOS18RollbackEnabled && [name isEqual:@"moduleFill"] && [desc isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *root = [desc mutableCopy];
        NSMutableDictionary *styles = [root[@"styles"] mutableCopy];
        NSMutableDictionary *highlight = [styles[@"moduleHighlight"] mutableCopy];
        NSMutableDictionary *off = [styles[@"moduleItemOff"] mutableCopy];
        NSMutableDictionary *filter = [highlight[@"filtering"] mutableCopy];
        NSMutableDictionary *props = [filter[@"filterProperties"] mutableCopy];
        if (props && off) {
            [props removeObjectForKey:@"inputBackdropAware"];
            filter[@"filterProperties"] = props;
            highlight[@"filtering"] = filter;
            off[@"filtering"] = @[
                @{@"filterType":@"colorSaturate", @"filterProperties":@{@"inputAmount":@1.5}},
                @{@"filterType":@"colorBrightness", @"filterProperties":@{@"inputAmount":@0.12}}
            ];
            styles[@"moduleHighlight"] = highlight;
            styles[@"moduleItemOff"] = off;
            root[@"styles"] = styles;
            desc = root;
        }
    }
    return %orig(name, desc, children);
}
%end

// vPhone has no physical backlight. Keep the display controller's availability
// and interaction flags intact while rendering its native highlight at full weight.
%hook CCUIContinuousSliderView

// DisplayModule 23G90 0x2a7a20e00 returns elasticContentView as its
// platter. Its material is a descendant of the slider, not an ancestor.
- (void)applyContinuousSliderCornerRadius:(CGFloat)radius {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *track = [self elasticContentView];
    UIView *material = objc_getAssociatedObject(track, &ccMaterialKey);
    if (!material) return;
    material.layer.cornerCurve = kCACornerCurveContinuous;
    material.layer.cornerRadius = radius;
    material.clipsToBounds = YES;
}
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *track = [self elasticContentView];
    UIView *material = objc_getAssociatedObject(track, &ccMaterialKey);
    if (!material) return;
    material.frame = track.bounds;
    material.layer.cornerCurve = kCACornerCurveContinuous;
    material.layer.cornerRadius = MIN([self continuousSliderCornerRadius],
        MIN(track.bounds.size.width, track.bounds.size.height) * 0.5);
    material.clipsToBounds = YES;
}
- (void)didMoveToWindow {
    %orig;
    if (kIOS18RollbackEnabled && self.window && IOS18DisplaySlider(self))
        [self applyInoperativeAppearance:NO];
}
- (void)applyInoperativeAppearance:(BOOL)inactive {
    %orig(kIOS18RollbackEnabled && inactive && IOS18DisplaySlider(self) ? NO : inactive);
}
%end

// 23G90 redirects these five entry points to _blankMaterialView.
%hook CCUIControlCenterMaterialView
+ (long long)_controlCenterModulesRecipe {
    if (kIOS18RollbackEnabled && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) return 4;
    return %orig;
}
+ (id)secondaryMaterialView { return kIOS18RollbackEnabled ? [self _tertiaryView] : %orig; }
// Direct 23G90 callers include CCUIRoundButton and CCUIMenuModuleViewController.
+ (id)_blankMaterialView { return kIOS18RollbackEnabled ? [self _darkMaterialView] : %orig; }
+ (id)controlCenterModuleBackgroundMaterial { return kIOS18RollbackEnabled ? [self _moduleBackgroundMaterialView] : %orig; }
+ (id)controlCenterDarkMaterial { return kIOS18RollbackEnabled ? [self _darkMaterialView] : %orig; }
+ (id)controlCenterLightFill { return kIOS18RollbackEnabled ? [self _lightFillView] : %orig; }
+ (id)controlCenterTertiaryMaterial { return kIOS18RollbackEnabled ? [self _tertiaryView] : %orig; }
+ (id)controlCenterTertiaryCapturingMaterial { return kIOS18RollbackEnabled ? [self _tertiaryMaterialView] : %orig; }
%end

%hook CCUIContentModuleContentContainerView
- (void)_configureGlass {
    if (!kIOS18RollbackEnabled || !IOS18ModuleMaterial(self, ![self moduleProvidesOwnPlatter])) %orig;
}
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        IOS18InstallMediaLayout();
        IOS18ModuleMaterial(self, ![self moduleProvidesOwnPlatter]);
    }
}
%end

%hook CCUIContentModuleContainerViewController
- (void)_applyTreatmentToContainerView:(UIView *)platter {
    if (!kIOS18RollbackEnabled || !IOS18ModuleMaterial(platter, YES)) %orig;
}
%end

%hook CCUIControlTemplateView
- (void)layoutSubviews {
    %orig;
    UIView *view = (UIView *)self;
    if (kIOS18RollbackEnabled && objc_getAssociatedObject(view, &ccMaterialKey))
        IOS18ModuleMaterial(view, YES);
}
%end

%hook CCUIControlHostView
- (void)layoutSubviews {
    %orig;
    UIView *host = ((UIView *)self).superview;
    if (!kIOS18RollbackEnabled || !host || host.class != UIView.class) return;
    for (UIView *v = host.superview; v; v = v.superview) {
        if (![NSStringFromClass(v.class) hasSuffix:@"GalleryIconView"]) continue;
        if (([host respondsToSelector:@selector(ccui_hasGlass)] && [host ccui_hasGlass]) ||
            objc_getAssociatedObject(host, &ccMaterialKey)) {
            if (IOS18ModuleMaterial(host, YES)) host.backgroundColor = UIColor.clearColor;
        }
        break;
    }
}
%end

%hook CCUIAccessoryButton
- (void)layoutSubviews {
    %orig;
    UIView *button = (UIView *)self;
    if (!kIOS18RollbackEnabled || !button.superview || button.bounds.size.height <= 0 ||
        button.bounds.size.width <= 2 * button.bounds.size.height ||
        [button.superview isKindOfClass:NSClassFromString(@"CCUIHeaderPocketView")]) return;
    UIView *material = objc_getAssociatedObject(button, &ccFooterKey);
    if (!material) {
        material = IOS18NewCCMaterial();
        if (!material) return;
        material.userInteractionEnabled = NO;
        material.clipsToBounds = YES;
        material.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(button, &ccFooterKey, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (material.superview != button.superview) [button.superview insertSubview:material belowSubview:button];
    IOS18SyncCCFooter(button);
}
- (void)willMoveToSuperview:(UIView *)parent {
    UIView *material = objc_getAssociatedObject(self, &ccFooterKey);
    if (material.superview != parent) [material removeFromSuperview];
    %orig;
}
- (void)setHidden:(BOOL)hidden { %orig; IOS18SyncCCFooter((UIView *)self); }
- (void)setAlpha:(CGFloat)alpha { %orig; IOS18SyncCCFooter((UIView *)self); }
- (void)setCenter:(CGPoint)center { %orig; IOS18SyncCCFooter((UIView *)self); }
- (void)setFrame:(CGRect)frame { %orig; IOS18SyncCCFooter((UIView *)self); }
- (void)setTransform:(CGAffineTransform)transform { %orig; IOS18SyncCCFooter((UIView *)self); }
%end

%hook CCUIRoundButton
- (void)_updateHighlightColor {
    // 23G90 initializes the flag without the setter. The native false branch
    // removes both glass backgrounds and applies the selected highlight.
    if (kIOS18RollbackEnabled) {
        Ivar flag = class_getInstanceVariable(NSClassFromString(@"CCUIRoundButton"), "_useTintedGlassAppearance");
        if (flag && !strcmp(ivar_getTypeEncoding(flag), @encode(BOOL)))
            *(BOOL *)((uint8_t *)(__bridge void *)self + ivar_getOffset(flag)) = NO;
    }
    %orig;
}
- (BOOL)useTintedGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(kIOS18RollbackEnabled ? NO : appearance); }
%end

%hook CCUILabeledRoundButton
- (BOOL)useTintedGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(kIOS18RollbackEnabled ? NO : appearance); }
%end

%hook CCUILabeledRoundButtonViewController
- (BOOL)useTintedGlassAppearance { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(kIOS18RollbackEnabled ? NO : appearance); }
%end

%end // ControlCenterClassic

// ============================================================================
// 4D. App Launch & Close Classic iOS 18.5 Zoom Animation (Disable iOS 26 Genie)
// ============================================================================
@protocol IOS18ClassicZoomOptions <NSObject>
- (void)setGenieDisabled:(BOOL)disabled;
@end

%group ClassicAppAnimations
%hook SBFluidSwitcherAnimationSettings
- (double)wallpaperScaleInApplication {
    double current = %orig;
    if (!kIOS18RollbackEnabled || current != 1.0 ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        UIAccessibilityIsReduceMotionEnabled()) return current;
    // 22F76 uses 1.2 for full-screen phone apps even when the switcher uses 1.1.
    const double target = 1.2;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        IOS18AppendLog([NSString stringWithFormat:@"AppWallpaperZoom %.3f -> %.3f", current, target]);
        @try {
            id spring = [(id)self valueForKey:@"wallpaperScaleSettings"];
            IOS18AppendLog([NSString stringWithFormat:@"WallpaperSpring response=%@ damping=%@ impulse=%@ behavior=%@",
                [spring valueForKey:@"response"], [spring valueForKey:@"dampingRatio"],
                [spring valueForKey:@"retargetImpulse"], [spring valueForKey:@"behaviorType"]]);
        } @catch (NSException *exception) { IOS18AppendLog(@"WallpaperSpring unavailable"); }
    });
    return target;
}
%end

%hook SBFullScreenToHomeIconZoomSwitcherModifier
// 23G90 didMoveToParentModifier: caches ! _genieDisabled directly from the ivar.
// Set it before attachment so frame selection and native attributes agree.
- (void)didMoveToParentModifier:(id)parent {
    if (parent && kIOS18RollbackEnabled && [(id)self respondsToSelector:@selector(setGenieDisabled:)]) {
        [(id<IOS18ClassicZoomOptions>)self setGenieDisabled:YES];
        static dispatch_once_t once;
        dispatch_once(&once, ^{ IOS18AppendLog(@"ClassicZoom attached before native frame selection"); });
    }
    %orig;
}
- (void)setGenieDisabled:(BOOL)disabled { %orig(kIOS18RollbackEnabled ? YES : disabled); }
- (BOOL)supportsGlassHighlight { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setSupportsGlassHighlight:(BOOL)highlight { %orig(kIOS18RollbackEnabled ? NO : highlight); }
%end
%hook SBDockToStageZoomWindowingModifier
- (id)genieAttributesForAppLayout:(id)layout { return kIOS18RollbackEnabled ? nil : %orig(layout); }
- (BOOL)wantsSpaceAccessoryViewGenieForAppLayout:(id)layout { return kIOS18RollbackEnabled ? NO : %orig(layout); }
%end

%hook SBHomePeekToFullScreenTransitionModifier
- (BOOL)wantsSpaceAccessoryViewGenieForAppLayout:(id)layout { return kIOS18RollbackEnabled ? NO : %orig(layout); }
%end

%end // ClassicAppAnimations

// ============================================================================
// 4E. Lock Screen Media Player, CoverSheet Glass & Notification Platter Restoration
// ============================================================================
%group MediaPlayerClassic
%hook UIView
- (void)mru_setGlassBackground {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
%end

%hook CSCoverSheetViewController
- (BOOL)_shouldAllowGlassCoverSheet { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)_updateBackgroundGlassView { if (!kIOS18RollbackEnabled) %orig; }
%end

%hook CSCoverSheetTransitionSettings
- (BOOL)supportsGlassEffects { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setSupportsGlassEffects:(BOOL)effects { %orig(kIOS18RollbackEnabled ? NO : effects); }
%end

// CSQuickActionsButton inherits the non-glass CSProminentButtonControl
// background. Its larger hit area must remain transparent.

@protocol IOS18ActivityInfo <NSObject>
- (id)activityDescriptorForContentView:(UIView *)view;
- (NSString *)platterTargetBundleIdentifier;
@end

@protocol IOS18PlayerPlatter <NSObject>
- (UIView *)_newDefaultBackgroundView;
- (void)_configureBackgroundView:(UIView *)background;
- (NSString *)materialGroupNameBase;
- (BOOL)supportsGlass;
- (void)setSupportsGlass:(BOOL)value;
- (long long)materialRecipe;
- (UIColor *)glassTintColor;
@end
static char IOS18PlayerMarker, IOS18PlayerOriginal, IOS18PlayerHidden, IOS18PlayerMaterial;

static BOOL IOS18IsPlayerHost(UIView *content) {
    for (UIView *child in content.subviews) {
        if (objc_getAssociatedObject(child, &IOS18PlayerMarker)) return YES;
    }
    return NO;
}

static void IOS18StyleMediaActivity(UIView *content) {
    if (!content || ![content isKindOfClass:NSClassFromString(@"PLPlatterCustomContentView")] ||
        !IOS18IsPlayerHost(content)) return;
    UIView *platter = content.superview;
    if (![platter isKindOfClass:NSClassFromString(@"NCPlatterView")]) return;
    id<IOS18PlayerPlatter> host = (id)platter;
    MTMaterialView *material = objc_getAssociatedObject(content, &IOS18PlayerMaterial);
    if (!material) {
        if (![host respondsToSelector:@selector(supportsGlass)] ||
            ![host respondsToSelector:@selector(setSupportsGlass:)] ||
            ![host respondsToSelector:@selector(_newDefaultBackgroundView)] ||
            ![host respondsToSelector:@selector(_configureBackgroundView:)]) return;
        // PLPlatterView resolves its own recipe, options, dynamic traits and group.
        UIView *background = [host _newDefaultBackgroundView];
        if (![background isKindOfClass:NSClassFromString(@"MTMaterialView")]) return;
        material = (MTMaterialView *)background;
        NSArray *saved = @[content.backgroundColor ?: NSNull.null, @(content.opaque), @([host supportsGlass])];
        objc_setAssociatedObject(content, &IOS18PlayerOriginal, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(content, &IOS18PlayerMaterial, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [host _configureBackgroundView:material];
        IOS18AppendLog([NSString stringWithFormat:@"Player48 group=%@ recipe=%lld tint=%@ glass=%@ traits=%ld screen=%ld material=%@",
            [host respondsToSelector:@selector(materialGroupNameBase)] ? [host materialGroupNameBase] : nil,
            [host respondsToSelector:@selector(materialRecipe)] ? [host materialRecipe] : -1LL,
            [host respondsToSelector:@selector(glassTintColor)] ? [host glassTintColor] : nil,
            saved[2], (long)platter.traitCollection.userInterfaceStyle, (long)UIScreen.mainScreen.traitCollection.userInterfaceStyle,
            [material respondsToSelector:@selector(recipeName)] ? material.recipeName : nil]);
    }
    if ([host supportsGlass]) [host setSupportsGlass:NO];
    content.opaque = NO;
    content.backgroundColor = UIColor.clearColor;
    for (UIView *item in platter.subviews) {
        if (item != material && [item isKindOfClass:UIVisualEffectView.class] && !item.hidden) {
            objc_setAssociatedObject(item, &IOS18PlayerHidden, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            item.hidden = YES;
        }
    }
    if (!CGRectEqualToRect(material.frame, platter.bounds)) material.frame = platter.bounds;
}

// Short looks use initWithRecipe:supportsGlass: on 23G90. Select the
// non-glass branch before construction and keep it during cell reuse.
%hook NCNotificationShortLookView
- (BOOL)supportsGlass {
    if (kIOS18RollbackEnabled) return NO;
    return %orig;
}
- (void)setSupportsGlass:(BOOL)value {
    %orig(kIOS18RollbackEnabled ? NO : value);
}
- (void)_configurePlatterViewIfNeccesary {
    %orig;
    static NSUInteger samples;
    if (!kIOS18RollbackEnabled || samples >= 4) return;
    for (UIView *child in ((UIView *)self).subviews) {
        if (![child isKindOfClass:NSClassFromString(@"NCPlatterView")]) continue;
        samples++;
        IOS18AppendLog([NSString stringWithFormat:@"ShortLook48 %@", IOS18DescribeViewTree(child, 0)]);
        break;
    }
}
%end

%hook CSActivityViewController
- (void)viewWillLayoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled || ![(id)self respondsToSelector:@selector(activityDescriptorForContentView:)]) return;
    UIView *view = ((UIViewController *)self).view;
    id<IOS18ActivityInfo> descriptor = [(id<IOS18ActivityInfo>)self activityDescriptorForContentView:view];
    if (![descriptor respondsToSelector:@selector(platterTargetBundleIdentifier)]) return;
    NSString *bid = [descriptor platterTargetBundleIdentifier];
    if (![bid isEqualToString:@"com.apple.MediaRemoteUI"]) return;
    objc_setAssociatedObject(view,&IOS18PlayerMarker,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    IOS18StyleMediaActivity(view.superview);
}
%end

%hook PLPlatterCustomContentView
- (void)layoutSubviews {
    %orig;
    UIView *host = (UIView *)self;
    if (kIOS18RollbackEnabled && IOS18IsPlayerHost(host)) {
        IOS18StyleMediaActivity(host);
        return;
    }
    // Restore only a living host during reuse. UIKit also removes children during deallocation.
    NSArray *saved = objc_getAssociatedObject(host, &IOS18PlayerOriginal);
    if (!saved) return;
    objc_setAssociatedObject(host, &IOS18PlayerOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *material = objc_getAssociatedObject(host, &IOS18PlayerMaterial);
    [material removeFromSuperview];
    objc_setAssociatedObject(host, &IOS18PlayerMaterial, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([host.superview respondsToSelector:@selector(setSupportsGlass:)])
        [(id<IOS18PlayerPlatter>)host.superview setSupportsGlass:[saved[2] boolValue]];
    for (UIView *sub in host.superview.subviews) {
        if (!objc_getAssociatedObject(sub, &IOS18PlayerHidden)) continue;
        sub.hidden = NO;
        objc_setAssociatedObject(sub, &IOS18PlayerHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    host.opaque = [saved[1] boolValue];
    host.backgroundColor = saved[0] == NSNull.null ? nil : saved[0];
}
- (void)setBackgroundColor:(UIColor *)color {
    if (objc_getAssociatedObject(self, &IOS18PlayerMaterial)) color=UIColor.clearColor;
    %orig(color);
}
%end

%hook NCGlyphControl
- (void)_configureGlassForPresentedView {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
%end

%hook _UIButtonBarButtonVisualProviderIOS
- (void)_updateMonochromaticTreatment {
    if (kIOS18RollbackEnabled) return;
    %orig;
}
%end

%hook PLPlatterView
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIView *v = (UIView *)self;
    for (UIView *sub in v.subviews) {
        if (sub.tag == kIOS18ClassicBlurTag) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Glass"] || [cls containsString:@"Rim"] || [cls containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
}
%end

%hook MRUCoverSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled || !self.isViewLoaded || !self.view) return;
    UIView *v = self.view;
    v.backgroundColor = [UIColor clearColor];
    for (UIView *sub in v.subviews) {
        if (sub.tag == kIOS18ClassicBlurTag) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Glass"] || [cls containsString:@"Rim"] || [cls containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
    CGFloat radius = v.layer.cornerRadius > 8.0 ? v.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(v, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%hook MRUNowPlayingContainerView
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled || IOS18InCC((UIView *)self)) return;
    UIView *bg = [self respondsToSelector:@selector(backgroundView)] ? [self backgroundView] : nil;
    UIView *target = bg ?: (UIView *)self;
    for (UIView *sub in target.subviews) {
        if (sub.tag == kIOS18ClassicBlurTag) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Glass"] || [cls containsString:@"Rim"] || [cls containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
    CGFloat radius = target.layer.cornerRadius > 8.0 ? target.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(target, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%hook MediaControlsMaterialView
- (void)layoutSubviews {
    %orig;
    if (!kIOS18RollbackEnabled || IOS18InCC((UIView *)self)) return;
    UIView *v = (UIView *)self;
    v.backgroundColor = [UIColor clearColor];
    for (UIView *sub in v.subviews) {
        if (sub.tag == kIOS18ClassicBlurTag) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Glass"] || [cls containsString:@"Rim"] || [cls containsString:@"Specular"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
    CGFloat radius = v.layer.cornerRadius > 8.0 ? v.layer.cornerRadius : 24.0;
    IOS18EnsureFrostedBackdrop(v, radius, 0.14, UIBlurEffectStyleSystemThinMaterial);
}
%end

%end // MediaPlayerClassic

// ============================================================================
// 4C. Spotlight Embedded SpringBoardHome Icon Glass Suppression
//     (SearchUIHomeScreenAppIconView inherits from SBIconView/SBIconImageView)
// ============================================================================
%group SpotlightIconGlassOff

%hook SBIcon
- (BOOL)allowsGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBLeafIcon
- (BOOL)supportsIconLayers { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SBIconImageView
+ (BOOL)allowsImageLayer { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)shouldDisplayImageLayer { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)prefersFlatImageLayers { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)setPrefersFlatImageLayers:(BOOL)prefers { %orig(kIOS18RollbackEnabled ? YES : prefers); }
- (BOOL)isGlassHidden { return kIOS18RollbackEnabled ? YES : %orig; }
- (void)setGlassHidden:(BOOL)hidden { %orig(kIOS18RollbackEnabled ? YES : hidden); }
- (void)applyOrRemoveGlassIfNecessary { if (!kIOS18RollbackEnabled) %orig; }
- (BOOL)shouldBoostGlassWhitePoint { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)shouldHaveGlass { return kIOS18RollbackEnabled ? NO : %orig; }
- (BOOL)allowsGlassGrouping { return kIOS18RollbackEnabled ? NO : %orig; }
- (void)setAllowsGlassGrouping:(BOOL)allows { %orig(kIOS18RollbackEnabled ? NO : allows); }
- (void)applyGlass { if (!kIOS18RollbackEnabled) %orig; }
%end

%end // SpotlightIconGlassOff

// ============================================================================
// 4F. Classic iOS 18.5 App UI Groups (Phone, Calculator, Safari, Apple Music)
// ============================================================================
%group PhoneClassic

%hook CAUILayoutManager
- (NSInteger)current { return kIOS18RollbackEnabled ? 0 : %orig; }
%end

%hook TUFeatureFlags
- (BOOL)phoneClassicNewFavoritesEnabled { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook PHUIConfiguration
+ (NSUInteger)screenSize {
    NSUInteger orig = %orig;
    return kIOS18RollbackEnabled ? IOS18FixPHScreenSize(orig) : orig;
}
%end

%hook UIScreen
- (NSInteger)screenSizeCategory {
    NSInteger orig = %orig;
    return kIOS18RollbackEnabled ? IOS18FixScreenSizeCategory((UIScreen *)self, orig) : orig;
}
%end

%hook PHHandsetDialerNumberPadButton
+ (BOOL)isUsingGlass { return kIOS18RollbackEnabled ? NO : %orig; }
+ (BOOL)isUsingClearGlass { return kIOS18RollbackEnabled ? NO : %orig; }
+ (double)outerCircleDiameter {
    double orig = %orig;
    if (kIOS18RollbackEnabled && orig < 70.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 75.0;
    }
    return orig;
}
+ (double)verticalPadding {
    double orig = %orig;
    if (kIOS18RollbackEnabled && orig < 5.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 7.5;
    }
    return orig;
}
+ (double)unhighlightedCircleViewAlpha {
    if (kIOS18RollbackEnabled) {
        Class dyn = NSClassFromString(@"TPNumberPadDynamicButton");
        if (dyn && [dyn respondsToSelector:@selector(unhighlightedCircleViewAlpha)]) {
            double a = [(id<IOS18NumberPadButtonProto>)dyn unhighlightedCircleViewAlpha];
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
+ (BOOL)isUsingGlass { return kIOS18RollbackEnabled ? NO : %orig; }
+ (BOOL)isUsingClearGlass { return kIOS18RollbackEnabled ? NO : %orig; }
+ (double)horizontalPadding {
    double orig = %orig;
    if (kIOS18RollbackEnabled && orig < 5.0 &&
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        CGFloat maxPt = MAX(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        if (maxPt >= 840.0) return 13.6;
    }
    return orig;
}
%end

%hook PHBottomBarButtonConfiguration
+ (BOOL)usesGlass { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook TPGlassHelper
+ (void)applyClearGlassToSheet:(id)sheet { if (!kIOS18RollbackEnabled) %orig(sheet); }
+ (void)applyRegularGlassToSheet:(id)sheet { if (!kIOS18RollbackEnabled) %orig(sheet); }
%end

%end // PhoneClassic

%group CalculatorClassic

%hook UIView
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        UIView *v = (UIView *)self;
        if (IOS18IsCalcGlassInteractionView(v)) {
            IOS18CalcScheduleRelayout(v);
        } else if (v.subviews.count >= 12 &&
                   [NSStringFromClass([v class]) isEqualToString:@"SwiftUI._UIInheritedView"]) {
            IOS18CalcRebuildBackdropForContainer(v);
        }
    }
}
- (void)didMoveToWindow {
    %orig;
    if (kIOS18RollbackEnabled && ((UIView *)self).window && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcScheduleRelayout((UIView *)self);
    }
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (kIOS18RollbackEnabled && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, YES);
    }
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (kIOS18RollbackEnabled && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, NO);
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig(touches, event);
    if (kIOS18RollbackEnabled && IOS18IsCalcGlassInteractionView((UIView *)self)) {
        IOS18CalcSetPressed((UIView *)self, NO);
    }
}
%end

%end // CalculatorClassic

%group SafariClassic

%hook WBSFeatureAvailability
+ (BOOL)isSolariumEnabled { return kIOS18RollbackEnabled ? NO : %orig; }
+ (BOOL)isSolariumCompactTabBarEnabled { return kIOS18RollbackEnabled ? NO : %orig; }
%end

%hook SFFeatureManager
- (NSInteger)preferredCapsuleLayoutStyle {
    NSInteger orig = %orig;
    if (kIOS18RollbackEnabled && (orig == 3 || orig == 0)) {
        return 1; // Classic iOS 18.5 Bottom Tab Bar (never iOS 26 Compact Floating)
    }
    return orig;
}
%end

%hook SFUnifiedBarMetrics
- (double)itemCornerRadius { return kIOS18RollbackEnabled ? 10.0 : %orig; }
%end

%hook SFCapsuleCollectionView
- (double)capsuleBackgroundCornerRadius { return kIOS18RollbackEnabled ? 12.0 : %orig; }
- (id)topScrollPocketInteraction { return kIOS18RollbackEnabled ? nil : %orig; }
- (id)bottomScrollPocketInteraction { return kIOS18RollbackEnabled ? nil : %orig; }
- (void)setTopScrollPocketInteraction:(id)interaction { %orig(kIOS18RollbackEnabled ? nil : interaction); }
- (void)setBottomScrollPocketInteraction:(id)interaction { %orig(kIOS18RollbackEnabled ? nil : interaction); }
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        IOS18SafariStyleBottomBarInCollection((UIView *)self);
    }
}
%end

%hook SFThemeColorEffectView
- (id)scrollPocketInteraction { return kIOS18RollbackEnabled ? nil : %orig; }
- (void)setScrollPocketInteraction:(id)interaction { %orig(kIOS18RollbackEnabled ? nil : interaction); }
- (void)_applyTheme {
    %orig;
    if (kIOS18RollbackEnabled) {
        IOS18SafariStyleStatusBarBackdrop((UIView *)self);
    }
}
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        IOS18SafariStyleStatusBarBackdrop((UIView *)self);
    }
}
%end

%hook _SFBarTheme
+ (UIColor *)controlsTintColorForStyle:(NSInteger)style {
    if (kIOS18RollbackEnabled && (style == 0 || style == 1 || style == 2)) {
        return [UIColor systemBlueColor];
    }
    return %orig(style);
}
- (UIColor *)controlsTintColor {
    if (kIOS18RollbackEnabled) {
        id<IOS18SFBarThemeProto> theme = (id<IOS18SFBarThemeProto>)self;
        BOOL tinted = [theme respondsToSelector:@selector(backdropIsTinted)] &&
                      [theme backdropIsTinted];
        NSInteger style = [theme respondsToSelector:@selector(tintStyle)]
            ? [theme tintStyle] : 0;
        if (!tinted && (style == 0 || style == 1 || style == 2)) {
            return [UIColor systemBlueColor];
        }
    }
    return %orig;
}
%end

%hook SFCapsuleView
- (void)setBackgroundCornerRadius:(double)radius {
    if (kIOS18RollbackEnabled && radius > 13.0) {
        radius = 12.0;
    }
    %orig(radius);
}
- (double)backgroundCornerRadius {
    double r = %orig;
    if (kIOS18RollbackEnabled && r > 13.0) return 12.0;
    return r;
}
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        UIView *v = (UIView *)self;
        IOS18SafariStyleCapsuleView(v);
        Class colCls = NSClassFromString(@"SFCapsuleCollectionView");
        if (colCls) {
            for (UIView *p = v.superview; p; p = p.superview) {
                if ([p isKindOfClass:colCls]) {
                    IOS18SafariStyleBottomBarInCollection(p);
                    break;
                }
            }
        }
    }
}
%end

%hook UIView
- (void)safari_setFlexibleGlassBackgroundEnabled:(BOOL)enabled {
    %orig(kIOS18RollbackEnabled ? NO : enabled);
}
%end

%end // SafariClassic

%group MusicClassic

%hook UITabBarController
- (void)setBottomAccessory:(id)accessory {
    if (kIOS18RollbackEnabled) {
        %orig(nil);
        IOS18MusicSetBottomAccessory((UITabBarController *)self, accessory);
        return;
    }
    %orig(accessory);
}
- (void)setBottomAccessory:(id)accessory animated:(BOOL)animated {
    if (kIOS18RollbackEnabled) {
        %orig(nil, NO);
        IOS18MusicSetBottomAccessory((UITabBarController *)self, accessory);
        return;
    }
    %orig(accessory, animated);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
    }
}
- (void)setSelectedViewController:(UIViewController *)vc {
    %orig(vc);
    if (kIOS18RollbackEnabled) {
        IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
    }
}
- (void)setViewControllers:(NSArray<__kindof UIViewController *> *)vcs animated:(BOOL)animated {
    %orig(vcs, animated);
    if (kIOS18RollbackEnabled) {
        IOS18MusicUpdateMiniPlayerHost((UITabBarController *)self);
    }
}
%end

%hook UIButton
+ (instancetype)buttonWithConfiguration:(UIButtonConfiguration *)configuration primaryAction:(UIAction *)primaryAction {
    if (kIOS18RollbackEnabled && configuration) {
        configuration = IOS18MusicClassicActionButtonConfig(configuration);
    }
    return %orig(configuration, primaryAction);
}
- (void)setConfiguration:(UIButtonConfiguration *)configuration {
    if (kIOS18RollbackEnabled && configuration) {
        configuration = IOS18MusicClassicActionButtonConfig(configuration);
    }
    %orig(configuration);
}
- (void)updateConfiguration {
    %orig;
    if (!kIOS18RollbackEnabled) return;
    UIButton *btn = (UIButton *)self;
    UIButtonConfiguration *cur = btn.configuration;
    UIButtonConfiguration *patched = IOS18MusicClassicActionButtonConfig(cur);
    if (patched && patched != cur) {
        btn.configuration = patched;
    }
}
%end

%hook UIView
- (void)layoutSubviews {
    %orig;
    if (kIOS18RollbackEnabled) {
        UIView *v = (UIView *)self;
        if ([v isKindOfClass:[UIControl class]]) {
            IOS18MusicStyleActionControl((UIControl *)v);
        }
        IOS18MusicStyleAccountAvatarIfNeeded(v);
    }
}
%end

%end // MusicClassic

// ============================================================================
// 5. Constructor
// ============================================================================
%ctor {
    @autoreleasepool {
        kIOS18Log = os_log_create("com.ios18spec.classicui", "runtime");
        if ([[NSFileManager defaultManager] fileExistsAtPath:@"/private/var/tmp/ios18spec.disable"]) {
            kIOS18RollbackEnabled = NO;
            return;
        }
        NSString *procName = [[NSProcessInfo processInfo] processName] ?: @"";
        // Keep SpringBoard, PosterBoard, Poster extensions, iconservicesagent, and Spotlight
        // out of UIDesignRequiresCompatibility so live Gaussian blur, PosterBoard editor layout,
        // and Spotlight SearchUI pill/suggestions layout stay intact.
        kIsSystemShellProcess = [procName isEqualToString:@"SpringBoard"];
        kIsPosterProcess = [procName isEqualToString:@"PosterBoard"] ||
                           [procName containsString:@"Poster"];
        kIsSpotlightProcess = [procName isEqualToString:@"Spotlight"];
        kSkipCompatDesign = kIsSystemShellProcess ||
                            kIsSpotlightProcess ||
                            kIsPosterProcess ||
                            [procName isEqualToString:@"iconservicesagent"];

        if (IOS18Flag(@"observe")) {
            traceMetrics = YES;
            if (kIsSystemShellProcess || [procName containsString:@"Poster"]) {
                IOS18AppendLog([@"observe " stringByAppendingString:procName]);
                IOS18StartMetrics();
            }
            return;
        }
        void *ffSym = dlsym(RTLD_DEFAULT, "_os_feature_enabled_impl");
        if (ffSym) {
            MSHookFunction(ffSym,
                           (void *)hook_os_feature_enabled_impl,
                           (void **)&orig_os_feature_enabled_impl);
        }

        if (!kSkipCompatDesign) {
            MSHookFunction((void *)CFBundleGetValueForInfoDictionaryKey,
                           (void *)hook_CFBundleGetValueForInfoDictionaryKey,
                           (void **)&orig_CFBundleGetValueForInfoDictionaryKey);
            MSHookFunction((void *)CFBundleGetInfoDictionary,
                           (void *)hook_CFBundleGetInfoDictionary,
                           (void **)&orig_CFBundleGetInfoDictionary);
            void *solSym = dlsym(RTLD_DEFAULT, "_UISolariumEnabled");
            if (solSym) {
                MSHookFunction(solSym,
                               (void *)hook_UISolariumEnabled,
                               (void **)&orig_UISolariumEnabled);
            }
        }

        if ([procName isEqualToString:@"SpringBoard"]) {
            IOS18SyncClassicIconsToSandboxMirror();
            adaptiveBlur = !IOS18Flag(@"legacyblur");
            libraryExperiment = YES;
            %init(SpringBoardHomeClassic);
            %init(ControlCenterClassic);
            IOS18InstallCCRuntimeHooks();
            %init(ClassicAppAnimations);
            %init(MediaPlayerClassic);
            %init(PasscodeClassic);
            static int sSBRefreshToken = 0;
            notify_register_dispatch("com.ios18spec.classicui.refreshSpringBoard",
                                     &sSBRefreshToken,
                                     dispatch_get_main_queue(),
                                     ^(int token) {
                (void)token;
                IOS18PurgeSpringBoardIconCaches();
            });
        } else if ([procName isEqualToString:@"Spotlight"]) {
            %init(SpotlightIconGlassOff);
        } else if ([procName isEqualToString:@"MobilePhone"]) {
            %init(PhoneClassic);
        } else if ([procName isEqualToString:@"Calculator"]) {
            %init(CalculatorClassic);
        } else if ([procName isEqualToString:@"MobileSafari"]) {
            %init(SafariClassic);
        } else if ([procName isEqualToString:@"Music"]) {
            %init(MusicClassic);
        }
        BOOL hasIconServices = [procName isEqualToString:@"iconservicesagent"] ||
                               [procName isEqualToString:@"SpringBoard"] ||
                               NSClassFromString(@"ISIconLayer") != nil ||
                               NSClassFromString(@"ICRGlobalConfiguration") != nil;
        BOOL hasPosterOrCoverSheet = [procName isEqualToString:@"SpringBoard"] ||
                                     [procName isEqualToString:@"PosterBoard"] ||
                                     [procName containsString:@"Poster"] ||
                                     NSClassFromString(@"PREditorRootViewController") != nil ||
                                     NSClassFromString(@"CSProminentTimeView") != nil;
        if (hasPosterOrCoverSheet) {
            traceMetrics = IOS18Flag(@"metrics");
            clockExperiment = YES;
            geometryExperiment = YES;
            Class pickerClass = NSClassFromString(@"PREditingContentStylePickerComponentViewController");
            BOOL pickerEnabled = (pickerClass != nil);
            if (traceMetrics) IOS18AppendLog([NSString stringWithFormat:@"flags clock=%d picker=%d library=%d adaptive=%d layout=%d",
                clockExperiment, pickerEnabled, libraryExperiment, adaptiveBlur, geometryExperiment]);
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
            filterPalette = !pickerEnabled && [procName containsString:@"Poster"] && IOS18Flag(@"palette");
            %init(CoverSheetPosterClassic);
            %init(PaletteAppearance);
            if (traceMetrics) IOS18StartMetrics();
            if (filterPalette) {
                Class palette = NSClassFromString(@"PREditorContentStylePalette");
                Method styles = palette ? class_getInstanceMethod(palette, @selector(styles)) : NULL;
                char result[64] = {0};
                if (styles) method_getReturnType(styles, result, sizeof(result));
                if (result[0] == '@' && method_getNumberOfArguments(styles) == 2) {
                    %init(MixedPaletteOnly);
                }
            }
        }

        %init(_ungrouped);

        NSString *line = [NSString stringWithFormat:@"v0.10.59-alpha.2 loaded in %@ (pid=%d, shell=%d, skipCompat=%d, ff=%d, poster=%d, is=%d, icons=%@)",
                          procName, getpid(), (int)kIsSystemShellProcess, (int)kSkipCompatDesign, (int)(ffSym != NULL), (int)hasPosterOrCoverSheet, (int)hasIconServices, IOS18IconsDirectory() ?: @"none"];
        IOS18AppendLog(line);
    }
}

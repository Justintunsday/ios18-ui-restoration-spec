//
// ControlCenter.x — Control Center iOS 18.5 (22F76) Material & Geometry Restoration
// Cached runtime class/ivar lookups and guarded CALayer commits.
//

#import "Common.h"
#import <dlfcn.h>
#import <string.h>
#import <substrate.h>

@interface CCUIControlCenterMaterialView : UIView
+ (UIView *)_moduleBackgroundMaterialView;
+ (long long)_controlCenterBackgroundRecipe;
+ (UIView *)_darkMaterialView;
+ (UIView *)_lightFillView;
+ (UIView *)_tertiaryView;
+ (UIView *)_tertiaryMaterialView;
@end

@interface CCUIContentModuleContentContainerView : UIView
- (BOOL)moduleProvidesOwnPlatter;
@end

@interface CCUIOverlayBackgroundView : UIView
- (MTMaterialView *)materialView;
@end

@interface CCUIContinuousSliderView : UIControl
- (CGFloat)continuousSliderCornerRadius;
- (UIView *)elasticContentView;
- (void)applyInoperativeAppearance:(BOOL)value;
@end

@interface UIView (IOS18CCGlass)
- (BOOL)ccui_hasGlass;
- (void)ccui_removeGlass;
@end

static NSString *const IOS18CCSessionClassName = @"MediaControls.MediaControlsModuleSessionView";
static Class sCCSessionCls = Nil;
static char ccMaterialKey;
static char ccFooterKey;

static inline Class IOS18CCMTMaterialClass(void) {
    static Class sCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sCls = NSClassFromString(@"MTMaterialView"); });
    return sCls;
}

static inline Class IOS18CCMaterialFactoryClass(void) {
    static Class sCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sCls = NSClassFromString(@"CCUIControlCenterMaterialView"); });
    return sCls;
}

static void IOS18RemoveCCGlass(UIView *v) {
    if ([v respondsToSelector:@selector(ccui_hasGlass)] && [v ccui_hasGlass] &&
        [v respondsToSelector:@selector(ccui_removeGlass)]) {
        [v ccui_removeGlass];
    }
}

static UIView *IOS18NewCCMaterial(void) {
    Class factory = IOS18CCMaterialFactoryClass();
    if (![factory respondsToSelector:@selector(_moduleBackgroundMaterialView)]) return nil;
    return [factory _moduleBackgroundMaterialView];
}

static void IOS18DetachCCMaterial(UIView *host, UIView *material) {
    [material removeFromSuperview];
    objc_setAssociatedObject(host, &ccMaterialKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL IOS18ModuleMaterial(UIView *host, BOOL enabled) {
    if (![host isKindOfClass:[UIView class]]) return NO;
    UIView *material = objc_getAssociatedObject(host, &ccMaterialKey);
    if (!enabled) {
        if (material) IOS18DetachCCMaterial(host, material);
        return YES;
    }

    static Class sTemplateCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sTemplateCls = NSClassFromString(@"CCUIControlTemplateView"); });
    Class mtCls = IOS18CCMTMaterialClass();

    if (sTemplateCls && [host isKindOfClass:sTemplateCls]) {
        for (UIView *child in host.subviews) {
            if (child == material || !mtCls || ![child isKindOfClass:mtCls]) continue;
            if (child.hidden || child.alpha < 0.99 || !CGRectEqualToRect(child.frame, host.bounds)) continue;
            if (![child respondsToSelector:@selector(recipe)] || [(MTMaterialView *)child recipe] != 4) continue;
            IOS18RemoveCCGlass(host);
            if (material) IOS18DetachCCMaterial(host, material);
            return YES;
        }
    }
    if (!material) {
        material = IOS18NewCCMaterial();
        if (!mtCls || ![material isKindOfClass:mtCls]) return NO;
        material.userInteractionEnabled = NO;
        material.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        material.clipsToBounds = YES;
        objc_setAssociatedObject(host, &ccMaterialKey, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    IOS18RemoveCCGlass(host);
    if (sCCSessionCls && object_getClass(host) == sCCSessionCls &&
        host.backgroundColor && ![host.backgroundColor isEqual:UIColor.clearColor]) {
        host.backgroundColor = UIColor.clearColor;
    }

    if (!material.clipsToBounds) material.clipsToBounds = YES;
    if (!CGRectEqualToRect(material.frame, host.bounds)) material.frame = host.bounds;
    CALayer *ml = material.layer;
    CALayer *hl = host.layer;
    if (ml.maskedCorners != hl.maskedCorners) ml.maskedCorners = hl.maskedCorners;
    if (ml.cornerCurve != hl.cornerCurve) ml.cornerCurve = hl.cornerCurve;
    if (fabs(ml.cornerRadius - hl.cornerRadius) >= 0.01) ml.cornerRadius = hl.cornerRadius;
    if (host.subviews.firstObject != material) [host insertSubview:material atIndex:0];
    return YES;
}

static void IOS18CCSession(UIView *view) {
    if (!IOS18FeatOn(IOS18FeatControlCenter) || !IOS18InCC(view)) return;
    if (IOS18ModuleMaterial(view, YES) && !view.clipsToBounds) view.clipsToBounds = YES;
}

static void (*originalSessionLayout)(UIView *, SEL);
static void IOS18SessionLayout(UIView *view, SEL cmd) {
    originalSessionLayout(view, cmd);
    IOS18CCSession(view);
}

static void (*originalSessionColor)(UIView *, SEL, UIColor *);
static void IOS18SessionColor(UIView *view, SEL cmd, UIColor *color) {
    if (IOS18FeatOn(IOS18FeatControlCenter) && color && IOS18InCC(view)) color = UIColor.clearColor;
    originalSessionColor(view, cmd, color);
}

static void IOS18InstallMediaLayout(void) {
    if (originalSessionLayout) return;
    Class session = NSClassFromString(IOS18CCSessionClassName);
    if (!session) return;
    sCCSessionCls = session;
    MSHookMessageEx(session, @selector(layoutSubviews), (IMP)IOS18SessionLayout, (IMP *)&originalSessionLayout);
    MSHookMessageEx(session, @selector(setBackgroundColor:), (IMP)IOS18SessionColor, (IMP *)&originalSessionColor);
}

static BOOL IOS18DisplaySlider(UIResponder *slider) {
    static Class sDisplayCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sDisplayCls = NSClassFromString(@"CCUIDisplayModuleViewController"); });
    for (UIResponder *r = slider; sDisplayCls && r; r = r.nextResponder) {
        if ([r isKindOfClass:sDisplayCls]) return YES;
    }
    return NO;
}

static CGFloat (*originalCCExpandedRadius)(void);
static CGFloat IOS18SliderRadius(void) {
    CGFloat radius = originalCCExpandedRadius();
    if (!IOS18FeatOn(IOS18FeatControlCenter) || radius < 60.0 ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return radius;
    CGSize size = UIScreen.mainScreen.bounds.size;
    CGFloat width = MIN(size.width, size.height);
    if (width >= 428.0) return 46.0;
    if (width >= 414.0) return UIScreen.mainScreen.scale >= 3.0 ? 45.0 : 42.0;
    if (width >= 393.0) return 40.0;
    if (width >= 390.0) return 42.0;
    if (width >= 375.0) return UIScreen.mainScreen.scale >= 3.0 ? 41.0 : 38.0;
    return 34.0;
}

static void IOS18SyncCCFooter(UIView *button) {
    UIView *material = objc_getAssociatedObject(button, &ccFooterKey);
    if (!material) return;
    if (material.hidden != button.hidden) material.hidden = button.hidden;
    if (fabs(material.alpha - button.alpha) >= 0.001) material.alpha = button.alpha;
    if (!CGRectEqualToRect(material.bounds, button.bounds)) material.bounds = button.bounds;
    if (!CGPointEqualToPoint(material.center, button.center)) material.center = button.center;
    if (!CGAffineTransformEqualToTransform(material.transform, button.transform)) material.transform = button.transform;
    CGFloat r = button.bounds.size.height * 0.5;
    if (fabs(material.layer.cornerRadius - r) >= 0.01) material.layer.cornerRadius = r;
}

%group ControlCenterClassic

%hook CCUIOverlayBackgroundView
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatControlCenter)) return;
    MTMaterialView *backdrop = [self materialView];
    if ([backdrop.recipeName isEqualToString:@"overlayBackground"]) {
        Class factory = IOS18CCMaterialFactoryClass();
        if ([factory respondsToSelector:@selector(_controlCenterBackgroundRecipe)]) {
            backdrop.recipe = [factory _controlCenterBackgroundRecipe];
        }
    }
}
%end

%hook MTRecipeMaterialSettings
- (id)initWithRecipeName:(id)name andDescription:(id)desc descendantDescriptions:(id)children bundle:(id)bundle {
    if (IOS18FeatOn(IOS18FeatControlCenter) && [name isEqual:@"modulesBackground"] && [desc isKindOfClass:[NSDictionary class]]) {
        NSDictionary *base = ((NSDictionary *)desc)[@"baseMaterial"];
        NSDictionary *filter = [base isKindOfClass:[NSDictionary class]] ? base[@"materialFiltering"] : nil;
        if ([filter isKindOfClass:[NSDictionary class]] && [filter[@"blurRadius"] isEqual:@25] &&
            [filter[@"zoom"] isKindOfClass:[NSNumber class]] && fabs([filter[@"zoom"] doubleValue] - 0.04) < 0.00001) {
            NSMutableDictionary *settings = [filter mutableCopy];
            settings[@"blurRadius"] = @30;
            settings[@"zoom"] = @0.05;
            NSMutableDictionary *material = [base mutableCopy];
            material[@"materialFiltering"] = settings;
            NSMutableDictionary *recipe = [desc mutableCopy];
            recipe[@"baseMaterial"] = material;
            return %orig(name, recipe, children, bundle);
        }
    }
    return %orig;
}
%end

%hook MTVisualStyleSet
- (id)initWithName:(id)name visualStyleSetDescription:(id)desc andDescendantDescriptions:(id)children {
    if (IOS18FeatOn(IOS18FeatControlCenter) && [name isEqual:@"moduleFill"] && [desc isKindOfClass:[NSDictionary class]]) {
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
                @{@"filterType": @"colorSaturate", @"filterProperties": @{@"inputAmount": @1.5}},
                @{@"filterType": @"colorBrightness", @"filterProperties": @{@"inputAmount": @0.12}}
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

%hook CCUIContinuousSliderView
- (void)applyContinuousSliderCornerRadius:(CGFloat)radius {
    %orig;
    if (!IOS18FeatOn(IOS18FeatControlCenter)) return;
    UIView *track = [self elasticContentView];
    UIView *material = objc_getAssociatedObject(track, &ccMaterialKey);
    if (!material) return;
    if (material.layer.cornerCurve != kCACornerCurveContinuous) material.layer.cornerCurve = kCACornerCurveContinuous;
    if (fabs(material.layer.cornerRadius - radius) >= 0.01) material.layer.cornerRadius = radius;
    if (!material.clipsToBounds) material.clipsToBounds = YES;
}
- (void)layoutSubviews {
    %orig;
    if (!IOS18FeatOn(IOS18FeatControlCenter)) return;
    UIView *track = [self elasticContentView];
    UIView *material = objc_getAssociatedObject(track, &ccMaterialKey);
    if (!material) return;
    if (!CGRectEqualToRect(material.frame, track.bounds)) material.frame = track.bounds;
    if (material.layer.cornerCurve != kCACornerCurveContinuous) material.layer.cornerCurve = kCACornerCurveContinuous;
    CGFloat r = MIN([self continuousSliderCornerRadius],
                    MIN(track.bounds.size.width, track.bounds.size.height) * 0.5);
    if (fabs(material.layer.cornerRadius - r) >= 0.01) material.layer.cornerRadius = r;
    if (!material.clipsToBounds) material.clipsToBounds = YES;
}
- (void)didMoveToWindow {
    %orig;
    if (IOS18FeatOn(IOS18FeatControlCenter) && self.window && IOS18DisplaySlider(self)) {
        [self applyInoperativeAppearance:NO];
    }
}
- (void)applyInoperativeAppearance:(BOOL)inactive {
    %orig(IOS18FeatOn(IOS18FeatControlCenter) && inactive && IOS18DisplaySlider(self) ? NO : inactive);
}
%end

%hook CCUIControlCenterMaterialView
+ (long long)_controlCenterModulesRecipe {
    if (IOS18FeatOn(IOS18FeatControlCenter) && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) return 4;
    return %orig;
}
+ (id)secondaryMaterialView { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _tertiaryView] : %orig; }
+ (id)_blankMaterialView { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _darkMaterialView] : %orig; }
+ (id)controlCenterModuleBackgroundMaterial { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _moduleBackgroundMaterialView] : %orig; }
+ (id)controlCenterDarkMaterial { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _darkMaterialView] : %orig; }
+ (id)controlCenterLightFill { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _lightFillView] : %orig; }
+ (id)controlCenterTertiaryMaterial { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _tertiaryView] : %orig; }
+ (id)controlCenterTertiaryCapturingMaterial { return IOS18FeatOn(IOS18FeatControlCenter) ? [self _tertiaryMaterialView] : %orig; }
%end

%hook CCUIContentModuleContentContainerView
- (void)_configureGlass {
    if (!IOS18FeatOn(IOS18FeatControlCenter) || !IOS18ModuleMaterial(self, ![self moduleProvidesOwnPlatter])) %orig;
}
- (void)layoutSubviews {
    %orig;
    if (IOS18FeatOn(IOS18FeatControlCenter)) {
        if (!originalSessionLayout) IOS18InstallMediaLayout();
        IOS18ModuleMaterial(self, ![self moduleProvidesOwnPlatter]);
    }
}
%end

%hook CCUIContentModuleContainerViewController
- (void)_applyTreatmentToContainerView:(UIView *)platter {
    if (!IOS18FeatOn(IOS18FeatControlCenter) || !IOS18ModuleMaterial(platter, YES)) %orig;
}
%end

%hook CCUIControlTemplateView
- (void)layoutSubviews {
    %orig;
    UIView *view = (UIView *)self;
    if (IOS18FeatOn(IOS18FeatControlCenter) && objc_getAssociatedObject(view, &ccMaterialKey)) {
        IOS18ModuleMaterial(view, YES);
    }
}
%end

%hook CCUIControlHostView
- (void)layoutSubviews {
    %orig;
    UIView *host = ((UIView *)self).superview;
    if (!IOS18FeatOn(IOS18FeatControlCenter) || !host || object_getClass(host) != [UIView class]) return;
    for (UIView *v = host.superview; v; v = v.superview) {
        const char *cname = class_getName(object_getClass(v));
        if (!cname) continue;
        size_t len = strlen(cname);
        if (len < 15 || strcmp(cname + len - 15, "GalleryIconView") != 0) continue;
        if (([host respondsToSelector:@selector(ccui_hasGlass)] && [host ccui_hasGlass]) ||
            objc_getAssociatedObject(host, &ccMaterialKey)) {
            if (IOS18ModuleMaterial(host, YES) && host.backgroundColor != UIColor.clearColor) {
                host.backgroundColor = UIColor.clearColor;
            }
        }
        break;
    }
}
%end

%hook CCUIAccessoryButton
- (void)layoutSubviews {
    %orig;
    UIView *button = (UIView *)self;
    static Class sHeaderPocketCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sHeaderPocketCls = NSClassFromString(@"CCUIHeaderPocketView"); });
    if (!IOS18FeatOn(IOS18FeatControlCenter) || !button.superview || button.bounds.size.height <= 0.0 ||
        button.bounds.size.width <= 2.0 * button.bounds.size.height ||
        (sHeaderPocketCls && [button.superview isKindOfClass:sHeaderPocketCls])) return;
    UIView *material = objc_getAssociatedObject(button, &ccFooterKey);
    if (!material) {
        material = IOS18NewCCMaterial();
        if (!material) return;
        material.userInteractionEnabled = NO;
        material.clipsToBounds = YES;
        material.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(button, &ccFooterKey, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (material.superview != button.superview) {
        [button.superview insertSubview:material belowSubview:button];
    }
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
    if (IOS18FeatOn(IOS18FeatControlCenter)) {
        static ptrdiff_t sTintedOffset = -1;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            Class cls = NSClassFromString(@"CCUIRoundButton");
            Ivar flag = cls ? class_getInstanceVariable(cls, "_useTintedGlassAppearance") : NULL;
            if (flag && !strcmp(ivar_getTypeEncoding(flag), @encode(BOOL))) {
                sTintedOffset = ivar_getOffset(flag);
            }
        });
        if (sTintedOffset >= 0) {
            *(BOOL *)((uint8_t *)(__bridge void *)self + sTintedOffset) = NO;
        }
    }
    %orig;
}
- (BOOL)useTintedGlassAppearance { return IOS18FeatOn(IOS18FeatControlCenter) ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(IOS18FeatOn(IOS18FeatControlCenter) ? NO : appearance); }
%end

%hook CCUILabeledRoundButton
- (BOOL)useTintedGlassAppearance { return IOS18FeatOn(IOS18FeatControlCenter) ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(IOS18FeatOn(IOS18FeatControlCenter) ? NO : appearance); }
%end

%hook CCUILabeledRoundButtonViewController
- (BOOL)useTintedGlassAppearance { return IOS18FeatOn(IOS18FeatControlCenter) ? NO : %orig; }
- (void)setUseTintedGlassAppearance:(BOOL)appearance { %orig(IOS18FeatOn(IOS18FeatControlCenter) ? NO : appearance); }
%end

%end // ControlCenterClassic

void IOS18InitControlCenter(void) {
    %init(ControlCenterClassic);
    IOS18InstallMediaLayout();
    void *expandedRadius = dlsym(RTLD_DEFAULT, "CCUISliderExpandedModuleContinuousCornerRadius");
    if (expandedRadius) {
        MSHookFunction(expandedRadius, (void *)IOS18SliderRadius, (void **)&originalCCExpandedRadius);
    }
}

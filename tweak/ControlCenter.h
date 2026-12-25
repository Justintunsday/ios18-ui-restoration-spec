#pragma once

// Internal to Tweak.x. Import after the shared MaterialKit declarations.
// Keep Logos hooks and group initialization in the main translation unit.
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

static NSString *const IOS18CCSessionClassName = @"MediaControls.MediaControlsModuleSessionView";

static BOOL IOS18InCC(UIView *view) {
    for (UIView *v = view; v; v = v.superview)
        if ([v isKindOfClass:NSClassFromString(@"CCUIContentModuleContentContainerView")]) return YES;
    return NO;
}

// 22F76 -[CCUIContentModuleContentContainerView _configureModuleMaterialViewIfNecessary].
// The factory owns the backdrop group and recipe. Leave all foreground layers alone.
@interface UIView (IOS18CCGlass)
- (BOOL)ccui_hasGlass;
- (void)ccui_removeGlass;
@end

static void IOS18RemoveCCGlass(UIView *v) {
    if ([v respondsToSelector:@selector(ccui_hasGlass)] && [v ccui_hasGlass] &&
        [v respondsToSelector:@selector(ccui_removeGlass)]) [v ccui_removeGlass];
}

@interface MTMaterialView (ClassicRecipe)
@property(nonatomic) long long recipe;
@property(nonatomic,copy) NSString *recipeName;
@end

static UIView *IOS18NewCCMaterial(void) {
    Class factory = NSClassFromString(@"CCUIControlCenterMaterialView");
    if (![factory respondsToSelector:@selector(_moduleBackgroundMaterialView)]) return nil;
    return [factory _moduleBackgroundMaterialView];
}

static char ccMaterialKey;
static void IOS18DetachCCMaterial(UIView *host, UIView *material) {
    [material removeFromSuperview];
    objc_setAssociatedObject(host, &ccMaterialKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL IOS18ModuleMaterial(UIView *host, BOOL enabled) {
    if (![host isKindOfClass:UIView.class]) return NO;
    UIView *material = objc_getAssociatedObject(host, &ccMaterialKey);
    if (!enabled) {
        IOS18DetachCCMaterial(host, material);
        return YES;
    }
    // Connection controls already own a rounded recipe-4 view. Reuse it
    // even when the system installs it after the first platter callback.
    if ([host isKindOfClass:NSClassFromString(@"CCUIControlTemplateView")]) {
        for (UIView *child in host.subviews) {
            if (child == material || ![child isKindOfClass:NSClassFromString(@"MTMaterialView")]) continue;
            if (child.hidden || child.alpha < .99 || !CGRectEqualToRect(child.frame, host.bounds)) continue;
            if (![child respondsToSelector:@selector(recipe)] || [(MTMaterialView *)child recipe] != 4) continue;
            IOS18RemoveCCGlass(host);
            if (material) IOS18DetachCCMaterial(host, material);
            return YES;
        }
    }
    if (!material) {
        material = IOS18NewCCMaterial();
        if (![material isKindOfClass:NSClassFromString(@"MTMaterialView")]) return NO;
        material.userInteractionEnabled = NO;
        material.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(host, &ccMaterialKey, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    IOS18RemoveCCGlass(host);
    if ([NSStringFromClass(host.class) isEqualToString:IOS18CCSessionClassName] && host.backgroundColor &&
        ![host.backgroundColor isEqual:UIColor.clearColor]) host.backgroundColor = UIColor.clearColor;
    material.clipsToBounds = YES;
    material.frame = host.bounds;
    material.layer.maskedCorners = host.layer.maskedCorners;
    material.layer.cornerCurve = host.layer.cornerCurve;
    material.layer.cornerRadius = host.layer.cornerRadius;
    if (host.subviews.firstObject != material) [host insertSubview:material atIndex:0];
    return YES;
}

@interface CCUIOverlayBackgroundView : UIView
- (MTMaterialView *)materialView;
@end

@interface CCUIContinuousSliderView : UIControl
- (CGFloat)continuousSliderCornerRadius;
- (UIView *)elasticContentView;
- (void)applyInoperativeAppearance:(BOOL)value;
@end

// The Swift session installs UIView._background directly, including on
// full-page sessions which never receive the platter treatment callback.
static void IOS18CCSession(UIView *view) {
    if (!kIOS18RollbackEnabled || !IOS18InCC(view)) return;
    if (IOS18ModuleMaterial(view, YES)) view.clipsToBounds = YES;
}

static void (*originalSessionLayout)(UIView *, SEL);
static void IOS18SessionLayout(UIView *view, SEL cmd) {
    originalSessionLayout(view, cmd);
    IOS18CCSession(view);
}

static void (*originalSessionColor)(UIView *, SEL, UIColor *);
static void IOS18SessionColor(UIView *view, SEL cmd, UIColor *color) {
    if (kIOS18RollbackEnabled && color && IOS18InCC(view)) color = UIColor.clearColor;
    originalSessionColor(view, cmd, color);
}

static void IOS18InstallMediaLayout(void) {
    if (originalSessionLayout) return;
    Class session = NSClassFromString(IOS18CCSessionClassName);
    if (!session) return;
    MSHookMessageEx(session, @selector(layoutSubviews), (IMP)IOS18SessionLayout, (IMP *)&originalSessionLayout);
    MSHookMessageEx(session, @selector(setBackgroundColor:), (IMP)IOS18SessionColor, (IMP *)&originalSessionColor);
}

static BOOL IOS18DisplaySlider(UIResponder *slider) {
    Class display = NSClassFromString(@"CCUIDisplayModuleViewController");
    for (UIResponder *r = slider; display && r; r = r.nextResponder)
        if ([r isKindOfClass:display]) return YES;
    return NO;
}

// Match the expanded 22F76 phone track. Leave compact controls alone.
static CGFloat (*originalCCExpandedRadius)(void);
static CGFloat IOS18SliderRadius(void) {
    CGFloat radius = originalCCExpandedRadius();
    if (!kIOS18RollbackEnabled || radius < 60 || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return radius;
    CGSize size = UIScreen.mainScreen.bounds.size;
    CGFloat width = MIN(size.width, size.height);
    if (width >= 428) return 46;
    if (width >= 414) return UIScreen.mainScreen.scale >= 3 ? 45 : 42;
    if (width >= 393) return 40;
    if (width >= 390) return 42;
    if (width >= 375) return UIScreen.mainScreen.scale >= 3 ? 41 : 38;
    return 34;
}

// The footer's foreground gets a vibrancy filter again after the gallery
// closes. Keep the native background outside that compositing subtree.
static char ccFooterKey;
static void IOS18SyncCCFooter(UIView *button) {
    UIView *material = objc_getAssociatedObject(button, &ccFooterKey);
    if (!material) return;
    material.hidden = button.hidden;
    material.alpha = button.alpha;
    material.bounds = button.bounds;
    material.center = button.center;
    material.transform = button.transform;
    material.layer.cornerRadius = button.bounds.size.height / 2;
}

static void IOS18InstallCCRuntimeHooks(void) {
    IOS18InstallMediaLayout();
    void *expandedRadius = dlsym(RTLD_DEFAULT, "CCUISliderExpandedModuleContinuousCornerRadius");
    if (expandedRadius) MSHookFunction(expandedRadius, (void *)IOS18SliderRadius, (void **)&originalCCExpandedRadius);
}

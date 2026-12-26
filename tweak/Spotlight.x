#import "Common.h"
typedef struct { CGFloat v[20]; } AGColourMatrix;
@interface UIBlurEffect (AGKeyboardBlur)
+ (instancetype)effectWithBlurRadius:(CGFloat)radius;
@end
@protocol AGMatrixEffects
+ (id)colorEffectMatrix:(AGColourMatrix)m;
@end

static char AGKeyboardKey, AGGradientKey;
static NSUInteger AGEpoch = 1;
static BOOL AGEnabled(void) { return IOS18FeatOn(IOS18FeatHomeSearchLibrary); }
static BOOL AGNeedsUpdate(UIView *view, const void *key) {
    NSUInteger stamp = (AGEpoch << 4) | (view.traitCollection.userInterfaceStyle << 1)
        | UIAccessibilityIsReduceTransparencyEnabled();
    if ([objc_getAssociatedObject(view,key) unsignedIntegerValue] == stamp) return NO;
    objc_setAssociatedObject(view,key,@(stamp),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}


@interface UIBlurEffect (AGSearchBlur)
+ (instancetype)_effectWithBlurRadius:(CGFloat)radius scale:(CGFloat)scale;
@end
@interface UIVisualEffectView (AGSearchEffects)
- (void)setBackgroundEffects:(NSArray *)effects;
@end
@protocol AGSearchColourEffects
+ (id)colorEffectSaturate:(CGFloat)value;
+ (id)colorEffectBrightness:(CGFloat)value;
+ (id)colorEffectLuminanceCurveMap:(NSArray *)points blendingAmount:(CGFloat)amount;
@end

// iPhone17,3 22F76, SpotlightUIInternal, bottomSearchFieldEnabled path.
// SPUITextField already measures 48 pt on 23G90 at default text size.
// Keep its dynamic sizing, cursor, accessories and keyboard transitions.
static void AGApplySearchEffects(UIVisualEffectView *header) {
    Class<AGSearchColourEffects> colour = (Class<AGSearchColourEffects>)NSClassFromString(@"UIColorEffect");
    BOOL reduced = UIAccessibilityIsReduceTransparencyEnabled();
    if (!reduced && [header respondsToSelector:@selector(setBackgroundEffects:)] &&
        [UIBlurEffect respondsToSelector:@selector(_effectWithBlurRadius:scale:)] &&
        [(Class)colour respondsToSelector:@selector(colorEffectSaturate:)] &&
        [(Class)colour respondsToSelector:@selector(colorEffectBrightness:)] &&
        [(Class)colour respondsToSelector:@selector(colorEffectLuminanceCurveMap:blendingAmount:)]) {
        @try {
            id blur = [UIBlurEffect _effectWithBlurRadius:30.0 scale:0.1];
            id saturation = [colour colorEffectSaturate:1.6];
            id brightness = [colour colorEffectBrightness:0.15];
            id curve = [colour colorEffectLuminanceCurveMap:@[@0.3, @0.5, @1, @0.77] blendingAmount:0.5];
            if (blur && saturation && brightness && curve) {
                [header setBackgroundEffects:@[blur, saturation, brightness, curve]];
                IOS18DebugLog(@"Spotlight: 22F76 bottom field effects installed");
                return;
            }
        } @catch (__unused NSException *exception) {}
    }
    if (reduced) {
        header.effect = nil;
        header.contentView.backgroundColor = UIColor.darkGrayColor;
    } else {
        header.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    }
    IOS18DebugLog(@"Spotlight: fallback search material");
}

// UIKBBackdropView transitionToStyle: in 22F76 UIKitCore. The input
// assistant can have zero height until the keyboard changes mode.
static void AGKeyboard(UIVisualEffectView *view) {
    if (!AGEnabled() || CGRectIsEmpty(view.bounds)) return;
    BOOL dark = view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL glass = IOS18ClassifyGlassEffect(view.effect) != 0;
    if (!AGNeedsUpdate(view,&AGKeyboardKey) && !glass) return;
    BOOL reduced = UIAccessibilityIsReduceTransparencyEnabled();
    if (glass || reduced) view.effect = nil;
    Class cls = NSClassFromString(@"UIColorEffect");
    BOOL applied = NO;
    if (!reduced && [view respondsToSelector:@selector(setBackgroundEffects:)] &&
            [UIBlurEffect respondsToSelector:@selector(effectWithBlurRadius:)] &&
            [cls respondsToSelector:@selector(colorEffectMatrix:)] &&
            [cls respondsToSelector:@selector(colorEffectSaturate:)]) {
        @try {
            AGColourMatrix dim = {{.27,0,0,0,0,.27,0,0,0,0,.27,0,0,0,0,.27,.1679,.1679,.1679,.73}};
            AGColourMatrix light = {{.1742,-.0998,-.0194,0,-.0509,.1252,-.0193,0,
                -.0509,-.0998,.2057,0,0,0,0,1,.8625,.87,.885,0}};
            NSMethodSignature *sig = [cls methodSignatureForSelector:@selector(colorEffectMatrix:)];
            NSUInteger size = 0;
            if (sig.numberOfArguments == 3)
                NSGetSizeAndAlignment([sig getArgumentTypeAtIndex:2], &size, NULL);
            if (size == sizeof(AGColourMatrix)) {
                id matrix = [(Class<AGMatrixEffects>)cls colorEffectMatrix:dark ? dim : light];
                id blur = [UIBlurEffect effectWithBlurRadius:20.0];
                id sat = [(Class<AGSearchColourEffects>)cls colorEffectSaturate:1.8];
                if (blur && matrix && sat) {
                    [view setBackgroundEffects:dark ? @[blur,sat,matrix] : @[blur,matrix]];
                    applied = YES;
                }
            }
        } @catch (__unused NSException *exception) {}
    }
    if (!applied && !reduced) view.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
    view.backgroundColor = reduced ? [UIColor colorWithWhite:dark ? .23 : .83 alpha:1] : UIColor.clearColor;
    if (kIOS18DebugLog) IOS18DebugLog([NSString stringWithFormat:@"Spotlight keyboard %@ %@ matrix=%d dark=%d glass=%d",
        NSStringFromClass(view.class),NSStringFromCGRect(view.bounds),applied,dark,IOS18ClassifyGlassEffect(view.effect)]);
}

static void AGTransition(UIView *host) {
    if (!AGEnabled() || CGRectIsEmpty(host.bounds) || UIAccessibilityIsReduceTransparencyEnabled()) return;
    BOOL dark = host.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    for (UIView *child in host.subviews) {
        if ([child isKindOfClass:NSClassFromString(@"SPUIKeyboardGaussianBlurView")]) {
            if (AGNeedsUpdate(child, &AGGradientKey)) {
                @try {
                    for (id filter in child.layer.filters) {
                        if ([[filter valueForKey:@"type"] isEqual:@"gaussianBlur"]) {
                            [filter setValue:@27 forKey:@"inputRadius"];
                            [child.layer setValue:@0.125 forKey:@"scale"];
                            if (kIOS18DebugLog) IOS18DebugLog(@"Spotlight Gaussian 27 scale 0.125");
                        }
                    }
                } @catch (__unused NSException *exception) {}
            }
        }
        for (UIView *part in child.subviews) {
            if (![part isKindOfClass:NSClassFromString(@"SPUIKeyboardGradientView")] ||
                ![part.layer isKindOfClass:CAGradientLayer.class] || !AGNeedsUpdate(part,&AGGradientKey)) continue;
            CAGradientLayer *g = (CAGradientLayer *)part.layer;
            CGFloat white = (dark ? 44.0 : 192.0)/255.0;
            g.locations = @[@0,@0.1,@0.25,@1];
            g.colors = @[(id)[UIColor colorWithWhite:white alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:white alpha:.4].CGColor,
                         (id)[UIColor colorWithWhite:white alpha:.39].CGColor,
                         (id)[UIColor colorWithWhite:white alpha:.27].CGColor];
            if (kIOS18DebugLog) IOS18DebugLog([NSString stringWithFormat:@"Spotlight gradient %@ dark=%d",NSStringFromCGRect(g.bounds),dark]);
        }
    }
}

%group AGKB
%hook UIKBBackdropView
- (void)layoutSubviews {
    %orig;
    AGKeyboard((UIVisualEffectView *)self);
}
%end
%end
%group AGAssistant
%hook UIKBVisualEffectView
- (void)layoutSubviews {
    %orig;
    AGKeyboard((UIVisualEffectView *)self);
}
%end
%end
%group AGTransitionGroup
%hook SPUIDynamicKeyboardVisualEffectView
- (void)layoutSubviews {
    %orig;
    AGTransition((UIView *)self);
}
%end
%end

static char AGHeaderStyleKey, AGClipKey;
%group AGSpotlightSearch
%hook SPUIHeaderBlurView
- (void)layoutSubviews {
    %orig;
    UIVisualEffectView *header = (UIVisualEffectView *)self;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || CGRectIsEmpty(header.bounds)) return;
    UIView *content = header.contentView;
    if (!content) return;
    if (AGNeedsUpdate(header, &AGHeaderStyleKey) || IOS18ClassifyGlassEffect(header.effect)) {
        AGApplySearchEffects(header);
    }
    IOS18SetContinuousCornerRadius(header, 16.0);
    IOS18SetContinuousCornerRadius(content, 16.0);
    if (content.layer.borderWidth) content.layer.borderWidth = 0;
    if (!header.clipsToBounds) header.clipsToBounds = YES;
    if (!UIAccessibilityIsReduceTransparencyEnabled()) {
        BOOL dark = header.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        UIColor *tint = [UIColor colorWithWhite:dark ? 1.0 : 0.0 alpha:dark ? 0.10 : 0.04];
        if (![content.backgroundColor isEqual:tint]) content.backgroundColor = tint;
    }
    // 23G90 still composites a specular stroke. Clip only the perimeter,
    // leaving the 48 pt input frame and keyboard hit targets unchanged.
    CALayer *clip = objc_getAssociatedObject(header, &AGClipKey);
    if (!clip) {
        clip = [CALayer layer];
        clip.backgroundColor = UIColor.blackColor.CGColor;
        clip.cornerCurve = kCACornerCurveContinuous;
        clip.cornerRadius = 16.0;
        objc_setAssociatedObject(header, &AGClipKey, clip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect inner = CGRectInset(header.bounds, 1.25, 1.25);
    if (header.layer.mask != clip || !CGRectEqualToRect(clip.frame, inner)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        clip.frame = inner;
        header.layer.mask = clip;
        [CATransaction commit];
    }
}
%end
%end

void IOS18InitSpotlightSearch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class kb = NSClassFromString(@"UIKBBackdropView");
        Class assistant = NSClassFromString(@"UIKBVisualEffectView");
        Class transition = NSClassFromString(@"SPUIDynamicKeyboardVisualEffectView");
        if ([kb isSubclassOfClass:UIVisualEffectView.class]) {
            %init(AGKB, UIKBBackdropView=kb);
        }
        if ([assistant isSubclassOfClass:UIVisualEffectView.class] && ![assistant isSubclassOfClass:kb]) {
            %init(AGAssistant, UIKBVisualEffectView=assistant);
        }
        if ([transition isSubclassOfClass:UIView.class]) {
            %init(AGTransitionGroup, SPUIDynamicKeyboardVisualEffectView=transition);
        }
        for (NSString *name in @[UIKeyboardWillChangeFrameNotification, UIKeyboardDidChangeFrameNotification,
                                 UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
            [[NSNotificationCenter defaultCenter] addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    ++AGEpoch;
                    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                        if (![scene isKindOfClass:UIWindowScene.class]) continue;
                        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
                            if (!win.hidden) [win setNeedsLayout];
                        }
                    }
                }];
        }

        Class header = NSClassFromString(@"SPUIHeaderBlurView");
        if ([header isSubclassOfClass:UIVisualEffectView.class]) {
            %init(AGSpotlightSearch, SPUIHeaderBlurView=header);
        }
    });
}

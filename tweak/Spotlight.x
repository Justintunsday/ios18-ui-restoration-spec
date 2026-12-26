#import "Common.h"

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

static char AGHeaderStyleKey, AGClipKey;
%group AGSpotlightSearch
%hook SPUIHeaderBlurView
- (void)layoutSubviews {
    %orig;
    UIVisualEffectView *header = (UIVisualEffectView *)self;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || CGRectIsEmpty(header.bounds)) return;
    UIView *content = header.contentView;
    if (!content) return;
    if (!objc_getAssociatedObject(header, &AGHeaderStyleKey)) {
        objc_setAssociatedObject(header, &AGHeaderStyleKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
        Class header = NSClassFromString(@"SPUIHeaderBlurView");
        if ([header isSubclassOfClass:UIVisualEffectView.class]) {
            %init(AGSpotlightSearch, SPUIHeaderBlurView=header);
        }
    });
}

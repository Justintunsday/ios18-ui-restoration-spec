#import "Common.h"

// Only the remote Spotlight header. Keep the original content, accessories,
// keyboard, cancellation controls and all system-managed sublayers in place.
static char AGHeaderStyleKey;
static char AGHeaderClipKey;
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
        header.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
        content.backgroundColor = UIColor.tertiarySystemFillColor;
    }
    // Keep the underlying continuous curve outside the visible circular mask at the corners.
    if (fabs(content.layer.cornerRadius - 7.0) > 0.01) {
        content.layer.cornerCurve = kCACornerCurveContinuous;
        content.layer.cornerRadius = 7.0;
    }
    if (content.layer.borderWidth) content.layer.borderWidth = 0;
    if (fabs(header.layer.cornerRadius - 7.0) > 0.01) {
        header.layer.cornerCurve = kCACornerCurveContinuous;
        header.layer.cornerRadius = 7.0;
    }
    if (!header.clipsToBounds) header.clipsToBounds = YES;
    // SearchUI paints a refractive hairline even after replacing the blur.
    // Clip just its perimeter without changing hit testing or text insets.
    CAShapeLayer *clip = objc_getAssociatedObject(header, &AGHeaderClipKey);
    if (!clip) {
        clip = [CAShapeLayer layer];
        objc_setAssociatedObject(header, &AGHeaderClipKey, clip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (header.layer.mask != clip || !CGRectEqualToRect(clip.frame, header.bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        clip.frame = header.bounds;
        CGRect inner = CGRectInset(clip.bounds, 1.5, 1.5);
        clip.path = [UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:12.0].CGPath;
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

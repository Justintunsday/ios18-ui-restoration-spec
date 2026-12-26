#import "Common.h"

// Only the remote Spotlight header. Keep the original content, accessories,
// keyboard, cancellation controls and all system-managed sublayers in place.
static char AGHeaderStyleKey;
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
    if (fabs(content.layer.cornerRadius - 12.0) > 0.01) {
        content.layer.cornerCurve = kCACornerCurveContinuous;
        content.layer.cornerRadius = 12.0;
    }
    if (content.layer.borderWidth) content.layer.borderWidth = 0;
    if (fabs(header.layer.cornerRadius - 12.0) > 0.01) {
        header.layer.cornerCurve = kCACornerCurveContinuous;
        header.layer.cornerRadius = 12.0;
    }
    if (!header.clipsToBounds) header.clipsToBounds = YES;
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

#import "Common.h"

// Spotlight keeps the editable field and its accessory buttons in contentView.
// Only replace the header backdrop, leaving the original input hierarchy intact.
static char AGSpotlightMaterialKey;
%group AGSpotlightSearch
%hook SPUIHeaderBlurView
- (void)layoutSubviews {
    %orig;
    UIVisualEffectView *header = (UIVisualEffectView *)self;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || CGRectIsEmpty(header.bounds)) return;
    UIView *content = header.contentView;
    if (!content || content.superview != header) return;
    UIView *material = objc_getAssociatedObject(header, &AGSpotlightMaterialKey);
    if (!material) {
        if (UIAccessibilityIsReduceTransparencyEnabled()) {
            material = [UIView new];
            material.backgroundColor = UIColor.secondarySystemBackgroundColor;
        } else {
            UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
                [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
            blur.contentView.backgroundColor = UIColor.tertiarySystemFillColor;
            material = blur;
        }
        material.userInteractionEnabled = NO;
        material.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(header, &AGSpotlightMaterialKey, material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (material.superview != content) [content insertSubview:material atIndex:0];
    if (!CGRectEqualToRect(material.frame, content.bounds)) material.frame = content.bounds;
    // The original field may use private glass layers even with effect == nil.
    for (CALayer *layer in header.layer.sublayers) {
        if (layer != content.layer && !layer.hidden) layer.hidden = YES;
    }
    for (UIView *surface in @[header, content]) {
        CALayer *layer = surface.layer;
        if (layer.borderWidth) layer.borderWidth = 0;
        if (layer.shadowOpacity) layer.shadowOpacity = 0;
        if (layer.mask) layer.mask = nil;
        if (layer.backgroundColor) layer.backgroundColor = nil;
        if (fabs(layer.cornerRadius-12.0) > 0.01) {
            layer.cornerCurve = kCACornerCurveContinuous;
            layer.cornerRadius = 12.0;
        }
        if (!layer.masksToBounds) layer.masksToBounds = YES;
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

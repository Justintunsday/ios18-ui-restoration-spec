#import "Common.h"

// Restrict the change to field-sized chrome inside Spotlight, never the
// fullscreen search backdrop or Siri suggestion containers.
static BOOL AGFieldSize(UIView *v) {
    CGSize size = v.bounds.size;
    return size.width >= 230 && size.height >= 34 && size.height <= 66;
}

static void AGTraceSearch(UIView *v, NSUInteger depth, NSMutableString *lines) {
    if (depth > 32 || lines.length > 90000) return;
    [lines appendFormat:@"%@%@ %@ r%.1f %@\n", [@"" stringByPaddingToLength:depth withString:@" " startingAtIndex:0],
        NSStringFromClass(v.class), NSStringFromCGRect(v.frame), v.layer.cornerRadius,
        [v isKindOfClass:UIVisualEffectView.class] ? NSStringFromClass(((UIVisualEffectView *)v).effect.class) : @""];
    for (UIView *child in v.subviews) AGTraceSearch(child, depth+1, lines);
}

static char AGClassicFieldKey;
%group AGSpotlightSearch
%hook UIVisualEffectView
- (void)layoutSubviews {
    %orig;
    UIVisualEffectView *bar = (UIVisualEffectView *)self;
    if (!IOS18FeatOn(IOS18FeatHomeSearchLibrary) || !AGFieldSize(bar)) return;
    BOOL styled = objc_getAssociatedObject(bar, &AGClassicFieldKey) != nil;
    if (IOS18ClassifyGlassEffect(bar.effect) == 1) {
        UIView *parent = bar.superview;
        for (int i=0; parent && i<6; i++,parent=parent.superview) {
            if ([parent isKindOfClass:UITextField.class] ||
                [NSStringFromClass(parent.class) containsString:@"SearchBar"] ||
                [NSStringFromClass(parent.class) containsString:@"SearchField"]) {
                objc_setAssociatedObject(bar, &AGClassicFieldKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                bar.effect = IOS18ClassicBlurForGlass();
                bar.backgroundColor = UIColor.tertiarySystemFillColor;
                styled = YES;
                break;
            }
        }
    }
    if (styled) {
        IOS18SetContinuousCornerRadius(bar, 12.0);
        bar.clipsToBounds = YES;
    }
}
%end
%end

void IOS18InitSpotlightSearch(void) {
    %init(AGSpotlightSearch);
    if (!kIOS18DebugLog) return;
    // Opt-in, one snapshot of class names and frames only. Never log query text.
    [[NSNotificationCenter defaultCenter] addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        UIWindow *window = note.object;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (!kIOS18DebugLog || window.hidden) return;
            NSMutableString *lines = [NSMutableString string];
            AGTraceSearch(window, 0, lines);
            IOS18DebugLog(lines);
        });
    }];
}

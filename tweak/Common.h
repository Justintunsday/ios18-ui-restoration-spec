#pragma once

// Common.h — Shared runtime state, fast utilities, and module entry points for IOS18ClassicUI
// Target: iOS 26.6.2 (23G90) -> iOS 18.5 (22F76), 393x852 pt @3x

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <math.h>
#import <unistd.h>
#import "Prefs.h"

typedef NS_ENUM(uint8_t, IOS18ProcessKind) {
    IOS18ProcOther = 0,
    IOS18ProcSpringBoard,
    IOS18ProcPoster,
    IOS18ProcSpotlight,
    IOS18ProcPhone,
    IOS18ProcCalculator,
    IOS18ProcSafari,
    IOS18ProcMusic,
    IOS18ProcIconServicesAgent
};

extern BOOL kIOS18RollbackEnabled;
extern uint32_t kIOS18FeatureMask;
extern BOOL kIOS18DebugLog;
extern BOOL kIOS18AdaptiveBlur;
extern BOOL kIsSystemShellProcess;
extern BOOL kIsPosterProcess;
extern BOOL kIsSpotlightProcess;
extern BOOL kSkipCompatDesign;
extern IOS18ProcessKind kIOS18ProcKind;

static inline BOOL IOS18FeatOn(uint32_t feat) {
    return kIOS18RollbackEnabled && ((kIOS18FeatureMask & feat) != 0);
}

static const NSInteger kIOS18ClassicBlurTag = 0x181818;

// Shared private framework declarations
@interface MTMaterialView : UIView
+ (instancetype)materialViewWithRecipe:(long long)recipe;
+ (instancetype)materialViewWithRecipeNamesByTraitCollection:(NSDictionary *)recipes
                                                    inBundle:(NSBundle *)bundle
                                                     options:(NSUInteger)options
                                            initialWeighting:(double)weighting
                                             scaleAdjustment:(id)scaleAdjustment
                               compatibleWithTraitCollection:(UITraitCollection *)traitCollection;
@property (nonatomic, assign) long long recipe;
@property (nonatomic, copy) NSString *recipeName;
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

struct IOS18IconImageInfo {
    CGSize size;
    double scale;
    double continuousCornerRadius;
};

// Shared utility functions (defined once in Tweak.x)
extern BOOL IOS18FlagExists(const char *key);
extern void IOS18DebugLog(NSString *line);

extern uint8_t IOS18ClassifyGlassEffect(UIVisualEffect *effect); // 0=none, 1=glass, 2=container
extern BOOL IOS18IsViewGlassObject(id obj);
extern void IOS18ClearViewGlass(UIView *v);
extern void IOS18HideGlassSubviews(UIView *v);
extern void IOS18SetContinuousCornerRadius(UIView *v, CGFloat radius);
extern UIUserInterfaceStyle IOS18MaterialUserInterfaceStyleForView(UIView *view);
extern void IOS18FrostedBackdropInRect(UIView *hostView, CGRect frame, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style);
extern void IOS18EnsureFrostedBackdrop(UIView *hostView, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style);
extern BOOL IOS18InCC(UIView *view);
extern NSInteger IOS18FixScreenSizeCategory(UIScreen *screen, NSInteger orig);
extern UIColor *IOS18GlassEffectTintColor(UIVisualEffect *effect);
extern UIVisualEffect *IOS18ClassicBlurForGlass(void);

// Module initializers
extern void IOS18InitIconGlassOff(void);
extern void IOS18InitSpringBoardHome(void);
extern void IOS18InitCoverSheetPoster(void);
extern void IOS18InitSpringBoardCoverSheet(void);
extern void IOS18InitControlCenter(void);
extern void IOS18InitPhoneClassic(void);
extern void IOS18InitCalculatorClassic(void);
extern void IOS18InitSafariClassic(void);
extern void IOS18InitMusicClassic(void);

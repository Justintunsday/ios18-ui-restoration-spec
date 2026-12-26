//
// Tweak.x — antiglass (v0.10.59-alpha.2)
// Core runtime entry point, fast-path feature-flag & Liquid Glass rollback,
// shared UI/material helpers, and sandbox icon mirror for SpringBoard.
//
// Target: iOS 26.6.2 (23G90) -> iOS 18.5 (22F76), 393x852 pt @3x
//

#import "Common.h"
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <notify.h>
#import <os/lock.h>
#import <string.h>
#import <substrate.h>
#import <sys/stat.h>

BOOL kIOS18RollbackEnabled = YES;
BOOL kIOS18DebugLog = NO;
BOOL kIOS18AdaptiveBlur = YES;
BOOL kIsSystemShellProcess = NO;
BOOL kIsPosterProcess = NO;
BOOL kIsSpotlightProcess = NO;
BOOL kSkipCompatDesign = NO;
IOS18ProcessKind kIOS18ProcKind = IOS18ProcOther;

// ============================================================================
// Shared Low-Overhead Runtime Helpers
// ============================================================================
BOOL IOS18FlagExists(const char *key) {
    if (!key || !*key) return NO;
    char path[128];
    int n = snprintf(path, sizeof(path), "/private/var/tmp/ios18spec.%s", key);
    if (n <= 0 || (size_t)n >= sizeof(path)) return NO;
    return access(path, F_OK) == 0;
}

void IOS18DebugLog(NSString *line) {
    if (!kIOS18DebugLog || !line.length) return;
    static NSString *sLogPath = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sLogPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ios18spec-loaded.txt"];
    });
    FILE *fp = fopen(sLogPath.UTF8String, "a");
    if (fp) {
        fprintf(fp, "%s\n", line.UTF8String);
        fclose(fp);
    }
}

@protocol IOS18GlassEffectTintProto <NSObject>
@optional
- (UIColor *)tintColor;
@end

UIColor *IOS18GlassEffectTintColor(UIVisualEffect *effect) {
    if (!effect || ![effect respondsToSelector:@selector(tintColor)]) return nil;
    UIColor *tint = [(id<IOS18GlassEffectTintProto>)effect tintColor];
    if ([tint isKindOfClass:[UIColor class]]) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        BOOL ok = [tint getRed:&r green:&g blue:&b alpha:&a];
        CGFloat ca = ok ? a : CGColorGetAlpha(tint.CGColor);
        if (ca > 0.01) return tint;
    }
    return nil;
}

// Fast-path UIGlassEffect classifier: 2 pointer/ISA checks skip 99.9% of calls
// (UIBlurEffect & UIVibrancyEffect) with zero NSStringFromClass allocations.
uint8_t IOS18ClassifyGlassEffect(UIVisualEffect *effect) {
    if (!effect) return 0;
    static Class sBlurCls = Nil;
    static Class sVibCls = Nil;
    static Class sGlassCls = Nil;
    static Class sGlassContainerCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sBlurCls = [UIBlurEffect class];
        sVibCls = [UIVibrancyEffect class];
        sGlassCls = NSClassFromString(@"UIGlassEffect");
        sGlassContainerCls = NSClassFromString(@"UIGlassContainerEffect");
    });
    Class cls = object_getClass(effect);
    if (cls == sBlurCls || cls == sVibCls) return 0;
    if (sGlassContainerCls && [effect isKindOfClass:sGlassContainerCls]) return 2;
    if (sGlassCls && [effect isKindOfClass:sGlassCls]) return 1;
    if ([effect isKindOfClass:sBlurCls] || [effect isKindOfClass:sVibCls]) return 0;
    const char *cname = class_getName(cls);
    if (cname) {
        if (strstr(cname, "GlassContainerEffect")) return 2;
        if (strstr(cname, "GlassEffect")) return 1;
    }
    return 0;
}

UIVisualEffect *IOS18ClassicBlurForGlass(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    UIBlurEffectStyle style = UIAccessibilityDarkerSystemColorsEnabled()
        ? UIBlurEffectStyleSystemThinMaterial
        : UIBlurEffectStyleSystemUltraThinMaterial;
    return [UIBlurEffect effectWithStyle:style];
}

BOOL IOS18IsViewGlassObject(id obj) {
    if (!obj) return NO;
    static Class sViewGlassCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sViewGlassCls = NSClassFromString(@"_UIViewGlass");
    });
    if (sViewGlassCls && [obj isKindOfClass:sViewGlassCls]) return YES;
    const char *cname = class_getName(object_getClass(obj));
    return cname && (strstr(cname, "ViewGlass") != NULL || strstr(cname, "GlassGroup") != NULL);
}

void IOS18ClearViewGlass(UIView *v) {
    if (!v || ![v respondsToSelector:@selector(_setBackground:)]) return;
    if (![v respondsToSelector:@selector(_background)] || IOS18IsViewGlassObject([v _background])) {
        [v _setBackground:nil];
    }
}

void IOS18HideGlassSubviews(UIView *v) {
    if (!v) return;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || sub.tag == kIOS18ClassicBlurTag) continue;
        const char *cname = class_getName(object_getClass(sub));
        if (cname && (strstr(cname, "Glass") != NULL ||
                      strstr(cname, "Rim") != NULL ||
                      strstr(cname, "Specular") != NULL)) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
}

void IOS18SetContinuousCornerRadius(UIView *v, CGFloat radius) {
    if (!v) return;
    if ([v respondsToSelector:@selector(_setContinuousCornerRadius:)]) {
        if ([v respondsToSelector:@selector(_continuousCornerRadius)] &&
            fabs([v _continuousCornerRadius] - radius) < 0.01) {
            return;
        }
        [v _setContinuousCornerRadius:radius];
    } else {
        CALayer *layer = v.layer;
        if (fabs(layer.cornerRadius - radius) >= 0.01) layer.cornerRadius = radius;
        if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
        if (!v.clipsToBounds) v.clipsToBounds = YES;
    }
}

UIUserInterfaceStyle IOS18MaterialUserInterfaceStyleForView(UIView *view) {
    UITraitCollection *traits = view.traitCollection;
    static BOOL sHasSBHHelper = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sHasSBHHelper = [UITraitCollection respondsToSelector:@selector(sbh_materialUserInterfaceStyleFromTraitCollection:)];
    });
    if (traits && sHasSBHHelper) {
        return [UITraitCollection sbh_materialUserInterfaceStyleFromTraitCollection:traits];
    }
    return traits ? traits.userInterfaceStyle : UIUserInterfaceStyleUnspecified;
}

static char kIOS18FrostedBackdropAssocKey;

void IOS18FrostedBackdropInRect(UIView *hostView, CGRect frame, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style) {
    if (!hostView || hostView.bounds.size.width < 1.0 || hostView.bounds.size.height < 1.0) return;

    UIView *classicBlur = objc_getAssociatedObject(hostView, &kIOS18FrostedBackdropAssocKey);
    if (!classicBlur) {
        static Class sMTCls = Nil;
        static BOOL sMTHasRecipe = NO;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            sMTCls = NSClassFromString(@"MTMaterialView");
            sMTHasRecipe = sMTCls && [sMTCls respondsToSelector:@selector(materialViewWithRecipe:)];
        });
        if (!kIOS18AdaptiveBlur && sMTHasRecipe) {
            MTMaterialView *mt = [sMTCls materialViewWithRecipe:19];
            if ([mt respondsToSelector:@selector(setBlurEnabled:)]) [mt setBlurEnabled:YES];
            if ([mt respondsToSelector:@selector(setWeighting:)]) mt.weighting = 1.0;
            mt.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            classicBlur = mt;
        }
        if (!classicBlur) {
            UIBlurEffect *blur = [UIBlurEffect effectWithStyle:style];
            UIVisualEffectView *vev = [[UIVisualEffectView alloc] initWithEffect:blur];
            if (!kIOS18AdaptiveBlur) {
                vev.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:whiteAlpha];
            }
            classicBlur = vev;
        }
        classicBlur.tag = kIOS18ClassicBlurTag;
        classicBlur.userInteractionEnabled = NO;
        classicBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        classicBlur.layer.cornerCurve = kCACornerCurveContinuous;
        classicBlur.clipsToBounds = YES;
        [hostView insertSubview:classicBlur atIndex:0];
        objc_setAssociatedObject(hostView, &kIOS18FrostedBackdropAssocKey, classicBlur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (classicBlur.superview != hostView) {
        [hostView insertSubview:classicBlur atIndex:0];
    } else if (hostView.subviews.firstObject != classicBlur) {
        [hostView sendSubviewToBack:classicBlur];
    }

    if (!CGRectEqualToRect(classicBlur.frame, frame)) classicBlur.frame = frame;
    if (fabs(classicBlur.layer.cornerRadius - cornerRadius) >= 0.01) classicBlur.layer.cornerRadius = cornerRadius;
    if (classicBlur.hidden) classicBlur.hidden = NO;
    if (classicBlur.alpha < 0.999) classicBlur.alpha = 1.0;
}

void IOS18EnsureFrostedBackdrop(UIView *hostView, CGFloat cornerRadius, CGFloat whiteAlpha, UIBlurEffectStyle style) {
    IOS18FrostedBackdropInRect(hostView, hostView.bounds, cornerRadius, whiteAlpha, style);
}

BOOL IOS18InCC(UIView *view) {
    static Class sCCContainerCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sCCContainerCls = NSClassFromString(@"CCUIContentModuleContentContainerView");
    });
    if (!sCCContainerCls) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if ([v isKindOfClass:sCCContainerCls]) return YES;
    }
    return NO;
}

// Exact 22F76 / 23G90 screen-size fallback for 393x852 @3x (2556 px) when
// MobileGestalt ProductType is not in Apple's hardcoded hash table.
NSInteger IOS18FixScreenSizeCategory(UIScreen *screen, NSInteger orig) {
    if (orig != 0 || !screen) return orig;
    if (screen.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return orig;
    CGFloat maxPt = MAX(screen.bounds.size.width, screen.bounds.size.height);
    if (maxPt >= 850.0 && maxPt <= 880.0) return 5;  // 393x852 / 402x874
    if (maxPt >= 920.0 && maxPt <= 970.0) return 10; // Pro Max
    return orig;
}

// ============================================================================
// 1. System-Wide Liquid Glass Opt-Out (Single-Pass Feature Flags + Cached Compat)
// ============================================================================
static inline BOOL IOS18FeatureIsGlassName(const char *f) {
    for (const char *p = f; *p; p++) {
        char c = *p;
        if (c == 'S' || c == 's') {
            if (p[1] == 'o' && strncmp(p + 2, "larium", 6) == 0) return YES;
        } else if (c == 'L') {
            if (p[1] == 'i' && strncmp(p + 2, "quidGlass", 9) == 0) return YES;
        } else if (c == 'E') {
            if (p[1] == 'n' && strncmp(p + 2, "hancedGlass", 11) == 0) return YES;
        }
    }
    return NO;
}

static BOOL (*orig_UISolariumEnabled)(void);
static BOOL hook_UISolariumEnabled(void) {
    return (kIOS18RollbackEnabled && !kSkipCompatDesign) ? NO
        : (orig_UISolariumEnabled ? orig_UISolariumEnabled() : NO);
}

static BOOL (*orig_os_feature_enabled_impl)(const char *domain, const char *feature);
static BOOL hook_os_feature_enabled_impl(const char *domain, const char *feature) {
    if (kIOS18RollbackEnabled && feature) {
        if (IOS18FeatureIsGlassName(feature)) {
            return NO;
        }
        if (domain) {
            switch (kIOS18ProcKind) {
                case IOS18ProcSpringBoard:
                case IOS18ProcPoster:
                    if (domain[0] == 'S' && strcmp(domain, "SpringBoard") == 0 &&
                        (strcmp(feature, "SUTU") == 0 || strcmp(feature, "Prism") == 0)) {
                        return NO;
                    }
                    break;
                case IOS18ProcPhone:
                    if (domain[0] == 'T' && strcmp(domain, "TelephonyUtilities") == 0 &&
                        strcmp(feature, "PhoneClassicNewFavorites") == 0) {
                        return NO;
                    }
                    break;
                case IOS18ProcSafari:
                    if (domain[0] == 'S' && strcmp(domain, "Safari") == 0 &&
                        (strcmp(feature, "slm") == 0 ||
                         strcmp(feature, "ctb") == 0 ||
                         strcmp(feature, "tc") == 0)) {
                        return NO;
                    }
                    break;
                case IOS18ProcMusic:
                    if (domain[0] == 'M') {
                        if (strcmp(domain, "Music") == 0) {
                            if (strcmp(feature, "bilby") == 0 ||
                                strcmp(feature, "joe") == 0 ||
                                strcmp(feature, "in_with_the_new") == 0) {
                                return NO;
                            }
                        } else if (strcmp(domain, "MusicKit") == 0) {
                            if (strcmp(feature, "library_pins") == 0) return NO;
                        } else if (strcmp(domain, "MusicUI") == 0) {
                            if (strcmp(feature, "account_hub") == 0) return NO;
                        }
                    }
                    break;
                default:
                    break;
            }
        }
    }
    return orig_os_feature_enabled_impl(domain, feature);
}

static CFTypeRef (*orig_CFBundleGetValueForInfoDictionaryKey)(CFBundleRef bundle, CFStringRef key);
static CFTypeRef hook_CFBundleGetValueForInfoDictionaryKey(CFBundleRef bundle, CFStringRef key) {
    if (kIOS18RollbackEnabled && bundle && key &&
        bundle == CFBundleGetMainBundle() &&
        CFEqual(key, CFSTR("UIDesignRequiresCompatibility"))) {
        return kCFBooleanTrue;
    }
    return orig_CFBundleGetValueForInfoDictionaryKey(bundle, key);
}

static CFDictionaryRef (*orig_CFBundleGetInfoDictionary)(CFBundleRef bundle);
static CFDictionaryRef hook_CFBundleGetInfoDictionary(CFBundleRef bundle) {
    CFDictionaryRef orig = orig_CFBundleGetInfoDictionary(bundle);
    if (kIOS18RollbackEnabled && bundle && orig && bundle == CFBundleGetMainBundle()) {
        if (CFDictionaryGetValue(orig, CFSTR("UIDesignRequiresCompatibility")) != kCFBooleanTrue) {
            static CFDictionaryRef sPatchedCFDict = NULL;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                CFMutableDictionaryRef mut = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, orig);
                if (mut) {
                    CFDictionarySetValue(mut, CFSTR("UIDesignRequiresCompatibility"), kCFBooleanTrue);
                    sPatchedCFDict = mut;
                }
            });
            if (sPatchedCFDict) return sPatchedCFDict;
        }
    }
    return orig;
}

%group CompatBundleHooks
%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (kIOS18RollbackEnabled &&
        self == [NSBundle mainBundle] &&
        [key isEqualToString:@"UIDesignRequiresCompatibility"]) {
        return @YES;
    }
    return %orig(key);
}

- (NSDictionary<NSString *, id> *)infoDictionary {
    NSDictionary<NSString *, id> *orig = %orig;
    if (kIOS18RollbackEnabled && self == [NSBundle mainBundle] && orig) {
        if (![orig[@"UIDesignRequiresCompatibility"] boolValue]) {
            static os_unfair_lock sDictLock = OS_UNFAIR_LOCK_INIT;
            static NSDictionary<NSString *, id> *sLastOrig = nil;
            static NSDictionary<NSString *, id> *sLastPatched = nil;
            os_unfair_lock_lock(&sDictLock);
            if (sLastOrig == orig && sLastPatched) {
                NSDictionary<NSString *, id> *hit = sLastPatched;
                os_unfair_lock_unlock(&sDictLock);
                return hit;
            }
            os_unfair_lock_unlock(&sDictLock);

            NSMutableDictionary *mut = [orig mutableCopy];
            mut[@"UIDesignRequiresCompatibility"] = @YES;
            NSDictionary<NSString *, id> *patched = [mut copy];

            os_unfair_lock_lock(&sDictLock);
            sLastOrig = orig;
            sLastPatched = patched;
            os_unfair_lock_unlock(&sDictLock);
            return patched;
        }
    }
    return orig;
}

%end
%end // CompatBundleHooks

// ============================================================================
// 2. Public UIVisualEffectView L1 Rollback (Fast-Path UIGlassEffect -> UIBlurEffect)
// ============================================================================
%group GlassVisualEffectHooks
%hook UIVisualEffectView

- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && effect) {
        uint8_t kind = IOS18ClassifyGlassEffect(effect);
        if (kind == 2) {
            return %orig(nil);
        }
        if (kind == 1) {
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
    }
    return %orig(effect);
}

- (void)setEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && effect) {
        uint8_t kind = IOS18ClassifyGlassEffect(effect);
        if (kind == 2) {
            %orig(nil);
            return;
        }
        if (kind == 1) {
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
    }
    %orig(effect);
}

%end
%end // GlassVisualEffectHooks

// ============================================================================
// 3. SpringBoard Classic Icon Sandbox Mirror & Cache Purge Listener
// ============================================================================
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
    // iconservicesagent can read them identically on both RootHide and Rootless.
    NSString *srcDir = @"/var/mobile/Library/IOS18Icons";
    struct stat st;
    if (stat(srcDir.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dstDir = @"/private/var/tmp/ios18spec-icons";
    NSString *dstDark = [dstDir stringByAppendingPathComponent:@"dark"];
    if (access(dstDark.fileSystemRepresentation, F_OK) != 0) {
        [fm createDirectoryAtPath:dstDark withIntermediateDirectories:YES attributes:nil error:nil];
        chmod(dstDir.fileSystemRepresentation, 0755);
        chmod(dstDark.fileSystemRepresentation, 0755);
    }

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
        IOS18DebugLog([NSString stringWithFormat:@"Mirrored %lu classic system icons -> %@", (unsigned long)updated, dstDir]);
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

// ============================================================================
// 4. Constructor
// ============================================================================
%ctor {
    @autoreleasepool {
        if (IOS18FlagExists("disable")) {
            kIOS18RollbackEnabled = NO;
            return;
        }
        kIOS18DebugLog = IOS18FlagExists("debug");

        NSString *procName = [[NSProcessInfo processInfo] processName] ?: @"";
        if ([procName isEqualToString:@"SpringBoard"]) {
            kIOS18ProcKind = IOS18ProcSpringBoard;
            kIsSystemShellProcess = YES;
        } else if ([procName isEqualToString:@"Spotlight"]) {
            kIOS18ProcKind = IOS18ProcSpotlight;
            kIsSpotlightProcess = YES;
        } else if ([procName isEqualToString:@"PosterBoard"] || [procName containsString:@"Poster"]) {
            kIOS18ProcKind = IOS18ProcPoster;
            kIsPosterProcess = YES;
        } else if ([procName isEqualToString:@"iconservicesagent"]) {
            kIOS18ProcKind = IOS18ProcIconServicesAgent;
        } else if ([procName isEqualToString:@"MobilePhone"]) {
            kIOS18ProcKind = IOS18ProcPhone;
        } else if ([procName isEqualToString:@"Calculator"]) {
            kIOS18ProcKind = IOS18ProcCalculator;
        } else if ([procName isEqualToString:@"MobileSafari"]) {
            kIOS18ProcKind = IOS18ProcSafari;
        } else if ([procName isEqualToString:@"Music"]) {
            kIOS18ProcKind = IOS18ProcMusic;
        }

        // Keep SpringBoard, PosterBoard, Poster extensions, iconservicesagent, and Spotlight
        // out of UIDesignRequiresCompatibility so live Gaussian blur, PosterBoard editor layout,
        // and Spotlight SearchUI pill/suggestions layout stay intact.
        kSkipCompatDesign = kIsSystemShellProcess || kIsSpotlightProcess || kIsPosterProcess ||
                            (kIOS18ProcKind == IOS18ProcIconServicesAgent);

        if (!kIsSpotlightProcess) {
            void *ffSym = dlsym(RTLD_DEFAULT, "_os_feature_enabled_impl");
            if (ffSym) {
                MSHookFunction(ffSym,
                               (void *)hook_os_feature_enabled_impl,
                               (void **)&orig_os_feature_enabled_impl);
            }
            %init(GlassVisualEffectHooks);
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
            %init(CompatBundleHooks);
        }

        switch (kIOS18ProcKind) {
            case IOS18ProcSpringBoard: {
                IOS18SyncClassicIconsToSandboxMirror();
                kIOS18AdaptiveBlur = !IOS18FlagExists("legacyblur");
                IOS18InitIconGlassOff();
                IOS18InitSpringBoardHome();
                IOS18InitControlCenter();
                IOS18InitCoverSheetPoster();
                IOS18InitSpringBoardCoverSheet();
                static int sSBRefreshToken = 0;
                notify_register_dispatch("com.ios18spec.classicui.refreshSpringBoard",
                                         &sSBRefreshToken,
                                         dispatch_get_main_queue(),
                                         ^(int token) {
                    (void)token;
                    IOS18PurgeSpringBoardIconCaches();
                });
                break;
            }
            case IOS18ProcSpotlight:
                IOS18InitIconGlassOff();
                break;
            case IOS18ProcPoster:
                IOS18InitCoverSheetPoster();
                break;
            case IOS18ProcPhone:
                IOS18InitPhoneClassic();
                break;
            case IOS18ProcCalculator:
                IOS18InitCalculatorClassic();
                break;
            case IOS18ProcSafari:
                IOS18InitSafariClassic();
                break;
            case IOS18ProcMusic:
                IOS18InitMusicClassic();
                break;
            default:
                if (NSClassFromString(@"PREditorRootViewController") != nil ||
                    NSClassFromString(@"CSProminentTimeView") != nil) {
                    IOS18InitCoverSheetPoster();
                }
                break;
        }

        if (kIOS18DebugLog) {
            IOS18DebugLog([NSString stringWithFormat:@"v0.10.59-alpha.2 loaded in %@ (pid=%d, kind=%u, skipCompat=%d)",
                           procName, getpid(), (unsigned)kIOS18ProcKind, (int)kSkipCompatDesign]);
        }
    }
}

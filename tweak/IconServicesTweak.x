//
// IconServicesTweak.x — antiglass (v0.10.59-alpha.2)
// Pure Foundation + CoreGraphics + ImageIO (ZERO UIKit dependency!)
// Targets: iconservicesagent + every process loading IconServices / IconFoundation
//
// Unified iOS 18.5 (22F76) Icon Pipeline on iOS 26.6.2 (23G90):
//   1. Disables iOS 26 Solarium / Liquid Glass / EnhancedGlass switches in
//      IconServices (ISDefaults) and IconFoundation (IFDefaults + IFSymbol).
//   2. Serves classic iOS 18.5 system app icons (Light + Dark) at the
//      IconServices source (ISCustomIconManager) so Home Screen, Dock, Folders,
//      App Library, Spotlight, Settings, Notifications, Lock Screen, Switcher,
//      Control Center, Share Sheet, Siri, Screen Time, Battery, Storage, Alerts,
//      Shortcuts, and Widgets share one identical cached icon pipeline.
//   3. Preserves dynamic Calendar (com.apple.mobilecal) and SpringBoard live Clock.
//   4. Renders multi-layer CoreUI .iconstack / Icon Composer icons completely flat
//      via direct CSI parsing (FlatStack.h), stripping all auto-generated Liquid
//      Glass specular highlights, lighting, translucency, bevels, and drop shadows
//      while preserving authored colors, gradients, textures, opacity, and masks.
//   5. Restores exact iOS 18.5 continuous corner radius (0.225) and native flat
//      _CUIGraphicVariantVectorGlyph rendering for Settings colored menu icons.
//   6. Self-heals com.apple.IconsCache on install, version bump, icon update,
//      enable/disable toggle, and explicit refresh notifications.
//

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <notify.h>
#import <sys/stat.h>
#import <unistd.h>
#import <math.h>
#import <string.h>
#import <substrate.h>

#import "FlatStack.h"

static BOOL kISClassicEnabled = YES;
static BOOL kIsIconServicesAgent = NO;

static NSString *const kIOS18IconsCacheDir =
    @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache";
static NSString *const kIOS18CacheStampFile = @".antiglass-stamp";
static NSString *const kIOS18AlphaVersion = @"0.10.59~alpha2";
static NSString *const kIOS18SandboxIconsDir = @"/private/var/tmp/ios18spec-icons";

static void IOS18ISLog(NSString *line) {
    if (!line.length) return;
    // /private/var/tmp/ is explicitly read-write in iconservicesagent entitlements
    FILE *fp = fopen("/private/var/tmp/ios18spec-iconservices.log", "a");
    if (fp) {
        fprintf(fp, "[%d] %s\n", (int)getpid(), line.UTF8String);
        fclose(fp);
    }
}

static BOOL IOS18ISFlagExists(NSString *key) {
    NSString *path = [@"/private/var/tmp/ios18spec." stringByAppendingString:key];
    struct stat st;
    return stat(path.fileSystemRepresentation, &st) == 0;
}

// ----------------------------------------------------------------------------
// Sandbox-safe resolution of classic system icons directory
// ----------------------------------------------------------------------------
static BOOL IOS18DirHasClassicIcons(NSString *dir) {
    if (!dir.length) return NO;
    // Quick readable probe (Seatbelt-safe: stat/access/open test)
    NSString *probe = [dir stringByAppendingPathComponent:@"com.apple.Preferences.png"];
    if (access(probe.fileSystemRepresentation, R_OK) == 0) return YES;
    NSArray<NSString *> *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    for (NSString *e in entries) {
        if ([e hasSuffix:@".png"]) {
            NSString *full = [dir stringByAppendingPathComponent:e];
            if (access(full.fileSystemRepresentation, R_OK) == 0) return YES;
        }
    }
    return NO;
}

static NSString *IOS18ClassicIconsDir(void) {
    static NSString *sFoundDir = nil;
    static CFAbsoluteTime sLastProbe = 0;
    static NSObject *sLock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sLock = [[NSObject alloc] init]; });

    @synchronized(sLock) {
        if (sFoundDir && access(sFoundDir.fileSystemRepresentation, R_OK | X_OK) == 0) {
            return sFoundDir;
        }
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (sLastProbe > 0 && (now - sLastProbe) < 2.0) {
            return nil;
        }
        sLastProbe = now;

        NSMutableArray<NSString *> *cands = [NSMutableArray array];
        Dl_info info;
        if (dladdr((const void *)IOS18ISLog, &info) && info.dli_fname) {
            NSString *dylibPath = [NSString stringWithUTF8String:info.dli_fname];
            NSString *root = [[[[dylibPath stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent]
                stringByDeletingLastPathComponent];
            if (root.length > 1) {
                [cands addObject:[root stringByAppendingPathComponent:@"Library/Application Support/IOS18ClassicUI/Icons"]];
            }
        }
        [cands addObject:kIOS18SandboxIconsDir];
        [cands addObject:@"/var/jb/Library/Application Support/IOS18ClassicUI/Icons"];
        [cands addObject:@"/Library/Application Support/IOS18ClassicUI/Icons"];
        [cands addObject:@"/var/mobile/Library/IOS18Icons"];

        for (NSString *cand in cands) {
            if (IOS18DirHasClassicIcons(cand)) {
                sFoundDir = [cand copy];
                break;
            }
        }
        return sFoundDir;
    }
}

static NSString *IOS18IconsSignature(NSString *dir) {
    if (!dir.length) return @"none";
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *light = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSUInteger lCount = 0;
    for (NSString *f in light) {
        if ([f hasSuffix:@".png"]) lCount++;
    }
    NSString *darkDir = [dir stringByAppendingPathComponent:@"dark"];
    NSArray<NSString *> *dark = [fm contentsOfDirectoryAtPath:darkDir error:nil];
    NSUInteger dCount = 0;
    for (NSString *f in dark) {
        if ([f hasSuffix:@".png"]) dCount++;
    }
    struct stat st;
    long long mtime = (stat(dir.fileSystemRepresentation, &st) == 0) ? (long long)st.st_mtime : 0;
    return [NSString stringWithFormat:@"%lu:%lu:%lld", (unsigned long)lCount, (unsigned long)dCount, mtime];
}

// ----------------------------------------------------------------------------
// Automatic IconServices Cache Invalidation (com.apple.IconsCache)
// ----------------------------------------------------------------------------
static void IOS18PurgeIconsCacheDirectory(NSString *newStamp, BOOL exitAfterPurge) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:kIOS18IconsCacheDir error:nil];
    if (!items) return;

    NSUInteger removed = 0;
    for (NSString *item in items) {
        if ([item isEqualToString:kIOS18CacheStampFile]) continue;
        NSString *full = [kIOS18IconsCacheDir stringByAppendingPathComponent:item];
        if ([fm removeItemAtPath:full error:nil]) {
            removed++;
        }
    }
    NSString *stampPath = [kIOS18IconsCacheDir stringByAppendingPathComponent:kIOS18CacheStampFile];
    [newStamp writeToFile:stampPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    IOS18ISLog([NSString stringWithFormat:@"Purged com.apple.IconsCache (%lu entries) -> stamp=%@",
        (unsigned long)removed, newStamp]);
    if (exitAfterPurge) {
        // Exit cleanly so launchd respawns iconservicesagent with an empty in-memory store
        _exit(0);
    }
}

static void IOS18ValidateOrPurgeIconsCache(BOOL enabled) {
    NSString *dir = enabled ? IOS18ClassicIconsDir() : nil;
    NSString *expected = enabled
        ? [NSString stringWithFormat:@"antiglass:%@:on:%@", kIOS18AlphaVersion, IOS18IconsSignature(dir)]
        : [NSString stringWithFormat:@"antiglass:%@:off", kIOS18AlphaVersion];
    NSString *stampPath = [kIOS18IconsCacheDir stringByAppendingPathComponent:kIOS18CacheStampFile];
    NSString *current = [NSString stringWithContentsOfFile:stampPath encoding:NSUTF8StringEncoding error:nil];
    if (![current isEqualToString:expected]) {
        // Only purge when disabled if we previously wrote an enabled stamp (avoid unnecessary churn on stock boots)
        if (!enabled && (!current.length || [current hasSuffix:@":off"])) {
            [expected writeToFile:stampPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
            return;
        }
        IOS18PurgeIconsCacheDirectory(expected, NO);
    }
}

// ----------------------------------------------------------------------------
// Pure CoreGraphics + ImageIO loader & Custom ISCompositorResource
// ----------------------------------------------------------------------------
static CGImageRef IOS18LoadPNGAtPath(NSString *path) CF_RETURNS_RETAINED {
    if (!path.length) return NULL;
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!src) return NULL;
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    return img;
}

static id IOS18WrapCGImageInIFImage(CGImageRef cgImg, double scale) {
    if (!cgImg) return nil;
    Class ifImgCls = NSClassFromString(@"IFImage");
    if (!ifImgCls) return nil;
    SEL selInit = @selector(initWithCGImage:scale:);
    if (![ifImgCls instancesRespondToSelector:selInit]) return nil;
    id obj = [ifImgCls alloc];
    return ((id (*)(id, SEL, CGImageRef, double))objc_msgSend)(obj, selInit, cgImg, scale > 0.0 ? scale : 3.0);
}

@interface IOS18ClassicAppIconResource : NSObject
@property (nonatomic, copy)   NSString *bundleIdentifier;
@property (nonatomic, copy)   NSString *lightPath;
@property (nonatomic, copy)   NSString *darkPath;
@property (nonatomic, assign) NSInteger appearance;
@property (nonatomic, assign) NSInteger appearanceVariant;
@property (nonatomic, assign) NSInteger layoutDirection;
@property (nonatomic, assign) NSUInteger platform;
@end

@implementation IOS18ClassicAppIconResource

- (BOOL)isPrecomposed {
    // Unmasked square artwork so ISiOSAppRecipe applies the exact 0.225 mask only when requested
    return NO;
}

- (BOOL)hasDarkResource {
    return self.darkPath.length > 0;
}

- (BOOL)hasTintableResource {
    return NO;
}

- (BOOL)hasResourceWithAppearance:(NSInteger)appearance {
    if (appearance == 0) return self.lightPath.length > 0;
    if (appearance == 1) return self.darkPath.length > 0;
    return NO;
}

- (BOOL)hasResourceWithAppearance:(NSInteger)appearance appearanceString:(NSString *)str {
    (void)str;
    return [self hasResourceWithAppearance:appearance];
}

- (id)imageForSize:(CGSize)size scale:(double)scale {
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0.0 || size.height <= 0.0) {
        return nil;
    }
    if (!isfinite(scale) || scale <= 0.0) scale = 3.0;

    BOOL wantDark = (self.appearance == 1) && (self.darkPath.length > 0);
    NSString *path = wantDark ? self.darkPath : self.lightPath;
    CGImageRef src = IOS18LoadPNGAtPath(path);
    if (!src && wantDark && self.lightPath.length > 0) {
        wantDark = NO;
        src = IOS18LoadPNGAtPath(self.lightPath);
    }
    if (!src) return nil;

    size_t pxW = (size_t)ceil(size.width * scale);
    size_t pxH = (size_t)ceil(size.height * scale);
    if (pxW < 16) pxW = 16; else if (pxW > 1024) pxW = 1024;
    if (pxH < 16) pxH = 16; else if (pxH > 1024) pxH = 1024;

    CGContextRef ctx = CGBitmapContextCreate(
        NULL, pxW, pxH, 8, 0, IOS18DisplayP3Space(),
        (CGBitmapInfo)(kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little));
    if (!ctx) {
        CGImageRelease(src);
        return nil;
    }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGRect rect = CGRectMake(0.0, 0.0, (CGFloat)pxW, (CGFloat)pxH);

    if (wantDark) {
        // Authentic iOS 18.5 charcoal tile ramp (49/255 at top -> 20/255 at bottom; CG origin is bottom-left)
        CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
        if (gray) {
            CGFloat comps[4] = { 49.0 / 255.0, 1.0, 20.0 / 255.0, 1.0 };
            CGGradientRef grad = CGGradientCreateWithColorComponents(gray, comps, NULL, 2);
            if (grad) {
                CGContextDrawLinearGradient(ctx, grad,
                                            CGPointMake(0.0, (CGFloat)pxH),
                                            CGPointMake(0.0, 0.0),
                                            kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
                CGGradientRelease(grad);
            }
            CGColorSpaceRelease(gray);
        }
    }

    CGContextDrawImage(ctx, rect, src);
    CGImageRelease(src);

    CGImageRef outCG = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!outCG) return nil;

    double effScale = (double)pxW / size.width;
    id ifImg = IOS18WrapCGImageInIFImage(outCG, effScale);
    CGImageRelease(outCG);
    return ifImg;
}

@end

static IOS18ClassicAppIconResource *IOS18CreateClassicResourceForBundleID(NSString *bid) {
    if (!kISClassicEnabled || !bid.length) return nil;
    // Keep Calendar dynamic (ISDateIcon / SBHCalendarApplicationIcon)
    if ([bid isEqualToString:@"com.apple.mobilecal"]) return nil;

    NSString *dir = IOS18ClassicIconsDir();
    if (!dir.length) return nil;

    NSString *lightPath = [dir stringByAppendingPathComponent:[bid stringByAppendingString:@".png"]];
    NSString *darkPath = [[dir stringByAppendingPathComponent:@"dark"]
        stringByAppendingPathComponent:[bid stringByAppendingString:@".png"]];

    BOOL hasLight = (access(lightPath.fileSystemRepresentation, R_OK) == 0);
    BOOL hasDark  = (access(darkPath.fileSystemRepresentation, R_OK) == 0);
    if (!hasLight && !hasDark) return nil;

    IOS18ClassicAppIconResource *res = [[IOS18ClassicAppIconResource alloc] init];
    res.bundleIdentifier = bid;
    res.lightPath = hasLight ? lightPath : nil;
    res.darkPath  = hasDark ? darkPath : nil;
    res.platform  = 4; // IFPlatformIOS
    return res;
}

// ----------------------------------------------------------------------------
// Helper to extract appearance mode (0=Light, 1=Dark, 2=Tintable) from ISAssetCatalogResource
// ----------------------------------------------------------------------------
static NSInteger IOS18ResolvedAppearanceForCatalogResource(id res) {
    if (!res) return 0;
    @try {
        SEL selApp = @selector(appearance);
        if ([res respondsToSelector:selApp]) {
            NSInteger a = ((NSInteger (*)(id, SEL))objc_msgSend)(res, selApp);
            if (a >= 0 && a <= 2) return a;
        }
        SEL selCatApp = NSSelectorFromString(@"catalogAppearance");
        if ([res respondsToSelector:selCatApp]) {
            NSInteger a = ((NSInteger (*)(id, SEL))objc_msgSend)(res, selCatApp);
            if (a >= 0 && a <= 2) return a;
        }
        SEL selDesc = NSSelectorFromString(@"compositingDescriptor");
        if ([res respondsToSelector:selDesc]) {
            id desc = ((id (*)(id, SEL))objc_msgSend)(res, selDesc);
            if (desc && [desc respondsToSelector:selApp]) {
                NSInteger a = ((NSInteger (*)(id, SEL))objc_msgSend)(desc, selApp);
                if (a >= 0 && a <= 2) return a;
            }
        }
    } @catch (__unused NSException *e) {}
    return 0;
}

static id IOS18RenderFlatStackResource(id res, CGSize size, double scale) {
    if (!res || !isfinite(size.width) || !isfinite(size.height) || !isfinite(scale)) return nil;
    double side = fmin(size.width, size.height);
    if (side <= 0.0 || scale <= 0.0) return nil;

    id catalog = nil;
    NSString *imageName = nil;
    @try {
        SEL selCat = NSSelectorFromString(@"catalog");
        SEL selName = NSSelectorFromString(@"imageName");
        if ([res respondsToSelector:selCat]) catalog = ((id (*)(id, SEL))objc_msgSend)(res, selCat);
        if ([res respondsToSelector:selName]) imageName = ((id (*)(id, SEL))objc_msgSend)(res, selName);
    } @catch (__unused NSException *e) {
        return nil;
    }
    if (!catalog || ![imageName isKindOfClass:[NSString class]] || imageName.length == 0) return nil;
    if (!IOS18CatalogHasIconStack(catalog, imageName)) return nil;

    NSInteger appMode = IOS18ResolvedAppearanceForCatalogResource(res);
    double rawPx = ceil(side * scale);
    if (rawPx < 16.0) rawPx = 16.0;
    if (rawPx > 1024.0) rawPx = 1024.0;
    size_t px = (size_t)rawPx;

    CGImageRef cg = NULL;
    @try {
        cg = IOS18CreateFlatIconFromCatalog(catalog, imageName, appMode, px);
    } @catch (__unused NSException *e) {
        cg = NULL;
    }
    if (!cg) return nil;

    id wrapped = IOS18WrapCGImageInIFImage(cg, (double)px / side);
    CGImageRelease(cg);
    return wrapped;
}

// ----------------------------------------------------------------------------
// Feature flag suppression inside headless daemons (IconFoundation / CoreUI)
// ----------------------------------------------------------------------------
static BOOL (*orig_is_os_feature_enabled_impl)(const char *domain, const char *feature);
static BOOL hook_is_os_feature_enabled_impl(const char *domain, const char *feature) {
    if (kISClassicEnabled && feature) {
        if (strstr(feature, "Solarium") != NULL ||
            strstr(feature, "solarium") != NULL ||
            strstr(feature, "LiquidGlass") != NULL ||
            strstr(feature, "EnhancedGlass") != NULL) {
            return NO;
        }
    }
    return orig_is_os_feature_enabled_impl(domain, feature);
}

// ============================================================================
// IconServices + IconFoundation + CoreUI Unified Classic Pipeline Hooks
// ============================================================================
@protocol IOS18ISProviderProto <NSObject>
@optional
- (id)iconResource;
- (void)setAllowNonDefaultAppearances:(BOOL)allow;
- (void)setAllowAlterationsToResourceArt:(BOOL)allow;
- (void)setPlatform:(NSUInteger)platform;
- (void)setResourceType:(NSUInteger)type;
- (void)setSuggestedRecipe:(id)recipe;
@end

@protocol IOS18ISDescriptorProto <NSObject>
@optional
- (NSInteger)appearance;
- (NSInteger)appearanceVariant;
- (CGSize)size;
- (NSUInteger)shape;
@end

@protocol IOS18ISAssetCatalogProto <NSObject>
@optional
- (id)catalog;
- (NSString *)imageName;
- (instancetype)initWithCatalog:(id)catalog imageName:(NSString *)name platform:(NSUInteger)platform;
- (id)_fallbackImageForSize:(CGSize)size scale:(double)scale;
@end

%group UnifiedIconServices

// 1. Master iOS 26 Solarium & Liquid Glass switches in IconServices
%hook ISDefaults
- (BOOL)isSolariumEnabled { return kISClassicEnabled ? NO : %orig; }
- (BOOL)isEnhancedGlassEnabled { return kISClassicEnabled ? NO : %orig; }
- (BOOL)isSolariumCornerRadiusEnabled { return kISClassicEnabled ? NO : %orig; }
- (BOOL)iconStackAppIconsAllowed { return kISClassicEnabled ? NO : %orig; }
- (BOOL)enableAppIconOverides { return kISClassicEnabled ? YES : %orig; }
- (BOOL)isDarkIconDimmingForDedicatedAssetsEnabled { return kISClassicEnabled ? NO : %orig; }
%end

// 2. Classic system app icon override at IconServices source (all processes + cache!)
%hook ISCustomIconManager
- (id)overrideResourceForBundleIdentifier:(NSString *)bundleIdentifier {
    if (kISClassicEnabled && bundleIdentifier.length > 0) {
        IOS18ClassicAppIconResource *res = IOS18CreateClassicResourceForBundleID(bundleIdentifier);
        if (res) return res;
    }
    return %orig(bundleIdentifier);
}
%end

%hook ISResourceProvider
- (instancetype)initWithResource:(id)resource templateResource:(id)templateResource {
    id rp = %orig(resource, templateResource);
    if (kISClassicEnabled && rp && [resource isKindOfClass:[IOS18ClassicAppIconResource class]]) {
        id<IOS18ISProviderProto> p = (id<IOS18ISProviderProto>)rp;
        if ([p respondsToSelector:@selector(setAllowNonDefaultAppearances:)]) [p setAllowNonDefaultAppearances:YES];
        if ([p respondsToSelector:@selector(setAllowAlterationsToResourceArt:)]) [p setAllowAlterationsToResourceArt:NO];
        if ([p respondsToSelector:@selector(setPlatform:)]) [p setPlatform:4];
        if ([p respondsToSelector:@selector(setResourceType:)]) [p setResourceType:1];
        Class appRecipeCls = NSClassFromString(@"ISiOSAppRecipe");
        if (appRecipeCls && [p respondsToSelector:@selector(setSuggestedRecipe:)]) {
            id recipe = [[appRecipeCls alloc] init];
            if (recipe) [p setSuggestedRecipe:recipe];
        }
    }
    return rp;
}
- (void)configureProviderFromDescriptor:(id)descriptor {
    %orig(descriptor);
    if (!kISClassicEnabled || !descriptor) return;
    id<IOS18ISProviderProto> p = (id<IOS18ISProviderProto>)self;
    if (![p respondsToSelector:@selector(iconResource)]) return;
    id res = [p iconResource];
    if ([res isKindOfClass:[IOS18ClassicAppIconResource class]]) {
        IOS18ClassicAppIconResource *classic = (IOS18ClassicAppIconResource *)res;
        id<IOS18ISDescriptorProto> d = (id<IOS18ISDescriptorProto>)descriptor;
        if ([d respondsToSelector:@selector(appearance)]) classic.appearance = [d appearance];
        if ([d respondsToSelector:@selector(appearanceVariant)]) classic.appearanceVariant = [d appearanceVariant];
    }
}
%end

// 3. Direct flat rendering for ALL multi-layer CoreUI .iconstack icons (3rd-party + iOS 26 system apps)
%hook ISAssetCatalogResource
+ (id)assetCatalogResourceWithURL:(NSURL *)url
                        imageName:(NSString *)imageName
                         platform:(NSUInteger)platform
                        isAppLike:(BOOL)isAppLike
                            error:(NSError **)error {
    id res = %orig(url, imageName, platform, isAppLike, error);
    if (res || !kISClassicEnabled || !url || !imageName.length) return res;

    // Fallback when supportsRequestingIconStacksForPlatform: == NO skips an .iconstack-only catalog
    @try {
        NSURL *carURL = url;
        if ([url.pathExtension caseInsensitiveCompare:@"car"] != NSOrderedSame) {
            NSURL *cand = [url URLByAppendingPathComponent:@"Assets.car"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cand.path]) {
                carURL = cand;
            }
        }
        Class catCls = NSClassFromString(@"CUICatalog");
        SEL selInit = NSSelectorFromString(@"initWithURL:error:");
        if (catCls && [catCls instancesRespondToSelector:selInit]) {
            NSError *catErr = nil;
            id catalog = ((id (*)(id, SEL, NSURL *, NSError **))objc_msgSend)([catCls alloc], selInit, carURL, &catErr);
            if (catalog && IOS18CatalogHasIconStack(catalog, imageName)) {
                id<IOS18ISAssetCatalogProto> created = [(id<IOS18ISAssetCatalogProto>)[self alloc]
                    initWithCatalog:catalog imageName:imageName platform:platform];
                if (created) {
                    if (error) *error = nil;
                    return created;
                }
            }
        }
    } @catch (__unused NSException *e) {}
    return nil;
}
- (BOOL)hasDarkResource {
    if (kISClassicEnabled) {
        id<IOS18ISAssetCatalogProto> me = (id<IOS18ISAssetCatalogProto>)self;
        id cat = [me respondsToSelector:@selector(catalog)] ? [me catalog] : nil;
        NSString *name = [me respondsToSelector:@selector(imageName)] ? [me imageName] : nil;
        if (cat && name.length && IOS18CatalogHasAppearanceStack(cat, name, 1)) {
            return YES;
        }
    }
    return %orig;
}
- (id)imageForSize:(CGSize)size scale:(double)scale {
    if (kISClassicEnabled) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
    }
    return %orig(size, scale);
}
%end

%hook ISIconStackAssetCatalogResource
- (id)imageForSize:(CGSize)size scale:(double)scale {
    if (kISClassicEnabled) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
    }
    return %orig(size, scale);
}
%end

%hook ISIconStackCompositeResource
- (id)imageForSize:(CGSize)size scale:(double)scale {
    if (kISClassicEnabled) {
        id<IOS18ISAssetCatalogProto> me = (id<IOS18ISAssetCatalogProto>)self;
        if ([me respondsToSelector:@selector(_fallbackImageForSize:scale:)]) {
            id fb = [me _fallbackImageForSize:size scale:scale];
            if (fb) return fb;
        }
    }
    return %orig(size, scale);
}
%end

// 4. Exact iOS 18.5 0.225 continuous corner radius across all IconServices surfaces
%hook ISShapeCompositorResource
+ (double)continuousCornerRadiusForSize:(CGSize)size {
    if (kISClassicEnabled) {
        return MIN(size.width, size.height) * 0.225;
    }
    return %orig(size);
}
%end

%hook ISContinuousRoundedRect
- (double)_cornerRadiusForSize:(CGSize)size {
    if (kISClassicEnabled) {
        return MIN(size.width, size.height) * 0.225;
    }
    return %orig(size);
}
%end

%hook ISShapeDetection
+ (double)standardCornerRadiusForSize:(CGSize)size {
    if (kISClassicEnabled) {
        return MIN(size.width, size.height) * 0.225;
    }
    return %orig(size);
}
%end

// 5. Defense-in-depth glass/specular/lighting suppression across IconServices + IconRendering
%hook ISPlatformInfo
- (BOOL)supportsRequestingIconStacksForPlatform:(unsigned long long)platform {
    return kISClassicEnabled ? NO : %orig(platform);
}
%end

%hook ISCompositingDescriptor
- (BOOL)useLegacyCompatibilityMode { return kISClassicEnabled ? YES : %orig; }
- (void)setUseLegacyCompatibilityMode:(BOOL)value { %orig(kISClassicEnabled ? YES : value); }
%end

%hook ISiOSAppRecipe
- (BOOL)shouldDrawBorder { return kISClassicEnabled ? NO : %orig; }
- (void)setShouldDrawBorder:(BOOL)value { %orig(kISClassicEnabled ? NO : value); }
%end

%hook ISRecipeFactory
- (BOOL)preferRichRecipe { return kISClassicEnabled ? NO : %orig; }
%end

%hook ISIconLayer
- (BOOL)hasLightEffects { return kISClassicEnabled ? NO : %orig; }
- (void)setHasLightEffects:(BOOL)effects { %orig(kISClassicEnabled ? NO : effects); }
%end

%hook ISIconLayerGroup
- (double)shadow { return kISClassicEnabled ? 0.0 : %orig; }
- (double)shadowForAppearance:(long long)a { return kISClassicEnabled ? 0.0 : %orig(a); }
- (long long)shadowStyle { return kISClassicEnabled ? 0 : %orig; }
- (long long)shadowStyleForAppearance:(long long)a { return kISClassicEnabled ? 0 : %orig(a); }
- (void)setShadow:(double)x { %orig(kISClassicEnabled ? 0.0 : x); }
- (void)setShadow:(double)x forAppearance:(long long)a { %orig(kISClassicEnabled ? 0.0 : x, a); }
- (void)setShadowStyle:(long long)x { %orig(kISClassicEnabled ? 0 : x); }
- (void)setShadowStyle:(long long)x forAppearance:(long long)a { %orig(kISClassicEnabled ? 0 : x, a); }
- (BOOL)hasSpecular { return kISClassicEnabled ? NO : %orig; }
- (void)setHasSpecular:(BOOL)s { %orig(kISClassicEnabled ? NO : s); }
- (void)setHasSpecular:(BOOL)s forAppearance:(long long)a { %orig(kISClassicEnabled ? NO : s, a); }
- (BOOL)hasSpecularForAppearance:(long long)a { return kISClassicEnabled ? NO : %orig(a); }
- (BOOL)hasOverlappingChildSpecularsCombined { return kISClassicEnabled ? NO : %orig; }
- (BOOL)hasOverlappingChildSpecularsCombinedForAppearance:(long long)a { return kISClassicEnabled ? NO : %orig(a); }
%end

%hook ISIconLayerElement
- (BOOL)hasEffects { return kISClassicEnabled ? NO : %orig; }
- (void)setHasEffects:(BOOL)e { %orig(kISClassicEnabled ? NO : e); }
- (BOOL)hasEffectsForAppearance:(long long)a { return kISClassicEnabled ? NO : %orig(a); }
- (void)setHasEffects:(BOOL)e forAppearance:(long long)a { %orig(kISClassicEnabled ? NO : e, a); }
%end

%hook ISFallbackIconDarkSegmented
- (BOOL)drawsLightingEffects { return kISClassicEnabled ? NO : %orig; }
- (id)initWithDarkImage:(CGImageRef)image drawsLightingEffects:(BOOL)effects feedback:(id)feedback {
    return %orig(image, kISClassicEnabled ? NO : effects, feedback);
}
%end

%hook ISFallbackIconTintedSegmented
- (BOOL)drawsLightingEffects { return kISClassicEnabled ? NO : %orig; }
- (id)initWithTintableImage:(CGImageRef)image drawsLightingEffects:(BOOL)effects feedback:(id)feedback {
    return %orig(image, kISClassicEnabled ? NO : effects, feedback);
}
%end

%hook ICRGlobalConfiguration
- (BOOL)effectsAreEnabled { return kISClassicEnabled ? NO : %orig; }
- (void)setEffectsAreEnabled:(BOOL)e { %orig(kISClassicEnabled ? NO : e); }
%end

%hook ICRFinalizedIcon
- (CGImageRef)renderedFullBleedIconWithConfiguration:(id)configuration excludeChicletSpecularHighlights:(BOOL)highlights {
    return %orig(configuration, kISClassicEnabled ? YES : highlights);
}
%end

%hook CUINamedIconLayerStack
- (id)finalizedIconWithSize:(CGSize)size scale:(long long)scale deviceClass:(long long)device appearance:(unsigned long long)appearance renderingMode:(id)mode layoutDirection:(unsigned long long)direction isLegacyContent:(BOOL)legacy {
    return %orig(size, scale, device, appearance, mode, direction, kISClassicEnabled ? YES : legacy);
}
- (id)_IS_imageWithSize:(CGSize)size scale:(long long)scale platform:(unsigned long long)platform appearance:(long long)appearance appearanceVariant:(long long)variant tintColor:(id)color isLegacy:(BOOL)legacy background:(unsigned long long)background {
    return %orig(size, scale, platform, appearance, variant, color, kISClassicEnabled ? YES : legacy, background);
}
%end

%end // UnifiedIconServices

// ============================================================================
// IconFoundation + CoreUI Graphic Symbol Restoration (Settings colored icons!)
// ============================================================================
%group UnifiedIconFoundation

%hook IFDefaults
- (BOOL)isSolariumEnabled { return kISClassicEnabled ? NO : %orig; }
- (BOOL)iconStackAppIconsAllowed { return kISClassicEnabled ? NO : %orig; }
%end

%hook IFSymbol
- (BOOL)_useIconStack { return kISClassicEnabled ? NO : %orig; }
%end

%hook CUIVectorGlyphGraphicVariantOptions
- (double)roundedRectCornerRadius {
    double r = %orig;
    if (kISClassicEnabled && r >= 0.24 && r <= 0.28) {
        return 0.225;
    }
    return r;
}
%end

%end // UnifiedIconFoundation

// ============================================================================
// Constructor
// ============================================================================
%ctor {
    @autoreleasepool {
        NSString *procName = [[NSProcessInfo processInfo] processName] ?: @"";
        kIsIconServicesAgent = [procName isEqualToString:@"iconservicesagent"];
        kISClassicEnabled = !IOS18ISFlagExists(@"disable");

        // Always validate/purge com.apple.IconsCache in iconservicesagent BEFORE returning on disable
        if (kIsIconServicesAgent) {
            IOS18ValidateOrPurgeIconsCache(kISClassicEnabled);

            static int sPurgeToken = 0;
            notify_register_dispatch("com.ios18spec.classicui.purgeIcons",
                                     &sPurgeToken,
                                     dispatch_get_main_queue(),
                                     ^(int token) {
                (void)token;
                BOOL en = !IOS18ISFlagExists(@"disable");
                NSString *dir = en ? IOS18ClassicIconsDir() : nil;
                NSString *stamp = en
                    ? [NSString stringWithFormat:@"antiglass:%@:on:%@", kIOS18AlphaVersion, IOS18IconsSignature(dir)]
                    : [NSString stringWithFormat:@"antiglass:%@:off", kIOS18AlphaVersion];
                IOS18PurgeIconsCacheDirectory(stamp, YES);
            });
        }

        if (!kISClassicEnabled) {
            if (kIsIconServicesAgent) {
                IOS18ISLog(@"v0.10.59-alpha.2 disabled via flag in iconservicesagent");
            }
            return;
        }

        if (kIsIconServicesAgent) {
            void *ffSym = dlsym(RTLD_DEFAULT, "_os_feature_enabled_impl");
            if (ffSym) {
                MSHookFunction(ffSym,
                               (void *)hook_is_os_feature_enabled_impl,
                               (void **)&orig_is_os_feature_enabled_impl);
            }
        }

        if (kIsIconServicesAgent || NSClassFromString(@"ISDefaults") != nil) {
            // Dynamically conform IOS18ClassicAppIconResource to ISAssetCatalogResource's protocols
            // (ISScalableCompositorResource / ISCompositorResource) so ISCompositor accepts it natively
            Class refCls = NSClassFromString(@"ISAssetCatalogResource");
            if (refCls) {
                unsigned int pCount = 0;
                Protocol * __unsafe_unretained *protos = class_copyProtocolList(refCls, &pCount);
                if (protos) {
                    for (unsigned int i = 0; i < pCount; i++) {
                        class_addProtocol([IOS18ClassicAppIconResource class], protos[i]);
                    }
                    free(protos);
                }
            }
            %init(UnifiedIconServices);
        }
        if (kIsIconServicesAgent || NSClassFromString(@"IFDefaults") != nil || NSClassFromString(@"IFSymbol") != nil) {
            %init(UnifiedIconFoundation);
        }

        if (kIsIconServicesAgent) {
            IOS18ISLog([NSString stringWithFormat:@"v0.10.59-alpha.2 active in iconservicesagent (icons=%@)",
                IOS18ClassicIconsDir() ?: @"pending-sync"]);
        }
    }
}

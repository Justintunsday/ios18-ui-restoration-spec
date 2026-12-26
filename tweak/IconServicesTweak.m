//
// IconServicesTweak.m — antiglass (v0.10.59-beta.1)
// Pure Objective-C + Foundation + CoreGraphics + ImageIO
// ZERO UIKit dependency AND ZERO libsubstrate/libellekit link dependency!
//
// Unified iOS 18.5 (22F76) Icon Pipeline on iOS 26.6.2 (23G90):
//   1. Uses pure <objc/runtime.h> swizzling so it loads safely inside
//      iconservicesagent (UID 276, temporary-sandbox) on RootHide & Rootless,
//      as well as every client process using IconServices / IconFoundation / UIKit.
//   2. Disables iOS 26 Solarium / Liquid Glass / EnhancedGlass switches in
//      IconServices (ISDefaults) and IconFoundation (IFDefaults + IFSymbol).
//   3. Serves classic iOS 18.5 system app icons (40 Light + 40 Dark) at the
//      IconServices source (ISCustomIconManager, ISApplicationIdentityIcon,
//      ISRecordResourceProvider) so every system surface shares one pipeline,
//      preserving dynamic Calendar (com.apple.mobilecal) and live SpringBoard Clock.
//   4. Renders multi-layer CoreUI .iconstack / Icon Composer icons completely flat
//      via direct CSI parsing (FlatStack.h), stripping all auto-generated Liquid
//      Glass specular highlights, lighting, translucency, bevels, and extra shadows
//      while preserving authored colors, gradients, textures, opacity, and dark layers.
//   5. Restores exact iOS 18.5 continuous corner radius (0.225) and flat
//      _CUIGraphicVariantVectorGlyph rendering for Settings colored menu icons.
//   6. Dual-mode transport:
//      - When injected into iconservicesagent (real jailbroken devices), publishes
//        com.ios18spec.classicui.agentActive and serves all clients via shared
//        com.apple.IconsCache with automatic stamp-based self-invalidation.
//      - When iconservicesagent is uninjected (e.g., restricted environments/vPhone),
//        client-side ISConcreteIcon transparently executes the identical
//        ISGenerationRequest pipeline locally with an in-process LRU cache and
//        graceful fallback to original behavior on any miss or sandbox denial.
//

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <notify.h>
#import <os/lock.h>
#import <sys/stat.h>
#import <unistd.h>
#import <math.h>
#import <string.h>
#import <stdatomic.h>

#import "FlatStack.h"
#import "Prefs.h"

static BOOL kISClassicEnabled = YES;
static uint32_t kISFeatureMask = IOS18FeatDefaultMask;
static BOOL kISDebugLog = NO;
static BOOL kIsIconServicesAgent = NO;
static NSString *kISProcessName = nil;

static inline BOOL IOS18ISFeatOn(uint32_t feat) {
    return kISClassicEnabled && ((kISFeatureMask & feat) != 0);
}

static NSString *const kIOS18IconsCacheDir =
    @"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache";
static NSString *const kIOS18CacheStampFile = @".antiglass-stamp";
static NSString *const kIOS18PackageVersion = @"0.10.59~beta1";
static NSString *const kIOS18SandboxIconsDir = @"/private/var/tmp/ios18spec-icons";
static const char *const kIOS18AgentActiveNotify = "com.ios18spec.classicui.agentActive";
static const char *const kIOS18PurgeNotify = "com.ios18spec.classicui.purgeIcons";

static void IOS18ISLog(NSString *line) {
    if (!kISDebugLog || !line.length) return;
    FILE *fp = fopen("/private/var/tmp/ios18spec-iconservices.log", "a");
    if (fp) {
        fprintf(fp, "[%d:%s] %s\n", (int)getpid(),
                kISProcessName ? kISProcessName.UTF8String : "?",
                line.UTF8String);
        fclose(fp);
    }
}

// ----------------------------------------------------------------------------
// Check whether iconservicesagent itself is running antiglass
// Uses shared-memory notify_check() to avoid per-lookup Mach IPC syscalls.
// ----------------------------------------------------------------------------
static BOOL IOS18IsIconServicesAgentActive(void) {
    if (kIsIconServicesAgent) return YES;
    static int sToken = -1;
    static atomic_bool sCachedActive = false;
    static atomic_bool sInitialized = false;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        int tok = -1;
        if (notify_register_check(kIOS18AgentActiveNotify, &tok) == NOTIFY_STATUS_OK) {
            sToken = tok;
        }
    });
    if (sToken < 0) return NO;
    int changed = 0;
    if (!atomic_load(&sInitialized) ||
        (notify_check(sToken, &changed) == NOTIFY_STATUS_OK && changed != 0)) {
        uint64_t state = 0;
        BOOL active = (notify_get_state(sToken, &state) == NOTIFY_STATUS_OK && state != 0);
        atomic_store(&sCachedActive, active);
        atomic_store(&sInitialized, true);
        return active;
    }
    return atomic_load(&sCachedActive);
}

// ----------------------------------------------------------------------------
// Sandbox-safe resolution & O(1) indexed bundle-ID sets of classic system icons
// (Eliminates all per-app access() syscalls for 3rd-party bundle identifiers)
// ----------------------------------------------------------------------------
static os_unfair_lock sIconsIndexLock = OS_UNFAIR_LOCK_INIT;
static NSString *sIndexedIconsDir = nil;
static NSSet<NSString *> *sLightIconIDs = nil;
static NSSet<NSString *> *sDarkIconIDs = nil;
static CFAbsoluteTime sLastDirProbe = 0;

static void IOS18InvalidateClassicIconsIndex(void) {
    os_unfair_lock_lock(&sIconsIndexLock);
    sIndexedIconsDir = nil;
    sLightIconIDs = nil;
    sDarkIconIDs = nil;
    sLastDirProbe = 0;
    os_unfair_lock_unlock(&sIconsIndexLock);
}

static BOOL IOS18DirHasClassicIcons(NSString *dir) {
    if (!dir.length) return NO;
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

static void IOS18EnsureClassicIconsIndexLocked(void) {
    if (sIndexedIconsDir) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (sLastDirProbe > 0 && (now - sLastDirProbe) < 2.0) return;
    sLastDirProbe = now;

    NSMutableArray<NSString *> *cands = [NSMutableArray arrayWithCapacity:5];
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

    NSString *found = nil;
    for (NSString *cand in cands) {
        if (IOS18DirHasClassicIcons(cand)) {
            found = [cand copy];
            break;
        }
    }
    if (!found) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableSet<NSString *> *light = [NSMutableSet setWithCapacity:48];
    for (NSString *e in [fm contentsOfDirectoryAtPath:found error:nil]) {
        if (e.length > 4 && [e hasSuffix:@".png"]) {
            [light addObject:[e substringToIndex:e.length - 4]];
        }
    }
    NSMutableSet<NSString *> *dark = [NSMutableSet setWithCapacity:48];
    NSString *darkDir = [found stringByAppendingPathComponent:@"dark"];
    for (NSString *e in [fm contentsOfDirectoryAtPath:darkDir error:nil]) {
        if (e.length > 4 && [e hasSuffix:@".png"]) {
            [dark addObject:[e substringToIndex:e.length - 4]];
        }
    }
    sIndexedIconsDir = found;
    sLightIconIDs = [light copy];
    sDarkIconIDs = [dark copy];
}

static NSString *IOS18ClassicIconsDir(void) {
    os_unfair_lock_lock(&sIconsIndexLock);
    IOS18EnsureClassicIconsIndexLocked();
    NSString *dir = sIndexedIconsDir;
    os_unfair_lock_unlock(&sIconsIndexLock);
    return dir;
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
        _exit(0);
    }
}

static NSString *IOS18CacheStampForCurrentState(void) {
    uint32_t iconBits = kISClassicEnabled ? (kISFeatureMask & IOS18FeatIconPipelineMask) : 0;
    if (iconBits == 0) {
        return [NSString stringWithFormat:@"antiglass:%@:r3:off", kIOS18PackageVersion];
    }
    NSString *sig = (iconBits & IOS18FeatClassicSystemIcons) ? IOS18IconsSignature(IOS18ClassicIconsDir()) : @"nosys";
    return [NSString stringWithFormat:@"antiglass:%@:r3:m%02x:%@", kIOS18PackageVersion, (unsigned)(iconBits >> 2), sig];
}

static void IOS18ValidateOrPurgeIconsCache(void) {
    NSString *expected = IOS18CacheStampForCurrentState();
    BOOL active = kISClassicEnabled && ((kISFeatureMask & IOS18FeatIconPipelineMask) != 0);
    NSString *stampPath = [kIOS18IconsCacheDir stringByAppendingPathComponent:kIOS18CacheStampFile];
    NSString *current = [NSString stringWithContentsOfFile:stampPath encoding:NSUTF8StringEncoding error:nil];
    if (![current isEqualToString:expected]) {
        if (!active && (!current.length || [current hasSuffix:@":off"])) {
            [expected writeToFile:stampPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
            return;
        }
        IOS18PurgeIconsCacheDirectory(expected, NO);
    }
}

// ----------------------------------------------------------------------------
// Pure CoreGraphics + ImageIO loader (with decoded CGImage NSCache) & Resource
// ----------------------------------------------------------------------------
@interface IOS18CGImageBox : NSObject
@property (nonatomic, assign, readonly) CGImageRef image;
- (instancetype)initWithCGImage:(CGImageRef)img;
@end

@implementation IOS18CGImageBox
- (instancetype)initWithCGImage:(CGImageRef)img {
    self = [super init];
    if (self) {
        _image = img ? CGImageRetain(img) : NULL;
    }
    return self;
}
- (void)dealloc {
    if (_image) CGImageRelease(_image);
}
@end

static NSCache<NSString *, IOS18CGImageBox *> *IOS18DecodedPNGCache(void) {
    static NSCache<NSString *, IOS18CGImageBox *> *sCache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sCache = [[NSCache alloc] init];
        sCache.countLimit = 96;
    });
    return sCache;
}

static CGImageRef IOS18LoadPNGAtPath(NSString *path) CF_RETURNS_RETAINED {
    if (!path.length) return NULL;
    IOS18CGImageBox *cached = [IOS18DecodedPNGCache() objectForKey:path];
    if (cached && cached.image) {
        return CGImageRetain(cached.image);
    }
    NSURL *url = [NSURL fileURLWithPath:path];
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!src) return NULL;
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (img) {
        IOS18CGImageBox *box = [[IOS18CGImageBox alloc] initWithCGImage:img];
        if (box) [IOS18DecodedPNGCache() setObject:box forKey:path];
    }
    return img;
}

@protocol IOS18IFImageInit <NSObject>
@optional
- (instancetype)initWithCGImage:(CGImageRef)image scale:(double)scale;
- (BOOL)placeholder;
- (CGImageRef)CGImage;
- (double)scale;
@end

static char kIOS18DebevelCheckedKey;

static inline void IOS18MarkIFImageDebevelClean(id ifImg) {
    if (ifImg) {
        objc_setAssociatedObject(ifImg, &kIOS18DebevelCheckedKey, @YES, OBJC_ASSOCIATION_ASSIGN);
    }
}

static inline BOOL IOS18IFImageIsDebevelChecked(id ifImg) {
    return ifImg && (objc_getAssociatedObject(ifImg, &kIOS18DebevelCheckedKey) != nil);
}

static id IOS18WrapCGImageInIFImage(CGImageRef cgImg, double scale) {
    if (!cgImg) return nil;
    static Class sIFImgCls = Nil;
    static BOOL sCanInit = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sIFImgCls = NSClassFromString(@"IFImage");
        sCanInit = sIFImgCls && [sIFImgCls instancesRespondToSelector:@selector(initWithCGImage:scale:)];
    });
    if (!sCanInit) return nil;
    return [(id<IOS18IFImageInit>)[sIFImgCls alloc] initWithCGImage:cgImg scale:(scale > 0.0 ? scale : 3.0)];
}

// ----------------------------------------------------------------------------
// Universal Xcode 26 Pre-Baked Icon Composer Bevel Stripper
//
// Some third-party apps compiled with Xcode 26 ship NO .iconstack at all; their
// Assets.car contains static 1024x1024 bitmaps exported from Icon Composer with
// the iOS 26 0.26-squircle Liquid Glass directional specular bevel baked right
// into the pixels (both Light and Dark appearances). Because iOS 26's 0.26 arc
// sits inward of iOS 18.5's 0.225 continuous corner, simply masking with 0.225
// leaves the baked specular rim visible on every surface.
//
// Detection uses the exact anisotropic physical signature of Icon Composer's
// 135°/-45° directional bevel (sharp bright ridge at t in [0.050..0.074] along
// TL & BR diagonals dramatically exceeding TR & BL, plus opaque corners). Normal
// flat icons and symmetric bordered icons never match and pass through untouched.
// Removal projects only the outer baked bevel band (inset 2.6%, corner r 20.5%)
// cleanly inward via bilinear sampling from the authored interior, preserving
// gradients, background grids, colors, and foreground artwork without dimming,
// blurring, or cropping.
// ----------------------------------------------------------------------------
static inline uint8_t IOS18ClampU8(double v) {
    if (v <= 0.0) return 0;
    if (v >= 255.0) return 255;
    return (uint8_t)(v + 0.5);
}

static inline void IOS18SampleBilinearBGRA(const uint8_t *buf, size_t stride, size_t N,
                                           double fx, double fy,
                                           double *outB, double *outG, double *outR, double *outA) {
    double maxCoord = (double)(N - 1);
    if (fx < 0.0) fx = 0.0; else if (fx > maxCoord) fx = maxCoord;
    if (fy < 0.0) fy = 0.0; else if (fy > maxCoord) fy = maxCoord;

    size_t x0 = (size_t)fx;
    size_t y0 = (size_t)fy;
    size_t x1 = (x0 + 1 < N) ? (x0 + 1) : x0;
    size_t y1 = (y0 + 1 < N) ? (y0 + 1) : y0;
    double tx = fx - (double)x0;
    double ty = fy - (double)y0;
    double omx = 1.0 - tx;
    double omy = 1.0 - ty;
    double w00 = omx * omy;
    double w10 = tx * omy;
    double w01 = omx * ty;
    double w11 = tx * ty;

    const uint8_t *p00 = buf + y0 * stride + x0 * 4;
    const uint8_t *p10 = buf + y0 * stride + x1 * 4;
    const uint8_t *p01 = buf + y1 * stride + x0 * 4;
    const uint8_t *p11 = buf + y1 * stride + x1 * 4;

    *outB = p00[0] * w00 + p10[0] * w10 + p01[0] * w01 + p11[0] * w11;
    *outG = p00[1] * w00 + p10[1] * w10 + p01[1] * w01 + p11[1] * w11;
    *outR = p00[2] * w00 + p10[2] * w10 + p01[2] * w01 + p11[2] * w11;
    *outA = p00[3] * w00 + p10[3] * w10 + p01[3] * w01 + p11[3] * w11;
}

static inline void IOS18SampleNormLumAlpha(const uint8_t *buf, size_t stride, size_t N,
                                           double nx, double ny, double *outLum, double *outAlpha) {
    double b, g, r, a;
    IOS18SampleBilinearBGRA(buf, stride, N, nx * (double)(N - 1), ny * (double)(N - 1), &b, &g, &r, &a);
    *outLum = 0.299 * r + 0.587 * g + 0.114 * b;
    *outAlpha = a;
}

static void IOS18DiagBevelMetrics(const uint8_t *buf, size_t stride, size_t N, int corner,
                                  double *outInLum, double *outPeakHi) {
    static const double kOutT[3] = { 0.028, 0.034, 0.040 };
    static const double kInT[3]  = { 0.095, 0.105, 0.115 };
    static const double kBandT[7] = { 0.050, 0.054, 0.058, 0.062, 0.066, 0.070, 0.074 };

    double outSum = 0.0, inSum = 0.0, maxBand = -1e9;
    for (int i = 0; i < 3; i++) {
        double t = kOutT[i], l = 0.0, a = 0.0;
        double nx = (corner == 0 || corner == 3) ? t : (1.0 - t);
        double ny = (corner == 0 || corner == 2) ? t : (1.0 - t);
        IOS18SampleNormLumAlpha(buf, stride, N, nx, ny, &l, &a);
        outSum += l;
    }
    for (int i = 0; i < 3; i++) {
        double t = kInT[i], l = 0.0, a = 0.0;
        double nx = (corner == 0 || corner == 3) ? t : (1.0 - t);
        double ny = (corner == 0 || corner == 2) ? t : (1.0 - t);
        IOS18SampleNormLumAlpha(buf, stride, N, nx, ny, &l, &a);
        inSum += l;
    }
    for (int i = 0; i < 7; i++) {
        double t = kBandT[i], l = 0.0, a = 0.0;
        double nx = (corner == 0 || corner == 3) ? t : (1.0 - t);
        double ny = (corner == 0 || corner == 2) ? t : (1.0 - t);
        IOS18SampleNormLumAlpha(buf, stride, N, nx, ny, &l, &a);
        if (l > maxBand) maxBand = l;
    }
    double outL = outSum / 3.0;
    double inL  = inSum / 3.0;
    if (outInLum) *outInLum = inL;
    if (outPeakHi) *outPeakHi = maxBand - fmax(outL, inL);
}

static BOOL IOS18EvaluateBevelSignature(const uint8_t *buf, size_t stride, size_t N,
                                        BOOL prescreen,
                                        BOOL *outSigStd, BOOL *outSigWhite,
                                        double *outTlHi, double *outBrHi, double *outTrHi, double *outBlHi) {
    double l1 = 0.0, a1 = 0.0, l2 = 0.0, a2 = 0.0;
    IOS18SampleNormLumAlpha(buf, stride, N, 0.03, 0.03, &l1, &a1);
    IOS18SampleNormLumAlpha(buf, stride, N, 0.97, 0.97, &l2, &a2);
    if (a1 < (prescreen ? 170.0 : 200.0) || a2 < (prescreen ? 170.0 : 200.0)) {
        return NO;
    }

    double tlIn = 0.0, tlHi = 0.0, brHi = 0.0, trHi = 0.0, blHi = 0.0;
    IOS18DiagBevelMetrics(buf, stride, N, 0, &tlIn, &tlHi);
    IOS18DiagBevelMetrics(buf, stride, N, 1, NULL, &brHi);
    IOS18DiagBevelMetrics(buf, stride, N, 2, NULL, &trHi);
    IOS18DiagBevelMetrics(buf, stride, N, 3, NULL, &blHi);

    double minDiag = fmin(tlHi, brHi);
    double maxOffDiag = fmax(trHi, blHi);
    BOOL sigStd = prescreen
        ? (tlHi >= 9.0 && brHi >= 9.0 && (minDiag > maxOffDiag + 6.0))
        : (tlHi >= 14.0 && brHi >= 14.0 && (minDiag > maxOffDiag + 10.0));

    BOOL sigWhite = NO;
    if (!sigStd && tlIn >= (prescreen ? 240.0 : 245.0) &&
        brHi >= (prescreen ? 6.0 : 10.0) &&
        (brHi > maxOffDiag + (prescreen ? 4.0 : 7.0))) {
        if (prescreen) {
            sigWhite = YES;
        } else {
            static const double kEdgeX[5] = { 0.35, 0.425, 0.50, 0.575, 0.65 };
            static const double kRimY[4]  = { 0.996, 0.992, 0.986, 0.980 };
            double botIn = 0.0;
            for (int i = 0; i < 5; i++) {
                double l = 0.0, a = 0.0;
                IOS18SampleNormLumAlpha(buf, stride, N, kEdgeX[i], 0.955, &l, &a);
                botIn += l;
            }
            botIn /= 5.0;
            double botRim = -1e9;
            for (int j = 0; j < 4; j++) {
                double s = 0.0;
                for (int i = 0; i < 5; i++) {
                    double l = 0.0, a = 0.0;
                    IOS18SampleNormLumAlpha(buf, stride, N, kEdgeX[i], kRimY[j], &l, &a);
                    s += l;
                }
                s /= 5.0;
                if (s > botRim) botRim = s;
            }
            if ((botRim - botIn) >= 3.5) {
                sigWhite = YES;
            }
        }
    }

    if (outSigStd) *outSigStd = sigStd;
    if (outSigWhite) *outSigWhite = sigWhite;
    if (outTlHi) *outTlHi = tlHi;
    if (outBrHi) *outBrHi = brHi;
    if (outTrHi) *outTrHi = trHi;
    if (outBlHi) *outBlHi = blHi;
    return sigStd || sigWhite;
}

static CGImageRef IOS18CreateDebeveledCGImageIfNeeded(CGImageRef src, CGSize targetSize, double targetScale) CF_RETURNS_RETAINED {
    if (!src) return NULL;
    size_t srcW = CGImageGetWidth(src);
    size_t srcH = CGImageGetHeight(src);
    if (srcW != srcH || srcW < 48 || srcW > 4096) return NULL;

    size_t N = 256;
    if (isfinite(targetSize.width) && isfinite(targetSize.height) && isfinite(targetScale) &&
        targetSize.width > 0.0 && targetSize.height > 0.0 && targetScale > 0.0) {
        size_t reqPx = (size_t)ceil(fmax(targetSize.width, targetSize.height) * targetScale);
        N = (reqPx < 128) ? 128 : reqPx;
    }
    if (N > srcW) N = srcW;
    if (N > 512) N = 512;
    if (N < 48) return NULL;

    CGColorSpaceRef srcCS = CGImageGetColorSpace(src);
    CGColorSpaceRef cs = (srcCS && CGColorSpaceGetModel(srcCS) == kCGColorSpaceModelRGB)
        ? srcCS : IOS18DisplayP3Space();
    CGBitmapInfo bmi = (CGBitmapInfo)(kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);

    // Stage 0: 4 KB (32x32) corner-alpha fast reject for pre-masked icons, glyphs & transparent assets
    CGImageAlphaInfo ai = CGImageGetAlphaInfo(src);
    if (ai != kCGImageAlphaNone && ai != kCGImageAlphaNoneSkipLast && ai != kCGImageAlphaNoneSkipFirst) {
        const size_t tinyN = 32;
        CGContextRef tctx = CGBitmapContextCreate(NULL, tinyN, tinyN, 8, tinyN * 4, IOS18DisplayP3Space(), bmi);
        if (tctx) {
            CGContextSetInterpolationQuality(tctx, kCGInterpolationLow);
            CGContextDrawImage(tctx, CGRectMake(0.0, 0.0, (CGFloat)tinyN, (CGFloat)tinyN), src);
            const uint8_t *tbuf = (const uint8_t *)CGBitmapContextGetData(tctx);
            BOOL cornersOpaque = YES;
            if (tbuf) {
                double l1 = 0.0, a1 = 0.0, l2 = 0.0, a2 = 0.0;
                IOS18SampleNormLumAlpha(tbuf, tinyN * 4, tinyN, 0.03, 0.03, &l1, &a1);
                IOS18SampleNormLumAlpha(tbuf, tinyN * 4, tinyN, 0.97, 0.97, &l2, &a2);
                cornersOpaque = (a1 >= 150.0 && a2 >= 150.0);
            }
            CGContextRelease(tctx);
            if (!cornersOpaque) return NULL;
        }
    }

    // Stage 1: For high-res requests (>192px, up to 1 MB), run a 64 KB (128x128) probe first
    // so 95%+ of flat icons never allocate a full 256x256..512x512 bitmap context.
    if (N > 192) {
        const size_t probeN = 128;
        CGContextRef pctx = CGBitmapContextCreate(NULL, probeN, probeN, 8, probeN * 4, cs, bmi);
        if (!pctx && cs != IOS18DisplayP3Space()) {
            pctx = CGBitmapContextCreate(NULL, probeN, probeN, 8, probeN * 4, IOS18DisplayP3Space(), bmi);
        }
        if (pctx) {
            CGContextSetInterpolationQuality(pctx, kCGInterpolationMedium);
            CGContextDrawImage(pctx, CGRectMake(0.0, 0.0, (CGFloat)probeN, (CGFloat)probeN), src);
            const uint8_t *pbuf = (const uint8_t *)CGBitmapContextGetData(pctx);
            BOOL candidate = pbuf ? IOS18EvaluateBevelSignature(pbuf, probeN * 4, probeN, YES, NULL, NULL, NULL, NULL, NULL, NULL) : YES;
            CGContextRelease(pctx);
            if (!candidate) return NULL;
        }
    }

    CGContextRef ctx = CGBitmapContextCreate(NULL, N, N, 8, 0, cs, bmi);
    if (!ctx && cs != IOS18DisplayP3Space()) {
        ctx = CGBitmapContextCreate(NULL, N, N, 8, 0, IOS18DisplayP3Space(), bmi);
    }
    if (!ctx) return NULL;

    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, (CGFloat)N, (CGFloat)N), src);

    uint8_t *buf = (uint8_t *)CGBitmapContextGetData(ctx);
    size_t stride = CGBitmapContextGetBytesPerRow(ctx);
    if (!buf || stride < N * 4) {
        CGContextRelease(ctx);
        return NULL;
    }

    BOOL sigStd = NO, sigWhite = NO;
    double tlHi = 0.0, brHi = 0.0, trHi = 0.0, blHi = 0.0;
    if (!IOS18EvaluateBevelSignature(buf, stride, N, NO, &sigStd, &sigWhite, &tlHi, &brHi, &trHi, &blHi)) {
        CGContextRelease(ctx);
        return NULL;
    }

    size_t totalBytes = stride * N;
    uint8_t *copy = (uint8_t *)malloc(totalBytes);
    if (!copy) {
        CGContextRelease(ctx);
        return NULL;
    }
    memcpy(copy, buf, totalBytes);

    double cx = 0.5 * (double)(N - 1);
    double cy = 0.5 * (double)(N - 1);
    double inset = 0.026 * (double)N;
    double rc = 0.205 * (double)N;
    double rcSq = rc * rc;
    double halfBox = 0.5 * (double)N - inset - rc;
    double targetR = rc - 0.002 * (double)N;

    for (size_t y = 0; y < N; y++) {
        double dy = (double)y - cy;
        double ady = fabs(dy);
        double qy = ady - halfBox;
        double oy = (qy > 0.0) ? qy : 0.0;
        uint8_t *rowOut = buf + y * stride;

        // Compute interior horizontal skip range where dist <= rc (eliminates ~85% of hypot() calls!)
        double skipAdxMax = -1.0;
        if (oy <= rc) {
            skipAdxMax = halfBox + ((oy == 0.0) ? rc : sqrt(fmax(0.0, rcSq - oy * oy))) - 1e-6;
        }

        for (size_t x = 0; x < N; x++) {
            double dx = (double)x - cx;
            double adx = fabs(dx);
            if (adx <= skipAdxMax) {
                // Jump straight past the untouched interior span to the right rim
                double rightStart = floor(cx + skipAdxMax);
                if (rightStart > (double)x) {
                    x = (rightStart < (double)N) ? (size_t)rightStart : (N - 1);
                }
                continue;
            }
            double qx = adx - halfBox;
            double ox = (qx > 0.0) ? qx : 0.0;
            double dist = hypot(ox, oy);
            if (dist > rc) {
                double sc = targetR / dist;
                double sx = cx + ((dx >= 0.0 ? 1.0 : -1.0) * ((qx > 0.0) ? (halfBox + ox * sc) : adx));
                double sy = cy + ((dy >= 0.0 ? 1.0 : -1.0) * ((qy > 0.0) ? (halfBox + oy * sc) : ady));
                double b, g, r, a;
                IOS18SampleBilinearBGRA(copy, stride, N, sx, sy, &b, &g, &r, &a);
                uint8_t *dst = rowOut + x * 4;
                dst[0] = IOS18ClampU8(b);
                dst[1] = IOS18ClampU8(g);
                dst[2] = IOS18ClampU8(r);
                dst[3] = IOS18ClampU8(a);
            }
        }
    }

    free(copy);
    CGImageRef outImg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);

    if (outImg && kISDebugLog) {
        IOS18ISLog([NSString stringWithFormat:@"debeveled static Icon Composer bitmap %zux%zu->%zux%zu (std=%d white=%d tl=%.1f br=%.1f tr=%.1f bl=%.1f)",
                    srcW, srcH, N, N, (int)sigStd, (int)sigWhite, tlHi, brHi, trHi, blHi]);
    }
    return outImg;
}

static id IOS18DebevelIFImageIfNeeded(id ifImg, CGSize size, double scale) {
    if (!IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) || !ifImg || IOS18IFImageIsDebevelChecked(ifImg)) return ifImg;
    id<IOS18IFImageInit> img = (id<IOS18IFImageInit>)ifImg;
    if ([img respondsToSelector:@selector(placeholder)] && [img placeholder]) return ifImg;
    if (![img respondsToSelector:@selector(CGImage)]) {
        IOS18MarkIFImageDebevelClean(ifImg);
        return ifImg;
    }
    CGImageRef cg = [img CGImage];
    if (!cg) return ifImg;

    CGImageRef cleaned = IOS18CreateDebeveledCGImageIfNeeded(cg, size, scale);
    if (!cleaned) {
        IOS18MarkIFImageDebevelClean(ifImg);
        return ifImg;
    }

    double side = fmin(size.width, size.height);
    double origScale = [img respondsToSelector:@selector(scale)] ? [img scale] : scale;
    double effScale = (isfinite(side) && side > 0.0)
        ? ((double)CGImageGetWidth(cleaned) / side)
        : ((isfinite(origScale) && origScale > 0.0) ? origScale : 3.0);
    id wrapped = IOS18WrapCGImageInIFImage(cleaned, effScale);
    CGImageRelease(cleaned);
    if (wrapped) {
        IOS18MarkIFImageDebevelClean(wrapped);
        return wrapped;
    }
    IOS18MarkIFImageDebevelClean(ifImg);
    return ifImg;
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
    // Unmasked square artwork so ISiOSAppRecipe applies the exact 0.225 mask & optional border cleanly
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
        // Cached iOS 18.5 charcoal tile ramp (49/255 top -> 20/255 bottom; CG origin bottom-left)
        static CGGradientRef sDarkTileGrad = NULL;
        static dispatch_once_t onceGrad;
        dispatch_once(&onceGrad, ^{
            CGColorSpaceRef gray = IOS18DeviceGraySpace();
            if (gray) {
                const CGFloat comps[4] = { 49.0 / 255.0, 1.0, 20.0 / 255.0, 1.0 };
                sDarkTileGrad = CGGradientCreateWithColorComponents(gray, comps, NULL, 2);
            }
        });
        if (sDarkTileGrad) {
            CGContextDrawLinearGradient(ctx, sDarkTileGrad,
                                        CGPointMake(0.0, (CGFloat)pxH),
                                        CGPointMake(0.0, 0.0),
                                        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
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
    IOS18MarkIFImageDebevelClean(ifImg);
    return ifImg;
}

@end

static IOS18ClassicAppIconResource *IOS18CreateClassicResourceForBundleID(NSString *bid) {
    if (!IOS18ISFeatOn(IOS18FeatClassicSystemIcons) || !bid.length) return nil;
    // Keep Calendar dynamic across every surface
    if ([bid isEqualToString:@"com.apple.mobilecal"]) return nil;

    os_unfair_lock_lock(&sIconsIndexLock);
    IOS18EnsureClassicIconsIndexLocked();
    NSString *dir = sIndexedIconsDir;
    BOOL hasLight = [sLightIconIDs containsObject:bid];
    BOOL hasDark  = [sDarkIconIDs containsObject:bid];
    os_unfair_lock_unlock(&sIconsIndexLock);

    if (!dir.length || (!hasLight && !hasDark)) return nil;

    IOS18ClassicAppIconResource *res = [[IOS18ClassicAppIconResource alloc] init];
    res.bundleIdentifier = bid;
    res.lightPath = hasLight ? [dir stringByAppendingPathComponent:[bid stringByAppendingString:@".png"]] : nil;
    res.darkPath  = hasDark  ? [[dir stringByAppendingPathComponent:@"dark"]
                                stringByAppendingPathComponent:[bid stringByAppendingString:@".png"]] : nil;
    res.platform  = 4; // IFPlatformIOS
    return res;
}

// ----------------------------------------------------------------------------
// Helper protocols for private IconServices / CoreUI selectors under ARC
// ----------------------------------------------------------------------------
@protocol IOS18ISProviderProto <NSObject>
@optional
- (id)iconResource;
- (id)record;
- (BOOL)_shouldTreatLikeApp;
- (void)setAllowNonDefaultAppearances:(BOOL)allow;
- (void)setAllowAlterationsToResourceArt:(BOOL)allow;
- (void)setPlatform:(NSUInteger)platform;
- (void)setResourceType:(NSUInteger)type;
- (void)setSuggestedRecipe:(id)recipe;
- (instancetype)initWithResource:(id)resource templateResource:(id)templateResource;
@end

@protocol IOS18ISDescriptorProto <NSObject>
@optional
- (NSInteger)appearance;
- (NSInteger)appearanceVariant;
- (CGSize)size;
- (double)scale;
- (NSUInteger)shape;
- (BOOL)drawBorder;
- (BOOL)shouldApplyMask;
- (BOOL)templateVariant;
- (NSUInteger)specialIconOptions;
- (NSUInteger)background;
- (NSUInteger)badgeOptions;
- (NSInteger)contrast;
- (NSInteger)vibrancy;
- (id)tintColor;
- (id)digest;
@end

@protocol IOS18ISAssetCatalogProto <NSObject>
@optional
- (id)catalog;
- (NSString *)imageName;
- (instancetype)initWithCatalog:(id)catalog imageName:(NSString *)name platform:(NSUInteger)platform;
- (id)_fallbackImageForSize:(CGSize)size scale:(double)scale;
- (id)_lookupForSize:(CGSize)size scale:(double)scale;
- (id)wrappedResource;
- (id)imageForSize:(CGSize)size scale:(double)scale;
- (CGImageRef)image;
- (double)scale;
@end

@protocol IOS18ISAppIdentityProto <NSObject>
@optional
- (NSString *)identityString;
- (instancetype)initWithIdentityString:(NSString *)identityString;
- (id)findApplicationRecordWithError:(NSError **)error;
- (NSString *)bundleIdentifier;
@end

@protocol IOS18ISGenRequestProto <NSObject>
@optional
- (void)setIcon:(id)icon;
- (void)setImageDescriptor:(id)descriptor;
- (id)generateImage;
- (id)digest;
@end

// ----------------------------------------------------------------------------
// Flat .iconstack rendering helper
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
    if (!IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) return nil;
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
    IOS18MarkIFImageDebevelClean(wrapped);
    return wrapped;
}

// ----------------------------------------------------------------------------
// Client-side ISConcreteIcon local generation cache (when agent is uninjected)
// ----------------------------------------------------------------------------
static NSCache<NSString *, id> *IOS18LocalImageCache(void) {
    static NSCache<NSString *, id> *sCache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sCache = [[NSCache alloc] init];
        sCache.countLimit = 256;
    });
    return sCache;
}

static _Thread_local int tIOS18InLocalGen = 0;

static BOOL IOS18ShouldLocallyGenerateIcon(id icon) {
    if (!icon) return NO;
    static Class sSymCls = Nil, sPhCls = Nil, sTrCls = Nil, sUnkCls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sSymCls = NSClassFromString(@"ISSymbolIcon");
        sPhCls  = NSClassFromString(@"ISPlaceholderIcon");
        sTrCls  = NSClassFromString(@"ISTransparentIcon");
        sUnkCls = NSClassFromString(@"ISUnknownIcon");
    });
    if ((sSymCls && [icon isKindOfClass:sSymCls]) ||
        (sPhCls  && [icon isKindOfClass:sPhCls])  ||
        (sTrCls  && [icon isKindOfClass:sTrCls])  ||
        (sUnkCls && [icon isKindOfClass:sUnkCls])) {
        return NO;
    }
    return YES;
}

static NSString *IOS18CacheKeyForIconAndDescriptor(id icon, id descriptor) {
    id<IOS18ISGenRequestProto> ic = (id<IOS18ISGenRequestProto>)icon;
    NSString *iconKey = nil;
    if ([ic respondsToSelector:@selector(digest)]) {
        id d = [ic digest];
        if ([d isKindOfClass:[NSUUID class]]) {
            iconKey = [(NSUUID *)d UUIDString];
        } else if (d) {
            iconKey = [d description];
        }
    }
    if (!iconKey.length) {
        iconKey = [NSString stringWithFormat:@"%p:%@", icon, NSStringFromClass([icon class])];
    }

    id<IOS18ISDescriptorProto> desc = (id<IOS18ISDescriptorProto>)descriptor;
    CGSize sz = [desc respondsToSelector:@selector(size)] ? [desc size] : CGSizeZero;
    double sc = [desc respondsToSelector:@selector(scale)] ? [desc scale] : 3.0;
    NSInteger app = [desc respondsToSelector:@selector(appearance)] ? [desc appearance] : 0;
    NSInteger appV = [desc respondsToSelector:@selector(appearanceVariant)] ? [desc appearanceVariant] : 0;
    NSUInteger shp = [desc respondsToSelector:@selector(shape)] ? [desc shape] : 0;
    BOOL brd = [desc respondsToSelector:@selector(drawBorder)] ? [desc drawBorder] : NO;
    BOOL msk = [desc respondsToSelector:@selector(shouldApplyMask)] ? [desc shouldApplyMask] : YES;
    BOOL tmpl = [desc respondsToSelector:@selector(templateVariant)] ? [desc templateVariant] : NO;
    NSUInteger spec = [desc respondsToSelector:@selector(specialIconOptions)] ? [desc specialIconOptions] : 0;
    NSUInteger bg = [desc respondsToSelector:@selector(background)] ? [desc background] : 0;
    NSUInteger bdg = [desc respondsToSelector:@selector(badgeOptions)] ? [desc badgeOptions] : 0;
    NSUInteger tintH = 0;
    if ([desc respondsToSelector:@selector(tintColor)]) {
        id tc = [desc tintColor];
        if (tc) tintH = [tc hash];
    }
    return [NSString stringWithFormat:@"%@|%.1fx%.1f@%.1f|a%ld:%ld|s%lu|b%d|m%d|t%d|o%lu|g%lu|d%lu|c%lu",
            iconKey, sz.width, sz.height, sc, (long)app, (long)appV,
            (unsigned long)shp, (int)brd, (int)msk, (int)tmpl,
            (unsigned long)spec, (unsigned long)bg, (unsigned long)bdg, (unsigned long)tintH];
}

static id IOS18GenerateLocalImageForIcon(id icon, id descriptor) {
    if (!kISClassicEnabled || kIsIconServicesAgent) return nil;
    if (!icon || !descriptor || tIOS18InLocalGen > 0) return nil;
    if (!IOS18ShouldLocallyGenerateIcon(icon)) return nil;

    id<IOS18ISDescriptorProto> desc = (id<IOS18ISDescriptorProto>)descriptor;
    if ([desc respondsToSelector:@selector(size)]) {
        CGSize sz = [desc size];
        if (!isfinite(sz.width) || !isfinite(sz.height) || sz.width <= 0.0 || sz.height <= 0.0) {
            return nil;
        }
    }

    NSString *key = IOS18CacheKeyForIconAndDescriptor(icon, descriptor);
    id cached = [IOS18LocalImageCache() objectForKey:key];
    if (cached) return cached;

    static Class sReqCls = Nil;
    static dispatch_once_t onceReq;
    dispatch_once(&onceReq, ^{ sReqCls = NSClassFromString(@"ISGenerationRequest"); });
    if (!sReqCls) return nil;

    id img = nil;
    tIOS18InLocalGen++;
    @try {
        id<IOS18ISGenRequestProto> req = [[sReqCls alloc] init];
        if (req && [req respondsToSelector:@selector(setIcon:)] &&
            [req respondsToSelector:@selector(setImageDescriptor:)] &&
            [req respondsToSelector:@selector(generateImage)]) {
            [req setIcon:icon];
            [req setImageDescriptor:[descriptor copy]];
            img = [req generateImage];
        }
    } @catch (__unused NSException *e) {
        img = nil;
    }
    tIOS18InLocalGen--;

    if (!img) {
        if (kISDebugLog) {
            IOS18ISLog([NSString stringWithFormat:@"localGen NIL icon=%@ desc=%@", icon, descriptor]);
        }
        return nil;
    }
    id<IOS18IFImageInit> ifImg = (id<IOS18IFImageInit>)img;
    if ([ifImg respondsToSelector:@selector(placeholder)] && [ifImg placeholder]) {
        if (kISDebugLog) {
            IOS18ISLog([NSString stringWithFormat:@"localGen PLACEHOLDER icon=%@ desc=%@", icon, descriptor]);
        }
        return nil;
    }
    if ([ifImg respondsToSelector:@selector(CGImage)] && [ifImg CGImage] == NULL) {
        if (kISDebugLog) {
            IOS18ISLog([NSString stringWithFormat:@"localGen NULL_CG icon=%@ desc=%@", icon, descriptor]);
        }
        return nil;
    }

    if (kISDebugLog) {
        CGImageRef cg = [ifImg respondsToSelector:@selector(CGImage)] ? [ifImg CGImage] : NULL;
        IOS18ISLog([NSString stringWithFormat:@"localGen OK icon=%@ size=%zux%zu",
                    icon, cg ? CGImageGetWidth(cg) : 0, cg ? CGImageGetHeight(cg) : 0]);
    }

    [IOS18LocalImageCache() setObject:img forKey:key];
    return img;
}

// ----------------------------------------------------------------------------
// Pure ObjC Runtime Swizzling Helpers (zero libsubstrate dependency!)
// ----------------------------------------------------------------------------
static BOOL IOS18HookInstance(Class cls, SEL sel, IMP replacement, IMP *outOrig) {
    if (!cls || !sel || !replacement) return NO;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    IMP cur = method_getImplementation(m);
    if (cur == replacement) return NO;
    if (outOrig) *outOrig = cur;
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
    return YES;
}

static BOOL IOS18HookClass(Class cls, SEL sel, IMP replacement, IMP *outOrig) {
    if (!cls || !sel || !replacement) return NO;
    Class meta = object_getClass((id)cls);
    if (!meta) return NO;
    Method m = class_getClassMethod(cls, sel);
    if (!m) return NO;
    IMP cur = method_getImplementation(m);
    if (cur == replacement) return NO;
    if (outOrig) *outOrig = cur;
    class_replaceMethod(meta, sel, replacement, method_getTypeEncoding(m));
    return YES;
}

// Helper for init-family method swizzling with 100% ARC-correct init ownership
static void IOS18ConfigureClassicResourceProvider(id rp, id resource) {
    if (!kISClassicEnabled || !rp || ![resource isKindOfClass:[IOS18ClassicAppIconResource class]]) return;
    id<IOS18ISProviderProto> p = (id<IOS18ISProviderProto>)rp;
    if ([p respondsToSelector:@selector(setAllowNonDefaultAppearances:)]) [p setAllowNonDefaultAppearances:YES];
    if ([p respondsToSelector:@selector(setAllowAlterationsToResourceArt:)]) [p setAllowAlterationsToResourceArt:NO];
    if ([p respondsToSelector:@selector(setPlatform:)]) [p setPlatform:4];
    if ([p respondsToSelector:@selector(setResourceType:)]) [p setResourceType:1];
    static Class sAppRecipeCls = Nil;
    static dispatch_once_t onceRec;
    dispatch_once(&onceRec, ^{ sAppRecipeCls = NSClassFromString(@"ISiOSAppRecipe"); });
    if (sAppRecipeCls && [p respondsToSelector:@selector(setSuggestedRecipe:)]) {
        id recipe = [[sAppRecipeCls alloc] init];
        if (recipe) [p setSuggestedRecipe:recipe];
    }
}

@interface NSObject (IOS18ISInitSwizzles)
- (instancetype)ios18_initWithResource:(id)resource templateResource:(id)templateResource __attribute__((objc_method_family(init)));
@end

@implementation NSObject (IOS18ISInitSwizzles)
- (instancetype)ios18_initWithResource:(id)resource templateResource:(id)templateResource {
    id rp = [self ios18_initWithResource:resource templateResource:templateResource];
    IOS18ConfigureClassicResourceProvider(rp, resource);
    return rp;
}
@end

static void IOS18SwizzleInitMethod(Class cls, SEL origSel, SEL swizSel) {
    if (!cls) return;
    Method origM = class_getInstanceMethod(cls, origSel);
    Method swizSrc = class_getInstanceMethod([NSObject class], swizSel);
    if (!origM || !swizSrc) return;
    if (method_getImplementation(origM) == method_getImplementation(swizSrc)) return;
    class_addMethod(cls, swizSel, method_getImplementation(swizSrc), method_getTypeEncoding(swizSrc));
    Method swizM = class_getInstanceMethod(cls, swizSel);
    if (!swizM || origM == swizM) return;
    BOOL added = class_addMethod(cls, origSel, method_getImplementation(swizM), method_getTypeEncoding(swizM));
    if (added) {
        class_replaceMethod(cls, swizSel, method_getImplementation(origM), method_getTypeEncoding(origM));
    } else {
        method_exchangeImplementations(origM, swizM);
    }
}

// ----------------------------------------------------------------------------
// Hook Implementations: IconServices
// ----------------------------------------------------------------------------
typedef BOOL (*IOS18BoolFn)(id, SEL);
typedef void (*IOS18SetBoolFn)(id, SEL, BOOL);
typedef double (*IOS18DoubleFn)(id, SEL);
typedef void (*IOS18SetDoubleFn)(id, SEL, double);
typedef double (*IOS18DoubleLongFn)(id, SEL, long long);
typedef void (*IOS18SetDoubleLongFn)(id, SEL, double, long long);
typedef long long (*IOS18LongFn)(id, SEL);
typedef long long (*IOS18LongLongFn)(id, SEL, long long);
typedef void (*IOS18SetLongFn)(id, SEL, long long);
typedef void (*IOS18SetLongLongFn)(id, SEL, long long, long long);
typedef BOOL (*IOS18BoolLongFn)(id, SEL, long long);
typedef void (*IOS18SetBoolLongFn)(id, SEL, BOOL, long long);
typedef BOOL (*IOS18BoolULongFn)(id, SEL, unsigned long long);
typedef double (*IOS18CornerSizeFn)(id, SEL, CGSize);
typedef id (*IOS18IdFn)(id, SEL);
typedef id (*IOS18IdIdFn)(id, SEL, id);
typedef id (*IOS18IdBoolFn)(id, SEL, BOOL);
typedef void (*IOS18VoidIdFn)(id, SEL, id);
typedef void (*IOS18VoidIdBlockFn)(id, SEL, id, void (^)(id));
typedef id (*IOS18ImgSizeScaleFn)(id, SEL, CGSize, double);
typedef id (*IOS18AssetCatCreateFn)(id, SEL, NSURL *, NSString *, NSUInteger, BOOL, NSError **);
typedef id (*IOS18ResFromBundleFn)(id, SEL, NSURL *, NSDictionary *, NSUInteger);
typedef CGImageRef (*IOS18ICRRenderFn)(id, SEL, id, BOOL);
typedef id (*IOS18CUIFinalizedFn)(id, SEL, CGSize, long long, long long, unsigned long long, id, unsigned long long, BOOL);
typedef id (*IOS18CUIISImgFn)(id, SEL, CGSize, long long, unsigned long long, long long, long long, id, BOOL, unsigned long long);

// ISDefaults
static IOS18BoolFn orig_ISDefaults_isSolarium = NULL;
static BOOL hook_ISDefaults_isSolarium(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass | IOS18FeatClassicIconGeom) ? NO : orig_ISDefaults_isSolarium(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_isEnhancedGlass = NULL;
static BOOL hook_ISDefaults_isEnhancedGlass(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISDefaults_isEnhancedGlass(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_isSolariumCorner = NULL;
static BOOL hook_ISDefaults_isSolariumCorner(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom) ? NO : orig_ISDefaults_isSolariumCorner(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_iconStackAllowed = NULL;
static BOOL hook_ISDefaults_iconStackAllowed(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISDefaults_iconStackAllowed(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_enableOverrides = NULL;
static BOOL hook_ISDefaults_enableOverrides(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatClassicSystemIcons) ? YES : orig_ISDefaults_enableOverrides(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_darkDimming = NULL;
static BOOL hook_ISDefaults_darkDimming(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISDefaults_darkDimming(self, _cmd);
}
static IOS18BoolFn orig_ISDefaults_prepBagOOP = NULL;
static BOOL hook_ISDefaults_prepBagOOP(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISDefaults_prepBagOOP(self, _cmd);
}

// ISResourceProvider +resourceWithBundleURL:iconDictionary:options:
// Clear bit 3 (0x8: allow ISIconStackCompositeResource wrapping of legacy loose PNG/asset icons)
static IOS18ResFromBundleFn orig_ISRP_resFromBundle = NULL;
static id hook_ISRP_resFromBundle(id self, SEL _cmd, NSURL *url, NSDictionary *iconDict, NSUInteger options) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        options &= ~8ULL;
    }
    return orig_ISRP_resFromBundle(self, _cmd, url, iconDict, options);
}

// ISPlatformInfo
static IOS18BoolULongFn orig_ISPlatformInfo_supportsStacks = NULL;
static BOOL hook_ISPlatformInfo_supportsStacks(id self, SEL _cmd, unsigned long long platform) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISPlatformInfo_supportsStacks(self, _cmd, platform);
}

// ISCustomIconManager
static IOS18IdIdFn orig_ISCustomIconManager_override = NULL;
static id hook_ISCustomIconManager_override(id self, SEL _cmd, id bundleIdentifier) {
    if (IOS18ISFeatOn(IOS18FeatClassicSystemIcons) && [bundleIdentifier isKindOfClass:[NSString class]] && ((NSString *)bundleIdentifier).length > 0) {
        IOS18ClassicAppIconResource *res = IOS18CreateClassicResourceForBundleID((NSString *)bundleIdentifier);
        if (res) return res;
    }
    return orig_ISCustomIconManager_override(self, _cmd, bundleIdentifier);
}

// ISApplicationIdentityIcon (Screen Time, Notifications, Shortcuts, Settings)
static IOS18IdBoolFn orig_ISAppIdentity_makeRP = NULL;
static id hook_ISAppIdentity_makeRP(id self, SEL _cmd, BOOL allowFallback) {
    if (IOS18ISFeatOn(IOS18FeatClassicSystemIcons)) {
        @try {
            id<IOS18ISAppIdentityProto> me = (id<IOS18ISAppIdentityProto>)self;
            NSString *idStr = [me respondsToSelector:@selector(identityString)] ? [me identityString] : nil;
            Class lsIdCls = NSClassFromString(@"LSApplicationIdentity");
            if (idStr.length && lsIdCls) {
                id<IOS18ISAppIdentityProto> appId = [(id<IOS18ISAppIdentityProto>)[lsIdCls alloc] initWithIdentityString:idStr];
                NSError *err = nil;
                id<IOS18ISAppIdentityProto> rec = [appId respondsToSelector:@selector(findApplicationRecordWithError:)]
                    ? [appId findApplicationRecordWithError:&err] : nil;
                NSString *bid = (rec && [rec respondsToSelector:@selector(bundleIdentifier)]) ? [rec bundleIdentifier] : nil;
                if (bid.length) {
                    IOS18ClassicAppIconResource *classic = IOS18CreateClassicResourceForBundleID(bid);
                    if (classic) {
                        Class rpCls = NSClassFromString(@"ISResourceProvider");
                        if (rpCls) {
                            id rp = [(id<IOS18ISProviderProto>)[rpCls alloc] initWithResource:classic templateResource:nil];
                            if (rp) return rp;
                        }
                    }
                }
            }
        } @catch (__unused NSException *e) {}
    }
    return orig_ISAppIdentity_makeRP(self, _cmd, allowFallback);
}

// ISRecordResourceProvider (catches all LSApplicationRecord-backed icon paths)
static const void *kIOS18ClassicResAssocKey = &kIOS18ClassicResAssocKey;

static IOS18IdFn orig_ISRecordRP_iconResource = NULL;
static id hook_ISRecordRP_iconResource(id self, SEL _cmd) {
    if (IOS18ISFeatOn(IOS18FeatClassicSystemIcons)) {
        id cached = objc_getAssociatedObject(self, kIOS18ClassicResAssocKey);
        if (cached) {
            return (cached == [NSNull null]) ? orig_ISRecordRP_iconResource(self, _cmd) : cached;
        }
        IOS18ClassicAppIconResource *classic = nil;
        @try {
            id<IOS18ISProviderProto> p = (id<IOS18ISProviderProto>)self;
            BOOL isApp = [p respondsToSelector:@selector(_shouldTreatLikeApp)] ? [p _shouldTreatLikeApp] : NO;
            if (isApp && [p respondsToSelector:@selector(record)]) {
                id<IOS18ISAppIdentityProto> rec = [p record];
                NSString *bid = (rec && [rec respondsToSelector:@selector(bundleIdentifier)]) ? [rec bundleIdentifier] : nil;
                if (bid.length) {
                    classic = IOS18CreateClassicResourceForBundleID(bid);
                }
            }
        } @catch (__unused NSException *e) {}
        objc_setAssociatedObject(self, kIOS18ClassicResAssocKey, classic ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (classic) {
            IOS18ConfigureClassicResourceProvider(self, classic);
            return classic;
        }
    }
    return orig_ISRecordRP_iconResource(self, _cmd);
}

static void IOS18ForwardDescriptorToClassicResource(id provider, id descriptor) {
    if (!kISClassicEnabled || !provider || !descriptor) return;
    id res = objc_getAssociatedObject(provider, kIOS18ClassicResAssocKey);
    if (![res isKindOfClass:[IOS18ClassicAppIconResource class]]) {
        id<IOS18ISProviderProto> p = (id<IOS18ISProviderProto>)provider;
        if ([p respondsToSelector:@selector(iconResource)]) {
            res = [p iconResource];
        }
    }
    if ([res isKindOfClass:[IOS18ClassicAppIconResource class]]) {
        IOS18ClassicAppIconResource *classic = (IOS18ClassicAppIconResource *)res;
        id<IOS18ISDescriptorProto> d = (id<IOS18ISDescriptorProto>)descriptor;
        if ([d respondsToSelector:@selector(appearance)]) classic.appearance = [d appearance];
        if ([d respondsToSelector:@selector(appearanceVariant)]) classic.appearanceVariant = [d appearanceVariant];
    }
}

static IOS18VoidIdFn orig_ISRP_configure = NULL;
static void hook_ISRP_configure(id self, SEL _cmd, id descriptor) {
    orig_ISRP_configure(self, _cmd, descriptor);
    IOS18ForwardDescriptorToClassicResource(self, descriptor);
}

static IOS18VoidIdFn orig_ISRecordRP_configure = NULL;
static void hook_ISRecordRP_configure(id self, SEL _cmd, id descriptor) {
    orig_ISRecordRP_configure(self, _cmd, descriptor);
    IOS18ForwardDescriptorToClassicResource(self, descriptor);
}

// ISAssetCatalogResource + ISIconStackAssetCatalogResource + ISMultisizedAppAssetCatalogResource
static IOS18AssetCatCreateFn orig_ISAssetCat_create = NULL;
static id hook_ISAssetCat_create(id self, SEL _cmd, NSURL *url, NSString *imageName,
                                 NSUInteger platform, BOOL isAppLike, NSError **error) {
    id res = orig_ISAssetCat_create(self, _cmd, url, imageName, platform, isAppLike, error);
    if (res || !IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) || !url || !imageName.length) return res;

    @try {
        NSURL *carURL = url;
        if ([url.pathExtension caseInsensitiveCompare:@"car"] != NSOrderedSame) {
            NSURL *cand = [url URLByAppendingPathComponent:@"Assets.car"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cand.path]) {
                carURL = cand;
            }
        }
        Class catCls = NSClassFromString(@"CUICatalog");
        if (catCls && [catCls instancesRespondToSelector:@selector(initWithURL:error:)]) {
            NSError *catErr = nil;
            id catalog = [(id<IOS18CUICatalogInit>)[catCls alloc] initWithURL:carURL error:&catErr];
            if (catalog && IOS18CatalogHasIconStack(catalog, imageName)) {
                id<IOS18ISAssetCatalogProto> created = [(id<IOS18ISAssetCatalogProto>)[(Class)self alloc]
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

static IOS18BoolFn orig_ISAssetCat_hasDark = NULL;
static BOOL hook_ISAssetCat_hasDark(id self, SEL _cmd) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id<IOS18ISAssetCatalogProto> me = (id<IOS18ISAssetCatalogProto>)self;
        id cat = [me respondsToSelector:@selector(catalog)] ? [me catalog] : nil;
        NSString *name = [me respondsToSelector:@selector(imageName)] ? [me imageName] : nil;
        if (cat && name.length && IOS18CatalogHasAppearanceStack(cat, name, 1)) {
            return YES;
        }
    }
    return orig_ISAssetCat_hasDark(self, _cmd);
}

static IOS18ImgSizeScaleFn orig_ISAssetCat_image = NULL;
static id hook_ISAssetCat_image(id self, SEL _cmd, CGSize size, double scale) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
        id img = orig_ISAssetCat_image(self, _cmd, size, scale);
        return IOS18DebevelIFImageIfNeeded(img, size, scale);
    }
    return orig_ISAssetCat_image(self, _cmd, size, scale);
}

static IOS18ImgSizeScaleFn orig_ISMultisized_image = NULL;
static id hook_ISMultisized_image(id self, SEL _cmd, CGSize size, double scale) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
        id img = orig_ISMultisized_image(self, _cmd, size, scale);
        return IOS18DebevelIFImageIfNeeded(img, size, scale);
    }
    return orig_ISMultisized_image(self, _cmd, size, scale);
}

static IOS18ImgSizeScaleFn orig_ISStackCat_image = NULL;
static id hook_ISStackCat_image(id self, SEL _cmd, CGSize size, double scale) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
    }
    return orig_ISStackCat_image(self, _cmd, size, scale);
}

static IOS18ImgSizeScaleFn orig_ISMultisizedApp_image = NULL;
static id hook_ISMultisizedApp_image(id self, SEL _cmd, CGSize size, double scale) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id flat = IOS18RenderFlatStackResource(self, size, scale);
        if (flat) return flat;
        id<IOS18ISAssetCatalogProto> me = (id<IOS18ISAssetCatalogProto>)self;
        if ([me respondsToSelector:@selector(_lookupForSize:scale:)]) {
            @try {
                id<IOS18ISAssetCatalogProto> named = [me _lookupForSize:size scale:scale];
                if (named && [named respondsToSelector:@selector(image)]) {
                    CGImageRef cg = [named image];
                    if (cg) {
                        double imgScale = [named respondsToSelector:@selector(scale)] ? [named scale] : scale;
                        if (!isfinite(imgScale) || imgScale <= 0.0) imgScale = (isfinite(scale) && scale > 0.0 ? scale : 3.0);
                        id wrapped = IOS18WrapCGImageInIFImage(cg, imgScale);
                        if (wrapped) return IOS18DebevelIFImageIfNeeded(wrapped, size, scale);
                    }
                }
            } @catch (__unused NSException *e) {}
        }
        id fallbackImg = orig_ISMultisizedApp_image(self, _cmd, size, scale);
        return IOS18DebevelIFImageIfNeeded(fallbackImg, size, scale);
    }
    return orig_ISMultisizedApp_image(self, _cmd, size, scale);
}

static IOS18ImgSizeScaleFn orig_ISStackComp_image = NULL;
static id hook_ISStackComp_image(id self, SEL _cmd, CGSize size, double scale) {
    if (IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass)) {
        id<IOS18ISAssetCatalogProto> me = (id<IOS18ISAssetCatalogProto>)self;
        if ([me respondsToSelector:@selector(wrappedResource)]) {
            id<IOS18ISAssetCatalogProto> wrapped = [me wrappedResource];
            if (wrapped && [wrapped respondsToSelector:@selector(imageForSize:scale:)]) {
                id img = [wrapped imageForSize:size scale:scale];
                if (img) return IOS18DebevelIFImageIfNeeded(img, size, scale);
            }
        }
        id origImg = orig_ISStackComp_image(self, _cmd, size, scale);
        return IOS18DebevelIFImageIfNeeded(origImg, size, scale);
    }
    return orig_ISStackComp_image(self, _cmd, size, scale);
}

// Suppress serialized Liquid Glass iconstack layerData across all stack resource classes
static IOS18ImgSizeScaleFn orig_ISMultisizedApp_layerData = NULL;
static id hook_ISMultisizedApp_layerData(id self, SEL _cmd, CGSize size, double scale) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? nil : orig_ISMultisizedApp_layerData(self, _cmd, size, scale);
}
static IOS18ImgSizeScaleFn orig_ISStackCat_layerData = NULL;
static id hook_ISStackCat_layerData(id self, SEL _cmd, CGSize size, double scale) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? nil : orig_ISStackCat_layerData(self, _cmd, size, scale);
}
static IOS18ImgSizeScaleFn orig_ISStackComp_layerData = NULL;
static id hook_ISStackComp_layerData(id self, SEL _cmd, CGSize size, double scale) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? nil : orig_ISStackComp_layerData(self, _cmd, size, scale);
}
static IOS18ImgSizeScaleFn orig_ISDynStack_layerData = NULL;
static id hook_ISDynStack_layerData(id self, SEL _cmd, CGSize size, double scale) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? nil : orig_ISDynStack_layerData(self, _cmd, size, scale);
}

// Corner radius (0.225 continuous rounded rect)
static IOS18CornerSizeFn orig_ISShapeComp_radius = NULL;
static double hook_ISShapeComp_radius(id self, SEL _cmd, CGSize size) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom) ? fmin(size.width, size.height) * 0.225 : orig_ISShapeComp_radius(self, _cmd, size);
}
static IOS18CornerSizeFn orig_ISContRect_radius = NULL;
static double hook_ISContRect_radius(id self, SEL _cmd, CGSize size) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom) ? fmin(size.width, size.height) * 0.225 : orig_ISContRect_radius(self, _cmd, size);
}
static IOS18CornerSizeFn orig_ISShapeDet_radius = NULL;
static double hook_ISShapeDet_radius(id self, SEL _cmd, CGSize size) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom) ? fmin(size.width, size.height) * 0.225 : orig_ISShapeDet_radius(self, _cmd, size);
}

// Defense-in-depth glass/specular/lighting suppression
static IOS18BoolFn orig_ISCompDesc_legacy = NULL;
static BOOL hook_ISCompDesc_legacy(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? YES : orig_ISCompDesc_legacy(self, _cmd);
}
static IOS18SetBoolFn orig_ISCompDesc_setLegacy = NULL;
static void hook_ISCompDesc_setLegacy(id self, SEL _cmd, BOOL v) {
    orig_ISCompDesc_setLegacy(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? YES : v);
}
static IOS18BoolFn orig_ISRecipeFact_preferRich = NULL;
static BOOL hook_ISRecipeFact_preferRich(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISRecipeFact_preferRich(self, _cmd);
}
static IOS18BoolFn orig_ISIconLayer_light = NULL;
static BOOL hook_ISIconLayer_light(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISIconLayer_light(self, _cmd);
}
static IOS18SetBoolFn orig_ISIconLayer_setLight = NULL;
static void hook_ISIconLayer_setLight(id self, SEL _cmd, BOOL v) {
    orig_ISIconLayer_setLight(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v);
}

static IOS18DoubleFn orig_ISLG_shadow = NULL;
static double hook_ISLG_shadow(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0.0 : orig_ISLG_shadow(self, _cmd); }
static IOS18DoubleLongFn orig_ISLG_shadowA = NULL;
static double hook_ISLG_shadowA(id self, SEL _cmd, long long a) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0.0 : orig_ISLG_shadowA(self, _cmd, a); }
static IOS18LongFn orig_ISLG_shadowStyle = NULL;
static long long hook_ISLG_shadowStyle(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0 : orig_ISLG_shadowStyle(self, _cmd); }
static IOS18LongLongFn orig_ISLG_shadowStyleA = NULL;
static long long hook_ISLG_shadowStyleA(id self, SEL _cmd, long long a) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0 : orig_ISLG_shadowStyleA(self, _cmd, a); }
static IOS18SetDoubleFn orig_ISLG_setShadow = NULL;
static void hook_ISLG_setShadow(id self, SEL _cmd, double x) { orig_ISLG_setShadow(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0.0 : x); }
static IOS18SetDoubleLongFn orig_ISLG_setShadowA = NULL;
static void hook_ISLG_setShadowA(id self, SEL _cmd, double x, long long a) { orig_ISLG_setShadowA(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0.0 : x, a); }
static IOS18SetLongFn orig_ISLG_setShadowStyle = NULL;
static void hook_ISLG_setShadowStyle(id self, SEL _cmd, long long x) { orig_ISLG_setShadowStyle(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0 : x); }
static IOS18SetLongLongFn orig_ISLG_setShadowStyleA = NULL;
static void hook_ISLG_setShadowStyleA(id self, SEL _cmd, long long x, long long a) { orig_ISLG_setShadowStyleA(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? 0 : x, a); }
static IOS18BoolFn orig_ISLG_hasSpec = NULL;
static BOOL hook_ISLG_hasSpec(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLG_hasSpec(self, _cmd); }
static IOS18SetBoolFn orig_ISLG_setHasSpec = NULL;
static void hook_ISLG_setHasSpec(id self, SEL _cmd, BOOL v) { orig_ISLG_setHasSpec(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v); }
static IOS18BoolLongFn orig_ISLG_hasSpecA = NULL;
static BOOL hook_ISLG_hasSpecA(id self, SEL _cmd, long long a) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLG_hasSpecA(self, _cmd, a); }
static IOS18SetBoolLongFn orig_ISLG_setHasSpecA = NULL;
static void hook_ISLG_setHasSpecA(id self, SEL _cmd, BOOL v, long long a) { orig_ISLG_setHasSpecA(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v, a); }
static IOS18BoolFn orig_ISLG_overlap = NULL;
static BOOL hook_ISLG_overlap(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLG_overlap(self, _cmd); }
static IOS18BoolLongFn orig_ISLG_overlapA = NULL;
static BOOL hook_ISLG_overlapA(id self, SEL _cmd, long long a) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLG_overlapA(self, _cmd, a); }

static IOS18BoolFn orig_ISLE_hasEff = NULL;
static BOOL hook_ISLE_hasEff(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLE_hasEff(self, _cmd); }
static IOS18SetBoolFn orig_ISLE_setHasEff = NULL;
static void hook_ISLE_setHasEff(id self, SEL _cmd, BOOL v) { orig_ISLE_setHasEff(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v); }
static IOS18BoolLongFn orig_ISLE_hasEffA = NULL;
static BOOL hook_ISLE_hasEffA(id self, SEL _cmd, long long a) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISLE_hasEffA(self, _cmd, a); }
static IOS18SetBoolLongFn orig_ISLE_setHasEffA = NULL;
static void hook_ISLE_setHasEffA(id self, SEL _cmd, BOOL v, long long a) { orig_ISLE_setHasEffA(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v, a); }

static IOS18BoolFn orig_ISDarkSeg_light = NULL;
static BOOL hook_ISDarkSeg_light(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISDarkSeg_light(self, _cmd); }
static IOS18BoolFn orig_ISTintSeg_light = NULL;
static BOOL hook_ISTintSeg_light(id self, SEL _cmd) { return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ISTintSeg_light(self, _cmd); }

// Client-side ISConcreteIcon hooks (ONLY active when iconservicesagent is NOT hooked)
static IOS18IdIdFn orig_ISConcrete_imageFromStore = NULL;
static id hook_ISConcrete_imageFromStore(id self, SEL _cmd, id descriptor) {
    if (kISClassicEnabled && !kIsIconServicesAgent && !IOS18IsIconServicesAgentActive()) {
        id localImg = IOS18GenerateLocalImageForIcon(self, descriptor);
        if (localImg) return localImg;
    }
    return orig_ISConcrete_imageFromStore(self, _cmd, descriptor);
}

static IOS18IdIdFn orig_ISConcrete_generate = NULL;
static id hook_ISConcrete_generate(id self, SEL _cmd, id descriptor) {
    if (kISClassicEnabled && !kIsIconServicesAgent && !IOS18IsIconServicesAgentActive()) {
        id localImg = IOS18GenerateLocalImageForIcon(self, descriptor);
        if (localImg) return localImg;
    }
    return orig_ISConcrete_generate(self, _cmd, descriptor);
}

static IOS18VoidIdBlockFn orig_ISConcrete_generateComp = NULL;
static void hook_ISConcrete_generateComp(id self, SEL _cmd, id descriptor, void (^completion)(id image)) {
    if (kISClassicEnabled && !kIsIconServicesAgent && !IOS18IsIconServicesAgentActive() && completion) {
        id descCopy = [descriptor copy];
        void (^compCopy)(id) = [completion copy];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            id localImg = IOS18GenerateLocalImageForIcon(self, descCopy);
            if (localImg) {
                compCopy(localImg);
            } else {
                orig_ISConcrete_generateComp(self, _cmd, descCopy, compCopy);
            }
        });
        return;
    }
    orig_ISConcrete_generateComp(self, _cmd, descriptor, completion);
}

// ----------------------------------------------------------------------------
// Hook Implementations: IconFoundation, CoreUI, IconRendering
// ----------------------------------------------------------------------------
static IOS18BoolFn orig_IFDefaults_isSolarium = NULL;
static BOOL hook_IFDefaults_isSolarium(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom | IOS18FeatThirdPartyDeGlass) ? NO : orig_IFDefaults_isSolarium(self, _cmd);
}
static IOS18BoolFn orig_IFDefaults_iconStackAllowed = NULL;
static BOOL hook_IFDefaults_iconStackAllowed(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom | IOS18FeatThirdPartyDeGlass) ? NO : orig_IFDefaults_iconStackAllowed(self, _cmd);
}
static IOS18BoolFn orig_IFSymbol_useIconStack = NULL;
static BOOL hook_IFSymbol_useIconStack(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatClassicIconGeom) ? NO : orig_IFSymbol_useIconStack(self, _cmd);
}
static IOS18ImgSizeScaleFn orig_IFImageBag_image = NULL;
static id hook_IFImageBag_image(id self, SEL _cmd, CGSize size, double scale) {
    id img = orig_IFImageBag_image(self, _cmd, size, scale);
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? IOS18DebevelIFImageIfNeeded(img, size, scale) : img;
}

static IOS18DoubleFn orig_CUIGraphic_cornerRadius = NULL;
static double hook_CUIGraphic_cornerRadius(id self, SEL _cmd) {
    double r = orig_CUIGraphic_cornerRadius(self, _cmd);
    if (IOS18ISFeatOn(IOS18FeatClassicIconGeom) && r >= 0.24 && r <= 0.28) {
        return 0.225;
    }
    return r;
}

static IOS18CUIFinalizedFn orig_CUINILS_finalized = NULL;
static id hook_CUINILS_finalized(id self, SEL _cmd, CGSize size, long long scale, long long device,
                                 unsigned long long appearance, id mode, unsigned long long direction, BOOL legacy) {
    return orig_CUINILS_finalized(self, _cmd, size, scale, device, appearance, mode, direction,
                                  IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? YES : legacy);
}
static IOS18CUIISImgFn orig_CUINILS_isImg = NULL;
static id hook_CUINILS_isImg(id self, SEL _cmd, CGSize size, long long scale, unsigned long long platform,
                             long long appearance, long long variant, id color, BOOL legacy, unsigned long long bg) {
    return orig_CUINILS_isImg(self, _cmd, size, scale, platform, appearance, variant, color,
                              IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? YES : legacy, bg);
}

static IOS18BoolFn orig_ICRGlobal_effects = NULL;
static BOOL hook_ICRGlobal_effects(id self, SEL _cmd) {
    return IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : orig_ICRGlobal_effects(self, _cmd);
}
static IOS18SetBoolFn orig_ICRGlobal_setEffects = NULL;
static void hook_ICRGlobal_setEffects(id self, SEL _cmd, BOOL v) {
    orig_ICRGlobal_setEffects(self, _cmd, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? NO : v);
}
static IOS18ICRRenderFn orig_ICRFinal_render = NULL;
static CGImageRef hook_ICRFinal_render(id self, SEL _cmd, id cfg, BOOL excludeSpec) {
    return orig_ICRFinal_render(self, _cmd, cfg, IOS18ISFeatOn(IOS18FeatThirdPartyDeGlass) ? YES : excludeSpec);
}

// ----------------------------------------------------------------------------
// Idempotent Hook Installation (supports both launch-time and lazy dlopen)
// ----------------------------------------------------------------------------
static atomic_bool sInstalledIS = false;
static atomic_bool sInstalledIF = false;
static atomic_bool sInstalledCUI = false;
static atomic_bool sInstalledICR = false;

static void IOS18InstallIconServicesHooks(void) {
    Class isDefaults = NSClassFromString(@"ISDefaults");
    if (!isDefaults) return;
    if (atomic_exchange(&sInstalledIS, true)) return;

    // Conform IOS18ClassicAppIconResource to ISAssetCatalogResource's protocols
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

    IOS18HookInstance(isDefaults, NSSelectorFromString(@"isSolariumEnabled"), (IMP)hook_ISDefaults_isSolarium, (IMP *)&orig_ISDefaults_isSolarium);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"isEnhancedGlassEnabled"), (IMP)hook_ISDefaults_isEnhancedGlass, (IMP *)&orig_ISDefaults_isEnhancedGlass);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"isSolariumCornerRadiusEnabled"), (IMP)hook_ISDefaults_isSolariumCorner, (IMP *)&orig_ISDefaults_isSolariumCorner);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"iconStackAppIconsAllowed"), (IMP)hook_ISDefaults_iconStackAllowed, (IMP *)&orig_ISDefaults_iconStackAllowed);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"enableAppIconOverides"), (IMP)hook_ISDefaults_enableOverrides, (IMP *)&orig_ISDefaults_enableOverrides);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"isDarkIconDimmingForDedicatedAssetsEnabled"), (IMP)hook_ISDefaults_darkDimming, (IMP *)&orig_ISDefaults_darkDimming);
    IOS18HookInstance(isDefaults, NSSelectorFromString(@"prepareImageBagIconsOutOfProcess"), (IMP)hook_ISDefaults_prepBagOOP, (IMP *)&orig_ISDefaults_prepBagOOP);

    Class platInfo = NSClassFromString(@"ISPlatformInfo");
    IOS18HookInstance(platInfo, NSSelectorFromString(@"supportsRequestingIconStacksForPlatform:"), (IMP)hook_ISPlatformInfo_supportsStacks, (IMP *)&orig_ISPlatformInfo_supportsStacks);

    Class customMgr = NSClassFromString(@"ISCustomIconManager");
    IOS18HookInstance(customMgr, NSSelectorFromString(@"overrideResourceForBundleIdentifier:"), (IMP)hook_ISCustomIconManager_override, (IMP *)&orig_ISCustomIconManager_override);

    Class appIdIcon = NSClassFromString(@"ISApplicationIdentityIcon");
    IOS18HookInstance(appIdIcon, NSSelectorFromString(@"_makeResourceProviderAllowIconResourceFallback:"), (IMP)hook_ISAppIdentity_makeRP, (IMP *)&orig_ISAppIdentity_makeRP);

    Class rpCls = NSClassFromString(@"ISResourceProvider");
    IOS18HookClass(rpCls, NSSelectorFromString(@"resourceWithBundleURL:iconDictionary:options:"), (IMP)hook_ISRP_resFromBundle, (IMP *)&orig_ISRP_resFromBundle);
    IOS18SwizzleInitMethod(rpCls, NSSelectorFromString(@"initWithResource:templateResource:"), @selector(ios18_initWithResource:templateResource:));
    IOS18HookInstance(rpCls, NSSelectorFromString(@"configureProviderFromDescriptor:"), (IMP)hook_ISRP_configure, (IMP *)&orig_ISRP_configure);

    Class recRP = NSClassFromString(@"ISRecordResourceProvider");
    IOS18HookInstance(recRP, NSSelectorFromString(@"iconResource"), (IMP)hook_ISRecordRP_iconResource, (IMP *)&orig_ISRecordRP_iconResource);
    IOS18HookInstance(recRP, NSSelectorFromString(@"configureProviderFromDescriptor:"), (IMP)hook_ISRecordRP_configure, (IMP *)&orig_ISRecordRP_configure);

    Class assetCat = NSClassFromString(@"ISAssetCatalogResource");
    IOS18HookClass(assetCat, NSSelectorFromString(@"assetCatalogResourceWithURL:imageName:platform:isAppLike:error:"), (IMP)hook_ISAssetCat_create, (IMP *)&orig_ISAssetCat_create);
    IOS18HookInstance(assetCat, NSSelectorFromString(@"hasDarkResource"), (IMP)hook_ISAssetCat_hasDark, (IMP *)&orig_ISAssetCat_hasDark);
    IOS18HookInstance(assetCat, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_ISAssetCat_image, (IMP *)&orig_ISAssetCat_image);

    Class multiBase = NSClassFromString(@"ISMultisizedAssetCatalogResource");
    if (multiBase && multiBase != assetCat) {
        Method mBase = class_getInstanceMethod(multiBase, NSSelectorFromString(@"imageForSize:scale:"));
        Method mCat  = class_getInstanceMethod(assetCat, NSSelectorFromString(@"imageForSize:scale:"));
        if (mBase && mBase != mCat) {
            IOS18HookInstance(multiBase, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_ISMultisized_image, (IMP *)&orig_ISMultisized_image);
        }
    }

    Class stackCat = NSClassFromString(@"ISIconStackAssetCatalogResource");
    IOS18HookInstance(stackCat, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_ISStackCat_image, (IMP *)&orig_ISStackCat_image);
    IOS18HookInstance(stackCat, NSSelectorFromString(@"layerDataForSize:scale:"), (IMP)hook_ISStackCat_layerData, (IMP *)&orig_ISStackCat_layerData);

    Class multiCat = NSClassFromString(@"ISMultisizedAppAssetCatalogResource");
    IOS18HookInstance(multiCat, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_ISMultisizedApp_image, (IMP *)&orig_ISMultisizedApp_image);
    IOS18HookInstance(multiCat, NSSelectorFromString(@"layerDataForSize:scale:"), (IMP)hook_ISMultisizedApp_layerData, (IMP *)&orig_ISMultisizedApp_layerData);

    Class stackComp = NSClassFromString(@"ISIconStackCompositeResource");
    IOS18HookInstance(stackComp, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_ISStackComp_image, (IMP *)&orig_ISStackComp_image);
    IOS18HookInstance(stackComp, NSSelectorFromString(@"layerDataForSize:scale:"), (IMP)hook_ISStackComp_layerData, (IMP *)&orig_ISStackComp_layerData);

    Class dynStack = NSClassFromString(@"ISDynamicIconStackResource");
    IOS18HookInstance(dynStack, NSSelectorFromString(@"layerDataForSize:scale:"), (IMP)hook_ISDynStack_layerData, (IMP *)&orig_ISDynStack_layerData);

    Class shapeComp = NSClassFromString(@"ISShapeCompositorResource");
    IOS18HookClass(shapeComp, NSSelectorFromString(@"continuousCornerRadiusForSize:"), (IMP)hook_ISShapeComp_radius, (IMP *)&orig_ISShapeComp_radius);

    Class contRect = NSClassFromString(@"ISContinuousRoundedRect");
    IOS18HookInstance(contRect, NSSelectorFromString(@"_cornerRadiusForSize:"), (IMP)hook_ISContRect_radius, (IMP *)&orig_ISContRect_radius);

    Class shapeDet = NSClassFromString(@"ISShapeDetection");
    IOS18HookClass(shapeDet, NSSelectorFromString(@"standardCornerRadiusForSize:"), (IMP)hook_ISShapeDet_radius, (IMP *)&orig_ISShapeDet_radius);

    Class compDesc = NSClassFromString(@"ISCompositingDescriptor");
    IOS18HookInstance(compDesc, NSSelectorFromString(@"useLegacyCompatibilityMode"), (IMP)hook_ISCompDesc_legacy, (IMP *)&orig_ISCompDesc_legacy);
    IOS18HookInstance(compDesc, NSSelectorFromString(@"setUseLegacyCompatibilityMode:"), (IMP)hook_ISCompDesc_setLegacy, (IMP *)&orig_ISCompDesc_setLegacy);

    Class recipeFact = NSClassFromString(@"ISRecipeFactory");
    IOS18HookInstance(recipeFact, NSSelectorFromString(@"preferRichRecipe"), (IMP)hook_ISRecipeFact_preferRich, (IMP *)&orig_ISRecipeFact_preferRich);

    Class iconLayer = NSClassFromString(@"ISIconLayer");
    IOS18HookInstance(iconLayer, NSSelectorFromString(@"hasLightEffects"), (IMP)hook_ISIconLayer_light, (IMP *)&orig_ISIconLayer_light);
    IOS18HookInstance(iconLayer, NSSelectorFromString(@"setHasLightEffects:"), (IMP)hook_ISIconLayer_setLight, (IMP *)&orig_ISIconLayer_setLight);

    Class lg = NSClassFromString(@"ISIconLayerGroup");
    IOS18HookInstance(lg, NSSelectorFromString(@"shadow"), (IMP)hook_ISLG_shadow, (IMP *)&orig_ISLG_shadow);
    IOS18HookInstance(lg, NSSelectorFromString(@"shadowForAppearance:"), (IMP)hook_ISLG_shadowA, (IMP *)&orig_ISLG_shadowA);
    IOS18HookInstance(lg, NSSelectorFromString(@"shadowStyle"), (IMP)hook_ISLG_shadowStyle, (IMP *)&orig_ISLG_shadowStyle);
    IOS18HookInstance(lg, NSSelectorFromString(@"shadowStyleForAppearance:"), (IMP)hook_ISLG_shadowStyleA, (IMP *)&orig_ISLG_shadowStyleA);
    IOS18HookInstance(lg, NSSelectorFromString(@"setShadow:"), (IMP)hook_ISLG_setShadow, (IMP *)&orig_ISLG_setShadow);
    IOS18HookInstance(lg, NSSelectorFromString(@"setShadow:forAppearance:"), (IMP)hook_ISLG_setShadowA, (IMP *)&orig_ISLG_setShadowA);
    IOS18HookInstance(lg, NSSelectorFromString(@"setShadowStyle:"), (IMP)hook_ISLG_setShadowStyle, (IMP *)&orig_ISLG_setShadowStyle);
    IOS18HookInstance(lg, NSSelectorFromString(@"setShadowStyle:forAppearance:"), (IMP)hook_ISLG_setShadowStyleA, (IMP *)&orig_ISLG_setShadowStyleA);
    IOS18HookInstance(lg, NSSelectorFromString(@"hasSpecular"), (IMP)hook_ISLG_hasSpec, (IMP *)&orig_ISLG_hasSpec);
    IOS18HookInstance(lg, NSSelectorFromString(@"setHasSpecular:"), (IMP)hook_ISLG_setHasSpec, (IMP *)&orig_ISLG_setHasSpec);
    IOS18HookInstance(lg, NSSelectorFromString(@"hasSpecularForAppearance:"), (IMP)hook_ISLG_hasSpecA, (IMP *)&orig_ISLG_hasSpecA);
    IOS18HookInstance(lg, NSSelectorFromString(@"setHasSpecular:forAppearance:"), (IMP)hook_ISLG_setHasSpecA, (IMP *)&orig_ISLG_setHasSpecA);
    IOS18HookInstance(lg, NSSelectorFromString(@"hasOverlappingChildSpecularsCombined"), (IMP)hook_ISLG_overlap, (IMP *)&orig_ISLG_overlap);
    IOS18HookInstance(lg, NSSelectorFromString(@"hasOverlappingChildSpecularsCombinedForAppearance:"), (IMP)hook_ISLG_overlapA, (IMP *)&orig_ISLG_overlapA);

    Class le = NSClassFromString(@"ISIconLayerElement");
    IOS18HookInstance(le, NSSelectorFromString(@"hasEffects"), (IMP)hook_ISLE_hasEff, (IMP *)&orig_ISLE_hasEff);
    IOS18HookInstance(le, NSSelectorFromString(@"setHasEffects:"), (IMP)hook_ISLE_setHasEff, (IMP *)&orig_ISLE_setHasEff);
    IOS18HookInstance(le, NSSelectorFromString(@"hasEffectsForAppearance:"), (IMP)hook_ISLE_hasEffA, (IMP *)&orig_ISLE_hasEffA);
    IOS18HookInstance(le, NSSelectorFromString(@"setHasEffects:forAppearance:"), (IMP)hook_ISLE_setHasEffA, (IMP *)&orig_ISLE_setHasEffA);

    Class darkSeg = NSClassFromString(@"ISFallbackIconDarkSegmented");
    IOS18HookInstance(darkSeg, NSSelectorFromString(@"drawsLightingEffects"), (IMP)hook_ISDarkSeg_light, (IMP *)&orig_ISDarkSeg_light);

    Class tintSeg = NSClassFromString(@"ISFallbackIconTintedSegmented");
    IOS18HookInstance(tintSeg, NSSelectorFromString(@"drawsLightingEffects"), (IMP)hook_ISTintSeg_light, (IMP *)&orig_ISTintSeg_light);

    // Client-side local ISGenerationRequest fallback (transparently inactive when iconservicesagent is hooked)
    if (!kIsIconServicesAgent) {
        Class concrete = NSClassFromString(@"ISConcreteIcon");
        IOS18HookInstance(concrete, NSSelectorFromString(@"_imageFromStoreForDescriptor:"), (IMP)hook_ISConcrete_imageFromStore, (IMP *)&orig_ISConcrete_imageFromStore);
        IOS18HookInstance(concrete, NSSelectorFromString(@"generateImageWithDescriptor:"), (IMP)hook_ISConcrete_generate, (IMP *)&orig_ISConcrete_generate);
        IOS18HookInstance(concrete, NSSelectorFromString(@"generateImageWithDescriptor:completion:"), (IMP)hook_ISConcrete_generateComp, (IMP *)&orig_ISConcrete_generateComp);
    }
}

static void IOS18InstallIconFoundationHooks(void) {
    Class ifDefaults = NSClassFromString(@"IFDefaults");
    Class ifSym = NSClassFromString(@"IFSymbol");
    if (!ifDefaults && !ifSym) return;
    if (atomic_exchange(&sInstalledIF, true)) return;

    IOS18HookInstance(ifDefaults, NSSelectorFromString(@"isSolariumEnabled"), (IMP)hook_IFDefaults_isSolarium, (IMP *)&orig_IFDefaults_isSolarium);
    IOS18HookInstance(ifDefaults, NSSelectorFromString(@"iconStackAppIconsAllowed"), (IMP)hook_IFDefaults_iconStackAllowed, (IMP *)&orig_IFDefaults_iconStackAllowed);
    IOS18HookInstance(ifSym, NSSelectorFromString(@"_useIconStack"), (IMP)hook_IFSymbol_useIconStack, (IMP *)&orig_IFSymbol_useIconStack);

    Class ifBag = NSClassFromString(@"IFImageBag");
    IOS18HookInstance(ifBag, NSSelectorFromString(@"imageForSize:scale:"), (IMP)hook_IFImageBag_image, (IMP *)&orig_IFImageBag_image);
}

static void IOS18InstallCoreUIHooks(void) {
    Class graphicOpts = NSClassFromString(@"CUIVectorGlyphGraphicVariantOptions");
    Class layerStack = NSClassFromString(@"CUINamedIconLayerStack");
    if (!graphicOpts && !layerStack) return;
    if (atomic_exchange(&sInstalledCUI, true)) return;

    IOS18HookInstance(graphicOpts, NSSelectorFromString(@"roundedRectCornerRadius"), (IMP)hook_CUIGraphic_cornerRadius, (IMP *)&orig_CUIGraphic_cornerRadius);
    IOS18HookInstance(layerStack, NSSelectorFromString(@"finalizedIconWithSize:scale:deviceClass:appearance:renderingMode:layoutDirection:isLegacyContent:"), (IMP)hook_CUINILS_finalized, (IMP *)&orig_CUINILS_finalized);
    IOS18HookInstance(layerStack, NSSelectorFromString(@"_IS_imageWithSize:scale:platform:appearance:appearanceVariant:tintColor:isLegacy:background:"), (IMP)hook_CUINILS_isImg, (IMP *)&orig_CUINILS_isImg);
}

static void IOS18InstallIconRenderingHooks(void) {
    Class icrGlobal = NSClassFromString(@"ICRGlobalConfiguration");
    Class icrFinal = NSClassFromString(@"ICRFinalizedIcon");
    if (!icrGlobal && !icrFinal) return;
    if (atomic_exchange(&sInstalledICR, true)) return;

    IOS18HookInstance(icrGlobal, NSSelectorFromString(@"effectsAreEnabled"), (IMP)hook_ICRGlobal_effects, (IMP *)&orig_ICRGlobal_effects);
    IOS18HookInstance(icrGlobal, NSSelectorFromString(@"setEffectsAreEnabled:"), (IMP)hook_ICRGlobal_setEffects, (IMP *)&orig_ICRGlobal_setEffects);
    IOS18HookInstance(icrFinal, NSSelectorFromString(@"renderedFullBleedIconWithConfiguration:excludeChicletSpecularHighlights:"), (IMP)hook_ICRFinal_render, (IMP *)&orig_ICRFinal_render);
}

static void IOS18InstallAllAvailableHooks(void) {
    IOS18InstallIconServicesHooks();
    IOS18InstallIconFoundationHooks();
    IOS18InstallCoreUIHooks();
    IOS18InstallIconRenderingHooks();
}

static atomic_bool sCtorReady = false;

static void IOS18DyldImageAdded(const struct mach_header *mh, intptr_t vmaddr_slide) {
    (void)vmaddr_slide;
    if (!atomic_load(&sCtorReady) || !kISClassicEnabled) return;
    if (atomic_load(&sInstalledIS) && atomic_load(&sInstalledIF) &&
        atomic_load(&sInstalledCUI) && atomic_load(&sInstalledICR)) {
        return;
    }
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname) return;
    const char *p = info.dli_fname;
    if (strstr(p, "IconServices") || strstr(p, "IconFoundation") ||
        strstr(p, "CoreUI") || strstr(p, "IconRendering")) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            IOS18InstallAllAvailableHooks();
        });
    }
}

static void IOS18ISReloadPrefs(void) {
    BOOL master = YES;
    uint32_t mask = IOS18LoadFeatureMask(&master);
    kISFeatureMask = mask;
    kISClassicEnabled = master && ((mask & IOS18FeatIconPipelineMask) != 0);
    kISDebugLog = (mask & IOS18FeatDebugLog) != 0;
}

// ----------------------------------------------------------------------------
// Constructor
// ----------------------------------------------------------------------------
__attribute__((constructor))
static void IOS18ClassicIconsInit(void) {
    @autoreleasepool {
        kISProcessName = [[[NSProcessInfo processInfo] processName] copy] ?: @"";
        kIsIconServicesAgent = [kISProcessName isEqualToString:@"iconservicesagent"];
        IOS18ISReloadPrefs();

        if (kIsIconServicesAgent) {
            IOS18ValidateOrPurgeIconsCache();

            int agentTok = -1;
            if (notify_register_check(kIOS18AgentActiveNotify, &agentTok) == NOTIFY_STATUS_OK) {
                notify_set_state(agentTok, kISClassicEnabled ? (uint64_t)getpid() : 0ULL);
                notify_post(kIOS18AgentActiveNotify);
            }

            static int sPurgeToken = 0;
            notify_register_dispatch(kIOS18PurgeNotify,
                                     &sPurgeToken,
                                     dispatch_get_main_queue(),
                                     ^(int token) {
                (void)token;
                IOS18InvalidateClassicIconsIndex();
                IOS18ISReloadPrefs();
                IOS18PurgeIconsCacheDirectory(IOS18CacheStampForCurrentState(), YES);
            });
        } else {
            static int sClientPurgeToken = 0;
            notify_register_dispatch(kIOS18PurgeNotify,
                                     &sClientPurgeToken,
                                     dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0),
                                     ^(int token) {
                (void)token;
                IOS18InvalidateClassicIconsIndex();
                IOS18ISReloadPrefs();
                [IOS18DecodedPNGCache() removeAllObjects];
                [IOS18LocalImageCache() removeAllObjects];
            });
            static int sClientPrefsToken = 0;
            notify_register_dispatch(kIOS18PrefsChangedNotify,
                                     &sClientPrefsToken,
                                     dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0),
                                     ^(int token) {
                (void)token;
                IOS18ISReloadPrefs();
            });
        }

        if (!kISClassicEnabled) {
            if (kIsIconServicesAgent && kISDebugLog) {
                IOS18ISLog(@"v0.10.59-beta.1 icon pipeline disabled via prefs/flag in iconservicesagent");
            }
            return;
        }

        IOS18InstallAllAvailableHooks();
        atomic_store(&sCtorReady, true);
        _dyld_register_func_for_add_image(IOS18DyldImageAdded);

        if (kISDebugLog &&
            (kIsIconServicesAgent ||
             [kISProcessName isEqualToString:@"SpringBoard"] ||
             [kISProcessName isEqualToString:@"Preferences"] ||
             [kISProcessName isEqualToString:@"Spotlight"] ||
             [kISProcessName isEqualToString:@"SharingViewService"])) {
            IOS18ISLog([NSString stringWithFormat:
                @"v0.10.59-beta.1 active (agent=%d, agentActive=%d, mask=0x%06x, IS=%d, IF=%d, CUI=%d, icons=%@)",
                (int)kIsIconServicesAgent,
                (int)IOS18IsIconServicesAgentActive(),
                kISFeatureMask,
                (int)atomic_load(&sInstalledIS),
                (int)atomic_load(&sInstalledIF),
                (int)atomic_load(&sInstalledCUI),
                IOS18ClassicIconsDir() ?: @"none"]);
        }
    }
}

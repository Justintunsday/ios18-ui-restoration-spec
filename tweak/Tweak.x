//
// Tweak.x — IOS18ClassicUI (v0.3.0 Clean-Room)
// Target: iOS 26.6.2 (arm64e, roothide + ElleKit) on local vphone research VM
// Scope :
//   1. In-App iOS 18 UI Restoration via BOTH CoreFoundation (CFBundleGetValueForInfoDictionaryKey /
//      CFBundleGetInfoDictionary) AND Foundation (NSBundle) for UIDesignRequiresCompatibility = YES
//      (WWDC25 Sessions 284/356, docs/04-restoration-spec.md §1.2)
//   2. L1 Material Rollback (UIGlassEffect -> classic iOS 18 UIBlurEffect)
//   3. Heartbeat log (/private/var/tmp/ios18spec-loaded.log) + Optional On-Device Runtime
//      Selector Probe (/private/var/tmp/ios18spec.probe) -> feeds tools/objc_header_diff.py
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <os/log.h>
#import <substrate.h>

static os_log_t kIOS18Log = nil;

static BOOL kIOS18RollbackEnabled = YES;
static BOOL kIsSystemShellProcess = NO;

// ============================================================================
// 1. CoreFoundation C-level Hooks for UIDesignRequiresCompatibility = YES
// UIKit reads UIDesignRequiresCompatibility very early via CFBundle APIs.
// ============================================================================
static CFTypeRef (*orig_CFBundleGetValueForInfoDictionaryKey)(CFBundleRef bundle, CFStringRef key);
static CFTypeRef hook_CFBundleGetValueForInfoDictionaryKey(CFBundleRef bundle, CFStringRef key) {
    if (kIOS18RollbackEnabled && !kIsSystemShellProcess &&
        bundle && key && bundle == CFBundleGetMainBundle() &&
        CFEqual(key, CFSTR("UIDesignRequiresCompatibility"))) {
        return kCFBooleanTrue;
    }
    return orig_CFBundleGetValueForInfoDictionaryKey(bundle, key);
}

static CFDictionaryRef (*orig_CFBundleGetInfoDictionary)(CFBundleRef bundle);
static CFDictionaryRef hook_CFBundleGetInfoDictionary(CFBundleRef bundle) {
    CFDictionaryRef orig = orig_CFBundleGetInfoDictionary(bundle);
    if (kIOS18RollbackEnabled && !kIsSystemShellProcess &&
        bundle && orig && bundle == CFBundleGetMainBundle()) {
        CFTypeRef val = CFDictionaryGetValue(orig, CFSTR("UIDesignRequiresCompatibility"));
        if (val != kCFBooleanTrue) {
            static CFDictionaryRef sPatchedDict = NULL;
            static dispatch_once_t onceToken;
            dispatch_once(&onceToken, ^{
                CFMutableDictionaryRef mut = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, orig);
                if (mut) {
                    CFDictionarySetValue(mut, CFSTR("UIDesignRequiresCompatibility"), kCFBooleanTrue);
                    sPatchedDict = mut;
                }
            });
            if (sPatchedDict) {
                return sPatchedDict;
            }
        }
    }
    return orig;
}

// ============================================================================
// 2. Foundation NSBundle Hooks (belt-and-suspenders alongside CFBundle)
// ============================================================================
%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (kIOS18RollbackEnabled && !kIsSystemShellProcess &&
        self == [NSBundle mainBundle] &&
        [key isEqualToString:@"UIDesignRequiresCompatibility"]) {
        return @YES;
    }
    return %orig(key);
}

- (NSDictionary<NSString *, id> *)infoDictionary {
    NSDictionary<NSString *, id> *orig = %orig;
    if (kIOS18RollbackEnabled && !kIsSystemShellProcess &&
        self == [NSBundle mainBundle] && orig) {
        if (![orig[@"UIDesignRequiresCompatibility"] boolValue]) {
            NSMutableDictionary *mut = [orig mutableCopy];
            mut[@"UIDesignRequiresCompatibility"] = @YES;
            return [mut copy];
        }
    }
    return orig;
}

%end

// ============================================================================
// 3. L1 Material Rollback Hook: UIVisualEffectView (Public UIKit API)
// ============================================================================
static BOOL IOS18IsLiquidGlassEffect(UIVisualEffect *effect) {
    if (!effect) return NO;
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (glassCls && [effect isKindOfClass:glassCls]) return YES;
    Class glassContainerCls = NSClassFromString(@"UIGlassContainerEffect");
    if (glassContainerCls && [effect isKindOfClass:glassContainerCls]) return YES;
    NSString *clsName = NSStringFromClass([effect class]);
    return [clsName containsString:@"GlassEffect"];
}

static UIVisualEffect *IOS18ClassicBlurForGlass(UIVisualEffect *originalEffect) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) {
        return nil;
    }
    UIBlurEffectStyle style = UIAccessibilityDarkerSystemColorsEnabled()
        ? UIBlurEffectStyleSystemThickMaterial
        : UIBlurEffectStyleSystemMaterial;
    (void)originalEffect;
    return [UIBlurEffect effectWithStyle:style];
}

%hook UIVisualEffectView

- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && IOS18IsLiquidGlassEffect(effect)) {
        return %orig(IOS18ClassicBlurForGlass(effect));
    }
    return %orig(effect);
}

- (void)setEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && IOS18IsLiquidGlassEffect(effect)) {
        %orig(IOS18ClassicBlurForGlass(effect));
        return;
    }
    %orig(effect);
}

%end

// ============================================================================
// 4. Heartbeat & Optional On-Device Runtime Selector Probe (/private/var/tmp)
// ============================================================================
static void IOS18AppendHeartbeat(NSString *procName) {
    if (kIOS18Log) {
        os_log_info(kIOS18Log, "v0.4.0 loaded in %{public}@ (pid=%d, shell=%d)",
                    procName, getpid(), (int)kIsSystemShellProcess);
    }
    NSString *tmpFile = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ios18spec-loaded.txt"];
    NSString *line = [NSString stringWithFormat:@"v0.4.0 loaded in %@ (pid=%d, shell=%d)\n",
                      procName, getpid(), (int)kIsSystemShellProcess];
    [line writeToFile:tmpFile atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static void IOS18MaybeWriteRuntimeSymbolList(NSString *procName) {
    if (![procName isEqualToString:@"SpringBoard"] &&
        ![procName isEqualToString:@"PosterBoard"]) {
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray<NSString *> *targetPrefixes = @[
            @"SBIcon", @"SBDock", @"SBFolder", @"SBH", @"SPUI",
            @"CSProminent", @"CSQuickActions", @"CSCoverSheet",
            @"PBFPoster", @"PRPoster", @"PREditor", @"PBUI", @"MTMaterial"
        ];

        NSMutableString *out = [NSMutableString stringWithCapacity:262144];
        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        if (!classes) return;

        for (unsigned int i = 0; i < classCount; i++) {
            const char *cname = class_getName(classes[i]);
            if (!cname) continue;
            NSString *clsName = [NSString stringWithUTF8String:cname];
            BOOL matched = NO;
            for (NSString *prefix in targetPrefixes) {
                if ([clsName hasPrefix:prefix]) {
                    matched = YES;
                    break;
                }
            }
            if (!matched) continue;

            unsigned int mCount = 0;
            Method *methods = class_copyMethodList(classes[i], &mCount);
            for (unsigned int j = 0; j < mCount; j++) {
                SEL sel = method_getName(methods[j]);
                if (sel) {
                    [out appendFormat:@"-[%@ %s]\n", clsName, sel_getName(sel)];
                }
            }
            if (methods) free(methods);

            unsigned int cmCount = 0;
            Method *cmethods = class_copyMethodList(object_getClass((id)classes[i]), &cmCount);
            for (unsigned int j = 0; j < cmCount; j++) {
                SEL sel = method_getName(cmethods[j]);
                if (sel) {
                    [out appendFormat:@"+[%@ %s]\n", clsName, sel_getName(sel)];
                }
            }
            if (cmethods) free(cmethods);
        }
        free(classes);

        NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"ios18spec-%@-symbols.sym", procName]];
        [out writeToFile:outPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        if (kIOS18Log) {
            os_log_info(kIOS18Log, "Wrote %{public}@ (%lu bytes)", outPath, (unsigned long)out.length);
        }
    });
}

%ctor {
    @autoreleasepool {
        kIOS18Log = os_log_create("com.ios18spec.classicui", "runtime");
        if ([[NSFileManager defaultManager] fileExistsAtPath:@"/private/var/tmp/ios18spec.disable"]) {
            kIOS18RollbackEnabled = NO;
            return;
        }
        NSString *procName = [[NSProcessInfo processInfo] processName] ?: @"";
        kIsSystemShellProcess = [procName isEqualToString:@"SpringBoard"] ||
                                [procName isEqualToString:@"PosterBoard"];

        if (!kIsSystemShellProcess) {
            MSHookFunction((void *)CFBundleGetValueForInfoDictionaryKey,
                           (void *)hook_CFBundleGetValueForInfoDictionaryKey,
                           (void **)&orig_CFBundleGetValueForInfoDictionaryKey);
            MSHookFunction((void *)CFBundleGetInfoDictionary,
                           (void *)hook_CFBundleGetInfoDictionary,
                           (void **)&orig_CFBundleGetInfoDictionary);
        }

        IOS18AppendHeartbeat(procName);
        IOS18MaybeWriteRuntimeSymbolList(procName);
    }
}

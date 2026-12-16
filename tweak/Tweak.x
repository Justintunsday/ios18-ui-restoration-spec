//
// Tweak.x — IOS18ClassicUI (v0.1.0 Clean-Room MVP)
// Target: iOS 26.6.2 (arm64e, rootless /var/jb + ElleKit) on local vphone research VM
// Scope : L1 Material Rollback (UIGlassEffect -> classic iOS 18 UIBlurEffect)
//         + Optional local Objective-C runtime selector logger for tools/objc_header_diff.py
//
// Design Alignment: docs/04-restoration-spec.md (§1.1 L1, §2.1, §4.1 Accessibility Precedence)
// Compliance      : Uses only public UIKit / ObjC runtime APIs + defensive dynamic checks.
//                   Zero hardcoded private offsets or proprietary firmware dumps.
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static BOOL kIOS18RollbackEnabled = YES;

// Helper: Detect iOS 26 UIGlassEffect / UIGlassContainerEffect dynamically without hard-linking
// so the tweak compiles cleanly against older SDKs too.
static BOOL IOS18IsLiquidGlassEffect(UIVisualEffect *effect) {
    if (!effect) return NO;
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (glassCls && [effect isKindOfClass:glassCls]) {
        return YES;
    }
    Class glassContainerCls = NSClassFromString(@"UIGlassContainerEffect");
    if (glassContainerCls && [effect isKindOfClass:glassContainerCls]) {
        return YES;
    }
    NSString *clsName = NSStringFromClass([effect class]);
    if ([clsName containsString:@"GlassEffect"]) {
        return YES;
    }
    return NO;
}

// Helper: Resolve classic iOS 18 UIBlurEffect respecting §4.1 Accessibility Precedence Matrix.
// P0: Reduce Transparency -> return nil / let UIKit fall back to high-opacity solid surfaces.
// P1: Dark/Light adaptive classic system material blur (Gaussian blur + saturation, no refraction).
static UIVisualEffect *IOS18ClassicBlurForGlass(UIVisualEffect *originalEffect) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) {
        // P0: Accessibility always wins over blur aesthetics.
        return nil;
    }

    UIBlurEffectStyle style = UIBlurEffectStyleSystemMaterial;
    if (UIAccessibilityDarkerSystemColorsEnabled()) {
        // P0: Increase Contrast -> denser classic material.
        style = UIBlurEffectStyleSystemThickMaterial;
    }

    (void)originalEffect;
    return [UIBlurEffect effectWithStyle:style];
}

// ============================================================================
// L1 Material Rollback Hook: UIVisualEffectView (Public UIKit API)
// Intercepts Liquid Glass effect assignment in SpringBoard & PosterBoard
// and replaces it with classic iOS 18 Gaussian blur material.
// ============================================================================
%hook UIVisualEffectView

- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && IOS18IsLiquidGlassEffect(effect)) {
        UIVisualEffect *classic = IOS18ClassicBlurForGlass(effect);
        return %orig(classic);
    }
    return %orig(effect);
}

- (void)setEffect:(UIVisualEffect *)effect {
    if (kIOS18RollbackEnabled && IOS18IsLiquidGlassEffect(effect)) {
        UIVisualEffect *classic = IOS18ClassicBlurForGlass(effect);
        %orig(classic);
        return;
    }
    %orig(effect);
}

%end

// ============================================================================
// Optional On-Device Runtime Selector Probe (Disabled by Default)
// Trigger: `touch /var/mobile/Library/Preferences/com.ios18spec.probe` + respring
// Output : `/tmp/ios18spec-<ProcessName>-symbols.sym` (standard `-[Class sel:]`
//          format consumable directly by `tools/objc_header_diff.py` in local_work/).
// ============================================================================
static void IOS18MaybeWriteRuntimeSymbolList(void) {
    NSString *flagPath = @"/var/mobile/Library/Preferences/com.ios18spec.probe";
    if (![[NSFileManager defaultManager] fileExistsAtPath:flagPath]) {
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

        NSString *procName = [[NSProcessInfo processInfo] processName];
        NSString *outPath = [NSString stringWithFormat:@"/tmp/ios18spec-%@-symbols.sym", procName];
        [out writeToFile:outPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        NSLog(@"[IOS18ClassicUI] Wrote runtime selector probe to %@", outPath);
    });
}

%ctor {
    @autoreleasepool {
        NSString *disableFlag = @"/var/mobile/Library/Preferences/com.ios18spec.disable";
        if ([[NSFileManager defaultManager] fileExistsAtPath:disableFlag]) {
            kIOS18RollbackEnabled = NO;
            NSLog(@"[IOS18ClassicUI] Disabled via kill-switch file.");
            return;
        }
        NSLog(@"[IOS18ClassicUI] Loaded in %@ (v0.1.0 L1 UIGlassEffect -> UIBlurEffect rollback active).",
              [[NSProcessInfo processInfo] processName]);
        IOS18MaybeWriteRuntimeSymbolList();
    }
}

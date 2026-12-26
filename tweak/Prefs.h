#pragma once

// Prefs.h — Shared zero-overhead bitmask preferences for antiglass
// Pure Foundation + POSIX (zero UIKit / zero libsubstrate — safe in iconservicesagent,
// IOS18ClassicUI, and AntiglassPrefs.bundle).

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <unistd.h>
#import <stdint.h>

#define kIOS18PrefsDomain        @"com.ios18spec.classicui"
#define kIOS18PrefsCanonicalPath @"/var/mobile/Library/Preferences/com.ios18spec.classicui.plist"
#define kIOS18PrefsMirrorPath    @"/private/var/tmp/ios18spec-prefs.plist"

#define kIOS18PrefsChangedNotify "com.ios18spec.classicui.prefsChanged"
#define kIOS18RespringNotify     "com.ios18spec.classicui.respring"

typedef NS_OPTIONS(uint32_t, IOS18FeatureMask) {
    IOS18FeatNone               = 0,
    IOS18FeatGlobalCompat       = (1u << 0),  // UIDesignRequiresCompatibility + Solarium flags
    IOS18FeatVisualEffects      = (1u << 1),  // UIVisualEffectView UIGlassEffect -> UIBlurEffect
    IOS18FeatClassicSystemIcons = (1u << 2),  // 40 classic Light/Dark system app icons
    IOS18FeatThirdPartyDeGlass  = (1u << 3),  // .iconstack flat CSI + static bevel strip + legacy de-glass
    IOS18FeatClassicIconGeom    = (1u << 4),  // 0.225 continuous corners + Settings colored menu icons / SF Symbols
    IOS18FeatHomeDock           = (1u << 5),  // Dock frosted capsule, 60pt 22F76 grid & edge page
    IOS18FeatHomeFolders        = (1u << 6),  // Classic folder background & crossfade transitions
    IOS18FeatHomeSearchLibrary  = (1u << 7),  // Search pill, App Library pods/search, Edit buttons & menus
    IOS18FeatHomeWidgetsClock   = (1u << 8),  // Widgets glass removal & classic live Clock dial
    IOS18FeatClassicAppZoom     = (1u << 9),  // Classic app launch/close zoom (disable Genie)
    IOS18FeatLockClockActions   = (1u << 10), // Lock Screen clock metrics, 50pt quick actions & cover glass off
    IOS18FeatLockPasscode       = (1u << 11), // Passcode frosted blur background & classic keypad
    IOS18FeatNotifPlayer        = (1u << 12), // Notification platters & Lock Screen media player
    IOS18FeatControlCenter      = (1u << 13), // Control Center materials, sliders & media session
    IOS18FeatPosterEditor       = (1u << 14), // PosterBoard editor glass picker & layout restoration
    IOS18FeatAppPhone           = (1u << 15), // Phone 5-tab layout & 75pt keypad
    IOS18FeatAppCalculator      = (1u << 16), // Calculator flat matte buttons (Basic & Scientific)
    IOS18FeatAppSafari          = (1u << 17), // Safari status bar, bottom chrome & System Blue icons
    IOS18FeatAppMusic           = (1u << 18), // Apple Music docked mini-player, buttons & avatar
    IOS18FeatLegacyBlur         = (1u << 19), // Fixed-light recipe-19 blur (default OFF)
    IOS18FeatDebugLog           = (1u << 20), // Opt-in diagnostic disk logging (default OFF)
};

enum : uint32_t {
    IOS18FeatIconPipelineMask =
        IOS18FeatClassicSystemIcons | IOS18FeatThirdPartyDeGlass | IOS18FeatClassicIconGeom,

    IOS18FeatDefaultMask =
        IOS18FeatGlobalCompat |
        IOS18FeatVisualEffects |
        IOS18FeatClassicSystemIcons |
        IOS18FeatThirdPartyDeGlass |
        IOS18FeatClassicIconGeom |
        IOS18FeatHomeDock |
        IOS18FeatHomeFolders |
        IOS18FeatHomeSearchLibrary |
        IOS18FeatHomeWidgetsClock |
        IOS18FeatClassicAppZoom |
        IOS18FeatLockClockActions |
        IOS18FeatLockPasscode |
        IOS18FeatNotifPlayer |
        IOS18FeatControlCenter |
        IOS18FeatPosterEditor |
        IOS18FeatAppPhone |
        IOS18FeatAppCalculator |
        IOS18FeatAppSafari |
        IOS18FeatAppMusic,
};

static inline BOOL IOS18PrefsFlagFileExists(const char *key) {
    if (!key || !*key) return NO;
    char path[128];
    int n = snprintf(path, sizeof(path), "/private/var/tmp/ios18spec.%s", key);
    if (n <= 0 || (size_t)n >= sizeof(path)) return NO;
    return access(path, F_OK) == 0;
}

static inline BOOL IOS18PrefsBool(NSDictionary *dict, NSString *key, BOOL defaultVal) {
    if (!dict) return defaultVal;
    id v = dict[key];
    if (!v || v == [NSNull null]) return defaultVal;
    if ([v respondsToSelector:@selector(boolValue)]) return [v boolValue];
    return defaultVal;
}

// Mirror persistent preferences into world-readable /private/var/tmp/ios18spec-prefs.plist
// so Seatbelt-sandboxed iconservicesagent (UID 276) and sandboxed apps read the exact same settings.
static inline void IOS18SyncPrefsMirror(NSDictionary *explicitDict) {
    @autoreleasepool {
        NSDictionary *dict = explicitDict;
        if (!dict) {
            struct stat stC, stM;
            if (stat(kIOS18PrefsCanonicalPath.fileSystemRepresentation, &stC) != 0) return;
            if (stat(kIOS18PrefsMirrorPath.fileSystemRepresentation, &stM) == 0 &&
                stM.st_size == stC.st_size && stM.st_mtime >= stC.st_mtime) {
                return;
            }
            dict = [NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsCanonicalPath];
        }
        if (!dict) return;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                                  format:NSPropertyListBinaryFormat_v1_0
                                                                 options:0
                                                                   error:nil];
        if (data.length && [data writeToFile:kIOS18PrefsMirrorPath atomically:YES]) {
            chmod(kIOS18PrefsMirrorPath.fileSystemRepresentation, 0644);
        }
    }
}

// Load preferences once into a single uint32_t bitmask.
// Returns 0 when disabled via /private/var/tmp/ios18spec.disable or master switch enabled=NO.
static inline uint32_t IOS18LoadFeatureMask(BOOL *outMasterEnabled) {
    if (IOS18PrefsFlagFileExists("disable")) {
        if (outMasterEnabled) *outMasterEnabled = NO;
        return IOS18FeatNone;
    }

    NSDictionary *dict = nil;
    if (access(kIOS18PrefsCanonicalPath.fileSystemRepresentation, R_OK) == 0) {
        dict = [NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsCanonicalPath];
    }
    if (!dict && access(kIOS18PrefsMirrorPath.fileSystemRepresentation, R_OK) == 0) {
        dict = [NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsMirrorPath];
    }

    BOOL master = IOS18PrefsBool(dict, @"enabled", YES);
    if (outMasterEnabled) *outMasterEnabled = master;
    if (!master) return IOS18FeatNone;

    uint32_t m = IOS18FeatNone;
    if (IOS18PrefsBool(dict, @"globalCompat", YES))              m |= IOS18FeatGlobalCompat;
    if (IOS18PrefsBool(dict, @"visualEffects", YES))             m |= IOS18FeatVisualEffects;
    if (IOS18PrefsBool(dict, @"classicSystemIcons", YES))        m |= IOS18FeatClassicSystemIcons;
    if (IOS18PrefsBool(dict, @"thirdPartyDeGlass", YES))         m |= IOS18FeatThirdPartyDeGlass;
    if (IOS18PrefsBool(dict, @"classicIconGeometry", YES))       m |= IOS18FeatClassicIconGeom;
    if (IOS18PrefsBool(dict, @"homeDock", YES))                  m |= IOS18FeatHomeDock;
    if (IOS18PrefsBool(dict, @"homeFolders", YES))               m |= IOS18FeatHomeFolders;
    if (IOS18PrefsBool(dict, @"homeSearchAndLibrary", YES))      m |= IOS18FeatHomeSearchLibrary;
    if (IOS18PrefsBool(dict, @"homeWidgetsAndClock", YES))       m |= IOS18FeatHomeWidgetsClock;
    if (IOS18PrefsBool(dict, @"classicAppZoom", YES))            m |= IOS18FeatClassicAppZoom;
    if (IOS18PrefsBool(dict, @"lockScreenClockAndActions", YES)) m |= IOS18FeatLockClockActions;
    if (IOS18PrefsBool(dict, @"lockScreenPasscode", YES))        m |= IOS18FeatLockPasscode;
    if (IOS18PrefsBool(dict, @"notificationsAndPlayer", YES))    m |= IOS18FeatNotifPlayer;
    if (IOS18PrefsBool(dict, @"controlCenter", YES))             m |= IOS18FeatControlCenter;
    if (IOS18PrefsBool(dict, @"posterEditor", YES))              m |= IOS18FeatPosterEditor;
    if (IOS18PrefsBool(dict, @"appPhone", YES))                  m |= IOS18FeatAppPhone;
    if (IOS18PrefsBool(dict, @"appCalculator", YES))             m |= IOS18FeatAppCalculator;
    if (IOS18PrefsBool(dict, @"appSafari", YES))                 m |= IOS18FeatAppSafari;
    if (IOS18PrefsBool(dict, @"appMusic", YES))                  m |= IOS18FeatAppMusic;
    if (IOS18PrefsBool(dict, @"legacyBlur", NO) || IOS18PrefsFlagFileExists("legacyblur")) {
        m |= IOS18FeatLegacyBlur;
    }
    if (IOS18PrefsBool(dict, @"debugLog", NO) ||
        IOS18PrefsFlagFileExists("debug") ||
        IOS18PrefsFlagFileExists("debugis")) {
        m |= IOS18FeatDebugLog;
    }
    return m;
}

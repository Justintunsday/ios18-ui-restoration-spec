//
// AntiglassRootListController.m — Native Settings.app preference panel for antiglass
// Reads/writes canonical /var/mobile/Library/Preferences/com.ios18spec.classicui.plist
// and mirrors to world-readable /private/var/tmp/ios18spec-prefs.plist (0644) so
// Seatbelt-sandboxed iconservicesagent and all apps see changes with zero overhead.
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <notify.h>
#import <sys/stat.h>
#import "../Prefs.h"

@interface PSSpecifier : NSObject
- (id)propertyForKey:(NSString *)key;
@end

@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
@end

@interface AntiglassRootListController : PSListController
@end

@implementation AntiglassRootListController {
    NSMutableDictionary<NSString *, id> *_prefs;
    BOOL _iconPrefsDirty;
}

- (NSMutableDictionary<NSString *, id> *)_loadPrefsDict {
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsCanonicalPath];
    if (!disk) {
        disk = [NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsMirrorPath];
    }
    return disk ? [disk mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)_persistPrefsDict:(NSDictionary *)dict {
    if (!dict) return;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (data.length) {
        [data writeToFile:kIOS18PrefsCanonicalPath atomically:YES];
        chmod(kIOS18PrefsCanonicalPath.fileSystemRepresentation, 0644);
    }
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)dict,
                             NULL,
                             (__bridge CFStringRef)kIOS18PrefsDomain,
                             kCFPreferencesCurrentUser,
                             kCFPreferencesAnyHost);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kIOS18PrefsDomain);
    IOS18SyncPrefsMirror(dict);
    notify_post(kIOS18PrefsChangedNotify);
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        _prefs = [self _loadPrefsDict];
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"注销"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(confirmRespring)];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    if (!_prefs) _prefs = [self _loadPrefsDict];
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length && _prefs[key] != nil) {
        return _prefs[key];
    }
    return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    if (!_prefs) _prefs = [self _loadPrefsDict];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return;

    if (value) {
        _prefs[key] = value;
    } else {
        [_prefs removeObjectForKey:key];
    }

    if ([key isEqualToString:@"enabled"] ||
        [key isEqualToString:@"classicSystemIcons"] ||
        [key isEqualToString:@"thirdPartyDeGlass"] ||
        [key isEqualToString:@"classicIconGeometry"]) {
        _iconPrefsDirty = YES;
    }

    [self _persistPrefsDict:_prefs];
}

- (void)_performRespringWithIconPurge:(BOOL)purgeIcons {
    [self _persistPrefsDict:_prefs ?: [self _loadPrefsDict]];
    if (purgeIcons || _iconPrefsDirty) {
        _iconPrefsDirty = NO;
        notify_post("com.ios18spec.classicui.purgeIcons");
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        notify_post(kIOS18RespringNotify);
    });
}

- (void)confirmRespring {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"注销主屏幕（Respring）"
                                                                message:@"将应用当前 antiglass 设置并重启主屏幕。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"立即注销"
                                           style:UIAlertActionStyleDestructive
                                         handler:^(__unused UIAlertAction *action) {
        [weakSelf _performRespringWithIconPurge:NO];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyAndRespring {
    [self _performRespringWithIconPurge:YES];
}

- (void)purgeIconCaches {
    [self _persistPrefsDict:_prefs ?: [self _loadPrefsDict]];
    _iconPrefsDirty = NO;
    notify_post("com.ios18spec.classicui.purgeIcons");
    notify_post("com.ios18spec.classicui.refreshSpringBoard");
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已发送图标缓存刷新"
                                                                message:@"已通知 iconservicesagent 与主屏幕重建图标缓存。如部分界面仍显示旧缓存，可点击「应用更改并注销主屏幕」。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)resetAllDefaults {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"恢复全部默认设置？"
                                                                message:@"所有还原开关将恢复为默认开启，高级/诊断开关恢复为关闭。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"恢复默认"
                                           style:UIAlertActionStyleDestructive
                                         handler:^(__unused UIAlertAction *action) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        s->_prefs = [NSMutableDictionary dictionary];
        s->_iconPrefsDirty = YES;
        [[NSUserDefaults standardUserDefaults] removePersistentDomainForName:kIOS18PrefsDomain];
        CFPreferencesAppSynchronize((__bridge CFStringRef)kIOS18PrefsDomain);
        unlink(kIOS18PrefsCanonicalPath.fileSystemRepresentation);
        unlink(kIOS18PrefsMirrorPath.fileSystemRepresentation);
        notify_post(kIOS18PrefsChangedNotify);
        [s reloadSpecifiers];
        UIAlertController *done = [UIAlertController alertControllerWithTitle:@"已恢复默认设置"
                                                                      message:@"是否立即注销主屏幕使所有默认项生效？"
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
        [done addAction:[UIAlertAction actionWithTitle:@"立即注销"
                                                 style:UIAlertActionStyleDefault
                                               handler:^(__unused UIAlertAction *a2) {
            [s _performRespringWithIconPurge:YES];
        }]];
        [s presentViewController:done animated:YES completion:nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

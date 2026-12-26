#import <UIKit/UIKit.h>
#import <notify.h>
#include "AGSchema.inc"
#import "Prefs.h"

// Independent of Settings' private list classes and PreferenceLoader.
@interface AGSettingsPanel : UITableViewController
@property(nonatomic,copy) NSArray *groups;
@property(nonatomic,strong) NSMutableDictionary *values;
@end

@implementation AGSettingsPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AntiGlass";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closePanel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"应用" style:UIBarButtonItemStylePlain target:self action:@selector(applyChanges)];
    self.values = [NSMutableDictionary dictionaryWithContentsOfFile:kIOS18PrefsCanonicalPath] ?:
                  [NSMutableDictionary dictionaryWithContentsOfFile:kIOS18PrefsMirrorPath] ?: [NSMutableDictionary dictionary];
    NSData *data = [NSData dataWithBytesNoCopy:AGSchema length:AGSchema_len freeWhenDone:NO];
    NSDictionary *schema = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    NSArray *items = schema[@"items"];
    NSMutableArray *groups = [NSMutableArray array];
    for (NSDictionary *item in items) {
        if ([item[@"cell"] isEqual:@"PSGroupCell"]) [groups addObject:[NSMutableArray array]];
        [groups.lastObject addObject:item];
    }
    self.groups = groups;
    if (!groups.count) self.title = @"无法读取 AntiGlass 配置";
}
- (void)closePanel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.groups.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [self.groups[s] count]-1; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return self.groups[s][0][@"label"]; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    return s == 0 ? @"开关自动保存。点「应用」重启主屏幕，并重新打开相关 App。关闭总开关后仍可通过 AG 进入。" : self.groups[s][0][@"footerText"];
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *item = self.groups[ip.section][ip.row+1];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *label = cell.defaultContentConfiguration;
    label.text = item[@"label"];
    label.textProperties.numberOfLines = 0;
    NSString *key = item[@"key"];
    if (key) {
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityIdentifier = key;
        toggle.accessibilityLabel = label.text;
        toggle.on = [self.values[key] ?: item[@"default"] boolValue];
        [toggle addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else label.textProperties.color = UIColor.systemBlueColor;
    cell.contentConfiguration = label;
    return cell;
}
- (BOOL)saveValues:(NSMutableDictionary *)next {
    IOS18SyncPrefsMirror(next);
    BOOL mirrored = [[NSDictionary dictionaryWithContentsOfFile:kIOS18PrefsMirrorPath] isEqual:next];
    BOOL saved = [next writeToFile:kIOS18PrefsCanonicalPath atomically:YES];
    if (!saved && (!mirrored || [[NSFileManager defaultManager] fileExistsAtPath:kIOS18PrefsCanonicalPath])) {
        IOS18SyncPrefsMirror(self.values);
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"无法保存设置" message:@"请检查偏好设置文件权限。" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return NO;
    }
    self.values = next;
    notify_post(kIOS18PrefsChangedNotify);
    return YES;
}
- (void)change:(UISwitch *)sender {
    NSMutableDictionary *next = self.values.mutableCopy;
    next[sender.accessibilityIdentifier] = @(sender.on);
    if (![self saveValues:next]) sender.on = !sender.on;
}
- (void)applyChanges { [self confirmReset:NO]; }
- (void)confirmReset:(BOOL)reset {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:reset ? @"恢复全部默认设置？" : @"应用更改并重启主屏幕？" message:reset ? @"当前开关选择将被覆盖。" : @"请先保存正在编辑的内容。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:reset ? @"恢复" : @"应用" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action){
        if (reset) {
            NSMutableDictionary *next = self.values.mutableCopy;
            for (NSArray *group in self.groups)
                for (NSDictionary *item in group)
                    if (item[@"key"]) [next removeObjectForKey:item[@"key"]];
            if ([self saveValues:next]) [self.tableView reloadData];
        } else {
            notify_post("com.ios18spec.classicui.purgeIcons");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC/2), dispatch_get_main_queue(), ^{ notify_post(kIOS18RespringNotify); });
        }
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSString *action = self.groups[ip.section][ip.row+1][@"action"];
    if ([action isEqual:@"applyAndRespring"]) [self applyChanges];
    if ([action isEqual:@"resetAllDefaults"]) [self confirmReset:YES];
    if ([action isEqual:@"purgeIconCaches"]) {
        notify_post("com.ios18spec.classicui.purgeIcons");
        notify_post("com.ios18spec.classicui.refreshSpringBoard");
    }
}
+ (void)attach:(UIWindow *)window {
    if (!window.rootViewController || window.windowLevel != UIWindowLevelNormal || [window viewWithTag:18052606]) return;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = 18052606;
    button.accessibilityLabel = @"AntiGlass";
    UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
    config.title = @"AG";
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    button.configuration = config;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveButton:)]];
    [window addSubview:button];
    [NSLayoutConstraint activateConstraints:@[
        [button.trailingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.trailingAnchor constant:-14],
        [button.bottomAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.bottomAnchor constant:-8],
        [button.heightAnchor constraintEqualToConstant:44]
    ]];
    [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
}
+ (void)moveButton:(UIPanGestureRecognizer *)pan {
    UIView *button = pan.view;
    UIWindow *window = button.window;
    CGRect bounds = UIEdgeInsetsInsetRect(window.bounds, window.safeAreaInsets);
    CGFloat half = CGRectGetHeight(button.bounds)/2 + 6;
    CGFloat y = [pan locationInView:window].y;
    button.transform = CGAffineTransformMakeTranslation(0, MIN(CGRectGetMaxY(bounds)-half, MAX(CGRectGetMinY(bounds)+half, y))-button.center.y);
}
+ (void)open:(UIButton *)button {
    UIViewController *root = button.window.rootViewController;
    if (root.presentedViewController) return;
    AGSettingsPanel *panel = [[self alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:panel];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [root presentViewController:nav animated:YES completion:nil];
}
@end

void AGInstallSettingsButton(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class]) [AGSettingsPanel attach:((UIWindowScene *)scene).keyWindow];
        }
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ [AGSettingsPanel attach:note.object]; });
    }];
}

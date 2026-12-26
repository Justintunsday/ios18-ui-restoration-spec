#import <UIKit/UIKit.h>
#import <notify.h>
#include "AGSchema.inc"
#import "Prefs.h"

#import <substrate.h>
#import <objc/runtime.h>
#import <dlfcn.h>
@interface AGSettingsPanel : UITableViewController
@property(nonatomic) BOOL compact;
@property(nonatomic,copy) NSArray *groups;
@property(nonatomic,strong) NSMutableDictionary *values;
@end

@implementation AGSettingsPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AntiGlass";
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
    if (self.compact) {
        self.tableView.scrollEnabled = NO;
        self.tableView.backgroundColor = UIColor.clearColor;
        self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        self.tableView.rowHeight = 48;
        self.tableView.estimatedRowHeight = 0;
        self.groups = @[@[@{@"label":@"AntiGlass"},
            @{@"label":@"启用 iOS 18 经典外观", @"key":@"enabled", @"default":@YES},
            @{@"label":@"自定义还原选项", @"action":@"details"},
            @{@"label":@"应用更改并注销主屏幕", @"action":@"applyAndRespring"}]];
        return;
    }
    self.groups = groups;
    if (!groups.count) self.title = @"无法读取 AntiGlass 配置";
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.groups.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return [self.groups[s] count]-1; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return self.groups[s][0][@"label"]; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (self.compact) return nil;
    return s == 0 ? @"开关自动保存。点「应用」重启主屏幕，并重新打开相关 App。关闭总开关后仍可从 Liquid Glass 进入。" : self.groups[s][0][@"footerText"];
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
    } else if ([item[@"action"] isEqual:@"details"]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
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
    if ([action isEqual:@"details"]) {
        AGSettingsPanel *detail = [[AGSettingsPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.parentViewController.navigationController pushViewController:detail animated:YES];
        return;
    }
    if ([action isEqual:@"applyAndRespring"]) [self applyChanges];
    if ([action isEqual:@"resetAllDefaults"]) [self confirmReset:YES];
    if ([action isEqual:@"purgeIconCaches"]) {
        notify_post("com.ios18spec.classicui.purgeIcons");
        notify_post("com.ios18spec.classicui.refreshSpringBoard");
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.compact) {
        self.values = [NSMutableDictionary dictionaryWithContentsOfFile:kIOS18PrefsCanonicalPath] ?:
                      [NSMutableDictionary dictionaryWithContentsOfFile:kIOS18PrefsMirrorPath] ?: [NSMutableDictionary dictionary];
        [self.tableView reloadData];
    }
}
@end

static UITableView *AGFindTable(UIView *view) {
    if ([view isKindOfClass:UITableView.class]) return (UITableView *)view;
    for (UIView *child in view.subviews) {
        UITableView *result = AGFindTable(child);
        if (result) return result;
    }
    return nil;
}

static char AGPanelKey;
static void (*AGOriginalLayout)(UIViewController *, SEL);
static void AGGlassLayout(UIViewController *owner, SEL cmd) {
    AGOriginalLayout(owner, cmd);
    if (!owner.isViewLoaded || objc_getAssociatedObject(owner, &AGPanelKey)) return;
    UITableView *table = AGFindTable(owner.view);
    if (!table || CGRectGetWidth(table.bounds) < 1) return;
    AGSettingsPanel *panel = [[AGSettingsPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
    panel.compact = YES;
    objc_setAssociatedObject(owner, &AGPanelKey, panel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [owner addChildViewController:panel];
    UIView *previous = table.tableFooterView;
    CGFloat offset = CGRectGetHeight(previous.frame);
    CGFloat width = CGRectGetWidth(table.bounds);
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, offset+220)];
    if (previous) [footer addSubview:previous];
    panel.view.frame = CGRectMake(0, offset, width, 220);
    panel.view.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [footer addSubview:panel.view];
    table.tableFooterView = footer;
    [panel didMoveToParentViewController:owner];
}

void AGInstallGlassSettings(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"DBSLiquidGlassController");
        if (!cls) {
            dlopen("/System/Library/PrivateFrameworks/Settings/DisplayAndBrightnessSettings.framework/DisplayAndBrightnessSettings", RTLD_LAZY | RTLD_LOCAL);
            cls = NSClassFromString(@"DBSLiquidGlassController");
        }
        if ([cls isSubclassOfClass:UIViewController.class]) {
            MSHookMessageEx(cls, @selector(viewDidLayoutSubviews), (IMP)AGGlassLayout, (IMP *)&AGOriginalLayout);
        }
    });
}

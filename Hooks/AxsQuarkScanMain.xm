#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "AxsQuarkScanConfig.h"
#import "AxsQuarkScanPreferences.h"
#import "AxsQuarkScanPrivate.h"

// ---------------------------------------------------------------- 工具

// 进程内即时生效的开关缓存：点面板立刻改变行为，不等写盘、不等通知。
static NSMutableDictionary<NSString *, NSNumber *> *AxsQuarkScanOverrides;

// 探测结果，直接显示在面板上，用户一眼看出钩子有没有挂上。
static NSMutableArray<NSString *> *AxsQuarkScanProbes;

// 每个钩子被调用的次数：面板上看到数字在涨，就说明钩子真的在跑。
static NSInteger AxsQuarkScanHitVip, AxsQuarkScanHitScan, AxsQuarkScanHitSuper;

static void axs_quarkscan_set_override(NSString *key, BOOL value) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ AxsQuarkScanOverrides = [NSMutableDictionary dictionary]; });
    AxsQuarkScanOverrides[key] = @(value);
}

static BOOL axs_quarkscan_flag(NSString *key, BOOL fallback) {
    NSNumber *override = AxsQuarkScanOverrides[key];
    if (override) return override.boolValue;
    id value = [[AxsQuarkScanConfig axs_quarkscan_shared] axs_quarkscan_valueForKey:key
                                                                        defaultValue:@(fallback)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : fallback;
}

static BOOL axs_quarkscan_active(void) {
    NSNumber *override = AxsQuarkScanOverrides[@"enabled"];
    if (override) return override.boolValue;
    return [[AxsQuarkScanConfig axs_quarkscan_shared] axs_quarkscan_isEnabled];
}

// 夸克是沙盒应用，/var/mobile/Library/Preferences 写不进去，日志落在自己的容器里。
static NSString *axs_quarkscan_logPath(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"quarkscan.log"];
}

#define AXS_QUARKSCAN_LOG_PATH @"/var/mobile/Library/Preferences/com.axs.quarkscan.log"

// 同时写 NSLog 和文件：真机上没电脑也能直接把日志发给开发者。
static void axs_quarkscan_filelog(NSString *line) {
    NSString *stamp = [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                    dateStyle:NSDateFormatterNoStyle
                                                    timeStyle:NSDateFormatterMediumStyle];
    NSString *text = [NSString stringWithFormat:@"%@ %@\n", stamp, line];
    NSFileManager *fm = [NSFileManager defaultManager];

    // 先落自己的沙盒容器，写不进去再试全局 Preferences。
    NSArray *candidates = @[axs_quarkscan_logPath(), AXS_QUARKSCAN_LOG_PATH];
    for (NSString *path in candidates) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        if ([attrs fileSize] > 200 * 1024) [fm removeItemAtPath:path error:NULL];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) {
            [fm createFileAtPath:path contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:path];
        }
        if (!fh) continue;
        [fh seekToEndOfFile];
        [fh writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
        break;
    }
}

static void axs_quarkscan_log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[QuarkScan] %@", text);
    axs_quarkscan_filelog(text);
}

// 关键事件，不受 verboseLog 开关影响
static void axs_quarkscan_trace(NSString *text) {
    NSLog(@"[QuarkScan] %@", text);
    axs_quarkscan_filelog([@"[trace] " stringByAppendingString:text]);
}

// ---------------------------------------------------------------- 三个判定，三个独立开关

// 夸克扫描的会员判定分散在三处，各自负责不同环节：
//   CameraUtil.isVip            —— 相机侧通用会员位（水印、滤镜、导出都会问）
//   QKCameraMemberManager.isScanVip —— 扫描专属会员位（高清档、原图直传）
//   UCCloudEnterMgr.isSuperVipMember —— 超级会员位（云盘/导出链路）
// 拆成三个开关，是因为"打开高清"会连带触发原图直传，成图会带背景灰边。
// 真机上逐个试，找到"只去水印、不触发高清"的那一个即可。

%hook CameraUtil
+ (BOOL)isVip {
    if (!axs_quarkscan_active()) return %orig;
    if (!axs_quarkscan_flag(@"hookIsVip", YES)) return %orig;
    AxsQuarkScanHitVip++;
    axs_quarkscan_log(@"CameraUtil isVip -> YES (第%ld次)", (long)AxsQuarkScanHitVip);
    return YES;
}
%end

// 实例方法：调用方直接对 nil 发消息也能进来
%hook QKCameraMemberManager
- (BOOL)isScanVip {
    if (!axs_quarkscan_active()) return %orig;
    if (!axs_quarkscan_flag(@"hookScanVip", NO)) return %orig;
    AxsQuarkScanHitScan++;
    axs_quarkscan_log(@"QKCameraMemberManager isScanVip -> YES (第%ld次)", (long)AxsQuarkScanHitScan);
    return YES;
}
%end

%hook UCCloudEnterMgr
- (BOOL)isSuperVipMember {
    if (!axs_quarkscan_active()) return %orig;
    if (!axs_quarkscan_flag(@"hookSuperVip", NO)) return %orig;
    AxsQuarkScanHitSuper++;
    axs_quarkscan_log(@"UCCloudEnterMgr isSuperVipMember -> YES (第%ld次)", (long)AxsQuarkScanHitSuper);
    return YES;
}
%end

// ---------------------------------------------------------------- 悬浮按钮

@interface AxsQuarkScanFloatWindow : UIWindow
@end

@interface AxsQuarkScanFloatPanel : UIViewController
@end

@interface AxsQuarkScanFloatHost : UIViewController
@end

@implementation AxsQuarkScanFloatWindow

// 只有按钮本身接触摸，窗口空白区域穿透给下层 App。
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self.rootViewController.view ? nil : hit;
}

@end

// ARC 下默认强引用，窗口不会被提前释放。
static AxsQuarkScanFloatWindow *AxsQuarkScanFloatWin;
static NSArray<NSString *> *AxsQuarkScanSwitchKeys;
static NSArray<NSString *> *AxsQuarkScanSwitchTitles;

@implementation AxsQuarkScanFloatPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];

    // 点空白处收起
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(axs_quarkscan_close)];
    [self.view addGestureRecognizer:tap];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.98];
    card.layer.cornerRadius = 16.0;
    card.layer.masksToBounds = YES;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:card];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"夸克扫描助手";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont boldSystemFontOfSize:17.0];
    [stack addArrangedSubview:title];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"切换后重新进扫描页生效";
    hint.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    hint.font = [UIFont systemFontOfSize:11.0];
    [stack addArrangedSubview:hint];

    // 钩子探测结果：类没找到、方法类型不对，这里会直接写出来。
    UILabel *probe = [[UILabel alloc] init];
    probe.text = AxsQuarkScanProbes.count ? [AxsQuarkScanProbes componentsJoinedByString:@"\n"] : @"探测中…";
    probe.numberOfLines = 0;
    probe.textColor = [UIColor colorWithRed:0.55 green:0.85 blue:0.55 alpha:1.0];
    probe.font = [UIFont fontWithName:@"Menlo" size:10.0] ?: [UIFont systemFontOfSize:10.0];
    [stack addArrangedSubview:probe];

    UILabel *hits = [[UILabel alloc] init];
    hits.text = [NSString stringWithFormat:@"命中 isVip=%ld scanVip=%ld superVip=%ld",
                 (long)AxsQuarkScanHitVip, (long)AxsQuarkScanHitScan, (long)AxsQuarkScanHitSuper];
    hits.textColor = [UIColor colorWithRed:1.0 green:0.80 blue:0.35 alpha:1.0];
    hits.font = [UIFont systemFontOfSize:10.0];
    hits.numberOfLines = 0;
    [stack addArrangedSubview:hits];

    for (NSUInteger i = 0; i < AxsQuarkScanSwitchKeys.count; i++) {
        NSString *key = AxsQuarkScanSwitchKeys[i];
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12.0;

        UILabel *label = [[UILabel alloc] init];
        label.text = AxsQuarkScanSwitchTitles[i];
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont systemFontOfSize:14.0];
        [label setContentHuggingPriority:UILayoutPriorityDefaultLow
                                 forAxis:UILayoutConstraintAxisHorizontal];

        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.on = axs_quarkscan_flag(key, i == 0);
        toggle.onTintColor = [UIColor colorWithRed:0.13 green:0.55 blue:1.0 alpha:1.0];
        toggle.tag = (NSInteger)i;
        [toggle addTarget:self action:@selector(axs_quarkscan_switchChanged:)
         forControlEvents:UIControlEventValueChanged];

        [row addArrangedSubview:label];
        [row addArrangedSubview:toggle];
        [stack addArrangedSubview:row];
    }

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"收起" forState:UIControlStateNormal];
    [close setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    close.backgroundColor = [UIColor colorWithRed:0.13 green:0.55 blue:1.0 alpha:1.0];
    close.layer.cornerRadius = 10.0;
    [close.heightAnchor constraintEqualToConstant:40.0].active = YES;
    [close addTarget:self action:@selector(axs_quarkscan_close)
    forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:close];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:290.0],

        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18.0],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18.0],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:18.0],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18.0],
    ]];
}

- (void)axs_quarkscan_switchChanged:(UISwitch *)sender {
    NSString *key = AxsQuarkScanSwitchKeys[(NSUInteger)sender.tag];
    // 先在进程内生效，沙盒写盘失败也不影响本次会话。
    axs_quarkscan_set_override(key, sender.isOn);
    NSError *error = nil;
    if (!axs_quarkscan_writePreference(key, @(sender.isOn), &error)) {
        axs_quarkscan_log(@"持久化失败（本次仍生效）%@: %@", key, error.localizedDescription);
        return;
    }
    axs_quarkscan_log(@"%@ = %d", key, sender.isOn);
}

- (void)axs_quarkscan_close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@implementation AxsQuarkScanFloatHost

- (void)axs_quarkscan_showPanel {
    if (self.presentedViewController) return;
    AxsQuarkScanFloatPanel *panel = [[AxsQuarkScanFloatPanel alloc] init];
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    panel.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:panel animated:YES completion:nil];
}

- (void)axs_quarkscan_pan:(UIPanGestureRecognizer *)gesture {
    UIView *button = gesture.view;
    UIView *host = button.superview;
    if (!host) return;
    CGPoint delta = [gesture translationInView:host];
    CGPoint c = button.center;
    c.x += delta.x;
    c.y += delta.y;
    // 限制在屏幕内，留一点边距免得拖丢
    CGFloat halfW = button.bounds.size.width / 2.0;
    c.x = MAX(halfW + 6.0, MIN(host.bounds.size.width - halfW - 6.0, c.x));
    c.y = MAX(halfW + 40.0, MIN(host.bounds.size.height - halfW - 20.0, c.y));
    button.center = c;
    [gesture setTranslation:CGPointZero inView:host];
}

@end

static UIWindowScene *axs_quarkscan_active_scene(void) {
    if (@available(iOS 13.0, *)) {
        UIWindowScene *fallback = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            if (scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
            if (!fallback) fallback = (UIWindowScene *)scene;
        }
        return fallback;
    }
    return nil;
}

static void axs_quarkscan_install_button(void) {
    if (AxsQuarkScanFloatWin) return;
    axs_quarkscan_trace(@"开始创建悬浮窗");

    AxsQuarkScanSwitchKeys = @[@"hookIsVip", @"hookScanVip", @"hookSuperVip"];
    AxsQuarkScanSwitchTitles = @[@"相机会员位", @"扫描会员位", @"超级会员位"];

    UIWindowScene *scene = axs_quarkscan_active_scene();
    CGSize screen = [UIScreen mainScreen].bounds.size;
    // 窗口本身铺满，靠 hitTest 让空白区域穿透，这样面板才能全屏呈现。
    // iOS 13 之后 window 必须挂到 scene 上，否则根本不会显示。
    if (scene) {
        AxsQuarkScanFloatWin = [[AxsQuarkScanFloatWindow alloc] initWithWindowScene:scene];
        AxsQuarkScanFloatWin.frame = CGRectMake(0, 0, screen.width, screen.height);
    } else {
        AxsQuarkScanFloatWin = [[AxsQuarkScanFloatWindow alloc]
            initWithFrame:CGRectMake(0, 0, screen.width, screen.height)];
    }
    AxsQuarkScanFloatWin.windowLevel = UIWindowLevelAlert + 100.0;
    AxsQuarkScanFloatWin.backgroundColor = UIColor.clearColor;
    AxsQuarkScanFloatWin.rootViewController = [[AxsQuarkScanFloatHost alloc] init];
    AxsQuarkScanFloatWin.hidden = NO;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(screen.width - 72.0, screen.height * 0.30, 54.0, 54.0);
    button.backgroundColor = [UIColor colorWithRed:0.13 green:0.55 blue:1.0 alpha:1.0];
    button.layer.cornerRadius = 27.0;
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.30;
    button.layer.shadowRadius = 6.0;
    button.layer.shadowOffset = CGSizeMake(0, 2);
    [button setTitle:@"扫" forState:UIControlStateNormal];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:21.0];
    [button addTarget:AxsQuarkScanFloatWin.rootViewController
               action:@selector(axs_quarkscan_showPanel)
     forControlEvents:UIControlEventTouchUpInside];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc]
        initWithTarget:AxsQuarkScanFloatWin.rootViewController
                action:@selector(axs_quarkscan_pan:)]];
    [AxsQuarkScanFloatWin.rootViewController.view addSubview:button];

    axs_quarkscan_log(@"悬浮按钮已创建");
}

static void axs_quarkscan_apply_button(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!axs_quarkscan_active() || !axs_quarkscan_flag(@"floatingButton", YES)) {
            AxsQuarkScanFloatWin.hidden = YES;
            axs_quarkscan_trace(@"总开关或悬浮按钮被关闭，不显示");
            return;
        }
        if (!AxsQuarkScanFloatWin) {
            axs_quarkscan_install_button();
        }
        AxsQuarkScanFloatWin.hidden = NO;
        axs_quarkscan_trace([NSString stringWithFormat:@"悬浮窗已显示 frame=%@", NSStringFromCGRect(AxsQuarkScanFloatWin.frame)]);
    });
}

// iOS 13+ scene 就绪时机不稳定，多打几次点，直到挂上为止。
static void axs_quarkscan_schedule_button(int attempt) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        axs_quarkscan_apply_button();
        if (attempt < 6 && !AxsQuarkScanFloatWin) {
            axs_quarkscan_schedule_button(attempt + 1);
        }
    });
}

// ---------------------------------------------------------------- 入口

// Darwin 通知是跨进程的，这里用一个常驻观察者对象接住。
@interface AxsQuarkScanObserver : NSObject
- (void)axs_quarkscan_prefsChanged:(id)note;
@end

@implementation AxsQuarkScanObserver
- (void)axs_quarkscan_prefsChanged:(id)note {
    axs_quarkscan_trace(@"配置变更，重新应用悬浮窗");
    axs_quarkscan_apply_button();
}
@end

static NSObject *axs_quarkscan_observer(void) {
    static AxsQuarkScanObserver *observer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ observer = [[AxsQuarkScanObserver alloc] init]; });
    return observer;
}

%ctor {
    @autoreleasepool {
        // 无条件打一行：只要这行出现，就证明 dylib 被 substrate 加载了。
        axs_quarkscan_trace([NSString stringWithFormat:@"LOADED pid=%d bundle=%@",
                             getpid(), [NSBundle mainBundle].bundleIdentifier]);

        // 探测三个类和方法是否真实存在，不存在就直接说清楚，别静悄悄地没效果。
        AxsQuarkScanProbes = [NSMutableArray array];
        NSArray *probes = @[@[@"CameraUtil", @"isVip"],
                            @[@"QKCameraMemberManager", @"isScanVip"],
                            @[@"UCCloudEnterMgr", @"isSuperVipMember"]];
        for (NSArray *pair in probes) {
            Class cls = objc_getClass([pair[0] UTF8String]);
            SEL sel = sel_registerName([pair[1] UTF8String]);
            BOOL hasClass = cls != Nil;
            BOOL hasMeta = hasClass && class_getClassMethod(cls, sel) != NULL;
            BOOL hasInst = hasClass && class_getInstanceMethod(cls, sel) != NULL;
            NSString *ok = (hasMeta || hasInst) ? @"OK" : @"MISS";
            NSString *line = [NSString stringWithFormat:@"%@ %@ %@", ok, pair[0], pair[1]];
            [AxsQuarkScanProbes addObject:line];
            axs_quarkscan_trace([NSString stringWithFormat:@"probe %@.%@ class=%d meta=%d inst=%d",
                                 pair[0], pair[1], hasClass, hasMeta, hasInst]);
        }

        // 只读快照，不写默认值。
        [AxsQuarkScanConfig axs_quarkscan_shared];

        [[NSNotificationCenter defaultCenter] addObserver:axs_quarkscan_observer()
            selector:@selector(axs_quarkscan_prefsChanged:)
                name:AxsQuarkScanPreferencesChanged object:nil];

        // 先立即试一次，然后每秒重试，直到 scene 就绪把窗口挂上。
        axs_quarkscan_schedule_button(0);
    }
}
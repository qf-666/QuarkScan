#import "AxsQuarkScanConfig.h"
#import "AxsQuarkScanPreferences.h"

@interface AxsQuarkScanConfig ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void axs_quarkscan_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    AxsQuarkScanConfig *config = (__bridge AxsQuarkScanConfig *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config axs_quarkscan_reload];
    });
}

@implementation AxsQuarkScanConfig

+ (instancetype)axs_quarkscan_shared {
    static AxsQuarkScanConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.axs.quarkscan.preferences", DISPATCH_QUEUE_SERIAL);
        [self axs_quarkscan_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, axs_quarkscan_preferencesDidChange,
            (__bridge CFStringRef)AxsQuarkScanPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Close the window between the first read and observer registration.
        dispatch_async(_reloadQueue, ^{ [self axs_quarkscan_reload]; });
    }
    return self;
}

- (void)axs_quarkscan_reload {
    self.snapshot = axs_quarkscan_readPreferences();
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:AxsQuarkScanPreferencesChanged object:self];
    });
}

- (id)axs_quarkscan_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

// 默认开启：没写过任何配置时插件也要生效，否则表现和没装一样。
- (BOOL)axs_quarkscan_isEnabled {
    id value = [self axs_quarkscan_valueForKey:@"enabled" defaultValue:@(YES)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end

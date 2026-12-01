#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "AxsQuarkScanPaths.h"

static NSString * const AxsQuarkScanPreferencesDomain = @"com.axs.quarkscan";
static NSString * const AxsQuarkScanPreferencesChanged = @"com.axs.quarkscan.preferences-changed";

// 夸克是沙盒应用：全局 Preferences 目录多半写不进去，
// 所以配置有两个落点，读的时候两个都看，写的时候挑能写的那个。
static NSString *axs_quarkscan_sandboxPreferencesPath(void) {
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (docs.length == 0) docs = NSTemporaryDirectory();
    return [docs stringByAppendingPathComponent:@"com.axs.quarkscan.plist"];
}

static NSDictionary *axs_quarkscan_loadFrom(NSString *path) {
    if (path.length == 0) return nil;
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfFile:path];
    return [values isKindOfClass:[NSDictionary class]] ? values : nil;
}

static inline NSDictionary *axs_quarkscan_readPreferences(void) {
    NSDictionary *values = axs_quarkscan_loadFrom(axs_quarkscan_preferencesPath());
    if (values) return values;
    values = axs_quarkscan_loadFrom(axs_quarkscan_sandboxPreferencesPath());
    if (values) return values;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:AxsQuarkScanPreferencesDomain];
    [defaults synchronize];
    return [defaults persistentDomainForName:AxsQuarkScanPreferencesDomain] ?: @{};
}

static inline BOOL axs_quarkscan_writePreferencesTo(NSString *path, NSMutableDictionary *values, NSError **error) {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSString *dir = [path stringByDeletingLastPathComponent];
    if ([manager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]) {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
                             format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (data && [data writeToFile:path options:NSDataWritingAtomic error:error]) return YES;
    }
    if (error && !*error) {
        *error = [NSError errorWithDomain:AxsQuarkScanPreferencesDomain code:3
                                userInfo:@{NSLocalizedDescriptionKey:
                                           [NSString stringWithFormat:@"无法写入 %@", path]}];
    }
    return NO;
}

static inline BOOL axs_quarkscan_writePreference(NSString *key, id value, NSError **error) {
    if (key.length == 0) return NO;
    NSMutableDictionary *values = [axs_quarkscan_readPreferences() mutableCopy];

    // 全局目录优先（设置 App 里的面板也读这里），失败退回自己的容器。
    NSArray *targets = @[axs_quarkscan_preferencesPath(), axs_quarkscan_sandboxPreferencesPath()];
    for (NSString *path in targets) {
        if (path.length == 0) continue;
        NSDictionary *existing = axs_quarkscan_loadFrom(path);
        NSMutableDictionary *merged = existing ? [existing mutableCopy] : [values mutableCopy];
        if (value) merged[key] = value;
        else [merged removeObjectForKey:key];
        if (axs_quarkscan_writePreferencesTo(path, merged, error)) {
            NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:AxsQuarkScanPreferencesDomain];
            [defaults setPersistentDomain:merged forName:AxsQuarkScanPreferencesDomain];
            [defaults synchronize];
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                (__bridge CFStringRef)AxsQuarkScanPreferencesChanged, NULL, NULL, true);
            return YES;
        }
    }
    return NO;
}

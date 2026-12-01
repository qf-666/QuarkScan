#pragma once

#import <Foundation/Foundation.h>

@interface AxsQuarkScanConfig : NSObject
+ (instancetype)axs_quarkscan_shared;
- (BOOL)axs_quarkscan_isEnabled;
- (id)axs_quarkscan_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)axs_quarkscan_reload;
@end

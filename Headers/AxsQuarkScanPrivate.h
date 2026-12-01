#pragma once

#import <UIKit/UIKit.h>

// 只在夸克 6.1.2 上核实过的私有接口。
// 三个 VIP 判定都是类方法，返回值 BOOL。

@interface CameraUtil : NSObject
+ (BOOL)isVip;
@end

@interface QKCameraMemberManager : NSObject
+ (BOOL)isScanVip;
@end

@interface UCCloudEnterMgr : NSObject
+ (BOOL)isSuperVipMember;
@end

#pragma once

#import <UIKit/UIKit.h>

// 只在夸克 6.1.2 上核实过的私有接口。
// 三个 VIP 判定都是类方法，返回值 BOOL。

@interface CameraUtil : NSObject
+ (BOOL)isVip;
@end

@interface QKCameraMemberManager : NSObject
// 实例方法（不是类方法），传 nil 给 objc_msgSend 也能命中
- (BOOL)isScanVip;
@end

@interface UCCloudEnterMgr : NSObject
- (BOOL)isVipMember;
- (BOOL)isSuperVipMember;
@end

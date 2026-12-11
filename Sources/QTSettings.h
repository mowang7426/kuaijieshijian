#pragma once
#import <Foundation/Foundation.h>
#import "QTDeviceInfo.h"
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSTimeInterval QTNormalizeAutoCloseSeconds(id _Nullable value);
FOUNDATION_EXPORT NSString *QTNormalizeHexColor(id _Nullable value, NSString *fallback);
FOUNDATION_EXPORT double QTNormalizeClockFontSize(id _Nullable value);
FOUNDATION_EXPORT NSString *QTNormalizeClockStyle(id _Nullable value);
/// Only the integer values 0 and 1 are accepted; invalid values fall back to mode 0.
FOUNDATION_EXPORT NSInteger QTNormalizeBubbleDismissMode(id _Nullable value);
/// Maps the nine switch keys to QTDeviceInfoModule bits. Missing, non-number and non-finite values are off.
FOUNDATION_EXPORT QTDeviceInfoModule QTDeviceInfoModulesFromPreferences(NSDictionary * _Nullable preferences);
@interface QTSettings : NSObject
@property(nonatomic) BOOL enabled;
@property(nonatomic) BOOL statusBarClockEnabled;
@property(nonatomic,copy) NSString *clockStyle;
@property(nonatomic) BOOL avoidActivity;
@property(nonatomic) BOOL weatherEnabled;
@property(nonatomic) BOOL festivalEnabled;
/// NetworkSpeedEnabled: defaults to YES, including malformed values.
@property(nonatomic) BOOL networkSpeedEnabled;
/// Nine opt-in device modules, all off by default; see QTDeviceInfoModule bit order.
@property(nonatomic) QTDeviceInfoModule deviceInfoModules;
/// 0: outside tap dismisses. 1: outside touch passes through without dismissing.
@property(nonatomic) NSInteger bubbleDismissMode;
@property(nonatomic) NSInteger weatherMode;
@property(nonatomic) NSInteger weatherForecastDays;
@property(nonatomic) NSTimeInterval weatherInterval;
@property(nonatomic) NSTimeInterval autoCloseSeconds;
@property(nonatomic,copy) NSString *clockGradientStartHex;
@property(nonatomic,copy) NSString *clockGradientEndHex;
@property(nonatomic) double clockFontSize;
@property(nonatomic,copy) NSString *weatherCity;
+ (instancetype)readCurrent;
@end
NS_ASSUME_NONNULL_END

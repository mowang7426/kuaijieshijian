#import "QTSettings.h"
#import "QTCommon.h"
#include <math.h>

NSTimeInterval QTNormalizeAutoCloseSeconds(id value) {
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length || [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound) return 30;
        value=@(text.doubleValue);
    }
    if (![value isKindOfClass:NSNumber.class]) return 30;
    double seconds=[value doubleValue];
    if (!isfinite(seconds) || seconds<0 || seconds>86400 || floor(seconds)!=seconds) return 30;
    return seconds;
}

NSString *QTNormalizeHexColor(id value, NSString *fallback) {
    if (![fallback isKindOfClass:NSString.class] || fallback.length!=7 || ![fallback hasPrefix:@"#"]) fallback=@"#4F8CFF";
    if (![value isKindOfClass:NSString.class]) return fallback.uppercaseString;
    NSString *text=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString;
    if ([text hasPrefix:@"#"]) text=[text substringFromIndex:1];
    if (text.length!=6) return fallback.uppercaseString;
    NSCharacterSet *invalid=[[NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEF"] invertedSet];
    if ([text rangeOfCharacterFromSet:invalid].location!=NSNotFound) return fallback.uppercaseString;
    return [@"#" stringByAppendingString:text];
}

double QTNormalizeClockFontSize(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 20;
    double size=[value doubleValue];
    if (!isfinite(size) || floor(size)!=size || size<16 || size>24) return 20;
    return size;
}

NSString *QTNormalizeClockStyle(id value) {
    if (![value isKindOfClass:NSString.class]) return @"system";
    if ([value isEqualToString:@"flap"] || [value isEqualToString:@"reel"]) return value;
    return @"system";
}

NSInteger QTNormalizeBubbleDismissMode(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    double mode=[value doubleValue];
    if (!isfinite(mode) || floor(mode)!=mode || mode<0 || mode>1) return 0;
    return (NSInteger)mode;
}

QTDeviceInfoModule QTDeviceInfoModulesFromPreferences(NSDictionary *preferences) {
    if (![preferences isKindOfClass:NSDictionary.class]) return 0;
    static NSDictionary<NSString *, NSNumber *> *mapping;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mapping=@{
            @"ChargingInfoEnabled": @(QTDeviceInfoCharging),
            @"BatteryInfoEnabled": @(QTDeviceInfoBattery),
            @"CPUInfoEnabled": @(QTDeviceInfoCPU),
            @"MemoryInfoEnabled": @(QTDeviceInfoMemory),
            @"StorageInfoEnabled": @(QTDeviceInfoStorage),
            @"ThermalInfoEnabled": @(QTDeviceInfoThermal),
            @"NetworkIPInfoEnabled": @(QTDeviceInfoNetworkIP),
            @"UptimeInfoEnabled": @(QTDeviceInfoUptime),
            @"BluetoothInfoEnabled": @(QTDeviceInfoBluetooth),
        };
    });
    QTDeviceInfoModule modules=0;
    for (NSString *key in mapping) {
        id value=preferences[key];
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) && [value boolValue]) modules |= (QTDeviceInfoModule)mapping[key].unsignedIntegerValue;
    }
    return modules;
}

static NSArray<NSString *> *QTDeviceInfoPreferenceKeys(void) {
    return @[
        @"ChargingInfoEnabled", @"BatteryInfoEnabled", @"CPUInfoEnabled", @"MemoryInfoEnabled",
        @"StorageInfoEnabled", @"ThermalInfoEnabled", @"NetworkIPInfoEnabled", @"UptimeInfoEnabled", @"BluetoothInfoEnabled",
    ];
}

@implementation QTSettings
+ (instancetype)readCurrent {
    // Called on the main queue after SpringBoard has finished launching.
    CFPreferencesAppSynchronize((__bridge CFStringRef)QT_DOMAIN);
    QTSettings *s=[QTSettings new];
    id (^read)(NSString *)=^id(NSString *key) {
        return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)QT_DOMAIN));
    };
    id value=read(@"Enabled"); s.enabled=value ? [value boolValue] : YES;
    value=read(@"AvoidActivity"); s.avoidActivity=value ? [value boolValue] : YES;
    value=read(@"WeatherEnabled"); s.weatherEnabled=value ? [value boolValue] : YES;
    value=read(@"FestivalEnabled"); s.festivalEnabled=value ? [value boolValue] : YES;
    value=read(@"NetworkSpeedEnabled"); s.networkSpeedEnabled=[value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) ? [value boolValue] : YES;

    NSMutableDictionary *deviceInfoPreferences=[NSMutableDictionary dictionary];
    for (NSString *key in QTDeviceInfoPreferenceKeys()) {
        value=read(key);
        if (value) deviceInfoPreferences[key]=value;
    }
    s.deviceInfoModules=QTDeviceInfoModulesFromPreferences(deviceInfoPreferences);
    value=read(@"BubbleDismissMode"); s.bubbleDismissMode=QTNormalizeBubbleDismissMode(value);

    value=read(@"WeatherRefreshMode"); s.weatherMode=[value integerValue]==1 ? 1 : 0;
    value=read(@"WeatherForecastDays"); s.weatherForecastDays=value ? MAX(0,MIN(3,[value integerValue])) : 3;
    value=read(@"WeatherRefreshInterval");
    s.weatherInterval=MAX(300, value ? [value doubleValue] : 900);
    value=read(@"AutoCloseSeconds");
    s.autoCloseSeconds=QTNormalizeAutoCloseSeconds(value);
    value=read(@"StatusBarClockEnabled"); s.statusBarClockEnabled=value ? [value boolValue] : YES;
    s.clockStyle=QTNormalizeClockStyle(read(@"ClockStyle"));
    s.clockGradientStartHex=QTNormalizeHexColor(read(@"ClockGradientStartHex"),@"#4F8CFF");
    s.clockGradientEndHex=QTNormalizeHexColor(read(@"ClockGradientEndHex"),@"#C45CFF");
    s.clockFontSize=QTNormalizeClockFontSize(read(@"ClockFontSize"));
    value=read(@"WeatherCity");
    s.weatherCity=[value isKindOfClass:NSString.class] && [value length] ? value : @"苏州市";
    return s;
}
@end

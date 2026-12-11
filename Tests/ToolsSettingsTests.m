// Compile both this file and Sources/QTSettings.m with:
// -DCFPreferencesAppSynchronize=QTToolsTestPreferencesAppSynchronize
// -DCFPreferencesCopyAppValue=QTToolsTestPreferencesCopyAppValue
// These test-only replacements never contact cfprefsd or read/write real preferences.
#if !defined(CFPreferencesAppSynchronize) || !defined(CFPreferencesCopyAppValue)
#error ToolsSettingsTests requires the two in-memory CFPreferences replacements above.
#endif
#import <Foundation/Foundation.h>
#import "QTSettings.h"
#import "QTCommon.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static NSUInteger QTToolsAssertions;
static NSDictionary *QTToolsPreferences;
static NSMutableSet<NSString *> *QTToolsReadKeys;
static NSUInteger QTToolsSynchronizations;
static NSArray<NSString *> *QTToolsDeviceKeys(void) {
    return @[
        @"ChargingInfoEnabled", @"BatteryInfoEnabled", @"CPUInfoEnabled", @"MemoryInfoEnabled",
        @"StorageInfoEnabled", @"ThermalInfoEnabled", @"NetworkIPInfoEnabled", @"UptimeInfoEnabled", @"BluetoothInfoEnabled",
    ];
}
static void QTToolsAssert(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "ToolsSettingsTests failed: %s\n", message);
        exit(EXIT_FAILURE);
    }
    QTToolsAssertions++;
}

Boolean QTToolsTestPreferencesAppSynchronize(CFStringRef applicationID) {
    QTToolsAssert([(__bridge NSString *)applicationID isEqualToString:QT_DOMAIN], "synchronization targets only the package domain");
    QTToolsSynchronizations++;
    return true;
}

CFPropertyListRef QTToolsTestPreferencesCopyAppValue(CFStringRef key, CFStringRef applicationID) {
    QTToolsAssert([(__bridge NSString *)applicationID isEqualToString:QT_DOMAIN], "reads target only the package domain");
    NSString *name=(__bridge NSString *)key;
    [QTToolsReadKeys addObject:name];
    id value=QTToolsPreferences[name];
    return value ? CFBridgingRetain(value) : NULL;
}

static QTSettings *QTReadFixture(NSDictionary *preferences) {
    QTToolsPreferences=[preferences copy];
    QTToolsReadKeys=[NSMutableSet set];
    NSUInteger synchronizations=QTToolsSynchronizations;
    QTSettings *settings=[QTSettings readCurrent];
    QTToolsAssert(QTToolsSynchronizations==synchronizations+1, "readCurrent uses the in-memory synchronization stub");
    NSMutableSet *required=[NSMutableSet setWithArray:QTToolsDeviceKeys()];
    [required addObjectsFromArray:@[@"Enabled", @"StatusBarClockEnabled", @"NetworkSpeedEnabled", @"BubbleDismissMode", @"WeatherEnabled", @"FestivalEnabled"]];
    QTToolsAssert([required isSubsetOfSet:QTToolsReadKeys], "readCurrent loads all independent switches and dismiss mode");
    QTToolsPreferences=nil;
    QTToolsReadKeys=nil;
    return settings;
}

static NSDictionary *QTReadPlist(NSString *path) {
    NSData *data=[NSData dataWithContentsOfFile:path];
    QTToolsAssert(data!=nil, "settings plist is readable");
    NSError *error=nil;
    id object=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:&error];
    QTToolsAssert([object isKindOfClass:NSDictionary.class] && error==nil, "settings plist is valid XML plist");
    return object;
}

static NSDictionary *QTSpecifierForKey(NSArray *items, NSString *key) {
    for (id item in items) {
        if ([item isKindOfClass:NSDictionary.class] && [item[@"key"] isEqual:key]) return item;
    }
    return nil;
}

static void QTTestDismissMode(void) {
    struct { id value; NSInteger expected; } cases[]={
        {@(0),0}, {@(1),1}, {@(0.0),0}, {@(1.0),1},
        {@(-1),0}, {@(2),0}, {@(0.5),0}, {@(NAN),0}, {@(INFINITY),0},
        {@"1",0}, {@"0",0}, {NSNull.null,0}, {nil,0},
    };
    for (NSUInteger i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        QTToolsAssert(QTNormalizeBubbleDismissMode(cases[i].value)==cases[i].expected, "dismiss mode accepts only numeric 0 or 1");
    }
}

static void QTTestDeviceMapping(void) {
    NSString * const keys[]={
        @"ChargingInfoEnabled", @"BatteryInfoEnabled", @"CPUInfoEnabled", @"MemoryInfoEnabled",
        @"StorageInfoEnabled", @"ThermalInfoEnabled", @"NetworkIPInfoEnabled", @"UptimeInfoEnabled", @"BluetoothInfoEnabled",
    };
    const QTDeviceInfoModule bits[]={
        QTDeviceInfoCharging, QTDeviceInfoBattery, QTDeviceInfoCPU, QTDeviceInfoMemory,
        QTDeviceInfoStorage, QTDeviceInfoThermal, QTDeviceInfoNetworkIP, QTDeviceInfoUptime, QTDeviceInfoBluetooth,
    };
    QTToolsAssert(QTDeviceInfoModulesFromPreferences(nil)==0, "missing preferences disable every module");
    QTToolsAssert(QTDeviceInfoModulesFromPreferences((id)@[])==0, "non-dictionary preferences disable every module");
    QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{})==0, "empty preferences disable every module");
    for (NSUInteger i=0;i<sizeof(keys)/sizeof(*keys);i++) {
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@YES})==bits[i], "each preference independently maps to its matching bit");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@NO})==0, "false switch disables its module");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@(1)})==bits[i], "numeric truthy switch enables its module");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@(0)})==0, "numeric zero disables its module");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@"YES"})==0, "string values do not enable modules");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:NSNull.null})==0, "null values do not enable modules");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@(NAN)})==0, "NaN values do not enable modules");
        QTToolsAssert(QTDeviceInfoModulesFromPreferences(@{keys[i]:@(INFINITY)})==0, "infinite values do not enable modules");
    }
    NSMutableDictionary *all=[NSMutableDictionary dictionary];
    for (NSUInteger i=0;i<sizeof(keys)/sizeof(*keys);i++) all[keys[i]]=@YES;
    QTToolsAssert(QTDeviceInfoModulesFromPreferences(all)==QTDeviceInfoAll, "all nine switches map to the complete mask");
    all[@"UnknownInfoEnabled"]=@YES;
    QTToolsAssert(QTDeviceInfoModulesFromPreferences(all)==QTDeviceInfoAll, "unknown keys are ignored");
}

static void QTTestReadCurrent(void) {
    QTSettings *defaults=QTReadFixture(@{});
    QTToolsAssert(defaults.enabled && defaults.statusBarClockEnabled, "capsule and independent clock both default on");
    QTToolsAssert(defaults.networkSpeedEnabled, "missing network preference defaults on through readCurrent");
    QTToolsAssert(defaults.deviceInfoModules==0, "missing device preferences default off through readCurrent");
    QTToolsAssert(defaults.bubbleDismissMode==0, "missing dismiss preference defaults to mode zero through readCurrent");
    QTToolsAssert(defaults.weatherEnabled && defaults.festivalEnabled, "existing weather and festival defaults remain on");
    QTToolsAssert(defaults.autoCloseSeconds==30 && defaults.weatherForecastDays==3 && defaults.weatherInterval==900, "existing timeout and weather defaults are preserved");
    QTToolsAssert(defaults.clockFontSize==20 && [defaults.clockStyle isEqualToString:@"system"], "existing clock defaults are preserved");

    struct { id value; BOOL expected; } networkCases[]={
        {nil,YES}, {@YES,YES}, {@NO,NO}, {@(1),YES}, {@(0),NO}, {@(-1),YES},
        {@"0",YES}, {@"YES",YES}, {NSNull.null,YES}, {@[],YES}, {@{},YES},
        {@(NAN),YES}, {@(INFINITY),YES}, {@(-INFINITY),YES},
    };
    for (NSUInteger i=0;i<sizeof(networkCases)/sizeof(networkCases[0]);i++) {
        NSDictionary *preferences=networkCases[i].value ? @{@"NetworkSpeedEnabled":networkCases[i].value} : @{};
        QTSettings *settings=QTReadFixture(preferences);
        QTToolsAssert(settings.networkSpeedEnabled==networkCases[i].expected, "network preference accepts finite numbers and otherwise defaults on");
        QTToolsAssert(settings.deviceInfoModules==0 && settings.bubbleDismissMode==0, "network preference does not opt into device modules or change dismiss mode");
    }

    NSArray<NSString *> *keys=QTToolsDeviceKeys();
    for (NSUInteger i=0;i<keys.count;i++) {
        QTSettings *settings=QTReadFixture(@{keys[i]:@YES});
        QTToolsAssert(settings.deviceInfoModules==(QTDeviceInfoModule)(1UL<<i), "readCurrent preserves each independent device module bit");
        QTToolsAssert(settings.networkSpeedEnabled, "device switches do not disable default network speed");
    }
    NSMutableDictionary *malformed=[NSMutableDictionary dictionary];
    NSArray *invalidValues=@[@"YES", NSNull.null, @(NAN), @(INFINITY), @[], @{}, @"1", @(-INFINITY)];
    for (NSUInteger i=0;i<keys.count;i++) malformed[keys[i]]=invalidValues[i % invalidValues.count];
    malformed[@"BubbleDismissMode"]=@"1";
    QTSettings *invalid=QTReadFixture(malformed);
    QTToolsAssert(invalid.deviceInfoModules==0 && invalid.bubbleDismissMode==0, "malformed device and dismiss values fall back safely through readCurrent");

    for (NSUInteger state=0;state<4;state++) {
        BOOL capsuleEnabled=(state&1)!=0;
        BOOL clockEnabled=(state&2)!=0;
        NSMutableDictionary *preferences=[@{
            @"Enabled":@(capsuleEnabled), @"StatusBarClockEnabled":@(clockEnabled),
            @"NetworkSpeedEnabled":@NO, @"BubbleDismissMode":@1,
            @"WeatherEnabled":@NO, @"FestivalEnabled":@NO,
            @"WeatherForecastDays":@2, @"WeatherRefreshMode":@1,
            @"WeatherRefreshInterval":@1200, @"WeatherCity":@"测试城市",
            @"AutoCloseSeconds":@0, @"ClockStyle":@"reel", @"ClockFontSize":@24,
            @"ClockGradientStartHex":@"#123456", @"ClockGradientEndHex":@"#ABCDEF",
        } mutableCopy];
        for (NSString *key in keys) preferences[key]=@YES;
        QTSettings *settings=QTReadFixture(preferences);
        QTToolsAssert(settings.enabled==capsuleEnabled && settings.statusBarClockEnabled==clockEnabled, "capsule and status-bar clock switches remain independent in all four combinations");
        QTToolsAssert(!settings.networkSpeedEnabled && settings.deviceInfoModules==QTDeviceInfoAll && settings.bubbleDismissMode==1, "tool and dismiss preferences remain independent of both enable switches");
        QTToolsAssert(!settings.weatherEnabled && !settings.festivalEnabled, "weather and festival retain their separate disabled values");
        QTToolsAssert(settings.weatherForecastDays==2 && settings.weatherMode==1 && settings.weatherInterval==1200 && [settings.weatherCity isEqualToString:@"测试城市"], "existing weather choices survive tool settings");
        QTToolsAssert(settings.autoCloseSeconds==0, "dismiss mode does not alter the existing no-timeout preference");
        QTToolsAssert(settings.clockFontSize==24 && [settings.clockStyle isEqualToString:@"reel"] && [settings.clockGradientStartHex isEqualToString:@"#123456"] && [settings.clockGradientEndHex isEqualToString:@"#ABCDEF"], "existing clock customization survives every enable-switch combination");
    }
}

static void QTTestResources(void) {
    NSDictionary *root=QTReadPlist(@"Resources/Root.plist.in");
    NSDictionary *tools=QTReadPlist(@"Resources/Tools.plist.in");
    NSArray *rootItems=root[@"items"];
    NSArray *toolItems=tools[@"items"];
    NSDictionary *moreTools=nil;
    for (id item in rootItems) {
        if ([item isKindOfClass:NSDictionary.class] && [item[@"label"] isEqual:@"更多工具"]) moreTools=item;
    }
    QTToolsAssert([moreTools[@"cell"] isEqual:@"PSLinkCell"] && [moreTools[@"detail"] isEqual:@"QTToolsListController"], "main settings link targets the tools controller");
    QTToolsAssert([tools[@"title"] isEqual:@"更多工具"], "tools resource has the expected page title");
    NSMutableSet *allKeys=[NSMutableSet set];
    for (NSDictionary *item in [rootItems arrayByAddingObjectsFromArray:toolItems]) {
        NSString *key=item[@"key"];
        if (!key) continue;
        QTToolsAssert(![allKeys containsObject:key], "each preference has exactly one settings row");
        [allKeys addObject:key];
        QTToolsAssert([item[@"defaults"] isEqual:@"@PACKAGE_ID@"], "every value row uses the package preference domain");
        QTToolsAssert([item[@"PostNotification"] isEqual:@"@PACKAGE_ID@/changed"], "every value row posts the package change notification");
    }
    for (NSString *key in @[@"Enabled", @"StatusBarClockEnabled", @"WeatherEnabled", @"FestivalEnabled", @"WeatherCity", @"WeatherForecastDays", @"AutoCloseSeconds", @"ClockStyle", @"ClockFontSize"]) {
        QTToolsAssert(QTSpecifierForKey(rootItems,key)!=nil, "existing capsule, clock, weather and festival settings stay on the main page");
    }
    QTToolsAssert([QTSpecifierForKey(rootItems,@"Enabled")[@"default"] isEqual:@YES] && [QTSpecifierForKey(rootItems,@"StatusBarClockEnabled")[@"default"] isEqual:@YES], "capsule and clock retain distinct on-by-default switches");
    NSMutableSet *expectedTools=[NSMutableSet setWithArray:QTToolsDeviceKeys()];
    [expectedTools addObject:@"NetworkSpeedEnabled"];
    NSMutableSet *actualTools=[NSMutableSet set];
    for (NSDictionary *item in toolItems) {
        NSString *key=item[@"key"];
        if (!key) continue;
        [actualTools addObject:key];
        QTToolsAssert([item[@"cell"] isEqual:@"PSSwitchCell"], "each tool is an independent framework switch");
        QTToolsAssert(QTSpecifierForKey(rootItems,key)==nil, "tool switches are centralized without duplicate main-page rows");
    }
    QTToolsAssert([actualTools isEqualToSet:expectedTools], "tools page contains exactly network speed and nine device switches");
    NSDictionary *dismiss=QTSpecifierForKey(rootItems,@"BubbleDismissMode");
    QTToolsAssert([dismiss[@"default"] isEqual:@0], "dismiss mode defaults to outside-tap dismissal");
    QTToolsAssert([dismiss[@"validValues"] isEqual:@[@0,@1]], "dismiss selector exposes only modes zero and one");

    NSDictionary *network=QTSpecifierForKey(toolItems,@"NetworkSpeedEnabled");
    QTToolsAssert([network[@"default"] isEqual:@YES], "network speed defaults on");
    NSString * const keys[]={
        @"ChargingInfoEnabled", @"BatteryInfoEnabled", @"CPUInfoEnabled", @"MemoryInfoEnabled",
        @"StorageInfoEnabled", @"ThermalInfoEnabled", @"NetworkIPInfoEnabled", @"UptimeInfoEnabled", @"BluetoothInfoEnabled",
    };
    for (NSUInteger i=0;i<sizeof(keys)/sizeof(*keys);i++) {
        NSString *key=keys[i];
        NSDictionary *specifier=QTSpecifierForKey(toolItems,key);
        QTToolsAssert(specifier!=nil, "all device modules have a settings switch");
        QTToolsAssert([specifier[@"default"] isEqual:@NO], "device information switches default off");
        QTToolsAssert([specifier[@"defaults"] isEqual:@"@PACKAGE_ID@"], "device switch uses the package preference domain");
        QTToolsAssert([specifier[@"PostNotification"] isEqual:@"@PACKAGE_ID@/changed"], "device switch posts the settings-changed notification");
    }
}

int main(void) {
    @autoreleasepool {
        QTTestDismissMode();
        QTTestDeviceMapping();
        QTTestReadCurrent();
        QTTestResources();
        printf("ToolsSettingsTests: %lu assertions passed; preferences used only in-memory stubs.\n",(unsigned long)QTToolsAssertions);
    }
    return 0;
}

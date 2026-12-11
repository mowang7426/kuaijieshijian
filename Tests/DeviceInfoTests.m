#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "QTDeviceInfo.h"
#import <arpa/inet.h>
#import <net/if.h>
#import <sys/socket.h>
#import <math.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#if !defined(QTDEVICEINFO_TESTING) || !QTDEVICEINFO_TESTING
#error Build DeviceInfoTests with QTDEVICEINFO_TESTING=1
#endif

id QTDeviceInfoTestGetter(id object, NSString *name);
NSArray *QTDeviceInfoTestBluetoothFields(id devices);
id QTDeviceInfoTestBluetoothObserver(id controller);
@interface QTDeviceBluetoothObserver : NSObject
- (void)invalidate;
@end
@interface QTDeviceBluetoothFixture : NSObject
@property (nonatomic) BOOL internal, connected, fake;
@property (nonatomic) NSInteger percentCharge;
@property (nonatomic, copy) NSString *name;
@end
@implementation QTDeviceBluetoothFixture
- (BOOL)isInternal { return _internal; }
- (BOOL)isConnected { return _connected; }
- (BOOL)isFake { return _fake; }
@end
@interface QTDeviceLegacyAccessory : NSObject
@end
@implementation QTDeviceLegacyAccessory
- (signed char)isInternal { return 0; }
- (unsigned int)percentCharge { return 42; }
- (NSString *)name { return @"Legacy accessory"; }
- (double)unsupported { return 0.5; }
- (id)throws { [NSException raise:@"Test" format:@"getter failure"]; return nil; }
@end
@interface QTDeviceControllerFixture : NSObject
@property (nonatomic, strong) id observer;
@property (nonatomic) NSUInteger adds, removes;
@end
@implementation QTDeviceControllerFixture
- (void)addBatteryDeviceObserver:(id)observer queue:(id)queue { (void)queue; _observer = observer; _adds++; }
- (void)removeBatteryDeviceObserver:(id)observer { if (_observer == observer) { _observer = nil; _removes++; } }
@end

NSArray *QTDeviceInfoTestBatteryFields(NSDictionary *data, double level, BOOL charging);
NSString *QTDeviceInfoTestBytes(uint64_t bytes);
NSString *QTDeviceInfoTestBattery(double level);
NSString *QTDeviceInfoTestCharging(NSInteger state);
NSString *QTDeviceInfoTestMemory(uint64_t pages, uint64_t size, uint64_t total, BOOL valid);
NSString *QTDeviceInfoTestStorage(uint64_t available, uint64_t total, uint64_t size, BOOL valid);
NSString *QTDeviceInfoTestCPU(const uint64_t *current, const uint64_t *previous);
NSString *QTDeviceInfoTestThermal(NSInteger state);
NSString *QTDeviceInfoTestUptime(long double seconds);
long double QTDeviceInfoTestContinuousSeconds(uint64_t ticks, uint32_t numerator, uint32_t denominator);
BOOL QTDeviceInfoTestInterface(const char *name, unsigned int flags);
NSString *QTDeviceInfoTestAddress(const struct sockaddr *address, const char *name);

@interface QTDeviceInfoProvider (Testing)
- (void)qt_testSetCollectionObserver:(void (^)(BOOL beginning))observer;
@end
@interface QTDeviceInfoRow (Testing)
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title detail:(NSString *)detail
                       symbolName:(NSString *)symbolName copyValue:(NSString *)copyValue;
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title detail:(NSString *)detail
                       symbolName:(NSString *)symbolName copyValue:(NSString *)copyValue fields:(NSArray *)fields;
@end

static NSUInteger QTDeviceAssertionCount;
static void QTDeviceAssert(BOOL condition, const char *message) {
    if (!condition) {
        // Never print sampled values: a row could contain a real local IP address.
        fprintf(stderr, "DeviceInfoTests failed: %s\n", message);
        exit(EXIT_FAILURE);
    }
    QTDeviceAssertionCount++;
}
static void QTDeviceEqual(NSString *actual, NSString *expected, const char *message) {
    QTDeviceAssert([actual isEqualToString:expected], message);
}
static BOOL QTDeviceWait(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + timeout;
    do {
        if (condition()) return YES;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    } while (NSProcessInfo.processInfo.systemUptime < deadline);
    return condition();
}
static void QTDevicePump(NSTimeInterval seconds) { (void)QTDeviceWait(^BOOL { return NO; }, seconds); }

/// Test-only worker barrier. All counters are synchronized; only the serial worker waits.
@interface QTDeviceTestProbe : NSObject
@property (nonatomic, readonly) NSUInteger begins;
@property (nonatomic, readonly) NSUInteger ends;
@property (nonatomic, readonly) NSUInteger maximumConcurrent;
@property (nonatomic, readonly) BOOL allOffMain;
@property (nonatomic, readonly) BOOL timedOut;
- (instancetype)initHoldingFirst:(BOOL)holding;
- (void)observe:(BOOL)beginning;
- (void)releaseFirst;
@end
@implementation QTDeviceTestProbe {
    dispatch_semaphore_t _release;
    NSUInteger _begins, _ends, _current, _maximumConcurrent;
    BOOL _holdFirst, _allOffMain, _timedOut;
}
- (instancetype)initHoldingFirst:(BOOL)holding {
    if ((self = [super init])) {
        _release = dispatch_semaphore_create(0);
        _holdFirst = holding;
        _allOffMain = YES;
    }
    return self;
}
- (NSUInteger)begins { @synchronized (self) { return _begins; } }
- (NSUInteger)ends { @synchronized (self) { return _ends; } }
- (NSUInteger)maximumConcurrent { @synchronized (self) { return _maximumConcurrent; } }
- (BOOL)allOffMain { @synchronized (self) { return _allOffMain; } }
- (BOOL)timedOut { @synchronized (self) { return _timedOut; } }
- (void)observe:(BOOL)beginning {
    BOOL hold = NO;
    @synchronized (self) {
        _allOffMain = _allOffMain && !NSThread.isMainThread;
        if (beginning) {
            _begins++;
            _current++;
            _maximumConcurrent = MAX(_maximumConcurrent, _current);
            hold = _holdFirst && _begins == 1;
        } else {
            _ends++;
            if (_current) _current--;
        }
    }
    if (hold && dispatch_semaphore_wait(_release, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
        @synchronized (self) { _timedOut = YES; }
    }
}
- (void)releaseFirst { dispatch_semaphore_signal(_release); }
@end

static void QTDeviceTestFormatting(void) {
    QTDeviceEqual(QTDeviceInfoTestBytes(0), @"0 B", "zero bytes");
    QTDeviceEqual(QTDeviceInfoTestBytes(1023), @"1023 B", "last byte-only value");
    QTDeviceEqual(QTDeviceInfoTestBytes(1024), @"1.0 KiB", "binary kibibyte boundary");
    QTDeviceEqual(QTDeviceInfoTestBytes(1536), @"1.5 KiB", "fractional kibibytes");
    QTDeviceEqual(QTDeviceInfoTestBytes(1ULL << 20), @"1.0 MiB", "binary mebibyte boundary");
    QTDeviceEqual(QTDeviceInfoTestBytes(1ULL << 30), @"1.0 GiB", "binary gibibyte boundary");
    QTDeviceEqual(QTDeviceInfoTestBytes(1ULL << 40), @"1.0 TiB", "binary tebibyte boundary");
    QTDeviceEqual(QTDeviceInfoTestBytes(UINT64_MAX), @"16.0 EiB", "maximum byte count cannot overflow");

    QTDeviceEqual(QTDeviceInfoTestBattery(0), @"0%", "zero battery is not unavailable");
    QTDeviceEqual(QTDeviceInfoTestBattery(1), @"100%", "full battery");
    QTDeviceEqual(QTDeviceInfoTestBattery(0.555), @"56%", "battery rounds once");
    QTDeviceEqual(QTDeviceInfoTestBattery(0.1234), @"12%", "battery fractional percentage");
    const double invalidLevels[] = {-1, -0.01, 1.01, NAN, INFINITY, -INFINITY};
    for (NSUInteger i = 0; i < sizeof(invalidLevels) / sizeof(*invalidLevels); i++)
        QTDeviceEqual(QTDeviceInfoTestBattery(invalidLevels[i]), @"暂不可用", "invalid battery is not fabricated");
    QTDeviceEqual(QTDeviceInfoTestCharging(UIDeviceBatteryStateUnknown), @"暂不可用", "unknown battery state");
    QTDeviceEqual(QTDeviceInfoTestCharging(UIDeviceBatteryStateUnplugged), @"未充电", "unplugged state");
    QTDeviceEqual(QTDeviceInfoTestCharging(UIDeviceBatteryStateCharging), @"充电中", "charging state");
    QTDeviceEqual(QTDeviceInfoTestCharging(UIDeviceBatteryStateFull), @"已充满", "full state");
    QTDeviceEqual(QTDeviceInfoTestCharging(99), @"暂不可用", "future battery state is unavailable");

    uint64_t gibibyte = 1ULL << 30;
    QTDeviceEqual(QTDeviceInfoTestMemory(0, 4096, gibibyte, YES), @"空闲 0 B / 总计 1.0 GiB", "genuinely zero free memory");
    QTDeviceEqual(QTDeviceInfoTestMemory(256, 4096, gibibyte, YES), @"空闲 1.0 MiB / 总计 1.0 GiB", "free pages multiplied by runtime page size");
    QTDeviceEqual(QTDeviceInfoTestMemory(1, 16384, gibibyte, YES), @"空闲 16.0 KiB / 总计 1.0 GiB", "non-4K pages supported");
    QTDeviceEqual(QTDeviceInfoTestMemory(1, 0, gibibyte, YES), @"暂不可用", "zero page size rejected");
    QTDeviceEqual(QTDeviceInfoTestMemory(1, 4096, 0, YES), @"暂不可用", "zero physical memory rejected");
    QTDeviceEqual(QTDeviceInfoTestMemory(2, 4096, 4096, YES), @"暂不可用", "free memory above total rejected");
    QTDeviceEqual(QTDeviceInfoTestMemory(UINT64_MAX, 2, UINT64_MAX, YES), @"暂不可用", "memory multiplication overflow rejected");
    QTDeviceEqual(QTDeviceInfoTestMemory(1, 4096, gibibyte, NO), @"暂不可用", "failed memory query rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(0, 262144, 4096, YES), @"可用 0 B / 总计 1.0 GiB", "zero available storage retained");
    QTDeviceEqual(QTDeviceInfoTestStorage(256, 262144, 4096, YES), @"可用 1.0 MiB / 总计 1.0 GiB", "storage uses available blocks");
    QTDeviceEqual(QTDeviceInfoTestStorage(2, 1, 4096, YES), @"暂不可用", "available storage above total rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(0, 0, 4096, YES), @"暂不可用", "zero storage total rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(1, 2, 0, YES), @"暂不可用", "zero storage block size rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(UINT64_MAX, UINT64_MAX, 2, YES), @"暂不可用", "available storage overflow rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(1, UINT64_MAX, 2, YES), @"暂不可用", "storage total overflow rejected");
    QTDeviceEqual(QTDeviceInfoTestStorage(1, 2, 4096, NO), @"暂不可用", "failed storage query rejected");

    QTDeviceEqual(QTDeviceInfoTestThermal(NSProcessInfoThermalStateNominal), @"正常", "nominal thermal pressure");
    QTDeviceEqual(QTDeviceInfoTestThermal(NSProcessInfoThermalStateFair), @"轻度热压力", "fair thermal pressure");
    QTDeviceEqual(QTDeviceInfoTestThermal(NSProcessInfoThermalStateSerious), @"严重热压力", "serious thermal pressure");
    QTDeviceEqual(QTDeviceInfoTestThermal(NSProcessInfoThermalStateCritical), @"临界热压力", "critical thermal pressure");
    QTDeviceEqual(QTDeviceInfoTestThermal(99), @"暂不可用", "unknown thermal state never called a temperature");
}

static void QTDeviceTestDetailedBattery(void) {
    NSDictionary *fixture = @{ @"Voltage": @4000, @"InstantAmperage": @(-1500), @"Temperature": @3289,
        @"CycleCount": @849, @"DesignCapacity": @4000, @"AppleRawMaxCapacity": @4200,
        @"ExternalConnected": @YES, @"AdapterDetails": @{ @"Watts": @20, @"IsWireless": @NO } };
    NSArray *charge = QTDeviceInfoTestBatteryFields(fixture, 0.5, YES);
    QTDeviceAssert(charge.count == 4, "charging has four ordered fields");
    QTDeviceEqual(charge[0][@"value"], @"20.0 W（适配器额定）", "adapter rated watts labeled distinctly");
    QTDeviceEqual(charge[1][@"value"], @"有线充电", "wired method requires explicit external power");
    QTDeviceEqual(charge[2][@"value"], @"-6.00 W（电池侧）", "battery-side power preserves discharge sign");
    QTDeviceEqual(charge[3][@"value"], @"4.000 V（电池）", "millivolts converted to volts");
    NSArray *battery = QTDeviceInfoTestBatteryFields(fixture, 0.5, NO);
    QTDeviceAssert(battery.count == 6, "battery has six ordered fields");
    NSArray *expected = @[@"50%", @"105%（容量比估算）", @"32.9 °C", @"849 次", @"-1500 mA", @"4200 / 4000 mAh（满充/设计）"];
    for (NSUInteger i = 0; i < expected.count; i++) QTDeviceEqual(battery[i][@"value"], expected[i], "battery units and estimate labels");
    for (NSDictionary *field in QTDeviceInfoTestBatteryFields(@{}, -1, NO))
        QTDeviceEqual(field[@"value"], @"暂不可用", "missing battery metrics never invented");
    NSMutableDictionary *changed = [fixture mutableCopy];
    changed[@"ExternalConnected"] = @NO;
    charge = QTDeviceInfoTestBatteryFields(changed, 0.5, YES);
    QTDeviceEqual(charge[0][@"value"], @"暂不可用", "unplugged stale adapter rating suppressed");
    QTDeviceEqual(charge[1][@"value"], @"未连接电源", "unplugged method");
    changed[@"ExternalConnected"] = @YES;
    changed[@"AdapterDetails"] = @{@"IsWireless": @YES};
    QTDeviceEqual(QTDeviceInfoTestBatteryFields(changed, 0.5, YES)[1][@"value"], @"无线充电", "wireless explicit flag");
    [changed removeObjectForKey:@"InstantAmperage"];
    changed[@"Amperage"] = @(4294965796ULL);
    QTDeviceEqual(QTDeviceInfoTestBatteryFields(changed, 0.5, NO)[4][@"value"], @"-1500 mA", "unsigned wrapped signed current recovered");
    changed[@"Temperature"] = @YES;
    changed[@"CycleCount"] = @(NAN);
    changed[@"DesignCapacity"] = @0;
    battery = QTDeviceInfoTestBatteryFields(changed, 0.5, NO);
    for (NSNumber *index in @[@1, @2, @3, @5]) QTDeviceEqual(battery[index.unsignedIntegerValue][@"value"], @"暂不可用", "malformed measurements rejected");
}

static void QTDeviceTestBluetooth(void) {
    QTDeviceBluetoothFixture *left = [QTDeviceBluetoothFixture new];
    left.name = @"AirPods 左"; left.connected = YES; left.percentCharge = 0;
    QTDeviceBluetoothFixture *right = [QTDeviceBluetoothFixture new];
    right.name = @"AirPods 右"; right.connected = YES; right.percentCharge = 100;
    QTDeviceBluetoothFixture *watch = [QTDeviceBluetoothFixture new];
    watch.name = @"Apple Watch"; watch.connected = YES; watch.percentCharge = 65;
    NSArray *fields = QTDeviceInfoTestBluetoothFields(@[left, right, watch]);
    QTDeviceAssert(fields.count == 3, "separate reported accessory parts are preserved");
    QTDeviceEqual(fields[0][@"value"], @"0%", "zero accessory battery is valid");
    QTDeviceEqual(fields[1][@"value"], @"100%", "full accessory battery is valid");
    QTDeviceEqual(fields[2][@"label"], @"Apple Watch", "system accessory display name preserved");
    left.internal = YES; right.connected = NO; watch.fake = YES;
    QTDeviceEqual(QTDeviceInfoTestBluetoothFields(@[left, right, watch])[0][@"value"], @"无已连接且上报电量的设备", "internal disconnected and fake devices excluded");
    QTDeviceLegacyAccessory *legacy = [QTDeviceLegacyAccessory new];
    fields = QTDeviceInfoTestBluetoothFields(@[legacy]);
    QTDeviceEqual(fields[0][@"value"], @"42%", "missing optional connected getter retains connected-list member with c and I ABI");
    QTDeviceAssert(QTDeviceInfoTestGetter(legacy, @"unsupported") == nil, "unsupported scalar ABI not invoked");
    QTDeviceAssert(QTDeviceInfoTestGetter(legacy, @"throws") == nil, "throwing getter safely unavailable");
    QTDeviceAssert(QTDeviceInfoTestGetter(legacy, @"missing") == nil, "absent getter safely unavailable");
    watch.fake = NO; watch.percentCharge = -1;
    QTDeviceEqual(QTDeviceInfoTestBluetoothFields(@[watch])[0][@"value"], @"暂不可用", "negative accessory reading not fabricated");
    watch.percentCharge = 101;
    QTDeviceEqual(QTDeviceInfoTestBluetoothFields(@[watch])[0][@"value"], @"暂不可用", "accessory reading above 100 rejected");
    QTDeviceEqual(QTDeviceInfoTestBluetoothFields(nil)[0][@"value"], @"暂不可用", "unavailable collection distinct from empty collection");
    QTDeviceControllerFixture *controller = [QTDeviceControllerFixture new];
    QTDeviceBluetoothObserver *token = QTDeviceInfoTestBluetoothObserver(controller);
    QTDeviceAssert(controller.adds == 1 && controller.observer == token, "register observer to activate reporting");
    QTDeviceAssert([token respondsToSelector:NSSelectorFromString(@"connectedDevicesDidChange:")], "observer implements actual BatteryCenter callback");
    [token invalidate]; [token invalidate];
    QTDeviceAssert(controller.removes == 1 && controller.observer == nil, "subscription released exactly once");
    QTDeviceBluetoothObserver *unavailable = QTDeviceInfoTestBluetoothObserver([NSObject new]);
    [unavailable invalidate];
    QTDeviceAssert(unavailable != nil, "unsupported observer API safely ignored");
}

static void QTDeviceTestCPU(void) {
    const uint64_t previous[] = {100, 200, 30, 670};
    const uint64_t current[] = {130, 220, 40, 710};
    const uint64_t idle[] = {100, 200, 30, 770};
    const uint64_t busy[] = {200, 200, 30, 670};
    QTDeviceEqual(QTDeviceInfoTestCPU(current, NULL), @"采样中", "first CPU sample establishes a baseline");
    QTDeviceEqual(QTDeviceInfoTestCPU(NULL, previous), @"暂不可用", "failed CPU read is not zero");
    QTDeviceEqual(QTDeviceInfoTestCPU(NULL, NULL), @"暂不可用", "failed first CPU read");
    QTDeviceEqual(QTDeviceInfoTestCPU(current, previous), @"60.0%", "CPU load uses counter delta, including nice ticks");
    QTDeviceEqual(QTDeviceInfoTestCPU(idle, previous), @"0.0%", "entirely idle CPU interval");
    QTDeviceEqual(QTDeviceInfoTestCPU(busy, previous), @"100.0%", "entirely busy CPU interval");
    QTDeviceEqual(QTDeviceInfoTestCPU(previous, previous), @"采样中", "no tick delta does not invent a load");
    for (NSUInteger i = 0; i < 4; i++) {
        uint64_t reset[4];
        memcpy(reset, current, sizeof(reset));
        reset[i] = previous[i] - 1;
        QTDeviceEqual(QTDeviceInfoTestCPU(reset, previous), @"采样中", "any CPU counter rollback resets baseline");
    }
    const uint64_t zero[] = {0, 0, 0, 0};
    const uint64_t huge[] = {UINT64_MAX, UINT64_MAX, UINT64_MAX, UINT64_MAX};
    QTDeviceEqual(QTDeviceInfoTestCPU(huge, zero), @"75.0%", "summing CPU deltas does not overflow integers");
    const uint64_t wrapped[] = {2, 2, 2, 2};
    QTDeviceEqual(QTDeviceInfoTestCPU(wrapped, huge), @"采样中", "counter wrap is a new baseline");
    QTDeviceEqual(QTDeviceInfoTestCPU(current, wrapped), @"35.2%", "a sample after reset can produce a fresh delta");
}

static void QTDeviceTestUptime(void) {
    QTDeviceEqual(QTDeviceInfoTestUptime(0), @"00:00:00", "zero uptime");
    QTDeviceEqual(QTDeviceInfoTestUptime(59.99L), @"00:00:59", "uptime truncates fractional seconds");
    QTDeviceEqual(QTDeviceInfoTestUptime(60), @"00:01:00", "minute boundary");
    QTDeviceEqual(QTDeviceInfoTestUptime(3599), @"00:59:59", "last second of first hour");
    QTDeviceEqual(QTDeviceInfoTestUptime(3600), @"01:00:00", "hour boundary");
    QTDeviceEqual(QTDeviceInfoTestUptime(86399), @"23:59:59", "last second of first day");
    QTDeviceEqual(QTDeviceInfoTestUptime(86400), @"1 天 00:00:00", "day boundary");
    QTDeviceEqual(QTDeviceInfoTestUptime(3 * 86400 + 4 * 3600 + 5 * 60 + 6), @"3 天 04:05:06", "multi-day uptime");
    const long double invalid[] = {-1, NAN, INFINITY, -INFINITY, (long double)UINT64_MAX};
    for (NSUInteger i = 0; i < sizeof(invalid) / sizeof(*invalid); i++)
        QTDeviceEqual(QTDeviceInfoTestUptime(invalid[i]), @"暂不可用", "invalid uptime rejected before integer conversion");
    QTDeviceAssert(QTDeviceInfoTestContinuousSeconds(0, 125, 3) == 0, "zero continuous time");
    QTDeviceAssert(fabsl(QTDeviceInfoTestContinuousSeconds(24000000, 125, 3) - 1) < 1e-12L, "continuous time uses Mach timebase");
    QTDeviceAssert(QTDeviceInfoTestContinuousSeconds(10, 0, 1) < 0 && QTDeviceInfoTestContinuousSeconds(10, 1, 0) < 0, "invalid timebase rejected");
    long double huge = QTDeviceInfoTestContinuousSeconds(UINT64_MAX, UINT32_MAX, 1);
    long double expected = (long double)UINT64_MAX * UINT32_MAX / 1e9L;
    QTDeviceAssert(isfinite(huge) && fabsl(huge / expected - 1) < 1e-12L, "continuous-time conversion does not overflow uint64 nanoseconds");
}

static NSString *QTDeviceFakeIPv4(const char *text) {
    struct sockaddr_in address = {0};
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    QTDeviceAssert(inet_pton(AF_INET, text, &address.sin_addr) == 1, "synthetic IPv4 fixture parses");
    return QTDeviceInfoTestAddress((const struct sockaddr *)&address, "en0");
}
static NSString *QTDeviceFakeIPv6(const char *text, const char *name, uint32_t scope) {
    struct sockaddr_in6 address = {0};
    address.sin6_len = sizeof(address);
    address.sin6_family = AF_INET6;
    address.sin6_scope_id = scope;
    QTDeviceAssert(inet_pton(AF_INET6, text, &address.sin6_addr) == 1, "synthetic IPv6 fixture parses");
    return QTDeviceInfoTestAddress((const struct sockaddr *)&address, name);
}
static void QTDeviceTestNetworkFiltering(void) {
    unsigned int flags = IFF_UP | IFF_RUNNING;
    QTDeviceAssert(QTDeviceInfoTestInterface("en0", flags), "active Wi-Fi interface accepted");
    QTDeviceAssert(QTDeviceInfoTestInterface("en123", flags), "numeric en interfaces accepted");
    QTDeviceAssert(QTDeviceInfoTestInterface("pdp_ip0", flags), "active cellular interface accepted");
    QTDeviceAssert(QTDeviceInfoTestInterface("pdp_ip12", flags), "numeric cellular suffix accepted");
    const char *invalid[] = {NULL, "", "en", "enx", "en-1", "pdp_ip", "pdp_ipx", "lo0", "utun0", "awdl0", "bridge0"};
    for (NSUInteger i = 0; i < sizeof(invalid) / sizeof(*invalid); i++)
        QTDeviceAssert(!QTDeviceInfoTestInterface(invalid[i], flags), "unrelated or malformed interface excluded");
    QTDeviceAssert(!QTDeviceInfoTestInterface("en0", IFF_UP), "non-running interface excluded");
    QTDeviceAssert(!QTDeviceInfoTestInterface("en0", IFF_RUNNING), "down interface excluded");
    QTDeviceAssert(!QTDeviceInfoTestInterface("en0", flags | IFF_LOOPBACK), "loopback flag always excluded");
    QTDeviceAssert(QTDeviceInfoTestAddress(NULL, "en0") == nil, "missing socket address excluded");
    struct sockaddr unknown = {0};
    unknown.sa_family = AF_UNSPEC;
    QTDeviceAssert(QTDeviceInfoTestAddress(&unknown, "en0") == nil, "unknown address family excluded");
    unknown.sa_family = AF_LINK;
    QTDeviceAssert(QTDeviceInfoTestAddress(&unknown, "en0") == nil, "link-layer/MAC addresses never collected");
    // Documentation/private fixtures only. No real interface addresses are printed by this suite.
    QTDeviceEqual(QTDeviceFakeIPv4("192.0.2.1"), @"192.0.2.1", "documentation IPv4 retained");
    QTDeviceEqual(QTDeviceFakeIPv4("10.1.2.3"), @"10.1.2.3", "private local IPv4 retained");
    const char *invalid4[] = {"0.0.0.0", "255.255.255.255", "127.0.0.1", "127.2.3.4", "224.0.0.1", "239.1.2.3"};
    for (NSUInteger i = 0; i < sizeof(invalid4) / sizeof(*invalid4); i++)
        QTDeviceAssert(QTDeviceFakeIPv4(invalid4[i]) == nil, "unspecified, broadcast, loopback and multicast IPv4 excluded");
    QTDeviceEqual(QTDeviceFakeIPv6("2001:db8::7", "en0", 0), @"2001:db8::7", "documentation IPv6 retained");
    QTDeviceEqual(QTDeviceFakeIPv6("fe80::1", "en0", 4), @"fe80::1%en0", "link-local IPv6 keeps interface zone");
    QTDeviceEqual(QTDeviceFakeIPv6("fe80::1", "pdp_ip0", 0), @"fe80::1%pdp_ip0", "link-local zone included even when scope number absent");
    QTDeviceAssert(QTDeviceFakeIPv6("fe80::1", NULL, 0) == nil, "link-local without interface zone excluded");
    QTDeviceAssert(QTDeviceFakeIPv6("fe80::1", "", 1) == nil, "empty IPv6 zone excluded");
    const char *invalid6[] = {"::", "::1", "ff02::1", "::ffff:127.0.0.1", "::ffff:0.0.0.0", "::ffff:224.0.0.1"};
    for (NSUInteger i = 0; i < sizeof(invalid6) / sizeof(*invalid6); i++)
        QTDeviceAssert(QTDeviceFakeIPv6(invalid6[i], "en0", 0) == nil, "unusable IPv6 and mapped loopback/multicast excluded");
    QTDeviceAssert(QTDeviceFakeIPv6("::ffff:192.0.2.1", "en0", 0).length > 0, "usable IPv4-mapped IPv6 accepted");
}

static void QTDeviceTestImmutableRows(void) {
    NSMutableString *identifier = [@"sample" mutableCopy], *title = [@"Title" mutableCopy];
    NSMutableString *detail = [@"Detail" mutableCopy], *symbol = [@"clock" mutableCopy], *copyValue = [@"Value" mutableCopy];
    QTDeviceInfoRow *row = [[QTDeviceInfoRow alloc] initWithIdentifier:identifier title:title detail:detail symbolName:symbol copyValue:copyValue];
    for (NSMutableString *value in @[identifier, title, detail, symbol, copyValue]) [value setString:@"changed"];
    QTDeviceEqual(row.identifier, @"sample", "row copies identifier input");
    QTDeviceEqual(row.title, @"Title", "row copies title input");
    QTDeviceEqual(row.detail, @"Detail", "row copies detail input");
    QTDeviceEqual(row.symbolName, @"clock", "row copies symbol input");
    QTDeviceEqual(row.copyValue, @"Value", "row copies copy-value input");
    QTDeviceAssert([row copy] == row, "immutable row copy returns same snapshot");
    QTDeviceAssert(row.fields.count == 0, "legacy rows keep empty fields");
    NSMutableString *label = [@"Metric" mutableCopy], *value = [@"Reading" mutableCopy];
    NSMutableDictionary *field = [@{@"label": label, @"value": value} mutableCopy];
    NSMutableArray *fields = [NSMutableArray arrayWithObjects:field, @{@"label": @1}, nil];
    QTDeviceInfoRow *expanded = [[QTDeviceInfoRow alloc] initWithIdentifier:@"test" title:@"Test" detail:@"Detail" symbolName:@"cpu" copyValue:nil fields:fields];
    [label setString:@"changed"]; [value setString:@"changed"]; [field removeAllObjects]; [fields removeAllObjects];
    QTDeviceAssert(expanded.fields.count == 1 && ![expanded.fields isKindOfClass:NSMutableArray.class] && ![expanded.fields.firstObject isKindOfClass:NSMutableDictionary.class], "detailed fields are a filtered deep immutable snapshot");
    QTDeviceEqual(expanded.fields.firstObject[@"label"], @"Metric", "field label copied");
    QTDeviceEqual(expanded.fields.firstObject[@"value"], @"Reading", "field value copied");
    NSArray<NSString *> *keys = @[@"identifier", @"title", @"detail", @"symbolName", @"copyValue", @"fields"];
    for (NSString *key in keys) {
        NSString *setter = [NSString stringWithFormat:@"set%@%@:", [[key substringToIndex:1] uppercaseString], [key substringFromIndex:1]];
        QTDeviceAssert(![row respondsToSelector:NSSelectorFromString(setter)], "row exposes no mutable setter");
        BOOL rejected = NO;
        @try { [row setValue:@"bad" forKey:key]; }
        @catch (NSException *exception) { (void)exception; rejected = YES; }
        QTDeviceAssert(rejected, "row rejects direct KVC ivar mutation");
    }
}

static void QTDeviceTestModulesAndCallbacks(void) {
    QTDeviceInfoProvider *provider = [QTDeviceInfoProvider new];
    QTDeviceTestProbe *probe = [[QTDeviceTestProbe alloc] initHoldingFirst:NO];
    [provider qt_testSetCollectionObserver:^(BOOL beginning) { [probe observe:beginning]; }];
    __block NSUInteger callbacks = 0;
    __block BOOL mainCallbacks = YES;
    provider.onUpdate = ^{ callbacks++; mainCallbacks = mainCallbacks && NSThread.isMainThread; };
    QTDeviceAssert(provider.onUpdate != nil && !provider.active && provider.rows.count == 0, "provider starts inactive with empty snapshot");
    [provider refresh];
    [provider startWithModules:(QTDeviceInfoModule)(1UL << 20)];
    QTDevicePump(0.03);
    QTDeviceAssert(!provider.active && callbacks == 0 && probe.begins == 0, "inactive refresh and unknown-only mask do no work");
    NSArray<NSString *> *identifiers = @[@"charging", @"battery", @"cpu", @"memory", @"storage", @"thermal", @"networkIP", @"uptime", @"bluetooth"];
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        NSUInteger target = callbacks + 1;
        [provider startWithModules:(QTDeviceInfoModule)((1UL << i) | (1UL << 20))];
        QTDeviceAssert(provider.active && provider.rows.count == 0, "new module selection clears old snapshot immediately");
        QTDeviceAssert(QTDeviceWait(^BOOL { return callbacks == target; }, 5), "selected module callback arrives");
        QTDeviceAssert(provider.rows.count == 1, "one row per selected module; unknown bits ignored");
        QTDeviceInfoRow *row = provider.rows.firstObject;
        QTDeviceEqual(row.identifier, identifiers[i], "stable per-module identifier");
        QTDeviceAssert(row.title.length && row.detail.length && row.symbolName.length, "each selected row has complete display fields");
        if (i != 6) QTDeviceAssert(row.copyValue == nil, "only IP row may carry a copy value");
        else QTDeviceAssert([row.detail isEqualToString:@"暂不可用"] ? row.copyValue == nil : row.copyValue.length > 0, "IP copy availability matches successful local query");
        if (i == 2) {
            QTDeviceAssert([row.detail isEqualToString:@"采样中"] || [row.detail isEqualToString:@"暂不可用"], "provider CPU first sample never presents a made-up percentage");
            QTDeviceAssert(row.fields.count == 1 && [row.fields.firstObject[@"label"] isEqualToString:@"使用率"], "CPU shows usage only, without unavailable frequency");
        }
    }
    NSUInteger target = callbacks + 1;
    [provider startWithModules:(QTDeviceInfoModule)(QTDeviceInfoAll | (1UL << 20))];
    QTDeviceAssert(QTDeviceWait(^BOOL { return callbacks == target; }, 5), "all-module callback arrives");
    NSArray<QTDeviceInfoRow *> *snapshot = provider.rows;
    QTDeviceAssert(snapshot.count == 9 && ![snapshot isKindOfClass:NSMutableArray.class], "all rows are in an immutable snapshot array");
    for (NSUInteger i = 0; i < identifiers.count; i++) QTDeviceEqual(snapshot[i].identifier, identifiers[i], "all modules remain in defined bit order");
    QTDevicePump(0.06);
    QTDeviceAssert(callbacks == target && probe.begins == target, "collector has no automatic timer or repeated callback");
    provider.onUpdate = nil;
    NSUInteger priorEnds = probe.ends;
    [provider refresh];
    QTDeviceAssert(QTDeviceWait(^BOOL { return probe.ends == priorEnds + 1; }, 5), "refresh samples even without callback");
    QTDevicePump(0.03);
    QTDeviceAssert(provider.rows != snapshot && callbacks == target, "nil callback does not suppress new snapshot");
    [provider stop];
    QTDeviceAssert(!provider.active && provider.rows.count == 0 && callbacks == target, "stop clears without invoking callback");
    QTDeviceAssert(snapshot.count == 9, "previously retained snapshot survives stop unchanged");
    [provider refresh];
    QTDevicePump(0.03);
    QTDeviceAssert(probe.begins == priorEnds + 1 && mainCallbacks && probe.allOffMain && probe.maximumConcurrent == 1, "only worker samples and only main invokes callbacks");
}

static void QTDeviceTestCoalescing(void) {
    QTDeviceInfoProvider *provider = [QTDeviceInfoProvider new];
    QTDeviceTestProbe *probe = [[QTDeviceTestProbe alloc] initHoldingFirst:YES];
    [provider qt_testSetCollectionObserver:^(BOOL beginning) { [probe observe:beginning]; }];
    __block NSUInteger callbacks = 0;
    provider.onUpdate = ^{ callbacks++; };
    [provider startWithModules:QTDeviceInfoCPU];
    QTDeviceAssert(QTDeviceWait(^BOOL { return probe.begins == 1; }, 5), "first coalescing worker entered");
    for (NSUInteger i = 0; i < 100; i++) { [provider refresh]; [provider startWithModules:QTDeviceInfoCPU]; }
    QTDevicePump(0.02);
    QTDeviceAssert(probe.begins == 1 && callbacks == 0, "same-mask start and refresh coalesce while busy");
    [probe releaseFirst];
    QTDeviceAssert(QTDeviceWait(^BOOL { return callbacks == 1; }, 5), "coalesced sample accepted");
    QTDevicePump(0.04);
    QTDeviceAssert(probe.begins == 1 && probe.ends == 1, "coalesced refreshes create no backlog");
    [provider startWithModules:QTDeviceInfoCPU];
    QTDeviceAssert(QTDeviceWait(^BOOL { return callbacks == 2; }, 5), "same-mask start refreshes after idle");
    QTDeviceAssert(probe.begins == 2 && probe.maximumConcurrent == 1 && probe.allOffMain && !probe.timedOut, "serial CPU refresh does not block main");
    [provider stop];
}

static void QTDeviceTestStaleCompletion(void) {
    QTDeviceInfoProvider *provider = [QTDeviceInfoProvider new];
    QTDeviceTestProbe *probe = [[QTDeviceTestProbe alloc] initHoldingFirst:YES];
    [provider qt_testSetCollectionObserver:^(BOOL beginning) { [probe observe:beginning]; }];
    __block NSUInteger callbacks = 0;
    provider.onUpdate = ^{ callbacks++; };
    [provider startWithModules:QTDeviceInfoThermal];
    QTDeviceAssert(QTDeviceWait(^BOOL { return probe.begins == 1; }, 5), "stop test worker entered");
    [provider stop];
    [provider refresh];
    [probe releaseFirst];
    QTDeviceAssert(QTDeviceWait(^BOOL { return probe.ends == 1; }, 5), "stopped job allowed to finish");
    QTDevicePump(0.06);
    QTDeviceAssert(callbacks == 0 && !provider.active && provider.rows.count == 0 && probe.begins == 1, "late stopped completion is discarded");

    QTDeviceInfoProvider *changing = [QTDeviceInfoProvider new];
    QTDeviceTestProbe *changingProbe = [[QTDeviceTestProbe alloc] initHoldingFirst:YES];
    [changing qt_testSetCollectionObserver:^(BOOL beginning) { [changingProbe observe:beginning]; }];
    __block NSUInteger changingCallbacks = 0;
    changing.onUpdate = ^{ changingCallbacks++; };
    [changing startWithModules:QTDeviceInfoThermal];
    QTDeviceAssert(QTDeviceWait(^BOOL { return changingProbe.begins == 1; }, 5), "configuration test worker entered");
    for (NSUInteger i = 0; i < 100; i++) [changing startWithModules:(i % 2 ? QTDeviceInfoMemory : QTDeviceInfoStorage)];
    [changing startWithModules:QTDeviceInfoUptime];
    QTDeviceAssert(changing.rows.count == 0 && changingProbe.begins == 1, "new configurations replace pending selection, not worker jobs");
    [changingProbe releaseFirst];
    QTDeviceAssert(QTDeviceWait(^BOOL { return changingCallbacks == 1; }, 5), "newest configuration accepted after stale worker finishes");
    QTDevicePump(0.04);
    QTDeviceAssert(changingProbe.begins == 2 && changingProbe.ends == 2 && changing.rows.count == 1, "exactly one replacement sample; no stale callbacks or backlog");
    QTDeviceEqual(changing.rows.firstObject.identifier, @"uptime", "stale configuration cannot overwrite newest rows");
    QTDeviceAssert(changingProbe.maximumConcurrent == 1 && !changingProbe.timedOut, "configuration changes preserve one in-flight job");
    [changing stop];

    QTDeviceInfoProvider *restarting = [QTDeviceInfoProvider new];
    QTDeviceTestProbe *restartProbe = [[QTDeviceTestProbe alloc] initHoldingFirst:YES];
    [restarting qt_testSetCollectionObserver:^(BOOL beginning) { [restartProbe observe:beginning]; }];
    __block NSUInteger restartCallbacks = 0;
    restarting.onUpdate = ^{ restartCallbacks++; };
    [restarting startWithModules:QTDeviceInfoThermal];
    QTDeviceAssert(QTDeviceWait(^BOOL { return restartProbe.begins == 1; }, 5), "restart test worker entered");
    [restarting stop];
    [restarting startWithModules:QTDeviceInfoMemory];
    [restarting startWithModules:QTDeviceInfoMemory];
    [restarting refresh];
    QTDeviceAssert(restartProbe.begins == 1 && restarting.rows.count == 0, "stop/restart waits for old job, even with repeated start");
    [restartProbe releaseFirst];
    QTDeviceAssert(QTDeviceWait(^BOOL { return restartCallbacks == 1; }, 5), "restart receives only fresh completion");
    QTDevicePump(0.03);
    QTDeviceAssert(restartProbe.begins == 2 && restartProbe.maximumConcurrent == 1, "restart never overlaps old collection");
    QTDeviceEqual(restarting.rows.firstObject.identifier, @"memory", "restart result follows new module selection");
    [restarting startWithModules:0];
    QTDeviceAssert(!restarting.active && restarting.rows.count == 0 && restartCallbacks == 1, "empty mask is stop without callback");
}

static void QTDeviceTestBatteryLeaseAndDealloc(void) {
    UIDevice *device = UIDevice.currentDevice;
    BOOL original = device.isBatteryMonitoringEnabled;
    for (NSUInteger enabled = 0; enabled < 2; enabled++) {
        // This is UIDevice's per-process monitoring flag, not a persisted system preference.
        device.batteryMonitoringEnabled = enabled != 0;
        QTDeviceInfoProvider *first = [QTDeviceInfoProvider new], *second = [QTDeviceInfoProvider new];
        [first startWithModules:QTDeviceInfoBattery];
        [second startWithModules:QTDeviceInfoCharging];
        QTDeviceAssert(device.isBatteryMonitoringEnabled, "battery monitoring acquired for overlapping providers");
        [first stop];
        QTDeviceAssert(device.isBatteryMonitoringEnabled, "one provider cannot disable another's battery monitoring");
        [second startWithModules:QTDeviceInfoThermal];
        QTDeviceAssert(device.isBatteryMonitoringEnabled == (enabled != 0), "switching away from battery restores original monitoring");
        [second stop];
    }
    device.batteryMonitoringEnabled = NO;
    QTDeviceTestProbe *probe = [[QTDeviceTestProbe alloc] initHoldingFirst:YES];
    __block NSUInteger callbacks = 0;
    __weak QTDeviceInfoProvider *weakProvider;
    @autoreleasepool {
        QTDeviceInfoProvider *provider = [QTDeviceInfoProvider new];
        weakProvider = provider;
        [provider qt_testSetCollectionObserver:^(BOOL beginning) { [probe observe:beginning]; }];
        provider.onUpdate = ^{ callbacks++; };
        [provider startWithModules:QTDeviceInfoBattery];
        QTDeviceAssert(QTDeviceWait(^BOOL { return probe.begins == 1; }, 5), "deallocation test worker entered");
        QTDeviceAssert(device.isBatteryMonitoringEnabled, "battery monitoring active before dealloc");
        provider = nil;
    }
    QTDeviceAssert(weakProvider == nil && !device.isBatteryMonitoringEnabled, "worker does not retain provider; dealloc restores monitoring");
    [probe releaseFirst];
    QTDeviceAssert(QTDeviceWait(^BOOL { return probe.ends == 1; }, 5), "orphaned worker finishes safely");
    QTDevicePump(0.03);
    QTDeviceAssert(callbacks == 0 && !probe.timedOut, "deallocated provider receives no late callback");
    device.batteryMonitoringEnabled = original;
}

static void QTDeviceTestReentrantCallback(void) {
    QTDeviceInfoProvider *provider = [QTDeviceInfoProvider new];
    __weak QTDeviceInfoProvider *weakProvider = provider;
    __block NSUInteger callbacks = 0;
    provider.onUpdate = ^{
        callbacks++;
        QTDeviceInfoProvider *strongProvider = weakProvider;
        if (callbacks == 1) {
            [strongProvider stop];
            [strongProvider startWithModules:QTDeviceInfoUptime];
        }
    };
    [provider startWithModules:QTDeviceInfoThermal];
    QTDeviceAssert(QTDeviceWait(^BOOL { return callbacks == 2; }, 5), "callback can stop/restart without lost refresh");
    QTDeviceEqual(provider.rows.firstObject.identifier, @"uptime", "reentrant restart owns final snapshot");
    QTDevicePump(0.03);
    QTDeviceAssert(callbacks == 2, "reentrant restart creates no extra callback");
    [provider stop];
}

int main(void) {
    @autoreleasepool {
        QTDeviceAssert(NSThread.isMainThread, "test API calls run on main");
        QTDeviceTestFormatting();
        QTDeviceTestDetailedBattery();
        QTDeviceTestBluetooth();
        QTDeviceTestCPU();
        QTDeviceTestUptime();
        QTDeviceTestNetworkFiltering();
        QTDeviceTestImmutableRows();
        QTDeviceTestModulesAndCallbacks();
        QTDeviceTestCoalescing();
        QTDeviceTestStaleCompletion();
        QTDeviceTestBatteryLeaseAndDealloc();
        QTDeviceTestReentrantCallback();
        printf("DeviceInfoTests passed: %lu assertions; no sampled values logged.\n", (unsigned long)QTDeviceAssertionCount);
    }
    return 0;
}

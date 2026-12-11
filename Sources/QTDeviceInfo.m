#import "QTDeviceInfo.h"
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <mach/mach_time.h>
#import <sys/mount.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <arpa/inet.h>
#import <math.h>
#import <stdint.h>
#import <stddef.h>
#import <string.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const QTDeviceUnavailable = @"暂不可用";
static NSString *const QTDeviceSampling = @"采样中";

@interface QTDeviceInfoRow ()
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title
                            detail:(NSString *)detail symbolName:(NSString *)symbolName
                         copyValue:(nullable NSString *)copyValue;
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title
                            detail:(NSString *)detail symbolName:(NSString *)symbolName
                         copyValue:(nullable NSString *)copyValue fields:(NSArray<NSDictionary<NSString *, NSString *> *> *)fields;
@end

@implementation QTDeviceInfoRow
+ (BOOL)accessInstanceVariablesDirectly { return NO; }
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title
                            detail:(NSString *)detail symbolName:(NSString *)symbolName
                         copyValue:(NSString *)copyValue {
    return [self initWithIdentifier:identifier title:title detail:detail symbolName:symbolName copyValue:copyValue fields:@[]];
}
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title
                            detail:(NSString *)detail symbolName:(NSString *)symbolName
                         copyValue:(NSString *)copyValue fields:(NSArray<NSDictionary<NSString *, NSString *> *> *)fields {
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _title = [title copy];
        _detail = [detail copy];
        _symbolName = [symbolName copy];
        _copyValue = [copyValue copy];
        NSMutableArray *snapshot = [NSMutableArray array];
        for (NSDictionary *field in fields) {
            if (![field isKindOfClass:NSDictionary.class] || ![field[@"label"] isKindOfClass:NSString.class] ||
                ![field[@"value"] isKindOfClass:NSString.class]) continue;
            [snapshot addObject:@{@"label": [field[@"label"] copy], @"value": [field[@"value"] copy]}];
        }
        _fields = [snapshot copy];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
@end

typedef struct {
    BOOL valid;
    uint64_t user, system, nice, idle;
} QTDeviceCPUTicks;

typedef struct {
    NSInteger state;
    double level;
} QTDeviceBatterySnapshot;

@interface QTDeviceInfoSample : NSObject
@property (nonatomic, copy) NSArray<QTDeviceInfoRow *> *rows;
@property (nonatomic) QTDeviceCPUTicks cpu;
@end
@implementation QTDeviceInfoSample
@end

static NSString *QTDeviceChargingDetail(NSInteger state) {
    switch (state) {
        case UIDeviceBatteryStateUnplugged: return @"未充电";
        case UIDeviceBatteryStateCharging: return @"充电中";
        case UIDeviceBatteryStateFull: return @"已充满";
        default: return QTDeviceUnavailable;
    }
}

static NSString *QTDeviceBatteryDetail(double level) {
    if (!isfinite(level) || level < 0 || level > 1) return QTDeviceUnavailable;
    return [NSString stringWithFormat:@"%.0f%%", round(level * 100.0)];
}

static NSString *QTDeviceByteDetail(uint64_t bytes) {
    if (bytes < 1024) return [NSString stringWithFormat:@"%llu B", (unsigned long long)bytes];
    static NSString *const units[] = {@"KiB", @"MiB", @"GiB", @"TiB", @"PiB", @"EiB"};
    long double value = (long double)bytes / 1024.0L;
    NSUInteger unit = 0;
    while (value >= 1024.0L && unit < 5) { value /= 1024.0L; unit++; }
    return [NSString stringWithFormat:@"%.1f %@", (double)value, units[unit]];
}

static BOOL QTDeviceMultiply(uint64_t count, uint64_t size, uint64_t *result) {
    if (size == 0 || count > UINT64_MAX / size) return NO;
    *result = count * size;
    return YES;
}

static NSString *QTDeviceCapacityDetail(uint64_t available, uint64_t total, BOOL valid, BOOL memory) {
    if (!valid || total == 0 || available > total) return QTDeviceUnavailable;
    return [NSString stringWithFormat:@"%@ %@ / 总计 %@", memory ? @"空闲" : @"可用",
            QTDeviceByteDetail(available), QTDeviceByteDetail(total)];
}

static NSString *QTDeviceMemoryDetail(uint64_t freePages, uint64_t pageSize, uint64_t total, BOOL valid) {
    uint64_t freeBytes = 0;
    if (!valid || !QTDeviceMultiply(freePages, pageSize, &freeBytes)) return QTDeviceUnavailable;
    return QTDeviceCapacityDetail(freeBytes, total, YES, YES);
}

static NSString *QTDeviceStorageDetail(uint64_t availableBlocks, uint64_t totalBlocks,
                                     uint64_t blockSize, BOOL valid) {
    uint64_t available = 0, total = 0;
    if (!valid || !QTDeviceMultiply(availableBlocks, blockSize, &available) ||
        !QTDeviceMultiply(totalBlocks, blockSize, &total)) return QTDeviceUnavailable;
    return QTDeviceCapacityDetail(available, total, YES, NO);
}

static NSString *QTDeviceCPUDetail(QTDeviceCPUTicks current, QTDeviceCPUTicks previous) {
    if (!current.valid) return QTDeviceUnavailable;
    // Counter rollback/wrap is a new baseline, never a fabricated 0% or a huge spike.
    if (!previous.valid || current.user < previous.user || current.system < previous.system ||
        current.nice < previous.nice || current.idle < previous.idle) return QTDeviceSampling;
    long double busy = (long double)(current.user - previous.user) +
                       (long double)(current.system - previous.system) +
                       (long double)(current.nice - previous.nice);
    long double total = busy + (long double)(current.idle - previous.idle);
    if (total <= 0) return QTDeviceSampling;
    return [NSString stringWithFormat:@"%.1f%%", (double)(100.0L * busy / total)];
}

static NSString *QTDeviceThermalDetail(NSInteger state) {
    switch (state) {
        case NSProcessInfoThermalStateNominal: return @"正常";
        case NSProcessInfoThermalStateFair: return @"轻度热压力";
        case NSProcessInfoThermalStateSerious: return @"严重热压力";
        case NSProcessInfoThermalStateCritical: return @"临界热压力";
        default: return QTDeviceUnavailable;
    }
}

static long double QTDeviceContinuousSeconds(uint64_t ticks, uint32_t numerator, uint32_t denominator) {
    if (numerator == 0 || denominator == 0) return -1;
    // Convert before multiplying: long uptimes must not overflow uint64_t nanoseconds.
    return (long double)ticks * numerator / denominator / 1000000000.0L;
}

static NSString *QTDeviceUptimeDetail(long double seconds) {
    if (!isfinite(seconds) || seconds < 0 || seconds >= (long double)UINT64_MAX) return QTDeviceUnavailable;
    uint64_t whole = (uint64_t)floorl(seconds);
    uint64_t days = whole / 86400, hours = whole / 3600 % 24;
    uint64_t minutes = whole / 60 % 60, remainder = whole % 60;
    NSString *clock = [NSString stringWithFormat:@"%02llu:%02llu:%02llu", (unsigned long long)hours,
                       (unsigned long long)minutes, (unsigned long long)remainder];
    return days ? [NSString stringWithFormat:@"%llu 天 %@", (unsigned long long)days, clock] : clock;
}

static BOOL QTDeviceAcceptInterface(const char *name, unsigned int flags) {
    if (!name || (flags & (IFF_UP | IFF_RUNNING)) != (IFF_UP | IFF_RUNNING) || (flags & IFF_LOOPBACK)) return NO;
    const char *suffix = NULL;
    if (strncmp(name, "en", 2) == 0) suffix = name + 2;
    else if (strncmp(name, "pdp_ip", 6) == 0) suffix = name + 6;
    if (!suffix || *suffix == '\0') return NO;
    for (; *suffix; suffix++) if (*suffix < '0' || *suffix > '9') return NO;
    return YES;
}

static BOOL QTDeviceAcceptIPv4(struct in_addr address) {
    uint32_t value = ntohl(address.s_addr);
    return value != INADDR_ANY && value != INADDR_BROADCAST && (value >> 24) != 127 && !IN_MULTICAST(value);
}

static NSString *QTDeviceLocalAddress(const struct sockaddr *address, const char *interfaceName) {
    if (!address) return nil;
    char buffer[INET6_ADDRSTRLEN] = {0};
    if (address->sa_family == AF_INET) {
        const struct sockaddr_in *ipv4 = (const struct sockaddr_in *)address;
        if (!QTDeviceAcceptIPv4(ipv4->sin_addr) || !inet_ntop(AF_INET, &ipv4->sin_addr, buffer, sizeof(buffer))) return nil;
    } else if (address->sa_family == AF_INET6) {
        const struct sockaddr_in6 *ipv6 = (const struct sockaddr_in6 *)address;
        if (IN6_IS_ADDR_UNSPECIFIED(&ipv6->sin6_addr) || IN6_IS_ADDR_LOOPBACK(&ipv6->sin6_addr) ||
            IN6_IS_ADDR_MULTICAST(&ipv6->sin6_addr)) return nil;
        if (IN6_IS_ADDR_V4MAPPED(&ipv6->sin6_addr)) {
            struct in_addr mapped;
            memcpy(&mapped, &ipv6->sin6_addr.s6_addr[12], sizeof(mapped));
            if (!QTDeviceAcceptIPv4(mapped)) return nil;
        }
        if (!inet_ntop(AF_INET6, &ipv6->sin6_addr, buffer, sizeof(buffer))) return nil;
        if (IN6_IS_ADDR_LINKLOCAL(&ipv6->sin6_addr) || ipv6->sin6_scope_id != 0) {
            if (!interfaceName || !*interfaceName) return nil;
            return [NSString stringWithFormat:@"%s%%%s", buffer, interfaceName];
        }
    } else {
        return nil; // Never inspect AF_LINK, MAC addresses or ifa_data.
    }
    return [NSString stringWithUTF8String:buffer];
}

static void QTDeviceCollectLocalIPs(NSString **detail, NSString **copyValue) {
    *detail = QTDeviceUnavailable;
    *copyValue = nil;
    struct ifaddrs *head = NULL;
    if (getifaddrs(&head) != 0) return;
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *addresses = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (const struct ifaddrs *entry = head; entry; entry = entry->ifa_next) {
        if (!QTDeviceAcceptInterface(entry->ifa_name, entry->ifa_flags)) continue;
        NSString *address = QTDeviceLocalAddress(entry->ifa_addr, entry->ifa_name);
        NSString *name = [NSString stringWithUTF8String:entry->ifa_name];
        if (!address || !name) continue;
        NSString *key = [NSString stringWithFormat:@"%@/%@", name, address];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        [addresses addObject:@{@"name": name, @"address": address,
                               @"family": entry->ifa_addr->sa_family == AF_INET ? @"4" : @"6"}];
    }
    freeifaddrs(head);
    [addresses sortUsingComparator:^NSComparisonResult(NSDictionary *left, NSDictionary *right) {
        NSComparisonResult result = [left[@"name"] compare:right[@"name"]];
        if (result == NSOrderedSame) result = [left[@"family"] compare:right[@"family"]];
        if (result == NSOrderedSame) result = [left[@"address"] compare:right[@"address"]];
        return result;
    }];
    if (addresses.count == 0) return;
    NSMutableArray<NSString *> *lines = [NSMutableArray array], *values = [NSMutableArray array];
    for (NSDictionary *entry in addresses) {
        [lines addObject:[NSString stringWithFormat:@"%@ · %@", entry[@"name"], entry[@"address"]]];
        if (![values containsObject:entry[@"address"]]) [values addObject:entry[@"address"]];
    }
    *detail = [lines componentsJoinedByString:@"\n"];
    *copyValue = [values componentsJoinedByString:@"\n"];
}

static QTDeviceCPUTicks QTDeviceReadCPU(host_t host) {
    QTDeviceCPUTicks ticks = {0};
    host_cpu_load_info_data_t info = {0};
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    if (!MACH_PORT_VALID(host) || host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count) != KERN_SUCCESS ||
        count < HOST_CPU_LOAD_INFO_COUNT) return ticks;
    ticks.valid = YES;
    ticks.user = info.cpu_ticks[CPU_STATE_USER];
    ticks.system = info.cpu_ticks[CPU_STATE_SYSTEM];
    ticks.nice = info.cpu_ticks[CPU_STATE_NICE];
    ticks.idle = info.cpu_ticks[CPU_STATE_IDLE];
    return ticks;
}

static NSString *QTDeviceReadMemory(host_t host) {
    vm_statistics64_data_t info = {0};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    vm_size_t pageSize = 0;
    // Only free_count is used. Inactive, compressed and purgeable pages are NOT called free.
    BOOL valid = MACH_PORT_VALID(host) && host_page_size(host, &pageSize) == KERN_SUCCESS &&
        host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&info, &count) == KERN_SUCCESS &&
        (size_t)count * sizeof(integer_t) >= offsetof(vm_statistics64_data_t, free_count) + sizeof(info.free_count);
    return QTDeviceMemoryDetail(info.free_count, pageSize, NSProcessInfo.processInfo.physicalMemory, valid);
}

static NSString *QTDeviceReadStorage(void) {
    // The host's runtime home is on its data volume; never persist a resolved bootstrap path.
    const char *home = NSHomeDirectory().fileSystemRepresentation;
    struct statfs info = {0};
    if (!home || statfs(home, &info) != 0 || info.f_bsize == 0) return QTDeviceUnavailable;
    // f_bavail is available to an unprivileged user, not f_bfree and not purgeable estimates.
    return QTDeviceStorageDetail(info.f_bavail, info.f_blocks, info.f_bsize, YES);
}

static void QTDeviceAppendRow(NSMutableArray<QTDeviceInfoRow *> *rows, NSString *identifier, NSString *title,
                              NSString *detail, NSString *symbol, NSString *copyValue) {
    [rows addObject:[[QTDeviceInfoRow alloc] initWithIdentifier:identifier title:title detail:detail
                                                  symbolName:symbol copyValue:copyValue]];
}

static NSDictionary *QTDeviceReadBatteryRegistry(void) {
    // Resolve only read functions. No IOServiceOpen, user client or registry writes.
    static void *library;
    static CFMutableDictionaryRef (*matching)(const char *);
    static unsigned int (*service)(mach_port_t, CFDictionaryRef);
    static kern_return_t (*properties)(unsigned int, CFMutableDictionaryRef *, CFAllocatorRef, unsigned int);
    static kern_return_t (*releaseObject)(unsigned int);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
        if (!library) return;
        matching = dlsym(library, "IOServiceMatching");
        service = dlsym(library, "IOServiceGetMatchingService");
        properties = dlsym(library, "IORegistryEntryCreateCFProperties");
        releaseObject = dlsym(library, "IOObjectRelease");
    });
    if (!matching || !service || !properties || !releaseObject) return @{};
    unsigned int entry = service(MACH_PORT_NULL, matching("AppleSmartBattery"));
    if (!entry) return @{};
    CFMutableDictionaryRef result = NULL;
    kern_return_t status = properties(entry, &result, kCFAllocatorDefault, 0);
    releaseObject(entry);
    id value = CFBridgingRelease(result);
    return status == KERN_SUCCESS && [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSNumber *QTDeviceNumber(NSDictionary *data, NSString *key, double minimum, double maximum) {
    id value = data[key];
    if (![value isKindOfClass:NSNumber.class]) return nil;
    // CFBoolean is not a physical measurement (but remains valid for boolean keys).
    if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() &&
        ![key isEqualToString:@"ExternalConnected"] && ![key isEqualToString:@"IsWireless"]) return nil;
    double number = [value doubleValue];
    return isfinite(number) && number >= minimum && number <= maximum ? value : nil;
}
static NSDictionary *QTDeviceField(NSString *label, NSString *value) {
    return @{@"label": label, @"value": value ?: QTDeviceUnavailable};
}
static NSString *QTDeviceNumberText(NSNumber *number, NSString *format) {
    return number ? [NSString stringWithFormat:format, number.doubleValue] : QTDeviceUnavailable;
}
static NSArray *QTDeviceBatteryFields(NSDictionary *data, QTDeviceBatterySnapshot battery, BOOL charging) {
    NSDictionary *adapter = [data[@"AdapterDetails"] isKindOfClass:NSDictionary.class] ? data[@"AdapterDetails"] : @{};
    NSNumber *voltage = QTDeviceNumber(data, @"Voltage", 1, 30000);
    NSNumber *current = QTDeviceNumber(data, @"InstantAmperage", -30000, 30000) ?: QTDeviceNumber(data, @"Amperage", -30000, 30000);
    // Some registry versions expose the signed 32-bit current wrapped in an unsigned number.
    if (!current) {
        NSNumber *raw = QTDeviceNumber(data, @"Amperage", 2147483648.0, 4294967295.0);
        if (raw) { int32_t signedValue = (int32_t)raw.unsignedIntValue; if (signedValue >= -30000 && signedValue <= 30000) current = @(signedValue); }
    }
    if (charging) {
        NSNumber *external = QTDeviceNumber(data, @"ExternalConnected", 0, 1);
        NSNumber *wireless = QTDeviceNumber(adapter, @"IsWireless", 0, 1);
        NSString *method = !external ? QTDeviceUnavailable : !external.boolValue ? @"未连接电源" :
            !wireless ? QTDeviceUnavailable : wireless.boolValue ? @"无线充电" : @"有线充电";
        NSNumber *watts = external.boolValue ? QTDeviceNumber(adapter, @"Watts", 0.01, 1000) : nil;
        NSString *power = voltage && current ? [NSString stringWithFormat:@"%+.2f W（电池侧）", voltage.doubleValue * current.doubleValue / 1e6] : QTDeviceUnavailable;
        return @[QTDeviceField(@"功率", watts ? [NSString stringWithFormat:@"%.1f W（适配器额定）", watts.doubleValue] : QTDeviceUnavailable),
                 QTDeviceField(@"方式", method), QTDeviceField(@"实测", power),
                 QTDeviceField(@"电压", voltage ? [NSString stringWithFormat:@"%.3f V（电池）", voltage.doubleValue / 1000] : QTDeviceUnavailable)];
    }
    NSNumber *temperature = QTDeviceNumber(data, @"Temperature", -2000, 10000);
    NSNumber *cycles = QTDeviceNumber(data, @"CycleCount", 0, 100000);
    NSNumber *design = QTDeviceNumber(data, @"DesignCapacity", 1, 100000);
    NSNumber *full = QTDeviceNumber(data, @"AppleRawMaxCapacity", 1, 100000);
    NSString *health = full && design ? [NSString stringWithFormat:@"%.0f%%（容量比估算）", full.doubleValue / design.doubleValue * 100] : QTDeviceUnavailable;
    NSString *capacity = full && design ? [NSString stringWithFormat:@"%.0f / %.0f mAh（满充/设计）", full.doubleValue, design.doubleValue] : QTDeviceUnavailable;
    return @[QTDeviceField(@"电量", QTDeviceBatteryDetail(battery.level)), QTDeviceField(@"健康", health),
             QTDeviceField(@"温度", temperature ? [NSString stringWithFormat:@"%.1f °C", temperature.doubleValue / 100] : QTDeviceUnavailable),
             QTDeviceField(@"循环", QTDeviceNumberText(cycles, @"%.0f 次")),
             QTDeviceField(@"电流", QTDeviceNumberText(current, @"%+.0f mA")), QTDeviceField(@"容量", capacity)];
}
// Only allow no-argument getters with checked return ABI; never invoke a setter or scan.
static id QTDeviceGetter(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != 2) return nil;
    @try {
        NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
        invocation.target = object; invocation.selector = selector;
        const char *type = signature.methodReturnType;
        if (strcmp(type, @encode(id)) == 0) {
            [invocation invoke]; __unsafe_unretained id result = nil; [invocation getReturnValue:&result]; return result;
        }
        // Scalar encodings differ between framework releases; preserve the actual ABI.
#define QT_READ_SCALAR(code, scalar) if (strcmp(type, code) == 0) { scalar result = 0; [invocation invoke]; [invocation getReturnValue:&result]; return @(result); }
        QT_READ_SCALAR("B", bool)
        QT_READ_SCALAR("c", signed char)
        QT_READ_SCALAR("C", unsigned char)
        QT_READ_SCALAR("s", short)
        QT_READ_SCALAR("S", unsigned short)
        QT_READ_SCALAR("i", int)
        QT_READ_SCALAR("I", unsigned int)
        QT_READ_SCALAR("l", long)
        QT_READ_SCALAR("L", unsigned long)
        QT_READ_SCALAR("q", long long)
        QT_READ_SCALAR("Q", unsigned long long)
#undef QT_READ_SCALAR
    } @catch (NSException *exception) { (void)exception; }
    return nil;
}
static id QTDeviceBluetoothController(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ dlopen("/System/Library/PrivateFrameworks/BatteryCenter.framework/BatteryCenter", RTLD_LAZY | RTLD_LOCAL); });
    id controller = QTDeviceGetter(NSClassFromString(@"BCBatteryDeviceController"), @"_sharedPowerSourceController");
    if (!controller) controller = QTDeviceGetter(NSClassFromString(@"BCBatteryDeviceController"), @"sharedInstance");
    return controller;
}
static NSArray *QTDeviceBluetoothFieldsFromDevices(id devices) {
    if (![devices isKindOfClass:NSArray.class]) return @[QTDeviceField(@"设备电量", QTDeviceUnavailable)];
    NSMutableArray *fields = [NSMutableArray array];
    for (id device in devices) {
        // The collection already means connected; a missing optional getter is not disconnection.
        NSNumber *internal = QTDeviceGetter(device, @"isInternal");
        NSNumber *connected = QTDeviceGetter(device, @"isConnected");
        NSNumber *fake = QTDeviceGetter(device, @"isFake");
        if (![internal isKindOfClass:NSNumber.class] || internal.boolValue ||
            ([connected isKindOfClass:NSNumber.class] && !connected.boolValue) || [fake boolValue]) continue;
        id name = QTDeviceGetter(device, @"name");
        id percentage = QTDeviceGetter(device, @"percentCharge");
        NSNumber *valid = QTDeviceNumber(@{@"percent": percentage ?: NSNull.null}, @"percent", 0, 100);
        [fields addObject:QTDeviceField([name isKindOfClass:NSString.class] && [name length] ? name : @"未命名配件", QTDeviceNumberText(valid, @"%.0f%%"))];
    }
    return fields.count ? [fields copy] : @[QTDeviceField(@"设备电量", @"无已连接且上报电量的设备")];
}
static void QTDeviceAppendFieldsRow(NSMutableArray *rows, NSString *identifier, NSString *title,
                                     NSString *detail, NSString *symbol, NSArray *fields) {
    [rows addObject:[[QTDeviceInfoRow alloc] initWithIdentifier:identifier title:title detail:detail symbolName:symbol copyValue:nil fields:fields]];
}

static QTDeviceInfoSample *QTDeviceCollectSample(QTDeviceInfoModule modules, QTDeviceBatterySnapshot battery,
                                                QTDeviceCPUTicks previous, NSArray *bluetooth) {
    QTDeviceInfoSample *sample = [QTDeviceInfoSample new];
    NSMutableArray<QTDeviceInfoRow *> *rows = [NSMutableArray array];
    host_t host = (modules & (QTDeviceInfoCPU | QTDeviceInfoMemory)) ? mach_host_self() : MACH_PORT_NULL;
    NSDictionary *registry = (modules & (QTDeviceInfoCharging | QTDeviceInfoBattery)) ? QTDeviceReadBatteryRegistry() : @{};
    if (modules & QTDeviceInfoCharging) QTDeviceAppendFieldsRow(rows, @"charging", @"充电信息", QTDeviceChargingDetail(battery.state), @"bolt.fill", QTDeviceBatteryFields(registry, battery, YES));
    if (modules & QTDeviceInfoBattery) QTDeviceAppendFieldsRow(rows, @"battery", @"电池信息", QTDeviceBatteryDetail(battery.level), @"battery.100", QTDeviceBatteryFields(registry, battery, NO));
    if (modules & QTDeviceInfoCPU) {
        sample.cpu = QTDeviceReadCPU(host);
        NSString *usage = QTDeviceCPUDetail(sample.cpu, previous);
        QTDeviceAppendFieldsRow(rows, @"cpu", @"CPU", usage, @"cpu", @[QTDeviceField(@"使用率", usage)]);
    }
    if (modules & QTDeviceInfoMemory) QTDeviceAppendRow(rows, @"memory", @"内存", QTDeviceReadMemory(host), @"memorychip", nil);
    if (MACH_PORT_VALID(host)) mach_port_deallocate(mach_task_self(), host);
    if (modules & QTDeviceInfoStorage) QTDeviceAppendRow(rows, @"storage", @"存储", QTDeviceReadStorage(), @"internaldrive", nil);
    if (modules & QTDeviceInfoThermal) QTDeviceAppendRow(rows, @"thermal", @"系统热状态", QTDeviceThermalDetail(NSProcessInfo.processInfo.thermalState), @"thermometer.medium", nil);
    if (modules & QTDeviceInfoNetworkIP) {
        NSString *detail = nil, *copyValue = nil;
        QTDeviceCollectLocalIPs(&detail, &copyValue);
        QTDeviceAppendRow(rows, @"networkIP", @"本地 IP", detail, @"network", copyValue);
    }
    if (modules & QTDeviceInfoUptime) {
        mach_timebase_info_data_t timebase = {0};
        long double seconds = mach_timebase_info(&timebase) == KERN_SUCCESS
            ? QTDeviceContinuousSeconds(mach_continuous_time(), timebase.numer, timebase.denom) : -1;
        // mach_continuous_time advances while asleep; NSProcessInfo.systemUptime does not.
        QTDeviceAppendRow(rows, @"uptime", @"运行时间（含睡眠）", QTDeviceUptimeDetail(seconds), @"clock", nil);
    }
    if (modules & QTDeviceInfoBluetooth) QTDeviceAppendFieldsRow(rows, @"bluetooth", @"蓝牙设备电量", bluetooth.firstObject[@"value"] ?: QTDeviceUnavailable, @"headphones", bluetooth);
    sample.rows = rows;
    return sample;
}

// Main-thread shared lease: overlapping providers must not disable one another's monitoring.
static NSUInteger QTDeviceBatteryLeaseCount = 0;
static BOOL QTDeviceBatteryWasEnabled = NO;

static void QTDeviceAcquireBatteryMonitoring(void) {
    NSCAssert(NSThread.isMainThread, @"Battery monitoring must be accessed on main");
    if (QTDeviceBatteryLeaseCount++ == 0) {
        UIDevice *device = UIDevice.currentDevice;
        QTDeviceBatteryWasEnabled = device.isBatteryMonitoringEnabled;
        if (!QTDeviceBatteryWasEnabled) device.batteryMonitoringEnabled = YES;
    }
}

static void QTDeviceReleaseBatteryMonitoring(void) {
    NSCAssert(NSThread.isMainThread, @"Battery monitoring must be accessed on main");
    if (QTDeviceBatteryLeaseCount == 0) return;
    if (--QTDeviceBatteryLeaseCount == 0) UIDevice.currentDevice.batteryMonitoringEnabled = QTDeviceBatteryWasEnabled;
}

// BatteryCenter starts power-source reporting when the first observer is added.
// A separate token avoids a controller -> provider retain cycle; periodic refresh reads updates.
@interface QTDeviceBluetoothObserver : NSObject
@property (nonatomic, strong) id controller;
- (instancetype)initWithController:(id)controller;
@end
@implementation QTDeviceBluetoothObserver
- (instancetype)initWithController:(id)controller {
    if ((self = [super init])) {
        SEL add = NSSelectorFromString(@"addBatteryDeviceObserver:queue:");
        SEL remove = NSSelectorFromString(@"removeBatteryDeviceObserver:");
        NSMethodSignature *a = [controller methodSignatureForSelector:add];
        NSMethodSignature *r = [controller methodSignatureForSelector:remove];
        if (a.numberOfArguments == 4 && r.numberOfArguments == 3 &&
            strcmp(a.methodReturnType, "v") == 0 && strcmp(r.methodReturnType, "v") == 0 &&
            strcmp([a getArgumentTypeAtIndex:2], "@") == 0 && strcmp([a getArgumentTypeAtIndex:3], "@") == 0 &&
            strcmp([r getArgumentTypeAtIndex:2], "@") == 0) {
            _controller = controller;
            ((void (*)(id, SEL, id, id))objc_msgSend)(controller, add, self, dispatch_get_main_queue());
        }
    }
    return self;
}
- (void)connectedDevicesDidChange:(id)devices { (void)devices; }
- (void)invalidate {
    id controller = _controller;
    _controller = nil;
    if (controller) ((void (*)(id, SEL, id))objc_msgSend)(controller, NSSelectorFromString(@"removeBatteryDeviceObserver:"), self);
}
@end

@implementation QTDeviceInfoProvider {
    QTDeviceBluetoothObserver *_bluetoothObserver;
    dispatch_queue_t _collectionQueue;
    NSArray<QTDeviceInfoRow *> *_rows;
    void (^_onUpdate)(void);
    BOOL _active, _inFlight, _pendingStart, _ownsBatteryLease;
    QTDeviceInfoModule _modules;
    uint64_t _generation;
    QTDeviceCPUTicks _cpuBaseline;
#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
    void (^_testCollectionObserver)(BOOL beginning);
#endif
}

- (instancetype)init {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    if ((self = [super init])) {
        _rows = @[];
        dispatch_queue_attr_t attributes = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        _collectionQueue = dispatch_queue_create("com.mowang.quicktimefestival.device-info", attributes);
    }
    return self;
}

- (NSArray<QTDeviceInfoRow *> *)rows {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    return _rows;
}
- (BOOL)active {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    return _active;
}
- (void (^)(void))onUpdate {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    return _onUpdate;
}
- (void)setOnUpdate:(void (^)(void))onUpdate {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    _onUpdate = [onUpdate copy];
}

- (void)startWithModules:(QTDeviceInfoModule)modules {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    modules &= QTDeviceInfoAll;
    if (!modules) { [self stop]; return; }
    if (_active && modules == _modules) { [self refresh]; return; }
    _generation++;
    _modules = modules;
    _active = YES;
    if ((modules & QTDeviceInfoBluetooth) && !_bluetoothObserver)
        _bluetoothObserver = [[QTDeviceBluetoothObserver alloc] initWithController:QTDeviceBluetoothController()];
    else if (!(modules & QTDeviceInfoBluetooth)) { [_bluetoothObserver invalidate]; _bluetoothObserver = nil; }
    _rows = @[];
    _cpuBaseline = (QTDeviceCPUTicks){0};
    BOOL needsBattery = (modules & (QTDeviceInfoCharging | QTDeviceInfoBattery)) != 0;
    if (needsBattery && !_ownsBatteryLease) { QTDeviceAcquireBatteryMonitoring(); _ownsBatteryLease = YES; }
    else if (!needsBattery && _ownsBatteryLease) { QTDeviceReleaseBatteryMonitoring(); _ownsBatteryLease = NO; }
    if (_inFlight) _pendingStart = YES; // Only the newest configuration, never a refresh backlog.
    else [self refresh];
}

- (void)stop {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    _generation++;
    _active = NO;
    [_bluetoothObserver invalidate]; _bluetoothObserver = nil;
    _modules = 0;
    _rows = @[];
    _cpuBaseline = (QTDeviceCPUTicks){0};
    _pendingStart = NO;
    // _inFlight stays set until its completion: stop/start cannot schedule a second job.
    if (_ownsBatteryLease) { QTDeviceReleaseBatteryMonitoring(); _ownsBatteryLease = NO; }
}

- (void)refresh {
    NSAssert(NSThread.isMainThread, @"QTDeviceInfoProvider is a main-thread API");
    if (!_active || _inFlight) return;
    _inFlight = YES;
    _pendingStart = NO;
    uint64_t generation = _generation;
    QTDeviceInfoModule modules = _modules;
    QTDeviceCPUTicks previous = _cpuBaseline;
    QTDeviceBatterySnapshot battery = {UIDeviceBatteryStateUnknown, -1};
    if (_ownsBatteryLease) {
        UIDevice *device = UIDevice.currentDevice;
        battery.state = device.batteryState;
        battery.level = device.batteryLevel;
    }
    NSArray *bluetooth = (modules & QTDeviceInfoBluetooth) ? QTDeviceBluetoothFieldsFromDevices(QTDeviceGetter(_bluetoothObserver.controller, @"connectedDevices")) : @[];
#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
    void (^observer)(BOOL) = [_testCollectionObserver copy];
#endif
    __weak QTDeviceInfoProvider *weakSelf = self;
    dispatch_async(_collectionQueue, ^{
        @autoreleasepool {
#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
            if (observer) observer(YES);
#endif
            QTDeviceInfoSample *sample = QTDeviceCollectSample(modules, battery, previous, bluetooth);
#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
            if (observer) observer(NO);
#endif
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf qt_acceptSample:sample generation:generation];
            });
        }
    });
}

- (void)qt_acceptSample:(QTDeviceInfoSample *)sample generation:(uint64_t)generation {
    NSAssert(NSThread.isMainThread, @"Device info completion must run on main");
    _inFlight = NO;
    if (_active && generation == _generation) {
        _cpuBaseline = sample.cpu; // Failed reads invalidate the baseline as well.
        _rows = [sample.rows copy];
        void (^update)(void) = [_onUpdate copy];
        if (update) update();
    }
    if (_active && _pendingStart && !_inFlight) [self refresh];
}

- (void)dealloc {
    QTDeviceBluetoothObserver *observer = _bluetoothObserver;
    if (observer) {
        if (NSThread.isMainThread) [observer invalidate];
        else dispatch_async(dispatch_get_main_queue(), ^{ [observer invalidate]; });
    }
    // Worker/completion blocks never retain the provider. No battery/UIKit work on the worker.
    if (_ownsBatteryLease) {
        if (NSThread.isMainThread) QTDeviceReleaseBatteryMonitoring();
        else dispatch_async(dispatch_get_main_queue(), ^{ QTDeviceReleaseBatteryMonitoring(); });
    }
}

#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
- (void)qt_testSetCollectionObserver:(void (^)(BOOL beginning))observer {
    NSAssert(NSThread.isMainThread, @"Test observer must be set on main");
    _testCollectionObserver = [observer copy];
}
#endif
@end

#if defined(QTDEVICEINFO_TESTING) && QTDEVICEINFO_TESTING
// Pure formatting seams and one worker observer; never exported in the shipping build.
id QTDeviceInfoTestGetter(id object, NSString *name) { return QTDeviceGetter(object, name); }
NSArray *QTDeviceInfoTestBluetoothFields(id devices) { return QTDeviceBluetoothFieldsFromDevices(devices); }
id QTDeviceInfoTestBluetoothObserver(id controller) { return [[QTDeviceBluetoothObserver alloc] initWithController:controller]; }
NSArray *QTDeviceInfoTestBatteryFields(NSDictionary *data, double level, BOOL charging) {
    return QTDeviceBatteryFields(data, (QTDeviceBatterySnapshot){UIDeviceBatteryStateUnknown, level}, charging);
}
NSString *QTDeviceInfoTestBytes(uint64_t bytes) { return QTDeviceByteDetail(bytes); }
NSString *QTDeviceInfoTestBattery(double level) { return QTDeviceBatteryDetail(level); }
NSString *QTDeviceInfoTestCharging(NSInteger state) { return QTDeviceChargingDetail(state); }
NSString *QTDeviceInfoTestMemory(uint64_t pages, uint64_t size, uint64_t total, BOOL valid) {
    return QTDeviceMemoryDetail(pages, size, total, valid);
}
NSString *QTDeviceInfoTestStorage(uint64_t available, uint64_t total, uint64_t size, BOOL valid) {
    return QTDeviceStorageDetail(available, total, size, valid);
}
NSString *QTDeviceInfoTestCPU(const uint64_t *current, const uint64_t *previous) {
    QTDeviceCPUTicks now = {0}, before = {0};
    if (current) now = (QTDeviceCPUTicks){YES, current[0], current[1], current[2], current[3]};
    if (previous) before = (QTDeviceCPUTicks){YES, previous[0], previous[1], previous[2], previous[3]};
    return QTDeviceCPUDetail(now, before);
}
NSString *QTDeviceInfoTestThermal(NSInteger state) { return QTDeviceThermalDetail(state); }
NSString *QTDeviceInfoTestUptime(long double seconds) { return QTDeviceUptimeDetail(seconds); }
long double QTDeviceInfoTestContinuousSeconds(uint64_t ticks, uint32_t numerator, uint32_t denominator) {
    return QTDeviceContinuousSeconds(ticks, numerator, denominator);
}
BOOL QTDeviceInfoTestInterface(const char *name, unsigned int flags) { return QTDeviceAcceptInterface(name, flags); }
NSString *QTDeviceInfoTestAddress(const struct sockaddr *address, const char *name) { return QTDeviceLocalAddress(address, name); }
#endif

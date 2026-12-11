#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, QTDeviceInfoModule) {
    QTDeviceInfoCharging  = 1UL << 0,
    QTDeviceInfoBattery   = 1UL << 1,
    QTDeviceInfoCPU       = 1UL << 2,
    QTDeviceInfoMemory    = 1UL << 3,
    QTDeviceInfoStorage   = 1UL << 4,
    QTDeviceInfoThermal   = 1UL << 5,
    QTDeviceInfoNetworkIP = 1UL << 6,
    QTDeviceInfoUptime    = 1UL << 7,
    QTDeviceInfoBluetooth = 1UL << 8,
    QTDeviceInfoAll       = (1UL << 9) - 1,
};

/// Immutable display snapshot. Only the local-interface IP row has a copyValue.
@interface QTDeviceInfoRow : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *detail;
@property (nonatomic, readonly, copy) NSString *symbolName;
/// Ordered immutable label/value dictionaries; empty for legacy single-detail rows.
@property (nonatomic, readonly, copy) NSArray<NSDictionary<NSString *, NSString *> *> *fields;
@property (nullable, nonatomic, readonly, copy) NSString *copyValue;
- (nullable NSString *)copyValue __attribute__((objc_method_family(none)));
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
@end

/// Main-thread API, including property access and onUpdate. No timer or network requests.
@interface QTDeviceInfoProvider : NSObject
@property (nullable, nonatomic, copy) void (^onUpdate)(void);
/// One row per selected module, in bit order; empty initially and after stop.
/// Stable identifiers: charging, battery, cpu, memory, storage, thermal, networkIP, uptime, bluetooth.
/// IPs are assigned to local interfaces, NOT the result of a public-IP lookup.
@property (nonatomic, readonly, copy) NSArray<QTDeviceInfoRow *> *rows;
@property (nonatomic, readonly) BOOL active;

/// Starts an asynchronous sample. Unknown bits are ignored; an empty mask means stop.
/// Repeating the same active mask preserves the CPU baseline and coalesces in-flight work.
- (void)startWithModules:(QTDeviceInfoModule)modules;
/// Invalidates pending results, clears rows and restores prior battery monitoring.
/// Does not invoke onUpdate. Call when the capsule hides (dealloc also restores monitoring).
- (void)stop;
/// Inactive: no-op. Active: one serial background sample at most; no queued refresh backlog.
/// Only accepted results invoke onUpdate, on the main queue. Battery API access stays on main.
- (void)refresh;
@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// An immutable forecast for one Shanghai calendar day, created by the provider.
@interface QTWeatherDayForecast : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSString *dateText;   // yyyy-MM-dd
@property (nonatomic, readonly, copy) NSString *dayTitle;   // 明天 / 后天 / M/d
@property (nonatomic, readonly, copy) NSString *summary;
@property (nonatomic, readonly, copy) NSString *rangeText;  // e.g. 10°–18°
/// Celsius; NAN when unavailable.
@property (nonatomic, readonly) double minimumTemperature;
@property (nonatomic, readonly) double maximumTemperature;
@property (nonatomic, readonly, copy) NSString *symbolName;
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
@end

@interface QTWeatherProvider : NSObject
@property (nullable, nonatomic, copy) void (^onUpdate)(void);
@property (nonatomic, readonly, copy) NSString *cityTitle;
@property (nonatomic, readonly, copy) NSString *summary;
@property (nonatomic, readonly, copy) NSString *temperatureText;
@property (nonatomic, readonly, copy) NSString *rangeText;
/// Today's Shanghai-calendar-day extremes in Celsius; NAN if absent, disabled, or stale.
@property (nonatomic, readonly) double minimumTemperature;
@property (nonatomic, readonly) double maximumTemperature;
/// Actual hourly samples in (now, now + 2h], labeled with Shanghai HH:mm.
/// Returns “未来2小时天气暂不可用” when no valid returned samples cover that window.
@property (nonatomic, readonly, copy) NSString *hourlySummaryText;
@property (nonatomic, readonly, copy) NSString *airQualityText;
@property (nonatomic, readonly, copy) NSString *updatedText;
@property (nonatomic, readonly, copy) NSString *symbolName;
/// Tomorrow through today + 3, sorted and without gaps being fabricated; at most 3.
/// Empty when disabled, unavailable, or the source day is no longer today in Shanghai.
@property (nonatomic, readonly, copy) NSArray<QTWeatherDayForecast *> *dailyForecasts;
@property (nonatomic, readonly) BOOL loading;
@property (nonatomic, readonly) BOOL hasData;

/// All public methods and onUpdate callbacks are delivered on the main thread.
/// Network requests are asynchronous; no location services or persistent storage are used.
- (void)configureWithEnabled:(BOOL)enabled
                        city:(NSString *)city
                 refreshMode:(NSInteger)mode
                    interval:(NSTimeInterval)interval;
- (void)bubbleDidShow;
- (void)bubbleDidHide;
@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>
#import "QTWeather.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

BOOL QTWeatherTestParseCoordinates(NSString *value, double *latitude, double *longitude);
NSDictionary * _Nullable QTWeatherTestParseForecastPayload(id payload);
NSDictionary * _Nullable QTWeatherTestParseAQIPayload(id payload);

static NSUInteger QTWeatherAssertionCount = 0;

static void QTWeatherAssert(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "WeatherTests failed: %s\n", message);
        abort();
    }
    QTWeatherAssertionCount += 1;
}

static NSDictionary *QTWeatherDaily(id times, id codes, id maximums, id minimums) {
    return @{@"time": times, @"weather_code": codes, @"temperature_2m_max": maximums, @"temperature_2m_min": minimums};
}

static NSDictionary *QTWeatherPayload(id currentTime, id daily) {
    NSMutableDictionary *current = [@{@"temperature_2m": @23.4, @"weather_code": @2, @"is_day": @1} mutableCopy];
    if (currentTime) current[@"time"] = currentTime;
    NSMutableDictionary *payload = [@{@"current": current} mutableCopy];
    if (daily) payload[@"daily"] = daily;
    return payload;
}

static NSDictionary *QTWeatherStandardPayload(void) {
    // Deliberately not API order: today's high/low must not be taken from index 0.
    return QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(
        @[@"2025-02-02", @"2025-02-01", @"2025-02-03", @"2025-02-04", @"2025-02-05", @"2025-01-31"],
        @[@0, @2, @61, @3, @95, @0],
        @[@18, @27.2, @19, @21, @22, @20],
        @[@10, @16.8, @11, @12, @13, @9]));
}

static NSArray<QTWeatherDayForecast *> *QTWeatherDays(NSDictionary *dto) {
    return dto[@"dailyForecasts"];
}

static void QTWeatherTestCoordinates(void) {
    double latitude = 0.0, longitude = 0.0;
    QTWeatherAssert(QTWeatherTestParseCoordinates(@"31.2989, 120.5853", &latitude, &longitude), "valid coordinates parse");
    QTWeatherAssert(fabs(latitude - 31.2989) < 0.000001 && fabs(longitude - 120.5853) < 0.000001, "coordinate values retained");
    QTWeatherAssert(QTWeatherTestParseCoordinates(@"90,-180", &latitude, &longitude), "coordinate boundaries accepted");
    QTWeatherAssert(!QTWeatherTestParseCoordinates(@"90.0001,0", NULL, NULL), "latitude outside range rejected");
    QTWeatherAssert(!QTWeatherTestParseCoordinates(@"0,-180.0001", NULL, NULL), "longitude outside range rejected");
    QTWeatherAssert(!QTWeatherTestParseCoordinates(@"NaN,2", NULL, NULL), "non-finite coordinate rejected");
    QTWeatherAssert(!QTWeatherTestParseCoordinates(@"1,2,3", NULL, NULL), "extra coordinate fields rejected");
    QTWeatherAssert(!QTWeatherTestParseCoordinates(@"north,120", NULL, NULL), "non-numeric coordinate rejected");
}

static void QTWeatherTestCurrentAndThreeDayLimit(void) {
    NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherStandardPayload());
    QTWeatherAssert(dto != nil, "valid forecast payload parses");
    QTWeatherAssert([dto[@"temperatureText"] isEqualToString:@"23°"], "current temperature formatted");
    QTWeatherAssert([dto[@"rangeText"] isEqualToString:@"最高 27° / 最低 17°"], "today range found by exact date, not index zero");
    QTWeatherAssert([dto[@"summary"] isEqualToString:@"多云"], "WMO condition mapped");
    QTWeatherAssert([dto[@"symbolName"] isEqualToString:@"cloud.sun.fill"], "daytime SF Symbol mapped");
    QTWeatherAssert([dto[@"updatedText"] isEqualToString:@"更新于 08:05"], "API local time formatted");
    QTWeatherAssert([dto[@"sourceDateText"] isEqualToString:@"2025-02-01"], "source day retained for cache validity");
    NSArray<QTWeatherDayForecast *> *days = QTWeatherDays(dto);
    QTWeatherAssert(days.count == 3, "past, today, and beyond today plus three excluded");
    QTWeatherAssert([days[0].dateText isEqualToString:@"2025-02-02"] && [days[1].dateText isEqualToString:@"2025-02-03"] &&
                    [days[2].dateText isEqualToString:@"2025-02-04"], "future forecasts sorted by calendar day");
    QTWeatherAssert([days[0].dayTitle isEqualToString:@"明天"] && [days[1].dayTitle isEqualToString:@"后天"] &&
                    [days[2].dayTitle isEqualToString:@"2/4"], "relative day titles use date offsets, not array positions");
    QTWeatherAssert([days[0].rangeText isEqualToString:@"10°–18°"], "forecast formats low to high with en dash");
    QTWeatherAssert(days[0].minimumTemperature == 10.0 && days[0].maximumTemperature == 18.0, "daily numeric temperatures match their exact dated row");
    QTWeatherAssert([days[0].summary isEqualToString:@"晴"] && [days[0].symbolName isEqualToString:@"sun.max.fill"], "daily clear forecast uses daytime symbol");
    QTWeatherAssert([days[1].summary isEqualToString:@"降雨"] && [days[1].symbolName isEqualToString:@"cloud.rain.fill"], "daily rain mapping retained");
    QTWeatherAssert([days[2].summary isEqualToString:@"阴"] && [days[2].symbolName isEqualToString:@"cloud.fill"], "daily overcast mapping retained");
    QTWeatherAssert(![days isKindOfClass:NSMutableArray.class] && [days[0] copy] == days[0], "forecast array and copied models are immutable snapshots");
    QTWeatherAssert(![days[0] respondsToSelector:NSSelectorFromString(@"setDateText:")], "model exposes no mutable date setter");
    BOOL mutationRejected = NO;
    @try { [days[0] setValue:@"bad" forKey:@"dateText"]; }
    @catch (NSException *exception) { (void)exception; mutationRejected = YES; }
    QTWeatherAssert(mutationRejected && [days[0].dateText isEqualToString:@"2025-02-02"], "model blocks KVC ivar mutation");

    NSDictionary *night = @{
        @"current": @{@"temperature_2m": @8, @"weather_code": @61, @"is_day": @0},
        @"daily": @{@"temperature_2m_max": @[@10], @"temperature_2m_min": @[@4]},
    };
    NSDictionary *nightDTO = QTWeatherTestParseForecastPayload(night);
    QTWeatherAssert([nightDTO[@"symbolName"] isEqualToString:@"cloud.rain.fill"], "legacy fixture without dates still has valid current weather");
    QTWeatherAssert([nightDTO[@"temperatureText"] isEqualToString:@"8°"] && [nightDTO[@"rangeText"] isEqualToString:@"—"] &&
                    QTWeatherDays(nightDTO).count == 0, "legacy undated arrays are never guessed to be today or tomorrow");
    QTWeatherAssert(QTWeatherTestParseForecastPayload(@{@"current": @{}, @"daily": @{}}) == nil, "malformed current observation rejected");
}

static void QTWeatherTestCalendarBoundaries(void) {
    NSArray<NSDictionary *> *cases = @[
        @{@"current": @"2025-01-31T23:45", @"dates": @[@"2025-02-01", @"2025-02-02", @"2025-02-03"], @"third": @"2/3"},
        @{@"current": @"2025-12-31T23:45", @"dates": @[@"2026-01-01", @"2026-01-02", @"2026-01-03"], @"third": @"1/3"},
        @{@"current": @"2024-02-28T23:45:00", @"dates": @[@"2024-02-29", @"2024-03-01", @"2024-03-02"], @"third": @"3/2"},
        @{@"current": @"2025-02-28T00:00", @"dates": @[@"2025-03-01", @"2025-03-02", @"2025-03-03"], @"third": @"3/3"},
    ];
    NSTimeZone *savedZone = NSTimeZone.defaultTimeZone;
    [NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneWithName:@"America/Los_Angeles"]];
    for (NSDictionary *testCase in cases) {
        NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(testCase[@"current"], QTWeatherDaily(testCase[@"dates"], @[@0, @2, @3], @[@18, @19, @20], @[@10, @11, @12])));
        NSArray<QTWeatherDayForecast *> *days = QTWeatherDays(dto);
        QTWeatherAssert(days.count == 3, "month/year/leap-day boundaries retain three Shanghai days");
        QTWeatherAssert([days[0].dayTitle isEqualToString:@"明天"] && [days[1].dayTitle isEqualToString:@"后天"] &&
                        [days[2].dayTitle isEqualToString:testCase[@"third"]], "day labels independent of process default timezone");
        QTWeatherAssert([days[0].dateText isEqualToString:testCase[@"dates"][0]] &&
                        [days[2].dateText isEqualToString:testCase[@"dates"][2]], "month/year date text remains exact");
        QTWeatherAssert([dto[@"rangeText"] isEqualToString:@"—"], "no today row means no invented current range");
    }
    [NSTimeZone setDefaultTimeZone:savedZone];
}

static void QTWeatherTestDuplicatesAndGaps(void) {
    NSDictionary *daily = QTWeatherDaily(
        @[@"2025-02-04", @"2025-02-02", @"2025-02-01", @"2025-02-02", @"2025-02-03", @"2025-02-03"],
        @[@3, @0, @2, @61, NSNull.null, @61],
        @[@21, @18, @27.2, @50, @19, @19], @[@12, @10, @16.8, @40, @11, @11]);
    NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", daily));
    NSArray<QTWeatherDayForecast *> *days = QTWeatherDays(dto);
    QTWeatherAssert(days.count == 3, "duplicates deduplicated after validation");
    QTWeatherAssert([days[0].rangeText isEqualToString:@"10°–18°"] && [days[0].summary isEqualToString:@"晴"], "first valid duplicate wins deterministically");
    QTWeatherAssert([days[1].summary isEqualToString:@"降雨"], "invalid duplicate does not hide later valid date");
    QTWeatherAssert([days[2].dateText isEqualToString:@"2025-02-04"], "unsorted input sorted without changing row associations");

    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[@"2025-02-04"], @[@71], @[@1], @[@-2])));
    days = QTWeatherDays(dto);
    QTWeatherAssert(days.count == 1 && [days[0].dayTitle isEqualToString:@"2/4"] && [days[0].rangeText isEqualToString:@"-2°–1°"], "missing tomorrow and day two are not fabricated or relabeled");

    NSMutableString *mutableDate = [@"2025-02-02" mutableCopy];
    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[mutableDate], @[@0], @[@18], @[@10])));
    [mutableDate setString:@"2099-01-01"];
    QTWeatherAssert([QTWeatherDays(dto)[0].dateText isEqualToString:@"2025-02-02"], "forecast copies mutable input date strings");
}

static void QTWeatherTestMalformedDaily(void) {
    NSArray *badSections = @[
        NSNull.null, @"bad", @[], @{},
        @{@"time": NSNull.null, @"weather_code": @[@0], @"temperature_2m_max": @[@18], @"temperature_2m_min": @[@10]},
        @{@"time": @[@"2025-02-02"], @"weather_code": @"bad", @"temperature_2m_max": @[@18], @"temperature_2m_min": @[@10]},
        @{@"time": @[@"2025-02-02"], @"weather_code": @[@0], @"temperature_2m_max": @{}, @"temperature_2m_min": @[@10]},
        @{@"time": @[@"2025-02-02"], @"weather_code": @[@0], @"temperature_2m_max": @[@18], @"temperature_2m_min": NSNull.null},
    ];
    for (id daily in badSections) {
        NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", daily));
        QTWeatherAssert(dto != nil && [dto[@"temperatureText"] isEqualToString:@"23°"], "bad daily section does not discard current observation");
        QTWeatherAssert(QTWeatherDays(dto).count == 0 && [dto[@"rangeText"] isEqualToString:@"—"], "bad arrays expose no fabricated range or forecast");
    }
    NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", nil));
    QTWeatherAssert(dto != nil && QTWeatherDays(dto).count == 0, "absent daily section preserves current data");
    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(
        @[@"2025-02-01", @"2025-02-02", @"2025-02-03", @"2025-02-04"], @[@2, @0, @3, @61], @[@27.2, @18], @[@16.8, @10, @11])));
    QTWeatherAssert(QTWeatherDays(dto).count == 1 && [QTWeatherDays(dto)[0].dateText isEqualToString:@"2025-02-02"], "unequal lengths keep only index-complete rows");
    QTWeatherAssert([dto[@"rangeText"] isEqualToString:@"最高 27° / 最低 17°"], "current range still uses complete same-day row");
    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", @{@"time": @[@"2025-02-01"], @"temperature_2m_max": @[@27.2], @"temperature_2m_min": @[@16.8]}));
    QTWeatherAssert([dto[@"rangeText"] isEqualToString:@"最高 27° / 最低 17°"] && QTWeatherDays(dto).count == 0, "today high/low does not require daily weather codes");

    NSArray *badRows = @[
        @{@"max": NSNull.null, @"min": @10, @"code": @0},
        @{@"max": @18, @"min": NSNull.null, @"code": @0},
        @{@"max": @18, @"min": @10, @"code": NSNull.null},
        @{@"max": @"18", @"min": @10, @"code": @0},
        @{@"max": @18, @"min": @"10", @"code": @0},
        @{@"max": @18, @"min": @10, @"code": @"0"},
        @{@"max": @18, @"min": @19, @"code": @0},
        @{@"max": @70.1, @"min": @10, @"code": @0},
        @{@"max": @18, @"min": @-100.1, @"code": @0},
        @{@"max": @(NAN), @"min": @10, @"code": @0},
        @{@"max": @18, @"min": @(INFINITY), @"code": @0},
        @{@"max": @18, @"min": @10, @"code": @-1},
        @{@"max": @18, @"min": @10, @"code": @100},
        @{@"max": @18, @"min": @10, @"code": @2.5},
        @{@"max": @18, @"min": @10, @"code": @4},
        @{@"max": @YES, @"min": @0, @"code": @0},
        @{@"max": @18, @"min": @10, @"code": @YES},
    ];
    for (NSDictionary *row in badRows) {
        dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[@"2025-02-02"], @[row[@"code"]], @[row[@"max"]], @[row[@"min"]])));
        QTWeatherAssert(dto != nil && QTWeatherDays(dto).count == 0, "invalid future row skipped without losing current weather");
    }
    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[@"2025-02-01", @"2025-02-02"], @[@2, @0], @[@10, @18], @[@20, @10])));
    QTWeatherAssert([dto[@"rangeText"] isEqualToString:@"—"] && QTWeatherDays(dto).count == 1, "inverted today range rejected independently of good future row");
    dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[@"2025-02-02"], @[@0], @[@70], @[@-100])));
    QTWeatherAssert(QTWeatherDays(dto).count == 1, "documented Celsius validation boundaries accepted");
}

static void QTWeatherTestInvalidDatesAndCurrent(void) {
    NSArray *badDates = @[NSNull.null, @42, @"", @"2025-2-28", @"2025-02-29", @"2025-02-30", @"2025-13-01", @"2025-00-01", @"2025-02-00", @"0000-02-28", @"2025-02-28T00:00", @"2025-02-28 "];
    for (id date in badDates) {
        NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(@"2025-02-27T08:05", QTWeatherDaily(@[date], @[@0], @[@18], @[@10])));
        QTWeatherAssert(dto != nil && QTWeatherDays(dto).count == 0, "invalid daily date not normalized or coerced");
    }
    NSArray *badCurrentTimes = @[NSNull.null, @42, @"", @"2025-02-30T08:05", @"2025-02-01T24:00", @"2025-02-01T08:60", @"2025-02-01T08:05:60", @"2025-02-01T08:05Z", @"2025-2-01T08:05"];
    for (id currentTime in badCurrentTimes) {
        NSDictionary *dto = QTWeatherTestParseForecastPayload(QTWeatherPayload(currentTime, QTWeatherStandardPayload()[@"daily"]));
        QTWeatherAssert(dto != nil && QTWeatherDays(dto).count == 0 && [dto[@"rangeText"] isEqualToString:@"—"], "invalid current date preserves observation but cannot anchor daily rows");
    }
    for (id temperature in @[NSNull.null, @"23", @(NAN), @(INFINITY), @70.1, @-100.1, @YES]) {
        NSDictionary *payload = @{@"current": @{@"temperature_2m": temperature, @"weather_code": @2, @"is_day": @1}};
        QTWeatherAssert(QTWeatherTestParseForecastPayload(payload) == nil, "invalid current temperature rejected");
    }
    for (id code in @[NSNull.null, @"2", @2.5, @100, @-1, @YES]) {
        QTWeatherAssert(QTWeatherTestParseForecastPayload(@{@"current": @{@"temperature_2m": @23, @"weather_code": code, @"is_day": @1}}) == nil, "invalid current code rejected");
    }
    for (id payload in @[NSNull.null, @[], @"bad", @{@"current": NSNull.null}]) {
        QTWeatherAssert(QTWeatherTestParseForecastPayload(payload) == nil, "bad root/current types rejected safely");
    }
}

static void QTWeatherTestHourlyParsing(void) {
    NSMutableDictionary *payload = [QTWeatherPayload(@"2025-12-31T23:30", nil) mutableCopy];
    payload[@"hourly"] = @{@"time": @[@"2026-01-01T01:00", @"2025-12-31T23:00", @"2026-01-01T00:00", @"2026-01-01T02:00", @"2026-01-01T00:00"],
                            @"weather_code": @[@61, @95, @0, @71, @3]};
    NSTimeZone *savedZone = NSTimeZone.defaultTimeZone;
    [NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneWithName:@"America/Los_Angeles"]];
    NSDictionary *dto = QTWeatherTestParseForecastPayload(payload);
    QTWeatherAssert([dto[@"hourlySummaryText"] isEqualToString:@"未来2小时：00:00 晴；01:00 降雨"], "hourly samples cross Shanghai midnight, sort, deduplicate, and exclude past/outside window");
    [NSTimeZone setDefaultTimeZone:savedZone];
    payload[@"hourly"] = @{@"time": @[@"2026-01-01T00:00", @"2026-01-01T01:00"], @"weather_code": @[NSNull.null, @61]};
    dto = QTWeatherTestParseForecastPayload(payload);
    QTWeatherAssert([dto[@"hourlySummaryText"] isEqualToString:@"未来2小时：01:00 降雨"], "missing first code never shifts association or invents missing hour");
    payload[@"hourly"] = @{@"time": @[@"2026-01-01T00:00", @"2026-01-01T01:00"], @"weather_code": @[@0]};
    QTWeatherAssert([QTWeatherTestParseForecastPayload(payload)[@"hourlySummaryText"] isEqualToString:@"未来2小时：00:00 晴"], "short codes array does not pad future hours");
    for (id hourly in @[NSNull.null, @[], @{}, @{@"time": @[@"2025-02-30T00:00", @"2026-01-01T00:00Z", @"2026-01-01T24:00", @"2026-01-01T01:00"], @"weather_code": @[@0, @0, @0, @4]}, @{@"time": @"bad", @"weather_code": @[@0]}]) {
        payload[@"hourly"] = hourly;
        dto = QTWeatherTestParseForecastPayload(payload);
        QTWeatherAssert(dto != nil && [dto[@"hourlySummaryText"] isEqualToString:@"未来2小时天气暂不可用"], "malformed hourly payload preserves observation without fabricated summary");
    }
}

static void QTWeatherTestAQI(void) {
    NSDictionary *dto = QTWeatherTestParseAQIPayload(@{@"current": @{@"us_aqi": @42}});
    QTWeatherAssert([dto[@"airQualityText"] isEqualToString:@"US AQI（无单位）：42"], "US AQI and unitless scale labeled explicitly");
    for (id value in @[@-1, @"bad", NSNull.null, @(NAN), @(INFINITY)]) {
        QTWeatherAssert(QTWeatherTestParseAQIPayload(@{@"current": @{@"us_aqi": value}}) == nil, "invalid AQI rejected");
    }
}

// Injected session/clock are private implementation seams, not public API. Responses
// run on a background queue, including already-cancelled tasks, to exercise the
// provider's actual asynchronous parsing, generation guards, and main delivery.
@interface QTWeatherProvider (QTWeatherTesting)
- (instancetype)initWithSession:(NSURLSession *)session;
- (NSDate *)currentDate;
@end

@interface QTWeatherTestClockProvider : QTWeatherProvider
@property (nonatomic, strong) NSDate *testDate;
@end
@implementation QTWeatherTestClockProvider
- (NSDate *)currentDate { return self.testDate ?: [super currentDate]; }
@end

typedef void (^QTWeatherTestCompletion)(NSData *, NSURLResponse *, NSError *);

@interface QTWeatherTestTask : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) QTWeatherTestCompletion completion;
@property (nonatomic) BOOL resumed;
@property (nonatomic) BOOL cancelled;
@property (nonatomic) BOOL delivered;
- (void)resume;
- (void)cancel;
- (void)deliverPayload:(id)payload error:(NSError *)error;
@end

@implementation QTWeatherTestTask
- (void)resume { self.resumed = YES; }
- (void)cancel { self.cancelled = YES; }
- (void)deliverPayload:(id)payload error:(NSError *)error {
    NSData *data = payload ? [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL] : nil;
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        self.completion(data, response, error);
        dispatch_async(dispatch_get_main_queue(), ^{ self.delivered = YES; });
    });
}
@end

@interface QTWeatherTestSession : NSObject
@property (nonatomic, strong) NSMutableArray<QTWeatherTestTask *> *tasks;
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url completionHandler:(QTWeatherTestCompletion)completion;
- (QTWeatherTestTask *)lastTaskForHost:(NSString *)host;
@end

@implementation QTWeatherTestSession
- (instancetype)init {
    self = [super init];
    if (self) _tasks = [NSMutableArray array];
    return self;
}
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url completionHandler:(QTWeatherTestCompletion)completion {
    QTWeatherTestTask *task = [QTWeatherTestTask new];
    task.url = url;
    task.completion = completion;
    [self.tasks addObject:task];
    return (NSURLSessionDataTask *)(id)task;
}
- (QTWeatherTestTask *)lastTaskForHost:(NSString *)host {
    for (QTWeatherTestTask *task in self.tasks.reverseObjectEnumerator) {
        if ([task.url.host isEqualToString:host]) return task;
    }
    return nil;
}
@end

static NSDate *QTWeatherTestDate(NSString *text) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss";
    NSDate *date = [formatter dateFromString:text];
    QTWeatherAssert(date != nil, "test clock fixture is valid");
    return date;
}

static void QTWeatherWaitUntil(BOOL (^condition)(void), const char *message) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while (!condition() && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    QTWeatherAssert(condition(), message);
}

static void QTWeatherDeliver(QTWeatherTestTask *task, id payload, NSError *error) {
    QTWeatherAssert(task != nil && task.resumed && !task.delivered, "mock delivers a resumed task exactly once");
    [task deliverPayload:payload error:error];
    QTWeatherWaitUntil(^BOOL { return task.delivered; }, "background response drained onto main queue");
}

static void QTWeatherAssertForecastURL(NSURL *url) {
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        if (item.value) items[item.name] = item.value;
    }
    QTWeatherAssert([url.host isEqualToString:@"api.open-meteo.com"] && [items[@"forecast_days"] isEqualToString:@"4"], "forecast request asks for today plus three");
    QTWeatherAssert([items[@"timezone"] isEqualToString:@"Asia/Shanghai"], "forecast request fixes Shanghai timezone");
    QTWeatherAssert([items[@"hourly"] isEqualToString:@"weather_code"], "forecast explicitly requests hourly weather codes");
    NSSet *dailyFields = [NSSet setWithArray:[items[@"daily"] componentsSeparatedByString:@","]];
    QTWeatherAssert([dailyFields isEqualToSet:[NSSet setWithArray:@[@"weather_code", @"temperature_2m_max", @"temperature_2m_min"]]], "forecast request includes weather code and both temperature extremes");
}

static QTWeatherTestClockProvider *QTWeatherTestProvider(QTWeatherTestSession *session, NSString *dateText) {
    QTWeatherTestClockProvider *provider = [[QTWeatherTestClockProvider alloc] initWithSession:(NSURLSession *)(id)session];
    provider.testDate = QTWeatherTestDate(dateText);
    provider.onUpdate = ^{ QTWeatherAssert(NSThread.isMainThread, "onUpdate always runs on main thread"); };
    return provider;
}

static NSError *QTWeatherOfflineError(void) {
    return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
}

static void QTWeatherTestProviderHourlyAndNumeric(void) {
    QTWeatherTestSession *session = [QTWeatherTestSession new];
    QTWeatherTestClockProvider *provider = QTWeatherTestProvider(session, @"2025-02-01T08:05:00");
    QTWeatherAssert(isnan(provider.minimumTemperature) && isnan(provider.maximumTemperature), "new provider has NAN extremes");
    [provider configureWithEnabled:YES city:@"31,120" refreshMode:1 interval:900];
    [provider bubbleDidShow];
    NSMutableDictionary *payload = [QTWeatherStandardPayload() mutableCopy];
    payload[@"hourly"] = @{@"time": @[@"2025-02-01T08:00", @"2025-02-01T09:00", @"2025-02-01T10:00", @"2025-02-01T11:00"], @"weather_code": @[@95, @0, @61, @71]};
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], payload, nil);
    QTWeatherAssert(fabs(provider.minimumTemperature - 16.8) < 0.000001 && fabs(provider.maximumTemperature - 27.2) < 0.000001, "provider extremes retain source precision");
    QTWeatherAssert([provider.hourlySummaryText isEqualToString:@"未来2小时：09:00 晴；10:00 降雨"], "provider uses actual next two hours");
    provider.testDate = QTWeatherTestDate(@"2025-02-01T09:00:00");
    QTWeatherAssert([provider.hourlySummaryText isEqualToString:@"未来2小时：10:00 降雨；11:00 降雪"], "reading cached hourly data recomputes now window including exact upper boundary");
    provider.testDate = QTWeatherTestDate(@"2025-02-01T11:00:00");
    QTWeatherAssert([provider.hourlySummaryText isEqualToString:@"未来2小时天气暂不可用"], "past hourly records cannot be presented as future");
    provider.testDate = QTWeatherTestDate(@"2025-02-02T00:00:00");
    QTWeatherAssert(isnan(provider.minimumTemperature) && isnan(provider.maximumTemperature), "today numeric extremes expire at Shanghai midnight");
    [provider configureWithEnabled:NO city:@"31,120" refreshMode:1 interval:900];
    QTWeatherAssert(isnan(provider.minimumTemperature) && isnan(provider.maximumTemperature) && [provider.hourlySummaryText isEqualToString:@"未来2小时天气暂不可用"], "disable clears numeric and hourly data");
    provider.testDate = QTWeatherTestDate(@"2025-02-01T08:06:00");
    [provider configureWithEnabled:YES city:@"31,120" refreshMode:1 interval:900];
    QTWeatherAssert(fabs(provider.minimumTemperature - 16.8) < 0.000001 && [provider.hourlySummaryText isEqualToString:@"未来2小时：09:00 晴；10:00 降雨"], "same-day memory cache restores numeric and hourly data");
    [provider configureWithEnabled:YES city:@"32,121" refreshMode:1 interval:900];
    QTWeatherAssert(isnan(provider.minimumTemperature) && [provider.hourlySummaryText isEqualToString:@"未来2小时天气暂不可用"], "city change never exposes previous city's additional data");
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], QTWeatherPayload(@"2025-02-01T08:05", nil), nil);
    QTWeatherAssert(isnan(provider.minimumTemperature) && isnan(provider.maximumTemperature), "missing current range exposes NAN instead of zero");
    [provider configureWithEnabled:NO city:@"32,121" refreshMode:1 interval:900];
}

static void QTWeatherTestProviderCacheAndCityChanges(void) {
    QTWeatherTestSession *session = [QTWeatherTestSession new];
    QTWeatherTestClockProvider *provider = QTWeatherTestProvider(session, @"2025-02-01T08:05:00");
    QTWeatherAssert(provider.dailyForecasts.count == 0, "new provider has empty forecasts");
    [provider configureWithEnabled:YES city:@"31.2989,120.5853" refreshMode:1 interval:900];
    QTWeatherAssert(session.tasks.count == 0 && !provider.hasData, "on-show mode waits before network request");
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == 2 && provider.loading, "show starts asynchronous forecast and AQI");
    QTWeatherTestTask *weather = [session lastTaskForHost:@"api.open-meteo.com"];
    QTWeatherAssertForecastURL(weather.url);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @42}}, nil);
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0, "AQI arriving first cannot expose missing forecasts");
    QTWeatherDeliver(weather, QTWeatherStandardPayload(), nil);
    QTWeatherAssert(provider.hasData && !provider.loading && provider.dailyForecasts.count == 3, "forecast response populates all three days");
    QTWeatherAssert([provider.rangeText isEqualToString:@"最高 27° / 最低 17°"] && [provider.airQualityText isEqualToString:@"US AQI（无单位）：42"], "current range and early AQI retained alongside forecasts");
    NSArray<QTWeatherDayForecast *> *snapshot = provider.dailyForecasts;
    [provider bubbleDidHide];
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == 2 && provider.dailyForecasts.count == 3, "same-day five-minute memory cache restores forecasts without network");

    [provider configureWithEnabled:NO city:@"31.2989,120.5853" refreshMode:1 interval:900];
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0, "disable clears forecasts and current display");
    [provider bubbleDidHide];
    [provider configureWithEnabled:YES city:@"31.2989,120.5853" refreshMode:1 interval:900];
    QTWeatherAssert(provider.dailyForecasts.count == 0, "reenable before refresh does not resurrect disabled display");
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == 2 && provider.dailyForecasts.count == 3, "same-city same-day cache survives disable in memory");

    [provider bubbleDidHide];
    [provider configureWithEnabled:YES city:@"32,121" refreshMode:1 interval:900];
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0, "city change clears old city forecasts immediately");
    [provider bubbleDidShow];
    QTWeatherTestTask *cityBAir = [session lastTaskForHost:@"air-quality-api.open-meteo.com"];
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], nil, QTWeatherOfflineError());
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0 && cityBAir.cancelled, "failed new city never leaves former city's forecast or AQI request");
    NSUInteger requestCount = session.tasks.count;
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == requestCount && provider.dailyForecasts.count == 0, "failed city's retry backoff remains empty");
    [provider configureWithEnabled:YES city:@"31.2989,120.5853" refreshMode:1 interval:900];
    QTWeatherAssert(session.tasks.count == requestCount && provider.dailyForecasts.count == 3, "switching back restores only matching city cache");
    QTWeatherAssert(snapshot.count == 3 && [snapshot[0].dateText isEqualToString:@"2025-02-02"], "prior immutable snapshot unaffected by resets");

    provider.testDate = [provider.testDate dateByAddingTimeInterval:301];
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == requestCount + 2, "expired same-day cache requests refresh");
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], nil, QTWeatherOfflineError());
    QTWeatherAssert(provider.hasData && provider.dailyForecasts.count == 3 && [provider.summary isEqualToString:@"更新失败，显示上次天气"], "same-city failed refresh may retain same-day previous forecasts");
    requestCount = session.tasks.count;
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == requestCount, "same-city error backoff prevents repeated requests");
    provider.testDate = [provider.testDate dateByAddingTimeInterval:61];
    [provider bubbleDidShow];
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], QTWeatherPayload(@"2025-02-01T08:11", nil), nil);
    QTWeatherAssert(provider.hasData && provider.dailyForecasts.count == 0 && [provider.temperatureText isEqualToString:@"23°"], "valid refresh without daily data clears old forecasts, preserving current weather");
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @18}}, nil);
    QTWeatherAssert([provider.airQualityText isEqualToString:@"US AQI（无单位）：18"], "late AQI still updates current weather without forecasts");
    [provider configureWithEnabled:NO city:@"31.2989,120.5853" refreshMode:1 interval:900];
}

static void QTWeatherTestLateGenerationResponses(void) {
    QTWeatherTestSession *session = [QTWeatherTestSession new];
    QTWeatherTestClockProvider *provider = QTWeatherTestProvider(session, @"2025-02-01T08:05:00");
    [provider configureWithEnabled:YES city:@"31,120" refreshMode:1 interval:900];
    [provider bubbleDidShow];
    QTWeatherTestTask *oldWeather = [session lastTaskForHost:@"api.open-meteo.com"];
    QTWeatherTestTask *oldAir = [session lastTaskForHost:@"air-quality-api.open-meteo.com"];
    [provider configureWithEnabled:YES city:@"32,121" refreshMode:1 interval:900];
    QTWeatherAssert(oldWeather.cancelled && oldAir.cancelled && provider.dailyForecasts.count == 0, "switching city cancels old tasks and advances generation");
    QTWeatherDeliver(oldAir, @{@"current": @{@"us_aqi": @499}}, nil);
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0, "cancelled city's AQI response ignored");
    NSDictionary *cityB = QTWeatherPayload(@"2025-02-01T08:05", QTWeatherDaily(@[@"2025-02-04"], @[@71], @[@1], @[@-2]));
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], cityB, nil);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @18}}, nil);
    QTWeatherAssert(provider.hasData && provider.dailyForecasts.count == 1 && [provider.dailyForecasts[0].summary isEqualToString:@"降雪"], "new city forecast applied");
    QTWeatherDeliver(oldWeather, QTWeatherStandardPayload(), nil);
    QTWeatherAssert(provider.dailyForecasts.count == 1 && [provider.dailyForecasts[0].dayTitle isEqualToString:@"2/4"] &&
                    [provider.cityTitle isEqualToString:@"32.0000, 121.0000"] && [provider.airQualityText isEqualToString:@"US AQI（无单位）：18"], "late cancelled city's forecast cannot overwrite new city data");

    provider.testDate = [provider.testDate dateByAddingTimeInterval:301];
    [provider bubbleDidShow];
    QTWeatherTestTask *pendingWeather = [session lastTaskForHost:@"api.open-meteo.com"];
    QTWeatherTestTask *pendingAir = [session lastTaskForHost:@"air-quality-api.open-meteo.com"];
    [provider configureWithEnabled:NO city:@"32,121" refreshMode:1 interval:900];
    QTWeatherAssert(pendingWeather.cancelled && pendingAir.cancelled && provider.dailyForecasts.count == 0, "disable cancels in-flight refresh");
    QTWeatherDeliver(pendingWeather, QTWeatherStandardPayload(), nil);
    QTWeatherDeliver(pendingAir, @{@"current": @{@"us_aqi": @42}}, nil);
    QTWeatherAssert(!provider.hasData && provider.dailyForecasts.count == 0 && [provider.summary isEqualToString:@"天气已关闭"], "late disabled-generation responses cannot resurrect weather");
}

static void QTWeatherTestMidnightCache(void) {
    QTWeatherTestSession *session = [QTWeatherTestSession new];
    QTWeatherTestClockProvider *provider = QTWeatherTestProvider(session, @"2025-12-31T23:59:50");
    NSDictionary *yesterday = QTWeatherPayload(@"2025-12-31T23:45", QTWeatherDaily(@[@"2026-01-01", @"2026-01-02", @"2026-01-03"], @[@0, @2, @3], @[@18, @19, @20], @[@10, @11, @12]));
    [provider configureWithEnabled:YES city:@"31,120" refreshMode:1 interval:900];
    [provider bubbleDidShow];
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], yesterday, nil);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @42}}, nil);
    QTWeatherAssert(provider.dailyForecasts.count == 3 && [provider.dailyForecasts[0].dateText isEqualToString:@"2026-01-01"], "pre-midnight forecast is initially valid");
    provider.testDate = [provider.testDate dateByAddingTimeInterval:20];
    QTWeatherAssert(provider.dailyForecasts.count == 0, "open provider filters yesterday labels immediately at Shanghai midnight");
    NSUInteger requestCount = session.tasks.count;
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == requestCount + 2 && provider.dailyForecasts.count == 0, "cache younger than five minutes is rejected after source day changes");
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], yesterday, nil);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @42}}, nil);
    QTWeatherAssert(provider.hasData && provider.dailyForecasts.count == 0, "yesterday payload arriving after midnight cannot expose stale relative labels");
    requestCount = session.tasks.count;
    [provider bubbleDidShow];
    QTWeatherAssert(session.tasks.count == requestCount + 2, "cached stale-source payload does not count as fresh same-day cache");
    NSDictionary *today = QTWeatherPayload(@"2026-01-01T00:00", QTWeatherDaily(@[@"2026-01-01", @"2026-01-02", @"2026-01-03", @"2026-01-04"], @[@2, @0, @3, @61], @[@18, @19, @20, @21], @[@10, @11, @12, @13]));
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], today, nil);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @18}}, nil);
    QTWeatherAssert(provider.dailyForecasts.count == 3 && [provider.dailyForecasts[0].dateText isEqualToString:@"2026-01-02"] &&
                    [provider.dailyForecasts[0].dayTitle isEqualToString:@"明天"], "fresh day data starts tomorrow relative to new current day");
    [provider configureWithEnabled:NO city:@"31,120" refreshMode:1 interval:900];
}

static void QTWeatherTestGeocodingGeneration(void) {
    QTWeatherTestSession *session = [QTWeatherTestSession new];
    QTWeatherTestClockProvider *provider = QTWeatherTestProvider(session, @"2025-02-01T08:05:00");
    [provider configureWithEnabled:YES city:@"苏州市" refreshMode:1 interval:900];
    [provider bubbleDidShow];
    QTWeatherTestTask *oldGeocoding = [session lastTaskForHost:@"geocoding-api.open-meteo.com"];
    QTWeatherAssert(session.tasks.count == 1, "named city starts with asynchronous geocoding");
    [provider configureWithEnabled:YES city:@"杭州市" refreshMode:1 interval:900];
    QTWeatherTestTask *geocoding = [session lastTaskForHost:@"geocoding-api.open-meteo.com"];
    QTWeatherDeliver(oldGeocoding, @{@"results": @[@{@"name": @"苏州", @"latitude": @31.3, @"longitude": @120.6}]}, nil);
    QTWeatherAssert(oldGeocoding.cancelled && session.tasks.count == 2 && provider.dailyForecasts.count == 0, "stale city lookup cannot start old city's forecast");
    QTWeatherDeliver(geocoding, @{@"results": @[@{@"name": @"杭州", @"latitude": @30.3, @"longitude": @120.2}]}, nil);
    QTWeatherAssert(session.tasks.count == 4, "new city lookup starts weather and AQI requests");
    QTWeatherDeliver([session lastTaskForHost:@"api.open-meteo.com"], QTWeatherStandardPayload(), nil);
    QTWeatherDeliver([session lastTaskForHost:@"air-quality-api.open-meteo.com"], @{@"current": @{@"us_aqi": @42}}, nil);
    QTWeatherAssert([provider.cityTitle isEqualToString:@"杭州"] && provider.dailyForecasts.count == 3, "only resolved current city is displayed");
    [provider configureWithEnabled:NO city:@"杭州市" refreshMode:1 interval:900];
}

static BOOL QTWeatherLiveValuesAreValid(QTWeatherProvider *provider) {
    NSRegularExpression *temperaturePattern = [NSRegularExpression regularExpressionWithPattern:@"^-?[0-9]+°$" options:0 error:NULL];
    NSRegularExpression *rangePattern = [NSRegularExpression regularExpressionWithPattern:@"^最高 -?[0-9]+° / 最低 -?[0-9]+°$" options:0 error:NULL];
    NSRegularExpression *dayRangePattern = [NSRegularExpression regularExpressionWithPattern:@"^-?[0-9]+°–-?[0-9]+°$" options:0 error:NULL];
    if (!provider.hasData || provider.dailyForecasts.count != 3 ||
        !isfinite(provider.minimumTemperature) || !isfinite(provider.maximumTemperature) ||
        ![provider.hourlySummaryText hasPrefix:@"未来2小时："] ||
        ![temperaturePattern firstMatchInString:provider.temperatureText options:0 range:NSMakeRange(0, provider.temperatureText.length)] ||
        ![rangePattern firstMatchInString:provider.rangeText options:0 range:NSMakeRange(0, provider.rangeText.length)]) return NO;
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    NSDate *today = [calendar startOfDayForDate:NSDate.date];
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = calendar.timeZone;
    formatter.dateFormat = @"yyyy-MM-dd";
    for (NSUInteger index = 0; index < provider.dailyForecasts.count; index++) {
        QTWeatherDayForecast *day = provider.dailyForecasts[index];
        NSDate *expected = [calendar dateByAddingUnit:NSCalendarUnitDay value:(NSInteger)index + 1 toDate:today options:0];
        if (![day.dateText isEqualToString:[formatter stringFromDate:expected]] || day.summary.length == 0 || day.symbolName.length == 0 ||
            ![dayRangePattern firstMatchInString:day.rangeText options:0 range:NSMakeRange(0, day.rangeText.length)]) return NO;
        if (index == 0 && ![day.dayTitle isEqualToString:@"明天"]) return NO;
        if (index == 1 && ![day.dayTitle isEqualToString:@"后天"]) return NO;
    }
    return YES;
}

static int QTWeatherRunLiveTest(void) {
    @autoreleasepool {
        QTWeatherProvider *provider = [QTWeatherProvider new];
        __block BOOL callbackOffMain = NO;
        provider.onUpdate = ^{ if (!NSThread.isMainThread) callbackOffMain = YES; };
        [provider configureWithEnabled:YES city:@"苏州市" refreshMode:1 interval:900];
        [provider bubbleDidShow];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30.0];
        while ((!QTWeatherLiveValuesAreValid(provider) || [provider.airQualityText isEqualToString:@"US AQI（无单位）：查询中…"]) && deadline.timeIntervalSinceNow > 0) {
            [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        BOOL valid = QTWeatherLiveValuesAreValid(provider) && !callbackOffMain;
        if (!valid) {
            fprintf(stderr, "Live weather test failed within 30 seconds (summary: %s, days: %lu)\n", provider.summary.UTF8String ?: "unavailable", (unsigned long)provider.dailyForecasts.count);
        } else {
            printf("Live weather passed: %s, %s, %s, %s\n", provider.cityTitle.UTF8String, provider.temperatureText.UTF8String, provider.rangeText.UTF8String, provider.airQualityText.UTF8String);
            for (QTWeatherDayForecast *day in provider.dailyForecasts) {
                printf("  %s %s: %s, %s, %s\n", day.dateText.UTF8String, day.dayTitle.UTF8String, day.summary.UTF8String, day.rangeText.UTF8String, day.symbolName.UTF8String);
            }
        }
        [provider configureWithEnabled:NO city:@"苏州市" refreshMode:1 interval:900];
        return valid ? 0 : 1;
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 2 && strcmp(argv[1], "--live") == 0) return QTWeatherRunLiveTest();
        QTWeatherTestCoordinates();
        QTWeatherTestCurrentAndThreeDayLimit();
        QTWeatherTestCalendarBoundaries();
        QTWeatherTestDuplicatesAndGaps();
        QTWeatherTestMalformedDaily();
        QTWeatherTestInvalidDatesAndCurrent();
        QTWeatherTestHourlyParsing();
        QTWeatherTestProviderHourlyAndNumeric();
        QTWeatherTestAQI();
        QTWeatherTestProviderCacheAndCityChanges();
        QTWeatherTestLateGenerationResponses();
        QTWeatherTestMidnightCache();
        QTWeatherTestGeocodingGeneration();
        printf("WeatherTests passed: %lu assertions (offline parsing, async delivery, cache, city changes, midnight, generation)\n", (unsigned long)QTWeatherAssertionCount);
    }
    return 0;
}

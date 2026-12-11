#import "QTWeather.h"
#import <math.h>
#import <stdlib.h>

static NSString * const QTWeatherParseErrorDomain = @"com.mowang.quicktimefestival.weather.parse";
static const NSTimeInterval QTWeatherCacheLifetime = 300.0;
static const NSTimeInterval QTWeatherDefaultInterval = 900.0;
static const NSTimeInterval QTWeatherMinimumInterval = 300.0;
static const NSTimeInterval QTWeatherMaximumBackoff = 3600.0;

@interface QTWeatherDayForecast ()
- (instancetype)initWithDateText:(NSString *)dateText
                       dayTitle:(NSString *)dayTitle
                        summary:(NSString *)summary
                      rangeText:(NSString *)rangeText
                     symbolName:(NSString *)symbolName
             minimumTemperature:(double)minimumTemperature
             maximumTemperature:(double)maximumTemperature;
@end

@implementation QTWeatherDayForecast

- (instancetype)initWithDateText:(NSString *)dateText dayTitle:(NSString *)dayTitle summary:(NSString *)summary rangeText:(NSString *)rangeText symbolName:(NSString *)symbolName minimumTemperature:(double)minimumTemperature maximumTemperature:(double)maximumTemperature {
    self = [super init];
    if (self) {
        _dateText = [dateText copy];
        _dayTitle = [dayTitle copy];
        _summary = [summary copy];
        _rangeText = [rangeText copy];
        _minimumTemperature = minimumTemperature;
        _maximumTemperature = maximumTemperature;
        _symbolName = [symbolName copy];
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}

+ (BOOL)accessInstanceVariablesDirectly {
    return NO;
}

@end

static NSCalendar *QTWeatherCalendar(void) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    return calendar;
}

static BOOL QTWeatherReadDigits(NSString *text, NSUInteger location, NSUInteger length, NSInteger *result) {
    NSInteger value = 0;
    for (NSUInteger index = location; index < location + length; index++) {
        unichar digit = [text characterAtIndex:index];
        if (digit < '0' || digit > '9') return NO;
        value = value * 10 + (digit - '0');
    }
    if (result) *result = value;
    return YES;
}

static NSDate * _Nullable QTWeatherDayFromText(id value, NSCalendar *calendar) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = value;
    if (text.length != 10 || [text characterAtIndex:4] != '-' || [text characterAtIndex:7] != '-') return nil;
    NSInteger year = 0, month = 0, day = 0;
    if (!QTWeatherReadDigits(text, 0, 4, &year) || !QTWeatherReadDigits(text, 5, 2, &month) || !QTWeatherReadDigits(text, 8, 2, &day) ||
        year < 1 || month < 1 || month > 12 || day < 1 || day > 31) return nil;
    NSDateComponents *components = [NSDateComponents new];
    components.era = 1;
    components.year = year;
    components.month = month;
    components.day = day;
    NSDate *date = [calendar dateFromComponents:components];
    if (!date) return nil;
    NSDateComponents *checked = [calendar components:NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    // NSCalendar normalizes e.g. February 30; only an exact round trip is valid.
    return (checked.era == 1 && checked.year == year && checked.month == month && checked.day == day) ? date : nil;
}

static NSDate * _Nullable QTWeatherCurrentDay(id value, NSCalendar *calendar) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = value;
    if ((text.length != 16 && text.length != 19) || [text characterAtIndex:10] != 'T' || [text characterAtIndex:13] != ':') return nil;
    NSInteger hour = 0, minute = 0, second = 0;
    if (!QTWeatherReadDigits(text, 11, 2, &hour) || !QTWeatherReadDigits(text, 14, 2, &minute) || hour > 23 || minute > 59) return nil;
    if (text.length == 19 && ([text characterAtIndex:16] != ':' || !QTWeatherReadDigits(text, 17, 2, &second) || second > 59)) return nil;
    return QTWeatherDayFromText([text substringToIndex:10], calendar);
}

static NSDate * _Nullable QTWeatherTimestamp(id value, NSCalendar *calendar) {
    NSDate *day = QTWeatherCurrentDay(value, calendar);
    if (!day) return nil;
    NSString *text = value;
    NSInteger hour = 0, minute = 0, second = 0;
    QTWeatherReadDigits(text, 11, 2, &hour);
    QTWeatherReadDigits(text, 14, 2, &minute);
    if (text.length == 19) QTWeatherReadDigits(text, 17, 2, &second);
    return [day dateByAddingTimeInterval:hour * 3600.0 + minute * 60.0 + second];
}

static NSString *QTWeatherHourlySummary(NSArray<NSDictionary *> *samples, NSDate *now) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    formatter.dateFormat = @"HH:mm";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSDictionary *sample in samples) {
        NSDate *date = sample[@"date"];
        NSTimeInterval ahead = [date timeIntervalSinceDate:now];
        if (ahead > 0.0 && ahead <= 7200.0) {
            [parts addObject:[NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:date], sample[@"summary"]]];
        }
    }
    return parts.count ? [@"未来2小时：" stringByAppendingString:[parts componentsJoinedByString:@"；"]] : @"未来2小时天气暂不可用";
}

static NSString *QTWeatherDateText(NSDate *date) {
    NSDateComponents *components = [QTWeatherCalendar() components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)components.year, (long)components.month, (long)components.day];
}

static BOOL QTWeatherIsNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}

static NSString *QTWeatherTrimmedString(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static BOOL QTWeatherScanCoordinate(NSString *value, double *result) {
    NSString *trimmed = QTWeatherTrimmedString(value);
    if (trimmed.length == 0) return NO;
    NSScanner *scanner = [NSScanner scannerWithString:trimmed];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double parsed = 0;
    if (![scanner scanDouble:&parsed] || !scanner.isAtEnd || !isfinite(parsed)) return NO;
    if (result) *result = parsed;
    return YES;
}

static BOOL QTWeatherParseCoordinates(NSString *value, double *latitude, double *longitude) {
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@","];
    if (parts.count != 2) return NO;
    double lat = 0, lon = 0;
    if (!QTWeatherScanCoordinate(parts[0], &lat) || !QTWeatherScanCoordinate(parts[1], &lon)) return NO;
    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return NO;
    if (latitude) *latitude = lat;
    if (longitude) *longitude = lon;
    return YES;
}

static BOOL QTWeatherValidCoordinate(double latitude, double longitude) {
    return isfinite(latitude) && isfinite(longitude) && latitude >= -90.0 && latitude <= 90.0 && longitude >= -180.0 && longitude <= 180.0;
}

static NSString *QTWeatherCondition(NSInteger code, BOOL isDay, NSString **symbolName) {
    NSString *description = @"天气状况未知";
    NSString *symbol = @"questionmark.circle";
    if (code == 0) {
        description = @"晴";
        symbol = isDay ? @"sun.max.fill" : @"moon.stars.fill";
    } else if (code == 1) {
        description = @"大部晴朗";
        symbol = isDay ? @"cloud.sun.fill" : @"cloud.moon.fill";
    } else if (code == 2) {
        description = @"多云";
        symbol = isDay ? @"cloud.sun.fill" : @"cloud.moon.fill";
    } else if (code == 3) {
        description = @"阴";
        symbol = @"cloud.fill";
    } else if (code == 45 || code == 48) {
        description = @"雾";
        symbol = @"cloud.fog.fill";
    } else if (code >= 51 && code <= 57) {
        description = @"毛毛雨";
        symbol = @"cloud.drizzle.fill";
    } else if (code >= 61 && code <= 67) {
        description = @"降雨";
        symbol = @"cloud.rain.fill";
    } else if (code >= 71 && code <= 77) {
        description = @"降雪";
        symbol = @"cloud.snow.fill";
    } else if (code >= 80 && code <= 82) {
        description = @"阵雨";
        symbol = @"cloud.heavyrain.fill";
    } else if (code == 85 || code == 86) {
        description = @"阵雪";
        symbol = @"cloud.snow.fill";
    } else if (code == 95 || code == 96 || code == 99) {
        description = @"雷暴";
        symbol = @"cloud.bolt.rain.fill";
    }
    if (symbolName) *symbolName = symbol;
    return description;
}

static NSString *QTWeatherTimeText(id rawTime) {
    if ([rawTime isKindOfClass:NSString.class]) {
        NSString *time = (NSString *)rawTime;
        NSRange separator = [time rangeOfString:@"T"];
        if (separator.location != NSNotFound && time.length >= separator.location + 6) {
            NSString *clock = [time substringWithRange:NSMakeRange(separator.location + 1, 5)];
            if ([clock characterAtIndex:2] == ':') return [NSString stringWithFormat:@"更新于 %@", clock];
        }
    }
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    formatter.dateFormat = @"HH:mm";
    return [NSString stringWithFormat:@"更新于 %@", [formatter stringFromDate:NSDate.date]];
}

static BOOL QTWeatherIsTemperature(id value) {
    // Wider than observed terrestrial extremes, but rejects corrupt/unit-mismatched data.
    return QTWeatherIsNumber(value) && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
        [value doubleValue] >= -100.0 && [value doubleValue] <= 70.0;
}

static BOOL QTWeatherIsCode(id value) {
    if (!QTWeatherIsNumber(value) || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double code = [value doubleValue];
    return code >= 0 && code <= 99 && floor(code) == code;
}

static BOOL QTWeatherIsDailyCode(id value) {
    if (!QTWeatherIsCode(value)) return NO;
    switch ([value integerValue]) {
        case 0: case 1: case 2: case 3: case 45: case 48:
        case 51: case 53: case 55: case 56: case 57:
        case 61: case 63: case 65: case 66: case 67:
        case 71: case 73: case 75: case 77:
        case 80: case 81: case 82: case 85: case 86:
        case 95: case 96: case 99:
            return YES;
        default:
            return NO;
    }
}

static NSArray *QTWeatherArray(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}

static NSDictionary * _Nullable QTWeatherParseForecastPayload(id payload) {
    if (![payload isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *current = payload[@"current"];
    if (![current isKindOfClass:NSDictionary.class]) return nil;
    id temperature = current[@"temperature_2m"];
    id weatherCodeValue = current[@"weather_code"];
    id isDayValue = current[@"is_day"];
    if (!QTWeatherIsTemperature(temperature) || !QTWeatherIsCode(weatherCodeValue) || !QTWeatherIsNumber(isDayValue) ||
        ([isDayValue doubleValue] != 0.0 && [isDayValue doubleValue] != 1.0)) return nil;
    NSString *symbol = nil;
    NSString *condition = QTWeatherCondition([weatherCodeValue integerValue], [isDayValue boolValue], &symbol);
    NSCalendar *calendar = QTWeatherCalendar();
    NSDate *currentDay = QTWeatherCurrentDay(current[@"time"], calendar);
    NSString *sourceDateText = currentDay ? [current[@"time"] substringToIndex:10] : @"";
    NSMutableDictionary *dto = [@{
        @"temperatureValue": @([temperature doubleValue]),
        @"temperatureText": [NSString stringWithFormat:@"%.0f°", [temperature doubleValue]],
        @"rangeText": @"—",
        @"summary": condition,
        @"symbolName": symbol ?: @"questionmark.circle",
        @"updatedText": QTWeatherTimeText(current[@"time"]),
        @"sourceDateText": sourceDateText,
        @"dailyForecasts": @[],
    } mutableCopy];
    NSDictionary *hourly = [payload[@"hourly"] isKindOfClass:NSDictionary.class] ? payload[@"hourly"] : nil;
    NSArray *hourTimes = QTWeatherArray(hourly[@"time"]);
    NSArray *hourCodes = QTWeatherArray(hourly[@"weather_code"]);
    NSMutableDictionary<NSDate *, NSDictionary *> *samplesByDate = [NSMutableDictionary dictionary];
    for (NSUInteger index = 0; index < hourTimes.count && index < hourCodes.count; index++) {
        NSDate *date = QTWeatherTimestamp(hourTimes[index], calendar);
        if (!date || !QTWeatherIsDailyCode(hourCodes[index]) || samplesByDate[date]) continue;
        samplesByDate[date] = @{@"date": date, @"summary": QTWeatherCondition([hourCodes[index] integerValue], YES, NULL)};
    }
    NSMutableArray<NSDictionary *> *samples = [NSMutableArray array];
    for (NSDate *date in [samplesByDate.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [samples addObject:samplesByDate[date]];
    }
    dto[@"hourlySamples"] = [samples copy];
    NSDate *sourceTime = QTWeatherTimestamp(current[@"time"], calendar);
    dto[@"hourlySummaryText"] = sourceTime ? QTWeatherHourlySummary(samples, sourceTime) : @"未来2小时天气暂不可用";
    // A missing/bad daily section never makes a valid current observation unusable.
    NSDictionary *daily = [payload[@"daily"] isKindOfClass:NSDictionary.class] ? payload[@"daily"] : nil;
    if (!currentDay || !daily) return [dto copy];
    NSArray *times = QTWeatherArray(daily[@"time"]);
    NSArray *maximums = QTWeatherArray(daily[@"temperature_2m_max"]);
    NSArray *minimums = QTWeatherArray(daily[@"temperature_2m_min"]);
    NSArray *codes = QTWeatherArray(daily[@"weather_code"]);
    NSMutableDictionary<NSString *, QTWeatherDayForecast *> *forecastsByDate = [NSMutableDictionary dictionary];
    BOOL foundTodayRange = NO;
    for (NSUInteger index = 0; index < times.count; index++) {
        // Only complete rows at the same index may be used; never shift/pad arrays.
        if (index >= maximums.count || index >= minimums.count) continue;
        NSDate *date = QTWeatherDayFromText(times[index], calendar);
        id maximum = maximums[index], minimum = minimums[index];
        if (!date || !QTWeatherIsTemperature(maximum) || !QTWeatherIsTemperature(minimum) || [minimum doubleValue] > [maximum doubleValue]) continue;
        NSInteger offset = [calendar components:NSCalendarUnitDay fromDate:currentDay toDate:date options:0].day;
        if (offset == 0 && !foundTodayRange) {
            dto[@"maximumValue"] = maximum;
            dto[@"minimumValue"] = minimum;
            dto[@"rangeText"] = [NSString stringWithFormat:@"最高 %.0f° / 最低 %.0f°", [maximum doubleValue], [minimum doubleValue]];
            foundTodayRange = YES;
        }
        if (offset < 1 || offset > 3 || index >= codes.count || !QTWeatherIsDailyCode(codes[index])) continue;
        NSString *dateText = times[index];
        if (forecastsByDate[dateText]) continue; // First complete, valid row wins.
        NSString *dayTitle = nil;
        if (offset == 1) dayTitle = @"明天";
        else if (offset == 2) dayTitle = @"后天";
        else {
            NSDateComponents *parts = [calendar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
            dayTitle = [NSString stringWithFormat:@"%ld/%ld", (long)parts.month, (long)parts.day];
        }
        NSString *daySymbol = nil;
        NSString *summary = QTWeatherCondition([codes[index] integerValue], YES, &daySymbol);
        NSString *rangeText = [NSString stringWithFormat:@"%.0f°–%.0f°", [minimum doubleValue], [maximum doubleValue]];
        forecastsByDate[dateText] = [[QTWeatherDayForecast alloc] initWithDateText:dateText
                                                                      dayTitle:dayTitle
                                                                       summary:summary
                                                                     rangeText:rangeText
                                                                    symbolName:daySymbol ?: @"questionmark.circle"
                                                            minimumTemperature:[minimum doubleValue]
                                                            maximumTemperature:[maximum doubleValue]];
    }
    NSMutableArray<QTWeatherDayForecast *> *forecasts = [NSMutableArray arrayWithCapacity:3];
    for (NSString *dateText in [forecastsByDate.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [forecasts addObject:forecastsByDate[dateText]];
    }
    dto[@"dailyForecasts"] = [forecasts copy];
    return [dto copy];
}

static NSDictionary * _Nullable QTWeatherParseAQIPayload(id payload) {
    if (![payload isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *current = payload[@"current"];
    id value = [current isKindOfClass:NSDictionary.class] ? current[@"us_aqi"] : nil;
    if (!QTWeatherIsNumber(value) || [value doubleValue] < 0) return nil;
    double aqi = [value doubleValue];
    return @{
        @"usAQI": @(aqi),
        @"airQualityText": [NSString stringWithFormat:@"US AQI（无单位）：%.0f", aqi],
    };
}

#ifdef QTWEATHER_TESTING
BOOL QTWeatherTestParseCoordinates(NSString *value, double *latitude, double *longitude) {
    return QTWeatherParseCoordinates(value, latitude, longitude);
}
NSDictionary * _Nullable QTWeatherTestParseForecastPayload(id payload) {
    return QTWeatherParseForecastPayload(payload);
}
NSDictionary * _Nullable QTWeatherTestParseAQIPayload(id payload) {
    return QTWeatherParseAQIPayload(payload);
}
#endif

static NSString *QTWeatherCityQuery(NSString *city) {
    NSString *result = QTWeatherTrimmedString(city);
    if ([result hasSuffix:@"市"] && result.length > 1) result = [result substringToIndex:result.length - 1];
    return result;
}

static NSURL * _Nullable QTWeatherURL(NSString *base, NSArray<NSURLQueryItem *> *items) {
    NSURLComponents *components = [NSURLComponents componentsWithString:base];
    components.queryItems = items;
    return components.URL;
}

static id _Nullable QTWeatherJSONObject(NSData *data, NSURLResponse *response, NSError *error) {
    if (error || ![response isKindOfClass:NSHTTPURLResponse.class]) return nil;
    NSInteger statusCode = ((NSHTTPURLResponse *)response).statusCode;
    if (statusCode < 200 || statusCode >= 300) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
}

@interface QTWeatherProvider ()
- (instancetype)initWithSession:(NSURLSession *)session;
- (NSDate *)currentDate;
@end

@implementation QTWeatherProvider {
    NSURLSession *_session;
    NSURLSessionDataTask *_geocodingTask;
    NSURLSessionDataTask *_forecastTask;
    NSURLSessionDataTask *_airQualityTask;
    NSTimer *_timer;
    NSMutableDictionary<NSString *, NSMutableDictionary *> *_cacheByCity;
    NSString *_cityQuery;
    NSString *_cityCacheKey;
    NSInteger _refreshMode;
    NSTimeInterval _refreshInterval;
    NSUInteger _generation;
    NSUInteger _failureCount;
    NSDate *_retryAfterDate;
    NSDictionary *_pendingAirQualityDTO;
    NSUInteger _pendingAirQualityGeneration;
    BOOL _pendingAirQualityReceived;
    BOOL _enabled;
    BOOL _bubbleVisible;
    NSArray<QTWeatherDayForecast *> *_dailyForecasts;
    NSString *_forecastDateText;
    double _minimumTemperature;
    double _maximumTemperature;
    NSArray<NSDictionary *> *_hourlySamples;
}

@synthesize onUpdate = _onUpdate;
@synthesize cityTitle = _cityTitle;
@synthesize summary = _summary;
@synthesize temperatureText = _temperatureText;
@synthesize rangeText = _rangeText;
@synthesize airQualityText = _airQualityText;
@synthesize updatedText = _updatedText;
@synthesize symbolName = _symbolName;
@synthesize loading = _loading;
@synthesize hasData = _hasData;

- (instancetype)init {
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    configuration.URLCache = nil;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.timeoutIntervalForRequest = 15.0;
    configuration.timeoutIntervalForResource = 25.0;
    configuration.HTTPShouldSetCookies = NO;
    return [self initWithSession:[NSURLSession sessionWithConfiguration:configuration]];
}

- (instancetype)initWithSession:(NSURLSession *)session {
    self = [super init];
    if (self) {
        _session = session;
        _cacheByCity = [NSMutableDictionary dictionary];
        _cityQuery = @"";
        _cityCacheKey = @"";
        _refreshMode = 0;
        _refreshInterval = QTWeatherDefaultInterval;
        _cityTitle = @"天气";
        _summary = @"尚未查询天气";
        _temperatureText = @"—";
        _rangeText = @"—";
        _airQualityText = @"US AQI（无单位）：暂不可用";
        _updatedText = @"—";
        _symbolName = @"cloud";
        _dailyForecasts = @[];
        _forecastDateText = @"";
        _minimumTemperature = NAN;
        _maximumTemperature = NAN;
        _hourlySamples = @[];
    }
    return self;
}

- (NSDate *)currentDate {
    return NSDate.date;
}

- (NSArray<QTWeatherDayForecast *> *)dailyForecasts {
    [self assertMainThread];
    // Even an already-open bubble must not render yesterday's "明天" after midnight.
    return (_enabled && [_forecastDateText isEqualToString:QTWeatherDateText([self currentDate])]) ? _dailyForecasts : @[];
}

- (double)minimumTemperature {
    [self assertMainThread];
    return (_enabled && [_forecastDateText isEqualToString:QTWeatherDateText([self currentDate])]) ? _minimumTemperature : NAN;
}

- (double)maximumTemperature {
    [self assertMainThread];
    return (_enabled && [_forecastDateText isEqualToString:QTWeatherDateText([self currentDate])]) ? _maximumTemperature : NAN;
}

- (NSString *)hourlySummaryText {
    [self assertMainThread];
    return QTWeatherHourlySummary((_enabled && _hasData) ? _hourlySamples : @[], [self currentDate]);
}

- (void)applyDailyForecastsFromData:(NSDictionary *)data {
    _minimumTemperature = QTWeatherIsTemperature(data[@"minimumValue"]) ? [data[@"minimumValue"] doubleValue] : NAN;
    _maximumTemperature = QTWeatherIsTemperature(data[@"maximumValue"]) ? [data[@"maximumValue"] doubleValue] : NAN;
    _hourlySamples = [data[@"hourlySamples"] isKindOfClass:NSArray.class] ? [data[@"hourlySamples"] copy] : @[];
    _forecastDateText = [data[@"sourceDateText"] isKindOfClass:NSString.class] ? [data[@"sourceDateText"] copy] : @"";
    _dailyForecasts = [_forecastDateText isEqualToString:QTWeatherDateText([self currentDate])] && [data[@"dailyForecasts"] isKindOfClass:NSArray.class]
        ? [data[@"dailyForecasts"] copy] : @[];
}

- (void)assertMainThread {
    NSAssert(NSThread.isMainThread, @"QTWeatherProvider must be used on the main thread");
}

- (void)notifyUpdate {
    [self assertMainThread];
    void (^callback)(void) = self.onUpdate;
    if (callback) callback();
}

- (void)invalidateTimer {
    [_timer invalidate];
    _timer = nil;
}

- (void)cancelNetworkRequestsAndAdvanceGeneration {
    _generation += 1;
    [_geocodingTask cancel];
    [_forecastTask cancel];
    [_airQualityTask cancel];
    _geocodingTask = nil;
    _forecastTask = nil;
    _airQualityTask = nil;
    _loading = NO;
}

- (void)resetDisplayWithSummary:(NSString *)message cityTitle:(NSString *)title {
    _cityTitle = [title copy] ?: @"天气";
    _summary = [message copy];
    _temperatureText = @"—";
    _rangeText = @"—";
    _airQualityText = @"US AQI（无单位）：暂不可用";
    _updatedText = @"—";
    _symbolName = @"questionmark.circle";
    _dailyForecasts = @[];
    _forecastDateText = @"";
    _minimumTemperature = NAN;
    _maximumTemperature = NAN;
    _hourlySamples = @[];
    _loading = NO;
    _hasData = NO;
}

- (void)configureWithEnabled:(BOOL)enabled city:(NSString *)city refreshMode:(NSInteger)mode interval:(NSTimeInterval)interval {
    [self assertMainThread];
    NSString *query = QTWeatherCityQuery(city ?: @"");
    NSString *cacheKey = query.lowercaseString;
    NSInteger normalizedMode = (mode == 1) ? 1 : 0;
    NSTimeInterval normalizedInterval = (isfinite(interval) && interval > 0.0) ? MAX(QTWeatherMinimumInterval, interval) : QTWeatherDefaultInterval;
    BOOL wasEnabled = _enabled;
    BOOL cityChanged = ![_cityCacheKey isEqualToString:cacheKey];
    BOOL modeChanged = _refreshMode != normalizedMode;
    BOOL intervalChanged = fabs(_refreshInterval - normalizedInterval) > 0.001;
    _cityQuery = query;
    _cityCacheKey = cacheKey;
    _refreshMode = normalizedMode;
    _refreshInterval = normalizedInterval;
    _enabled = enabled;

    if (!enabled) {
        [self invalidateTimer];
        if (wasEnabled || cityChanged) [self cancelNetworkRequestsAndAdvanceGeneration];
        if (wasEnabled || cityChanged || ![_summary isEqualToString:@"天气已关闭"]) {
            [self resetDisplayWithSummary:@"天气已关闭" cityTitle:(query.length ? query : @"天气")];
            [self notifyUpdate];
        }
        return;
    }

    if (cityChanged) {
        [self cancelNetworkRequestsAndAdvanceGeneration];
        _failureCount = 0;
        _retryAfterDate = nil;
        [self resetDisplayWithSummary:(query.length ? @"等待天气查询" : @"请输入城市名或纬度,经度") cityTitle:(query.length ? query : @"天气")];
    }

    if (_refreshMode == 0) {
        if (wasEnabled == NO || modeChanged || intervalChanged || cityChanged) {
            [self invalidateTimer];
            _timer = [NSTimer scheduledTimerWithTimeInterval:_refreshInterval
                                                     target:self
                                                   selector:@selector(qt_timerFired:)
                                                   userInfo:nil
                                                    repeats:YES];
        }
        if (!wasEnabled || cityChanged || modeChanged || intervalChanged) [self refreshIfNeeded];
    } else {
        [self invalidateTimer];
        if (cityChanged) [self notifyUpdate];
        if (_bubbleVisible && (!wasEnabled || cityChanged || modeChanged)) [self refreshIfNeeded];
    }
}

- (void)qt_timerFired:(NSTimer *)timer {
    [self assertMainThread];
    if (_enabled && _refreshMode == 0) [self refreshIfNeeded];
}

- (void)bubbleDidShow {
    [self assertMainThread];
    _bubbleVisible = YES;
    if (_enabled && _refreshMode == 1) [self refreshIfNeeded];
}

- (void)bubbleDidHide {
    [self assertMainThread];
    _bubbleVisible = NO;
}

- (void)refreshIfNeeded {
    [self assertMainThread];
    if (!_enabled || _loading) return;
    NSDate *now = [self currentDate];
    NSMutableDictionary *cached = _cacheByCity[_cityCacheKey];
    NSDate *cachedAt = cached[@"date"];
    NSDictionary *cachedData = cached[@"data"];
    BOOL sameSourceDay = [cachedData isKindOfClass:NSDictionary.class] &&
        [cachedData[@"sourceDateText"] isKindOfClass:NSString.class] &&
        [cachedData[@"sourceDateText"] isEqualToString:QTWeatherDateText(now)];
    if (sameSourceDay && [cachedAt isKindOfClass:NSDate.class] && [now timeIntervalSinceDate:cachedAt] >= 0.0 && [now timeIntervalSinceDate:cachedAt] < QTWeatherCacheLifetime) {
        [self applyCachedData:cachedData];
        [self notifyUpdate];
        return;
    }
    if (_retryAfterDate && [now compare:_retryAfterDate] == NSOrderedAscending) {
        if (!_hasData) {
            _summary = @"天气获取失败，请稍后重试";
            _symbolName = @"exclamationmark.cloud";
            [self notifyUpdate];
        }
        return;
    }
    if (_cityQuery.length == 0) {
        [self resetDisplayWithSummary:@"请输入城市名或纬度,经度" cityTitle:@"天气"];
        [self notifyUpdate];
        return;
    }
    _loading = YES;
    NSUInteger requestGeneration = ++_generation;
    _pendingAirQualityDTO = nil;
    _pendingAirQualityGeneration = requestGeneration;
    _pendingAirQualityReceived = NO;
    if (!_hasData) {
        _summary = @"正在查询天气…";
        _symbolName = @"cloud";
    }
    [self notifyUpdate];
    if (!_enabled || _generation != requestGeneration) return;

    double latitude = 0.0, longitude = 0.0;
    if (QTWeatherParseCoordinates(_cityQuery, &latitude, &longitude)) {
        NSString *title = [NSString stringWithFormat:@"%.4f, %.4f", latitude, longitude];
        [self fetchForecastAtLatitude:latitude longitude:longitude cityTitle:title generation:requestGeneration];
        return;
    }
    if ([_cityQuery containsString:@","]) {
        [self failWeatherWithMessage:@"坐标无效，请输入有效的纬度,经度" generation:requestGeneration];
        return;
    }

    NSURL *url = QTWeatherURL(@"https://geocoding-api.open-meteo.com/v1/search", @[
        [NSURLQueryItem queryItemWithName:@"name" value:_cityQuery],
        [NSURLQueryItem queryItemWithName:@"count" value:@"10"],
        [NSURLQueryItem queryItemWithName:@"language" value:@"zh"],
        [NSURLQueryItem queryItemWithName:@"format" value:@"json"],
        [NSURLQueryItem queryItemWithName:@"countryCode" value:@"CN"],
    ]);
    if (!url) {
        [self failWeatherWithMessage:@"城市搜索暂不可用，请稍后重试" generation:requestGeneration];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _geocodingTask = [_session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id payload = data ? QTWeatherJSONObject(data, response, error) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            QTWeatherProvider *strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_enabled || strongSelf->_generation != requestGeneration) return;
            strongSelf->_geocodingTask = nil;
            double foundLatitude = 0.0, foundLongitude = 0.0;
            NSString *resolvedTitle = nil;
            if ([payload isKindOfClass:NSDictionary.class] && [payload[@"results"] isKindOfClass:NSArray.class]) {
                for (id result in (NSArray *)payload[@"results"]) {
                    if (![result isKindOfClass:NSDictionary.class]) continue;
                    id latValue = result[@"latitude"];
                    id lonValue = result[@"longitude"];
                    if (!QTWeatherIsNumber(latValue) || !QTWeatherIsNumber(lonValue)) continue;
                    double candidateLatitude = [latValue doubleValue];
                    double candidateLongitude = [lonValue doubleValue];
                    if (!QTWeatherValidCoordinate(candidateLatitude, candidateLongitude)) continue;
                    foundLatitude = candidateLatitude;
                    foundLongitude = candidateLongitude;
                    id name = result[@"name"];
                    resolvedTitle = [name isKindOfClass:NSString.class] ? name : strongSelf->_cityQuery;
                    break;
                }
            }
            if (!resolvedTitle) {
                NSString *message = ([payload isKindOfClass:NSDictionary.class] && [payload[@"results"] isKindOfClass:NSArray.class])
                    ? @"未找到城市，请检查名称或输入坐标"
                    : @"城市搜索失败，请检查网络后重试";
                [strongSelf failWeatherWithMessage:message generation:requestGeneration];
                return;
            }
            [strongSelf fetchForecastAtLatitude:foundLatitude longitude:foundLongitude cityTitle:resolvedTitle generation:requestGeneration];
        });
    }];
    [_geocodingTask resume];
}

- (void)fetchForecastAtLatitude:(double)latitude longitude:(double)longitude cityTitle:(NSString *)cityTitle generation:(NSUInteger)requestGeneration {
    if (!QTWeatherValidCoordinate(latitude, longitude)) {
        [self failWeatherWithMessage:@"坐标无效，请输入有效的纬度,经度" generation:requestGeneration];
        return;
    }
    NSArray<NSURLQueryItem *> *coordinates = @[
        [NSURLQueryItem queryItemWithName:@"latitude" value:[NSString stringWithFormat:@"%.8f", latitude]],
        [NSURLQueryItem queryItemWithName:@"longitude" value:[NSString stringWithFormat:@"%.8f", longitude]],
    ];
    NSMutableArray<NSURLQueryItem *> *weatherItems = [coordinates mutableCopy];
    [weatherItems addObjectsFromArray:@[
        [NSURLQueryItem queryItemWithName:@"current" value:@"temperature_2m,weather_code,is_day"],
        [NSURLQueryItem queryItemWithName:@"daily" value:@"weather_code,temperature_2m_max,temperature_2m_min"],
        [NSURLQueryItem queryItemWithName:@"hourly" value:@"weather_code"],
        [NSURLQueryItem queryItemWithName:@"timezone" value:@"Asia/Shanghai"],
        [NSURLQueryItem queryItemWithName:@"forecast_days" value:@"4"],
    ]];
    NSURL *weatherURL = QTWeatherURL(@"https://api.open-meteo.com/v1/forecast", weatherItems);
    NSArray<NSURLQueryItem *> *airItems = [coordinates arrayByAddingObjectsFromArray:@[
        [NSURLQueryItem queryItemWithName:@"current" value:@"us_aqi"],
        [NSURLQueryItem queryItemWithName:@"timezone" value:@"Asia/Shanghai"],
        [NSURLQueryItem queryItemWithName:@"forecast_days" value:@"1"],
    ]];
    NSURL *airURL = QTWeatherURL(@"https://air-quality-api.open-meteo.com/v1/air-quality", airItems);
    if (!weatherURL) {
        [self failWeatherWithMessage:@"天气服务暂不可用，请稍后重试" generation:requestGeneration];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _forecastTask = [_session dataTaskWithURL:weatherURL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id payload = data ? QTWeatherJSONObject(data, response, error) : nil;
        NSDictionary *dto = QTWeatherParseForecastPayload(payload);
        dispatch_async(dispatch_get_main_queue(), ^{
            QTWeatherProvider *strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_enabled || strongSelf->_generation != requestGeneration) return;
            strongSelf->_forecastTask = nil;
            if (!dto) {
                [strongSelf->_airQualityTask cancel];
                strongSelf->_airQualityTask = nil;
                [strongSelf failWeatherWithMessage:@"天气获取失败，请稍后重试" generation:requestGeneration];
                return;
            }
            [strongSelf applyForecastDTO:dto cityTitle:cityTitle generation:requestGeneration];
        });
    }];
    [_forecastTask resume];

    if (airURL) {
        _airQualityTask = [_session dataTaskWithURL:airURL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            id payload = data ? QTWeatherJSONObject(data, response, error) : nil;
            NSDictionary *dto = QTWeatherParseAQIPayload(payload);
            dispatch_async(dispatch_get_main_queue(), ^{
                QTWeatherProvider *strongSelf = weakSelf;
                if (!strongSelf || !strongSelf->_enabled || strongSelf->_generation != requestGeneration) return;
                strongSelf->_airQualityTask = nil;
                if (strongSelf->_pendingAirQualityGeneration == requestGeneration && !strongSelf->_hasData) {
                    strongSelf->_pendingAirQualityDTO = dto;
                    strongSelf->_pendingAirQualityReceived = YES;
                    return;
                }
                if (!strongSelf->_hasData) return;
                NSString *airText = dto[@"airQualityText"];
                strongSelf->_airQualityText = [airText isKindOfClass:NSString.class] ? airText : @"US AQI（无单位）：暂不可用";
                NSMutableDictionary *cache = strongSelf->_cacheByCity[strongSelf->_cityCacheKey];
                NSMutableDictionary *data = cache[@"data"];
                if ([data isKindOfClass:NSMutableDictionary.class]) data[@"airQualityText"] = strongSelf->_airQualityText;
                [strongSelf notifyUpdate];
            });
        }];
        [_airQualityTask resume];
    } else {
        _airQualityText = @"US AQI（无单位）：暂不可用";
        _pendingAirQualityDTO = nil;
        _pendingAirQualityGeneration = requestGeneration;
        _pendingAirQualityReceived = YES;
    }
}

- (void)applyForecastDTO:(NSDictionary *)dto cityTitle:(NSString *)cityTitle generation:(NSUInteger)requestGeneration {
    if (_generation != requestGeneration || !_enabled) return;
    _cityTitle = [cityTitle copy];
    _summary = [dto[@"summary"] isKindOfClass:NSString.class] ? dto[@"summary"] : @"天气状况未知";
    _temperatureText = [dto[@"temperatureText"] isKindOfClass:NSString.class] ? dto[@"temperatureText"] : @"—";
    _rangeText = [dto[@"rangeText"] isKindOfClass:NSString.class] ? dto[@"rangeText"] : @"—";
    _updatedText = [dto[@"updatedText"] isKindOfClass:NSString.class] ? dto[@"updatedText"] : @"—";
    _symbolName = [dto[@"symbolName"] isKindOfClass:NSString.class] ? dto[@"symbolName"] : @"questionmark.circle";
    [self applyDailyForecastsFromData:dto];
    NSDictionary *pendingAirDTO = (_pendingAirQualityReceived && _pendingAirQualityGeneration == requestGeneration) ? _pendingAirQualityDTO : nil;
    NSString *pendingAirText = pendingAirDTO[@"airQualityText"];
    if (_pendingAirQualityReceived && _pendingAirQualityGeneration == requestGeneration) {
        _airQualityText = [pendingAirText isKindOfClass:NSString.class] ? pendingAirText : @"US AQI（无单位）：暂不可用";
    } else {
        _airQualityText = @"US AQI（无单位）：查询中…";
    }
    _loading = NO;
    _hasData = YES;
    _failureCount = 0;
    _retryAfterDate = nil;
    NSMutableDictionary *data = [dto mutableCopy];
    data[@"cityTitle"] = _cityTitle;
    data[@"airQualityText"] = _airQualityText;
    _cacheByCity[_cityCacheKey] = [@{ @"date": [self currentDate], @"data": data } mutableCopy];
    [self notifyUpdate];
}

- (void)applyCachedData:(NSDictionary *)data {
    _cityTitle = [data[@"cityTitle"] isKindOfClass:NSString.class] ? data[@"cityTitle"] : _cityQuery;
    _summary = [data[@"summary"] isKindOfClass:NSString.class] ? data[@"summary"] : @"天气状况未知";
    _temperatureText = [data[@"temperatureText"] isKindOfClass:NSString.class] ? data[@"temperatureText"] : @"—";
    _rangeText = [data[@"rangeText"] isKindOfClass:NSString.class] ? data[@"rangeText"] : @"—";
    _airQualityText = [data[@"airQualityText"] isKindOfClass:NSString.class] ? data[@"airQualityText"] : @"US AQI（无单位）：暂不可用";
    _updatedText = [data[@"updatedText"] isKindOfClass:NSString.class] ? data[@"updatedText"] : @"—";
    _symbolName = [data[@"symbolName"] isKindOfClass:NSString.class] ? data[@"symbolName"] : @"questionmark.circle";
    [self applyDailyForecastsFromData:data];
    _loading = NO;
    _hasData = YES;
}

- (void)failWeatherWithMessage:(NSString *)message generation:(NSUInteger)requestGeneration {
    if (_generation != requestGeneration || !_enabled) return;
    _loading = NO;
    _failureCount += 1;
    double delay = MIN(QTWeatherMaximumBackoff, 60.0 * pow(2.0, (double)MIN(_failureCount - 1, 6)));
    _retryAfterDate = [[self currentDate] dateByAddingTimeInterval:delay];
    if (_hasData) {
        _summary = @"更新失败，显示上次天气";
    } else {
        _dailyForecasts = @[];
        _forecastDateText = @"";
        _minimumTemperature = NAN;
        _maximumTemperature = NAN;
        _hourlySamples = @[];
        _summary = [message copy];
        _temperatureText = @"—";
        _rangeText = @"—";
        _airQualityText = @"US AQI（无单位）：暂不可用";
        _updatedText = @"—";
        _symbolName = @"exclamationmark.cloud";
    }
    [self notifyUpdate];
}

@end

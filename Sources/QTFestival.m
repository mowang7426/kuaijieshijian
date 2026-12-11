#import "QTFestival.h"
#import <math.h>

// 无共享可变 calendar/formatter、无文件/网络/偏好设置访问。
// 日历日运算只用 Asia/Shanghai，不把相隔秒数除以 86400 当作天数。
static NSCalendar *QTCalendar(NSCalendarIdentifier identifier) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:identifier];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    calendar.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    return calendar;
}

static NSDate *QTCivilDate(NSCalendar *calendar, NSInteger year, NSInteger month, NSInteger day) {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.era = 1;
    c.year = year;
    c.month = month;
    c.day = day;
    c.hour = 12;
    NSDate *date = [calendar dateFromComponents:c];
    if (!date || !isfinite(date.timeIntervalSince1970)) return nil;
    NSDateComponents *roundtrip = [calendar components:NSCalendarUnitEra | NSCalendarUnitYear |
                                  NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    if (roundtrip.era != 1 || roundtrip.year != year || roundtrip.month != month || roundtrip.day != day) return nil;
    return [calendar startOfDayForDate:date];
}

static NSDate *QTValidatedDay(NSDate *date, NSCalendar *solar) {
    if (![date isKindOfClass:[NSDate class]] || !isfinite(date.timeIntervalSince1970)) {
        [NSException raise:NSInvalidArgumentException format:@"必须提供有限的 NSDate"];
    }
    NSDate *today = [solar startOfDayForDate:date];
    if (!today || !isfinite(today.timeIntervalSince1970) ||
        [solar component:NSCalendarUnitEra fromDate:today] != 1) {
        [NSException raise:NSInvalidArgumentException format:@"日期必须为可表示的公元日期"];
    }
    return today;
}

static NSString *QTDateText(NSCalendar *calendar, NSDate *date) {
    NSDateComponents *c = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay
                                     fromDate:date];
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)c.year, (long)c.month, (long)c.day];
}

@interface QTFestivalEntry ()
@property (nonatomic, readonly) NSUInteger catalogIndex;
- (instancetype)initWithName:(NSString *)name category:(NSString *)category index:(NSUInteger)index
                        date:(NSDate *)date today:(NSDate *)today calendar:(NSCalendar *)calendar;
@end

@implementation QTFestivalEntry
- (instancetype)initWithName:(NSString *)name category:(NSString *)category index:(NSUInteger)index
                        date:(NSDate *)date today:(NSDate *)today calendar:(NSCalendar *)calendar {
    self = [super init];
    if (self) {
        _name = [name copy];
        _categoryText = [category copy];
        _catalogIndex = index;
        _date = date;
        _daysAway = [calendar components:NSCalendarUnitDay fromDate:today toDate:date options:0].day;
        _dateText = [QTDateText(calendar, date) copy];
    }
    return self;
}
@end

#pragma mark - 二十四节气：太阳地心视黄经每隔 15 度

// 独立实现求根；以下是天文级数的数值系数，不是逐年节日日期表。
// VSOP87 地球黄经/日距与 63 项章动：NREL/TP-560-34302，表 A4.2、A4.3。
// https://www.nrel.gov/docs/fy08osti/34302.pdf
// TT-UT 使用 Espenak/Meeus 分段 ΔT；不是直接将 TT 当 UTC。
// https://eclipse.gsfc.nasa.gov/SEcat5/deltatpoly.html
// 对外只提供上海民用日期，不宣称太阳交节时刻具有秒级精度；尤其远期 ΔT 是预测。
typedef struct { double a, b, c; } QTTerm;
#define QT_COUNT(a) (sizeof(a) / sizeof((a)[0]))
static const QTTerm QTL0[] = {
    {175347046,0,0},{3341656,4.6692568,6283.07585},{34894,4.6261,12566.1517},
    {3497,2.7441,5753.3849},{3418,2.8289,3.5231},{3136,3.6277,77713.7715},
    {2676,4.4181,7860.4194},{2343,6.1352,3930.2097},{1324,0.7425,11506.7698},
    {1273,2.0371,529.691},{1199,1.1096,1577.3435},{990,5.233,5884.927},
    {902,2.045,26.298},{857,3.508,398.149},{780,1.179,5223.694},
    {753,2.533,5507.553},{505,4.583,18849.228},{492,4.205,775.523},
    {357,2.920,0.067},{317,5.849,11790.629},{284,1.899,796.298},
    {271,0.315,10977.079},{243,0.345,5486.778},{206,4.806,2544.314},
    {205,1.869,5573.143},{202,2.458,6069.777},{156,0.833,213.299},
    {132,3.411,2942.463},{126,1.083,20.775},{115,0.645,0.980},
    {103,0.636,4694.003},{102,0.976,15720.839},{102,4.267,7.114},
    {99,6.21,2146.17},{98,0.68,155.42},{86,5.98,161000.69},
    {85,1.30,6275.96},{85,3.67,71430.70},{80,1.81,17260.15},
    {79,3.04,12036.46},{75,1.76,5088.63},{74,3.50,3154.69},
    {74,4.68,801.82},{70,0.83,9437.76},{62,3.98,8827.39},
    {61,1.82,7084.90},{57,2.78,6286.60},{56,4.39,14143.50},
    {56,3.47,6279.55},{52,0.19,12139.55},{52,1.33,1748.02},
    {51,0.28,5856.48},{49,0.49,1194.45},{41,5.37,8429.24},
    {41,2.40,19651.05},{39,6.17,10447.39},{37,6.04,10213.29},
    {37,2.57,1059.38},{36,1.71,2352.87},{36,1.78,6812.77},
    {33,0.59,17789.85},{30,0.44,83996.85},{30,2.74,1349.87},{25,3.16,4690.48}
};
static const QTTerm QTL1[] = {
    {628331966747,0,0},{206059,2.678235,6283.07585},{4303,2.6351,12566.1517},
    {425,1.59,3.523},{119,5.796,26.298},{109,2.966,1577.344},
    {93,2.59,18849.23},{72,1.14,529.69},{68,1.87,398.15},
    {67,4.41,5507.55},{59,2.89,5223.69},{56,2.17,155.42},
    {45,0.40,796.30},{36,0.47,775.52},{29,2.65,7.11},
    {21,5.34,0.98},{19,1.85,5486.78},{19,4.97,213.30},
    {17,2.99,6275.96},{16,0.03,2544.31},{16,1.43,2146.17},
    {15,1.21,10977.08},{12,2.83,1748.02},{12,3.26,5088.63},
    {12,5.27,1194.45},{12,2.08,4694.00},{11,0.77,553.57},
    {10,1.30,6286.60},{10,4.24,1349.87},{9,2.70,242.73},
    {9,5.64,951.72},{8,5.30,2352.87},{6,2.65,9437.76},{6,4.67,4690.48}
};
static const QTTerm QTL2[] = {
    {52919,0,0},{8720,1.0721,6283.0758},{309,0.867,12566.152},
    {27,0.05,3.52},{16,5.19,26.30},{16,3.68,155.42},
    {10,0.76,18849.23},{9,2.06,77713.77},{7,0.83,775.52},
    {5,4.66,1577.34},{4,1.03,7.11},{4,3.44,5573.14},
    {3,5.14,796.30},{3,6.05,5507.55},{3,1.19,242.73},
    {3,6.12,529.69},{3,0.31,398.15},{3,2.28,553.57},
    {2,4.38,5223.69},{2,3.75,0.98}
};
static const QTTerm QTL3[] = {
    {289,5.844,6283.076},{35,0,0},{17,5.49,12566.15},
    {3,5.20,155.42},{1,4.72,3.52},{1,5.30,18849.23},{1,5.97,242.73}
};
static const QTTerm QTL4[] = {{114,3.142,0},{8,4.13,6283.08},{1,3.84,12566.15}};
static const QTTerm QTL5[] = {{1,3.14,0}};
static const QTTerm QTR0[] = {
    {100013989,0,0},{1670700,3.0984635,6283.07585},{13956,3.05525,12566.1517},
    {3084,5.1985,77713.7715},{1628,1.1739,5753.3849},{1576,2.8469,7860.4194},
    {925,5.453,11506.77},{542,4.564,3930.21},{472,3.661,5884.927},
    {346,0.964,5507.553},{329,5.900,5223.694},{307,0.299,5573.143},
    {243,4.273,11790.629},{212,5.847,1577.344},{186,5.022,10977.079},
    {175,3.012,18849.228},{110,5.055,5486.778},{98,0.89,6069.78},
    {86,5.69,15720.84},{86,1.27,161000.69},{65,0.27,17260.15},
    {63,0.92,529.69},{57,2.01,83996.85},{56,5.24,71430.70},
    {49,3.25,2544.31},{47,2.58,775.52},{45,5.54,9437.76},
    {43,6.01,6275.96},{39,5.36,4694.00},{38,2.39,8827.39},
    {37,0.83,19651.05},{37,4.90,12139.55},{36,1.67,12036.46},
    {35,1.84,2942.46},{33,0.24,7084.90},{32,0.18,5088.63},
    {32,1.78,398.15},{28,1.21,6286.60},{28,1.90,6279.55},{26,4.59,10447.39}
};
static const QTTerm QTR1[] = {
    {103019,1.10749,6283.07585},{1721,1.0644,12566.1517},{702,3.142,0},
    {32,1.02,18849.23},{31,2.84,5507.55},{25,1.32,5223.69},
    {18,1.42,1577.34},{10,5.91,10977.08},{9,1.42,6275.96},{9,0.27,5486.78}
};
static const QTTerm QTR2[] = {
    {4359,5.7846,6283.0758},{124,5.579,12566.152},{12,3.14,0},
    {9,3.63,77713.77},{6,1.87,5573.14},{3,5.47,18849.23}
};
static const QTTerm QTR3[] = {{145,4.273,6283.076},{7,3.92,12566.15}};
static const QTTerm QTR4[] = {{4,2.56,6283.08}};

typedef struct { int d, m, mp, f, omega; double a, b; } QTNutationTerm;
static const QTNutationTerm QTNutation[] = {
    {0,0,0,0,1,-171996,-174.2},{-2,0,0,2,2,-13187,-1.6},
    {0,0,0,2,2,-2274,-0.2},{0,0,0,0,2,2062,0.2},
    {0,1,0,0,0,1426,-3.4},{0,0,1,0,0,712,0.1},
    {-2,1,0,2,2,-517,1.2},{0,0,0,2,1,-386,-0.4},
    {0,0,1,2,2,-301,0},{-2,-1,0,2,2,217,-0.5},
    {-2,0,1,0,0,-158,0},{-2,0,0,2,1,129,0.1},
    {0,0,-1,2,2,123,0},{2,0,0,0,0,63,0},
    {0,0,1,0,1,63,0.1},{2,0,-1,2,2,-59,0},
    {0,0,-1,0,1,-58,-0.1},{0,0,1,2,1,-51,0},
    {-2,0,2,0,0,48,0},{0,0,-2,2,1,46,0},
    {2,0,0,2,2,-38,0},{0,0,2,2,2,-31,0},
    {0,0,2,0,0,29,0},{-2,0,1,2,2,29,0},
    {0,0,0,2,0,26,0},{-2,0,0,2,0,-22,0},
    {0,0,-1,2,1,21,0},{0,2,0,0,0,17,-0.1},
    {2,0,-1,0,1,16,0},{-2,2,0,2,2,-16,0.1},
    {0,1,0,0,1,-15,0},{-2,0,1,0,1,-13,0},
    {0,-1,0,0,1,-12,0},{0,0,2,-2,0,11,0},
    {2,0,-1,2,1,-10,0},{2,0,1,2,2,-8,0},
    {0,1,0,2,2,7,0},{-2,1,1,0,0,-7,0},
    {0,-1,0,2,2,-7,0},{2,0,0,2,1,-7,0},
    {2,0,1,0,0,6,0},{-2,0,2,2,2,6,0},
    {-2,0,1,2,1,6,0},{2,0,-2,0,1,-6,0},
    {2,0,0,0,1,-6,0},{0,-1,1,0,0,5,0},
    {-2,-1,0,2,1,-5,0},{-2,0,0,0,1,-5,0},
    {0,0,2,2,1,-5,0},{-2,0,2,0,1,4,0},
    {-2,1,0,2,1,4,0},{0,0,1,-2,0,4,0},
    {-1,0,1,0,0,-4,0},{-2,1,0,0,0,-4,0},
    {1,0,0,0,0,-4,0},{0,0,1,2,0,3,0},
    {0,0,-2,2,2,-3,0},{-1,-1,1,0,0,-3,0},
    {0,1,1,0,0,-3,0},{0,-1,1,2,2,-3,0},
    {2,-1,-1,2,2,-3,0},{0,0,3,2,2,-3,0},{2,-1,0,2,2,-3,0}
};
_Static_assert(QT_COUNT(QTL0) == 64 && QT_COUNT(QTL1) == 34 && QT_COUNT(QTL2) == 20,
               "VSOP87 longitude term counts");
_Static_assert(QT_COUNT(QTNutation) == 63, "Nutation term count");

static double QTSeries(const QTTerm *terms, size_t count, double t) {
    double sum = 0;
    for (size_t i = 0; i < count; ++i) sum += terms[i].a * cos(terms[i].b + terms[i].c * t);
    return sum;
}
#define QT_SERIES(a, t) QTSeries(a, QT_COUNT(a), t)

static double QTRadians(double degrees) { return degrees * M_PI / 180.0; }
static double QTNormalize(double degrees) {
    double result = fmod(degrees, 360.0);
    return result < 0 ? result + 360.0 : result;
}

static double QTDeltaT(double y) {
    double t, u;
    if (y < -500 || y >= 2150) { u = (y - 1820) / 100; return -20 + 32*u*u; }
    if (y < 500) {
        u = y / 100;
        return 10583.6 + u*(-1014.41 + u*(33.78311 + u*(-5.952053 + u*(-0.1798452 + u*(0.022174192 + u*0.0090316521)))));
    }
    if (y < 1600) {
        u = (y - 1000) / 100;
        return 1574.2 + u*(-556.01 + u*(71.23472 + u*(0.319781 + u*(-0.8503463 + u*(-0.005050998 + u*0.0083572073)))));
    }
    if (y < 1700) { t = y - 1600; return 120 + t*(-0.9808 + t*(-0.01532 + t/7129)); }
    if (y < 1800) { t = y - 1700; return 8.83 + t*(0.1603 + t*(-0.0059285 + t*(0.00013336 - t/1174000))); }
    if (y < 1860) {
        t = y - 1800;
        return 13.72 + t*(-0.332447 + t*(0.0068612 + t*(0.0041116 + t*(-0.00037436 + t*(0.0000121272 + t*(-0.0000001699 + t*0.000000000875))))));
    }
    if (y < 1900) { t = y - 1860; return 7.62 + t*(0.5737 + t*(-0.251754 + t*(0.01680668 + t*(-0.0004473624 + t/233174)))); }
    if (y < 1920) { t = y - 1900; return -2.79 + t*(1.494119 + t*(-0.0598939 + t*(0.0061966 - t*0.000197))); }
    if (y < 1941) { t = y - 1920; return 21.20 + t*(0.84493 + t*(-0.076100 + t*0.0020936)); }
    if (y < 1961) { t = y - 1950; return 29.07 + t*(0.407 + t*(-1.0/233 + t/2547)); }
    if (y < 1986) { t = y - 1975; return 45.45 + t*(1.067 + t*(-1.0/260 - t/718)); }
    if (y < 2005) { t = y - 2000; return 63.86 + t*(0.3345 + t*(-0.060374 + t*(0.0017275 + t*(0.000651814 + t*0.00002373599)))); }
    if (y < 2050) { t = y - 2000; return 62.92 + t*(0.32217 + t*0.005589); }
    u = (y - 1820) / 100;
    return -20 + 32*u*u - 0.5628*(2150 - y);
}

// 输入 TT 儒略日，输出太阳地心视黄经（度）。只需黄经，不计算地平坐标或折射。
static double QTSolarLongitude(double jde) {
    double t = (jde - 2451545.0) / 365250.0;
    double l = (QT_SERIES(QTL0,t) + t*(QT_SERIES(QTL1,t) + t*(QT_SERIES(QTL2,t)
             + t*(QT_SERIES(QTL3,t) + t*(QT_SERIES(QTL4,t) + t*QT_SERIES(QTL5,t)))))) / 1e8;
    double r = (QT_SERIES(QTR0,t) + t*(QT_SERIES(QTR1,t) + t*(QT_SERIES(QTR2,t)
             + t*(QT_SERIES(QTR3,t) + t*QT_SERIES(QTR4,t))))) / 1e8;
    double c = t * 10;
    double d = QTRadians(QTNormalize(297.85036 + c*(445267.111480 + c*(-0.0019142 + c/189474))));
    double m = QTRadians(QTNormalize(357.52772 + c*(35999.050340 + c*(-0.0001603 - c/300000))));
    double mp = QTRadians(QTNormalize(134.96298 + c*(477198.867398 + c*(0.0086972 + c/56250))));
    double f = QTRadians(QTNormalize(93.27191 + c*(483202.017538 + c*(-0.0036825 + c/327270))));
    double o = QTRadians(QTNormalize(125.04452 + c*(-1934.136261 + c*(0.0020708 + c/450000))));
    double nutation = 0;
    for (size_t i = 0; i < QT_COUNT(QTNutation); ++i) {
        QTNutationTerm n = QTNutation[i];
        nutation += (n.a + n.b*c) * sin(n.d*d + n.m*m + n.mp*mp + n.f*f + n.omega*o);
    }
    // 日心地球黄经 + 180 度 -> 地心太阳；章动(0.0001角秒)及光行差校正。
    return QTNormalize(l * 180.0/M_PI + 180.0 + nutation/36000000.0 - 20.4898/(3600*r));
}

static const double QTSolarTermAngles[] = {
    285.0, 300.0, 315.0, 330.0, 345.0, 0.0, 15.0, 30.0,
     45.0,  60.0,  75.0,  90.0, 105.0, 120.0, 135.0, 150.0,
    165.0, 180.0, 195.0, 210.0, 225.0, 240.0, 255.0, 270.0
};
static const NSInteger QTSolarTermMonths[] = {
    1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12
};
static const NSInteger QTSolarTermDays[] = {
    5, 20, 4, 19, 6, 21, 5, 20, 6, 21, 6, 21,
    7, 23, 7, 23, 7, 23, 8, 23, 7, 22, 7, 22
};
static NSString *QTSolarTermName(NSUInteger index) {
    static const char *names[] = {
        "小寒", "大寒", "立春", "雨水", "惊蛰", "春分", "清明节", "谷雨",
        "立夏", "小满", "芒种", "夏至", "小暑", "大暑", "立秋", "处暑",
        "白露", "秋分", "寒露", "霜降", "立冬", "小雪", "大雪", "冬至"
    };
    return [NSString stringWithUTF8String:names[index]];
}

static double QTTermDifference(double longitude, double target) {
    double result = QTNormalize(longitude - target);
    return result > 180.0 ? result - 360.0 : result;
}

static NSDate *QTSolarTermDate(NSCalendar *calendar, NSInteger year, NSUInteger index) {
    NSDate *approx = QTCivilDate(calendar, year, QTSolarTermMonths[index], QTSolarTermDays[index]);
    if (!approx) [NSException raise:NSInvalidArgumentException format:@"公历年份无法表示: %ld", (long)year];
    double center = approx.timeIntervalSince1970 / 86400.0 + 2440587.5;
    double lo = center - 8.0, hi = center + 8.0;
    double deltaDays = QTDeltaT(year + (QTSolarTermMonths[index] - 0.5) / 12.0) / 86400.0;
    double left = QTTermDifference(QTSolarLongitude(lo + deltaDays), QTSolarTermAngles[index]);
    double right = QTTermDifference(QTSolarLongitude(hi + deltaDays), QTSolarTermAngles[index]);
    if (!(left <= 0.0 && right >= 0.0)) {
        [NSException raise:NSInvalidArgumentException format:@"年份超出节气计算的有效区间: %ld", (long)year];
    }
    for (NSUInteger i = 0; i < 42; ++i) {
        double mid = (lo + hi) / 2.0;
        if (QTTermDifference(QTSolarLongitude(mid + deltaDays), QTSolarTermAngles[index]) < 0.0) lo = mid;
        else hi = mid;
    }
    NSDate *instant = [NSDate dateWithTimeIntervalSince1970:((lo + hi) / 2.0 - 2440587.5) * 86400.0];
    return [calendar startOfDayForDate:instant];
}

static NSDate *QTNextFixedDate(NSCalendar *calendar, NSDate *today, NSInteger month, NSInteger day) {
    NSInteger year = [calendar component:NSCalendarUnitYear fromDate:today];
    NSDate *candidate = QTCivilDate(calendar, year, month, day);
    if (!candidate || [candidate compare:today] == NSOrderedAscending) candidate = QTCivilDate(calendar, year + 1, month, day);
    if (!candidate) [NSException raise:NSInvalidArgumentException format:@"日期超出系统历法范围"];
    return candidate;
}

static NSDate *QTWeekdayDate(NSCalendar *calendar, NSInteger year, NSInteger month, NSInteger weekday, NSInteger ordinal) {
    NSDate *first = QTCivilDate(calendar, year, month, 1);
    if (!first) return nil;
    NSInteger firstWeekday = [calendar component:NSCalendarUnitWeekday fromDate:first];
    NSInteger day = 1 + (weekday - firstWeekday + 7) % 7 + (ordinal - 1) * 7;
    return QTCivilDate(calendar, year, month, day);
}

static NSDate *QTNextWeekdayDate(NSCalendar *calendar, NSDate *today, NSInteger month, NSInteger weekday, NSInteger ordinal) {
    NSInteger year = [calendar component:NSCalendarUnitYear fromDate:today];
    NSDate *candidate = QTWeekdayDate(calendar, year, month, weekday, ordinal);
    if (!candidate || [candidate compare:today] == NSOrderedAscending) candidate = QTWeekdayDate(calendar, year + 1, month, weekday, ordinal);
    if (!candidate) [NSException raise:NSInvalidArgumentException format:@"星期规则日期超出系统历法范围"];
    return candidate;
}

static NSDate *QTFutureLunarDate(NSCalendar *solar, NSCalendar *lunar, NSDate *today, NSInteger month, NSInteger day) {
    NSDate *cursor = today;
    for (NSUInteger offset = 0; offset <= 400; ++offset) {
        NSDateComponents *c = [lunar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:cursor];
        if (!c.isLeapMonth && c.month == month && c.day == day) return cursor;
        cursor = [solar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:cursor options:0];
        if (!cursor) break;
    }
    [NSException raise:NSInvalidArgumentException format:@"日期超出系统农历支持范围"];
    return nil;
}

static NSDate *QTFutureNewYearEve(NSCalendar *solar, NSCalendar *lunar, NSDate *today) {
    NSDate *cursor = today;
    for (NSUInteger offset = 0; offset <= 400; ++offset) {
        NSDateComponents *c = [lunar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:cursor];
        if (!c.isLeapMonth && c.month == 1 && c.day == 1) {
            NSDate *eve = [solar dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:cursor options:0];
            if (eve && [eve compare:today] != NSOrderedAscending) return eve;
        }
        cursor = [solar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:cursor options:0];
        if (!cursor) break;
    }
    [NSException raise:NSInvalidArgumentException format:@"日期超出系统农历支持范围"];
    return nil;
}

static void QTAppendEntry(NSMutableArray<QTFestivalEntry *> *entries, NSString *name, NSString *category,
                          NSUInteger index, NSDate *date, NSDate *today, NSCalendar *solar) {
    if (!date) [NSException raise:NSInvalidArgumentException format:@"节日日期无法表示: %@", name];
    [entries addObject:[[QTFestivalEntry alloc] initWithName:name category:category index:index
                                                        date:date today:today calendar:solar]];
}

@implementation QTFestivalCalendar
+ (NSString *)lunarDateTextForDate:(NSDate *)date {
    NSCalendar *solar = QTCalendar(NSCalendarIdentifierGregorian);
    NSDate *today = QTValidatedDay(date, solar);
    NSCalendar *lunar = QTCalendar(NSCalendarIdentifierChinese);
    NSDateComponents *c = [lunar components:NSCalendarUnitMonth | NSCalendarUnitDay fromDate:today];
    NSArray<NSString *> *months = @[@"", @"正月", @"二月", @"三月", @"四月", @"五月", @"六月", @"七月", @"八月", @"九月", @"十月", @"冬月", @"腊月"];
    NSArray<NSString *> *days = @[@"", @"初一", @"初二", @"初三", @"初四", @"初五", @"初六", @"初七", @"初八", @"初九", @"初十",
                                  @"十一", @"十二", @"十三", @"十四", @"十五", @"十六", @"十七", @"十八", @"十九", @"二十",
                                  @"廿一", @"廿二", @"廿三", @"廿四", @"廿五", @"廿六", @"廿七", @"廿八", @"廿九", @"三十"];
    if (c.month < 1 || c.month >= (NSInteger)months.count || c.day < 1 || c.day >= (NSInteger)days.count) {
        [NSException raise:NSInvalidArgumentException format:@"日期超出系统农历支持范围"];
    }
    return [NSString stringWithFormat:@"农历%@%@%@", c.isLeapMonth ? @"闰" : @"", months[c.month], days[c.day]];
}

+ (NSArray<QTFestivalEntry *> *)upcomingFromDate:(NSDate *)date {
    NSCalendar *solar = QTCalendar(NSCalendarIdentifierGregorian);
    NSDate *today = QTValidatedDay(date, solar);
    NSCalendar *lunar = QTCalendar(NSCalendarIdentifierChinese);
    NSInteger year = [solar component:NSCalendarUnitYear fromDate:today];
    NSMutableArray<QTFestivalEntry *> *entries = [NSMutableArray arrayWithCapacity:80];
    NSUInteger index = 0;

    // 前八项保留旧接口的核心名称和同日相对顺序。
    QTAppendEntry(entries, @"元旦", @"公历节日", index++, QTNextFixedDate(solar, today, 1, 1), today, solar);
    QTAppendEntry(entries, @"春节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 1, 1), today, solar);
    QTAppendEntry(entries, @"元宵节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 1, 15), today, solar);
    QTAppendEntry(entries, @"清明节", @"节气", index++, ({
        NSDate *d = QTSolarTermDate(solar, year, 6);
        [d compare:today] == NSOrderedAscending ? QTSolarTermDate(solar, year + 1, 6) : d;
    }), today, solar);
    QTAppendEntry(entries, @"劳动节", @"公历节日", index++, QTNextFixedDate(solar, today, 5, 1), today, solar);
    QTAppendEntry(entries, @"端午节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 5, 5), today, solar);
    QTAppendEntry(entries, @"中秋节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 8, 15), today, solar);
    QTAppendEntry(entries, @"国庆节", @"公历节日", index++, QTNextFixedDate(solar, today, 10, 1), today, solar);

    // 其余传统节日，共 15 项传统节日（含上述四项）。
    QTAppendEntry(entries, @"除夕", @"传统节日", index++, QTFutureNewYearEve(solar, lunar, today), today, solar);
    QTAppendEntry(entries, @"北方小年", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 12, 23), today, solar);
    QTAppendEntry(entries, @"南方小年", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 12, 24), today, solar);
    QTAppendEntry(entries, @"龙抬头", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 2, 2), today, solar);
    QTAppendEntry(entries, @"上巳节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 3, 3), today, solar);
    QTAppendEntry(entries, @"七夕节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 7, 7), today, solar);
    QTAppendEntry(entries, @"中元节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 7, 15), today, solar);
    QTAppendEntry(entries, @"重阳节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 9, 9), today, solar);
    QTAppendEntry(entries, @"寒衣节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 10, 1), today, solar);
    QTAppendEntry(entries, @"下元节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 10, 15), today, solar);
    QTAppendEntry(entries, @"腊八节", @"传统节日", index++, QTFutureLunarDate(solar, lunar, today, 12, 8), today, solar);

    // 19 项常见公历节日（含核心的元旦、劳动节、国庆节）。
    struct { NSString *name; NSInteger month; NSInteger day; } fixed[] = {
        {@"情人节",2,14},{@"妇女节",3,8},{@"植树节",3,12},{@"愚人节",4,1},{@"儿童节",6,1},
        {@"世界环境日",6,5},{@"平安夜",12,24},{@"圣诞节",12,25},{@"世界艾滋病日",12,1},
        {@"消费者权益日",3,15},{@"世界卫生日",4,7},{@"世界地球日",4,22},{@"世界读书日",4,23},
        {@"五四青年节",5,4},{@"国际护士节",5,12},{@"世界无烟日",5,31}
    };
    for (NSUInteger i = 0; i < sizeof(fixed) / sizeof(fixed[0]); ++i) {
        QTAppendEntry(entries, fixed[i].name, @"公历节日", index++, QTNextFixedDate(solar, today, fixed[i].month, fixed[i].day), today, solar);
    }

    // 22 项纪念日；母亲节、父亲节、感恩节是周规则日期。
    QTAppendEntry(entries, @"母亲节", @"纪念日", index++, QTNextWeekdayDate(solar, today, 5, 1, 2), today, solar);
    QTAppendEntry(entries, @"父亲节", @"纪念日", index++, QTNextWeekdayDate(solar, today, 6, 1, 3), today, solar);
    QTAppendEntry(entries, @"感恩节", @"纪念日", index++, QTNextWeekdayDate(solar, today, 11, 5, 4), today, solar);
    struct { NSString *name; NSInteger month; NSInteger day; } memorial[] = {
        {@"建党节",7,1},{@"建军节",8,1},{@"教师节",9,10},{@"记者节",11,8},{@"消防日",11,9},
        {@"光棍节",11,11},{@"国家公祭日",12,13},{@"世界旅游日",9,27},{@"国际和平日",9,21},
        {@"世界难民日",6,20},{@"世界人口日",7,11},{@"世界粮食日",10,16},{@"世界厕所日",11,19},
        {@"世界糖尿病日",11,14},{@"世界残疾人日",12,3},{@"全国爱眼日",6,6},{@"全国交通安全日",12,2},
        {@"世界水日",3,22},{@"世界海洋日",6,8}
    };
    for (NSUInteger i = 0; i < sizeof(memorial) / sizeof(memorial[0]); ++i) {
        QTAppendEntry(entries, memorial[i].name, @"纪念日", index++, QTNextFixedDate(solar, today, memorial[i].month, memorial[i].day), today, solar);
    }

    // 全部 24 项节气由太阳视黄经求根生成；清明节已在核心项中加入，避免重复。
    for (NSUInteger term = 0; term < 24; ++term) {
        if (term == 6) continue;
        NSDate *d = QTSolarTermDate(solar, year, term);
        if ([d compare:today] == NSOrderedAscending) d = QTSolarTermDate(solar, year + 1, term);
        QTAppendEntry(entries, QTSolarTermName(term), @"节气", index++, d, today, solar);
    }
    if (index != 80) [NSException raise:NSInternalInconsistencyException format:@"节日目录数量错误: %lu", (unsigned long)index];

    [entries sortUsingComparator:^NSComparisonResult(QTFestivalEntry *a, QTFestivalEntry *b) {
        NSComparisonResult order = [a.date compare:b.date];
        if (order != NSOrderedSame) return order;
        return a.catalogIndex < b.catalogIndex ? NSOrderedAscending :
               a.catalogIndex > b.catalogIndex ? NSOrderedDescending : NSOrderedSame;
    }];
    return [entries copy];
}
@end

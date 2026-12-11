#import <Foundation/Foundation.h>
#import "../Sources/QTFestival.h"
#import <math.h>
#import <stdarg.h>
#import <stdio.h>

/*
 离线回归测试：只验证 QTFestivalCalendar，不访问网络、偏好或屏幕。
 编译后先 ldid -STests/Tool.entitlements 签名，再运行。
*/
static NSUInteger QTChecks;
static NSUInteger QTFailures;

static void Check(BOOL passed, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
static void Check(BOOL passed, NSString *format, ...) {
    ++QTChecks;
    if (passed) return;
    ++QTFailures;
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    fprintf(stderr, "FAIL: %s\n", message.UTF8String);
}

static NSCalendar *Gregorian(void) {
    NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    calendar.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    return calendar;
}

static NSDate *Date(NSString *text) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.calendar = Gregorian();
    formatter.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyy-MM-dd";
    formatter.lenient = NO;
    NSDate *date = [formatter dateFromString:text];
    if (!date || ![[formatter stringFromDate:date] isEqualToString:text]) {
        [NSException raise:NSInvalidArgumentException format:@"测试日期无效: %@", text];
    }
    return date;
}

static NSString *Text(NSDate *date) {
    NSDateComponents *components = [Gregorian() components:NSCalendarUnitYear | NSCalendarUnitMonth |
                                                    NSCalendarUnitDay fromDate:date];
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)components.year,
            (long)components.month, (long)components.day];
}

static NSDate *AddDays(NSDate *date, NSInteger amount) {
    return [Gregorian() dateByAddingUnit:NSCalendarUnitDay value:amount toDate:date options:0];
}

static QTFestivalEntry *Entry(NSArray<QTFestivalEntry *> *entries, NSString *name) {
    for (QTFestivalEntry *entry in entries) {
        if ([entry.name isEqualToString:name]) return entry;
    }
    Check(NO, @"缺少节日 %@", name);
    return nil;
}

static void ExpectDate(NSArray<QTFestivalEntry *> *entries, NSString *name, NSString *expected) {
    QTFestivalEntry *entry = Entry(entries, name);
    if (!entry) return;
    Check([entry.dateText isEqualToString:expected], @"%@ 应为 %@，实际 %@", name, expected, entry.dateText);
    Check([entry.date isEqualToDate:Date(expected)], @"%@ date 不是 %@ 上海零点", name, expected);
}

static NSArray<QTFestivalEntry *> *Upcoming(NSString *text) {
    return [QTFestivalCalendar upcomingFromDate:Date(text)];
}

static BOOL ThrowsInvalid(void (^body)(void)) {
    @try {
        body();
    } @catch (NSException *exception) {
        return [exception.name isEqualToString:NSInvalidArgumentException];
    }
    return NO;
}

static void TestLunarText(void) {
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2024-02-10")] isEqualToString:@"农历正月初一"],
          @"春节农历格式错误");
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2024-02-24")] isEqualToString:@"农历正月十五"],
          @"元宵农历格式错误");
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2024-02-09")] isEqualToString:@"农历腊月三十"],
          @"大年三十农历格式错误");
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2025-01-28")] isEqualToString:@"农历腊月廿九"],
          @"小月除夕农历格式错误");
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2033-12-22")] isEqualToString:@"农历闰冬月初一"],
          @"2033 闰月农历格式错误");
    // 输入秒数和设备默认时区不改变上海的日界。
    NSDate *boundary = [Date(@"2024-02-10") dateByAddingTimeInterval:-0.001];
    NSString *before = [QTFestivalCalendar lunarDateTextForDate:boundary];
    NSString *after = [QTFestivalCalendar lunarDateTextForDate:Date(@"2024-02-10")];
    Check([before isEqualToString:@"农历腊月三十"] && [after isEqualToString:@"农历正月初一"], @"上海日界农历文本错误");
}

static void TestCatalogContract(void) {
    NSDate *input = Date(@"2024-01-01");
    NSArray<QTFestivalEntry *> *entries = [QTFestivalCalendar upcomingFromDate:input];
    Check(entries.count == 80, @"目录应有80项，实际 %lu", (unsigned long)entries.count);
    NSSet *categories = [NSSet setWithObjects:@"传统节日", @"公历节日", @"纪念日", @"节气", nil];
    NSMutableSet *names = [NSMutableSet setWithCapacity:entries.count];
    NSMutableDictionary<NSString *, NSNumber *> *catalogOrder = [NSMutableDictionary dictionaryWithCapacity:entries.count];
    NSDate *today = [Gregorian() startOfDayForDate:input];
    QTFestivalEntry *previous = nil;
    for (NSUInteger i = 0; i < entries.count; ++i) {
        QTFestivalEntry *entry = entries[i];
        Check(![names containsObject:entry.name], @"目录有重名 %@", entry.name);
        [names addObject:entry.name];
        catalogOrder[entry.name] = @(i);
        Check([categories containsObject:entry.categoryText] && entry.categoryText.length > 0,
              @"%@ 分类无效 %@", entry.name, entry.categoryText);
        Check([entry.date compare:today] != NSOrderedAscending, @"%@ 早于输入日", entry.name);
        Check(entry.daysAway >= 0 && entry.daysAway <= 400, @"%@ 天数越界 %ld", entry.name, (long)entry.daysAway);
        Check([entry.date isEqualToDate:[Gregorian() startOfDayForDate:entry.date]], @"%@ 不是上海零点", entry.name);
        Check([entry.dateText isEqualToString:Text(entry.date)], @"%@ dateText 错误", entry.name);
        Check([AddDays(today, entry.daysAway) isEqualToDate:entry.date], @"%@ daysAway 错误", entry.name);
        if (previous) {
            NSComparisonResult order = [previous.date compare:entry.date];
            Check(order != NSOrderedDescending, @"%@/%@ 日期未升序", previous.name, entry.name);
            if (order == NSOrderedSame) {
                Check([catalogOrder[previous.name] unsignedIntegerValue] < [catalogOrder[entry.name] unsignedIntegerValue],
                      @"%@/%@ 同日次序不稳定", previous.name, entry.name);
            }
        }
        previous = entry;
    }
    NSDictionary<NSString *, NSString *> *coreCategories = @{
        @"元旦": @"公历节日", @"春节": @"传统节日", @"元宵节": @"传统节日", @"清明节": @"节气",
        @"劳动节": @"公历节日", @"端午节": @"传统节日", @"中秋节": @"传统节日", @"国庆节": @"公历节日"
    };
    for (NSString *name in coreCategories) Check([Entry(entries, name).categoryText isEqualToString:coreCategories[name]], @"核心分类错误 %@", name);
    NSDictionary<NSString *, NSNumber *> *expectedCounts = @{@"传统节日": @15, @"公历节日": @19, @"纪念日": @22, @"节气": @24};
    for (NSString *category in expectedCounts) {
        NSUInteger count = 0;
        for (QTFestivalEntry *entry in entries) if ([entry.categoryText isEqualToString:category]) ++count;
        Check(count == expectedCounts[category].unsignedIntegerValue, @"%@ 应有 %@ 项，实际 %lu", category, expectedCounts[category], (unsigned long)count);
    }
}

static void TestCoreAndTerms(void) {
    NSArray<QTFestivalEntry *> *entries = Upcoming(@"2024-01-01");
    NSDictionary *expected = @{
        @"元旦": @"2024-01-01", @"春节": @"2024-02-10", @"元宵节": @"2024-02-24",
        @"清明节": @"2024-04-04", @"劳动节": @"2024-05-01", @"端午节": @"2024-06-10",
        @"中秋节": @"2024-09-17", @"国庆节": @"2024-10-01", @"立春": @"2024-02-04",
        @"春分": @"2024-03-20", @"夏至": @"2024-06-21", @"秋分": @"2024-09-22", @"冬至": @"2024-12-21"
    };
    for (NSString *name in expected) ExpectDate(entries, name, expected[name]);
    Check([[Entry(entries, @"清明节").categoryText copy] isEqualToString:@"节气"], @"清明分类错误");
    NSUInteger qingmingCount = 0;
    for (QTFestivalEntry *entry in entries) if ([entry.name isEqualToString:@"清明节"]) ++qingmingCount;
    Check(qingmingCount == 1, @"清明不应重复");

    NSArray *coincident = Upcoming(@"2020-10-01");
    QTFestivalEntry *midAutumn = Entry(coincident, @"中秋节");
    QTFestivalEntry *national = Entry(coincident, @"国庆节");
    Check([midAutumn.date isEqualToDate:national.date], @"2020 中秋/国庆应同日");
    Check([coincident indexOfObject:midAutumn] < [coincident indexOfObject:national], @"同日核心节日相对顺序改变");
}

static void TestLunarRolloverAndLeapMonth(void) {
    NSArray *entries = Upcoming(@"2024-01-01");
    ExpectDate(entries, @"除夕", @"2024-02-09");
    ExpectDate(entries, @"北方小年", @"2024-02-02");
    ExpectDate(entries, @"南方小年", @"2024-02-03");
    ExpectDate(entries, @"龙抬头", @"2024-03-11");
    ExpectDate(entries, @"七夕节", @"2024-08-10");
    ExpectDate(entries, @"腊八节", @"2024-01-18");
    ExpectDate(Upcoming(@"2025-01-01"), @"除夕", @"2025-01-28");
    ExpectDate(Upcoming(@"2025-01-29"), @"春节", @"2025-01-29");
    ExpectDate(Upcoming(@"2025-01-30"), @"元宵节", @"2025-02-12");
    ExpectDate(Upcoming(@"2033-12-22"), @"春节", @"2034-02-19");
    ExpectDate(Upcoming(@"2033-12-22"), @"除夕", @"2034-02-18");
    Check([[QTFestivalCalendar lunarDateTextForDate:Date(@"2033-12-22")] hasPrefix:@"农历闰"], @"2033 闰月格式未保留闰字");

    // 闰五月/闰八月不能成为端午/中秋的第二次机会。
    ExpectDate(Upcoming(@"2009-06-27"), @"端午节", @"2010-06-16");
    ExpectDate(Upcoming(@"1995-10-09"), @"中秋节", @"1996-09-27");
}

static void TestWeekdayRules(void) {
    NSDictionary *first = @{@"母亲节": @"2024-05-12", @"父亲节": @"2024-06-16", @"感恩节": @"2024-11-28"};
    NSDictionary *after = @{@"母亲节": @"2025-05-11", @"父亲节": @"2025-06-15", @"感恩节": @"2025-11-27"};
    for (NSString *name in first) {
        QTFestivalEntry *entry = Entry(Upcoming(first[name]), name);
        Check([entry.dateText isEqualToString:first[name]], @"%@ 2024 日期错误", name);
        Check(entry.daysAway == 0, @"%@ 当天不为0", name);
        QTFestivalEntry *next = Entry(Upcoming(Text(AddDays(entry.date, 1))), name);
        Check([next.dateText isEqualToString:after[name]], @"%@ 当天之后应跳到 %@，实际 %@", name, after[name], next.dateText);
    }
}

static void TestSnapshotAndInvalidInput(void) {
    NSArray *first = Upcoming(@"2024-01-01");
    NSArray *snapshot = [first valueForKey:@"dateText"];
    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    queue.maxConcurrentOperationCount = 4;
    NSMutableArray *errors = [NSMutableArray array];
    for (NSUInteger i = 0; i < 16; ++i) {
        [queue addOperationWithBlock:^{
            @autoreleasepool {
                @try {
                    NSArray *result = Upcoming(@"2024-01-01");
                    if (![[result valueForKey:@"dateText"] isEqualToArray:snapshot]) {
                        @synchronized (errors) { [errors addObject:@"并发结果不同"]; }
                    }
                } @catch (NSException *exception) {
                    @synchronized (errors) { [errors addObject:exception.reason ?: @"并发异常"]; }
                }
            }
        }];
    }
    [queue waitUntilAllOperationsAreFinished];
    Check(errors.count == 0, @"并发调用错误 %@", errors);
    Check([[first valueForKey:@"dateText"] isEqualToArray:snapshot], @"后续调用修改了旧结果");
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"
    Check(ThrowsInvalid(^{ (void)[QTFestivalCalendar upcomingFromDate:nil]; }), @"nil 输入未拒绝");
    Check(ThrowsInvalid(^{ (void)[QTFestivalCalendar lunarDateTextForDate:nil]; }), @"nil 农历输入未拒绝");
#pragma clang diagnostic pop
    Check(ThrowsInvalid(^{ (void)[QTFestivalCalendar upcomingFromDate:[NSDate dateWithTimeIntervalSince1970:NAN]]; }), @"NaN 输入未拒绝");
    Check(ThrowsInvalid(^{ (void)[QTFestivalCalendar lunarDateTextForDate:[NSDate dateWithTimeIntervalSince1970:INFINITY]]; }), @"Infinity 农历输入未拒绝");
}

int main(void) {
    @autoreleasepool {
        @try {
            TestLunarText();
            TestCatalogContract();
            TestCoreAndTerms();
            TestLunarRolloverAndLeapMonth();
            TestWeekdayRules();
            TestSnapshotAndInvalidInput();
        } @catch (NSException *exception) {
            Check(NO, @"测试异常 %@: %@", exception.name, exception.reason);
        }
        printf("FestivalTests: %lu checks, %lu failures\n", (unsigned long)QTChecks, (unsigned long)QTFailures);
        return QTFailures ? 1 : 0;
    }
}

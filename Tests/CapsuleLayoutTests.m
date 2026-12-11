#import <UIKit/UIKit.h>
#import "QTFestival.h"
#import "QTSettings.h"
#import "QTWeather.h"
#import "QTCapsule.h"

@interface QTCapsuleController (LayoutTesting)
+ (instancetype)shared;
- (void)buildCard;
- (void)layoutCardAnimated:(BOOL)animated;
- (void)refreshFestivals:(BOOL)force;
- (void)updateWeather;
- (void)configureTools;
- (void)updateDeviceInfo;
- (BOOL)acceptsPoint:(CGPoint)point;
- (void)hideCapsule;
- (void)tick;
@end
void QTTestCapsuleSetLocked(BOOL locked);
@interface QTDeviceInfoRow (LayoutTesting)
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title detail:(NSString *)detail symbolName:(NSString *)symbolName copyValue:(NSString *)copyValue;
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title detail:(NSString *)detail symbolName:(NSString *)symbolName copyValue:(NSString *)copyValue fields:(NSArray *)fields;
@end
@interface QTLayoutDevice : QTDeviceInfoProvider
@property(nonatomic,copy) NSArray *testRows;
@property(nonatomic) NSUInteger starts;
@property(nonatomic) NSUInteger stops;
@end
@implementation QTLayoutDevice
- (NSArray *)rows { return self.testRows ?: @[]; }
- (void)startWithModules:(QTDeviceInfoModule)modules { self.starts++; }
- (void)stop { self.stops++; self.testRows=@[]; }
- (void)refresh {}
@end

// Test-only duck-typed forecasts avoid network requests and provider implementation details.
@interface QTLayoutForecast : NSObject
@property(nonatomic,copy) NSString *dateText;
@property(nonatomic,copy) NSString *dayTitle;
@property(nonatomic,copy) NSString *summary;
@property(nonatomic,copy) NSString *rangeText;
@property(nonatomic,copy) NSString *symbolName;
@property(nonatomic) double minimumTemperature;
@property(nonatomic) double maximumTemperature;
@end
@implementation QTLayoutForecast
@end
@interface QTLayoutWeather : QTWeatherProvider
@property(nonatomic) BOOL testHasData;
@property(nonatomic,copy) NSArray *testForecasts;
@end
@implementation QTLayoutWeather
- (BOOL)hasData { return self.testHasData; }
- (NSString *)cityTitle { return @"苏州市"; }
- (NSString *)summary { return @"多云"; }
- (NSString *)temperatureText { return @"18°"; }
- (NSString *)rangeText { return @"10°–18°"; }
- (NSString *)airQualityText { return @"US AQI 40"; }
- (NSString *)updatedText { return @"测试数据"; }
- (NSString *)symbolName { return @"cloud.fill"; }
- (NSArray<QTWeatherDayForecast *> *)dailyForecasts { return self.testForecasts ?: @[]; }
@end

static NSUInteger checks=0, failures=0;
static void Check(BOOL ok, NSString *message) {
    checks++;
    if (!ok) { failures++; fprintf(stderr,"FAIL %s\n",message.UTF8String); }
}
static NSArray *Forecasts(void) {
    NSCalendar *calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.calendar=calendar; formatter.timeZone=calendar.timeZone;
    formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; formatter.dateFormat=@"yyyy-MM-dd";
    NSMutableArray *result=[NSMutableArray array];
    for (NSInteger offset=-1; offset<=4; offset++) {
        QTLayoutForecast *forecast=[QTLayoutForecast new];
        forecast.dateText=[formatter stringFromDate:[calendar dateByAddingUnit:NSCalendarUnitDay value:offset toDate:NSDate.date options:0]];
        forecast.dayTitle=offset==1 ? @"明天" : (offset==2 ? @"后天" : @"11/30");
        forecast.minimumTemperature=-10+offset; forecast.maximumTemperature=18+offset;
        forecast.summary=@"多云转小雨"; forecast.rangeText=@"-10°–18°"; forecast.symbolName=@"cloud.rain.fill";
        [result addObject:forecast];
    }
    return result;
}
static NSUInteger ForecastRowCount(UIStackView *stack) {
    NSUInteger count=0;
    for (UIView *row in stack.arrangedSubviews) if ([row.accessibilityIdentifier hasPrefix:@"qt.weather.forecast."]) count++;
    return count;
}
int main(void) {
    @autoreleasepool {
        QTCapsuleController *controller=[QTCapsuleController shared];
        QTSettings *settings=[QTSettings new]; settings.enabled=YES; settings.weatherEnabled=YES;
        settings.festivalEnabled=YES; settings.weatherForecastDays=3;
        QTLayoutWeather *weather=[QTLayoutWeather new]; weather.testHasData=YES; weather.testForecasts=Forecasts();
        [controller setValue:settings forKey:@"settings"]; [controller setValue:weather forKey:@"weather"];
        NSDateFormatter *date=[NSDateFormatter new]; date.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        date.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; date.dateFormat=@"yyyy年M月d日 EEEE";
        [controller setValue:date forKey:@"dateFormatter"];
        NSDateFormatter *day=[NSDateFormatter new]; day.calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        day.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; day.timeZone=date.timeZone; day.dateFormat=@"yyyy-MM-dd";
        [controller setValue:day forKey:@"dayFormatter"];
        // Hidden offscreen window: no makeKey/visibility changes, no user-screen actions.
        UIWindow *window=[[UIWindow alloc] initWithFrame:CGRectMake(0,0,390,844)];
        window.rootViewController=controller;
        controller.view.frame=window.bounds;
        [controller setValue:[NSValue valueWithCGRect:CGRectMake(20,12,78,36)] forKey:@"clockRect"];
        [controller setValue:@YES forKey:@"showing"];
        // Match app startup: preferences warm the date cache before labels exist.
        [controller refreshFestivals:YES];
        [controller buildCard];
        [[controller valueForKey:@"timeLabel"] setText:@"22:51:30"];
        [[controller valueForKey:@"uploadLabel"] setText:@"↑ 10.0 KB/s"];
        [[controller valueForKey:@"downloadLabel"] setText:@"↓ 20.0 KB/s"];
        [controller refreshFestivals:YES]; [controller updateWeather];
        UILabel *lunar=[controller valueForKey:@"lunarLabel"];
        Check([lunar.text isEqualToString:[QTFestivalCalendar lunarDateTextForDate:NSDate.date]],@"lunar text matches Shanghai calendar");
        Check([[controller valueForKey:@"dateLabel"] text].length>0,@"solar date populated");
        UIStackView *forecasts=[controller valueForKey:@"weatherForecasts"];
        Check(ForecastRowCount(forecasts)==3,@"default shows only tomorrow through third day, ignoring past and fourth day");
        settings.weatherEnabled=NO; [controller updateWeather];
        Check(forecasts.hidden && ForecastRowCount(forecasts)==0,@"weather off immediately clears forecast rows");
        settings.weatherEnabled=YES; [controller updateWeather];
        for (NSInteger days=0; days<=3; days++) {
            settings.weatherForecastDays=days; [controller updateWeather];
            Check(ForecastRowCount(forecasts)==(NSUInteger)days,[NSString stringWithFormat:@"forecast days setting %ld",(long)days]);
            Check(forecasts.hidden==(days==0),@"forecast visibility follows days setting");
        }
        settings.weatherForecastDays=3;
        weather.testHasData=NO; [controller updateWeather];
        Check(forecasts.hidden && ForecastRowCount(forecasts)==0,@"no weather clears forecast rows");
        weather.testHasData=YES; weather.testForecasts=@[]; [controller updateWeather];
        Check(!forecasts.hidden && ForecastRowCount(forecasts)==0,@"missing forecast has fallback without fake data");
        weather.testForecasts=Forecasts(); [controller updateWeather];
        UIStackView *festivalList=[controller valueForKey:@"festivalList"];
        Check(festivalList.hidden && festivalList.arrangedSubviews.count==0,@"collapsed festivals are lazy");
        for (NSNumber *widthNumber in @[@320,@390,@430]) {
            CGFloat width=widthNumber.doubleValue;
            window.frame=CGRectMake(0,0,width,844); controller.view.frame=window.bounds;
            [controller setValue:@NO forKey:@"expanded"]; [controller refreshFestivals:YES]; [controller layoutCardAnimated:NO];
            UIView *card=[controller valueForKey:@"card"];
            CGFloat collapsed=card.frame.size.height;
            Check(collapsed>150,@"collapsed card has nontrivial content height");
            Check(card.frame.size.width<=270, @"capsule uses compact maximum width");
            Check(card.frame.origin.x>=8 && CGRectGetMaxX(card.frame)<=width-8,@"card horizontally inside safe margins");
            UILabel *solar=[controller valueForKey:@"dateLabel"];
            Check(solar.frame.size.width>0 && lunar.frame.size.width>0,@"both solar and lunar labels have width");
            Check(CGRectGetMaxX(solar.frame)<=CGRectGetMinX(lunar.frame),@"solar and lunar labels do not overlap");
            [controller setValue:@YES forKey:@"expanded"]; [controller refreshFestivals:YES]; [controller layoutCardAnimated:NO];
            UIStackView *stack=[controller valueForKey:@"stack"]; UIScrollView *scroll=[controller valueForKey:@"scroll"];
            Check(card.frame.size.height>collapsed,@"expanded card is taller than collapsed");
            Check(CGRectGetMaxY(card.frame)<=window.bounds.size.height-14,@"expanded card fits on screen");
            Check(scroll.contentSize.height>scroll.bounds.size.height,@"large festival list scrolls instead of extending offscreen");
            Check(festivalList.arrangedSubviews.count==[QTFestivalCalendar upcomingFromDate:NSDate.date].count+1,@"all configured festivals and note have rows");
            CGFloat bottom=0;
            for (UIView *row in stack.arrangedSubviews) {
                if (row.hidden) continue;
                Check(row.frame.size.height>0,[NSString stringWithFormat:@"visible arranged row %@ has height %@",NSStringFromClass(row.class),NSStringFromCGRect(row.frame)]);
                Check(row.frame.origin.y>=bottom-1,@"top-level arranged rows do not overlap");
                bottom=CGRectGetMaxY(row.frame);
            }
            Check(bottom<=scroll.contentSize.height+1,@"scroll content includes last row");
            Check(![stack hasAmbiguousLayout],@"offscreen stack layout is unambiguous");
            settings.festivalEnabled=NO; [controller refreshFestivals:YES]; [controller layoutCardAnimated:NO];
            Check(festivalList.hidden,@"festival off hides expanded rows");
            Check([[controller valueForKey:@"lunarLabel"] text].length>0,@"lunar date stays visible when festivals disabled");
            settings.festivalEnabled=YES;
        }
        [controller setValue:@NO forKey:@"expanded"]; [controller refreshFestivals:YES];
        QTLayoutDevice *device=[QTLayoutDevice new];
        [controller setValue:device forKey:@"deviceInfo"];
        settings.networkSpeedEnabled=YES;
        [controller configureTools];
        Check(![[controller valueForKey:@"speedBlock"] isHidden],@"speed defaults can be displayed independently");
        settings.networkSpeedEnabled=NO; [controller configureTools];
        Check([[controller valueForKey:@"speedBlock"] isHidden] && ![[controller valueForKey:@"samplingSpeed"] boolValue],@"speed off hides and stops sampling");
        settings.deviceInfoModules=QTDeviceInfoAll; [controller configureTools];
        Check(device.starts>0,@"visible capsule starts selected modules");
        NSMutableArray *deviceRows=[NSMutableArray array];
        NSArray *identifiers=@[@"charging",@"battery",@"cpu",@"memory",@"storage",@"thermal",@"networkIP",@"uptime"];
        for (NSString *identifier in identifiers) {
            BOOL ip=[identifier isEqualToString:@"networkIP"];
            [deviceRows addObject:[[QTDeviceInfoRow alloc] initWithIdentifier:identifier title:identifier detail:ip ? @"en0 · 2001:db8:1234:5678:abcd:ef01:2345:6789\nen0 · 192.0.2.1" : @"测试数据" symbolName:@"cpu" copyValue:ip ? @"192.0.2.1" : nil]];
        }
        [deviceRows replaceObjectAtIndex:2 withObject:[[QTDeviceInfoRow alloc] initWithIdentifier:@"cpu" title:@"CPU" detail:@"17.1%" symbolName:@"cpu" copyValue:nil fields:@[@{@"label":@"使用率",@"value":@"17.1%"}]]];
        [deviceRows replaceObjectAtIndex:3 withObject:[[QTDeviceInfoRow alloc] initWithIdentifier:@"memory" title:@"内存" detail:@"空闲 258.0 MiB / 总计 5.5 GiB" symbolName:@"memorychip" copyValue:nil]];
        [deviceRows replaceObjectAtIndex:4 withObject:[[QTDeviceInfoRow alloc] initWithIdentifier:@"storage" title:@"存储" detail:@"可用 95.5 GiB / 总计 238.3 GiB" symbolName:@"internaldrive" copyValue:nil]];
        device.testRows=deviceRows; [controller updateDeviceInfo];
        UIStackView *deviceBlock=[controller valueForKey:@"deviceBlock"];
        UIStackView *system=(UIStackView *)deviceBlock.arrangedSubviews.firstObject;
        Check(system.arrangedSubviews.count==8 && !deviceBlock.hidden && [system.accessibilityIdentifier isEqualToString:@"qt.device.system"],@"all plain device rows share a system card");
        UIStackView *mainStack=[controller valueForKey:@"stack"];
        Check(mainStack.arrangedSubviews.lastObject==[controller valueForKey:@"speedBlock"],@"network speed is last section");
        Check([mainStack.arrangedSubviews indexOfObject:[controller valueForKey:@"weatherBlock"]]<[mainStack.arrangedSubviews indexOfObject:deviceBlock],@"weather precedes device information");
        UIStackView *preview=[controller valueForKey:@"festivalPreview"];
        Check(preview.arrangedSubviews.count==3,@"festival preview has two pairs and expansion hint");
        for (NSUInteger i=0;i<2;i++) Check([(UIStackView *)preview.arrangedSubviews[i] arrangedSubviews].count==2,@"festival preview has two columns");
        Check([[controller valueForKey:@"deviceCopyValue"] isEqualToString:@"192.0.2.1"],@"IP copy payload comes only from snapshot");
        for (NSNumber *width in @[@320,@390,@430]) {
            controller.view.frame=CGRectMake(0,0,width.doubleValue,844); [controller layoutCardAnimated:NO];
            for (UIStackView *row in system.arrangedSubviews) {
                Check(row.frame.size.height>0 && row.frame.size.width<=width.doubleValue-54,@"device rows fit narrow and wide layouts");
                if ([@[@"qt.device.cpu",@"qt.device.memory",@"qt.device.storage"] containsObject:row.accessibilityIdentifier]) {
                    UIStackView *line=(UIStackView *)row.arrangedSubviews.firstObject;
                    UILabel *value=(UILabel *)line.arrangedSubviews.lastObject;
                    Check(line.arrangedSubviews.count==3 && value.numberOfLines==1,@"CPU and capacity share consistent icon/title/single-value rows");
                    Check(row.bounds.size.height<23 && value.bounds.size.width>100,@"capacity values stay compact with usable width");
                }
            }
        }
        NSMutableArray *detailed=[NSMutableArray array];
        for (NSString *identifier in @[@"charging",@"battery",@"bluetooth"]) {
            [detailed addObject:[[QTDeviceInfoRow alloc] initWithIdentifier:identifier title:identifier detail:@"测试" symbolName:@"battery.100" copyValue:nil fields:@[@{@"label":@"电压",@"value":@"4.21 V"},@{@"label":@"长设备名称与不可用项",@"value":@"暂不可用"}]]];
        }
        [detailed removeLastObject];
        [detailed addObject:[[QTDeviceInfoRow alloc] initWithIdentifier:@"bluetooth" title:@"蓝牙设备电量" detail:@"43%" symbolName:@"headphones" copyValue:nil fields:@[@{@"label":@"落尘の Apple Watch",@"value":@"43%"},@{@"label":@"AirPods Pro ᴸ",@"value":@"8%"},@{@"label":@"AirPods 充电盒",@"value":@"61%"},@{@"label":@"AirPods Pro",@"value":@"100%"}]]];
        device.testRows=detailed; [controller updateDeviceInfo];
        Check(deviceBlock.arrangedSubviews.count==3 && [deviceBlock.arrangedSubviews[1].accessibilityIdentifier isEqualToString:@"qt.device.separator"],@"power and Bluetooth cards have a matching separator");
        for (NSNumber *width in @[@320,@390,@430]) {
            controller.view.frame=CGRectMake(0,0,width.doubleValue,844); [controller layoutCardAnimated:NO];
            UIScrollView *scroll=[controller valueForKey:@"scroll"];
            Check(!scroll.scrollEnabled,@"collapsed card never requires scrolling");
            Check(CGRectGetMaxY(mainStack.frame)<=scroll.bounds.size.height,@"all main content fits visible height");
            UIStackView *pair=(UIStackView *)deviceBlock.arrangedSubviews.firstObject;
            Check(pair.axis==UILayoutConstraintAxisVertical && pair.arrangedSubviews.count==3,@"power sections share full-width card with separator");
            UIStackView *bluetooth=(UIStackView *)deviceBlock.arrangedSubviews.lastObject;
            for (UIStackView *line in [bluetooth.arrangedSubviews subarrayWithRange:NSMakeRange(1,4)]) {
                UILabel *name=(UILabel *)line.arrangedSubviews.firstObject;
                UILabel *value=(UILabel *)line.arrangedSubviews.lastObject;
                Check(name.bounds.size.width>140,@"Bluetooth name uses spare horizontal space");
                Check(value.bounds.size.width>10 && CGRectGetMaxX(value.frame)<=line.bounds.size.width+1,@"Bluetooth percentage stays visible on right");
                Check(line.bounds.size.height<22,@"Bluetooth device stays on one compact row");
            }
        }
        NSMutableArray *full=[NSMutableArray arrayWithArray:detailed];
        [full addObjectsFromArray:deviceRows];
        device.testRows=full; [controller updateDeviceInfo];
        for (NSNumber *screenHeight in @[@667,@844,@932]) {
            controller.view.frame=CGRectMake(0,0,390,screenHeight.doubleValue);
            [controller layoutCardAnimated:NO];
            UIScrollView *scroll=[controller valueForKey:@"scroll"];
            Check(!scroll.scrollEnabled && CGRectGetMaxY(mainStack.frame)<=scroll.bounds.size.height,@"all enabled modules fit without scrolling at multiple heights");
        }
        [controller setValue:@YES forKey:@"hasAnchor"];
        UIView *card=[controller valueForKey:@"card"];
        CGPoint inside=CGPointMake(CGRectGetMidX(card.frame),CGRectGetMidY(card.frame));
        CGPoint outside=CGPointMake(1,1);
        settings.bubbleDismissMode=0;
        Check([controller acceptsPoint:inside] && [controller acceptsPoint:outside],@"outside-dismiss mode receives inside and outside touches");
        settings.bubbleDismissMode=1; [controller configureTools];
        Check([controller acceptsPoint:inside] && ![controller acceptsPoint:outside],@"pass-through mode receives only card touches");
        QTTestCapsuleSetLocked(YES);
        Check(![controller acceptsPoint:inside],@"locked capsule never receives touches");
        QTTestCapsuleSetLocked(NO);
        [controller hideCapsule];
        Check(device.stops>0 && deviceBlock.hidden && ![controller valueForKey:@"deviceCopyValue"],@"hide stops provider and clears device display and copy value");
        Check(![controller acceptsPoint:inside] && ![controller acceptsPoint:outside],@"hidden overlay accepts no touches");
        [controller setValue:@YES forKey:@"showing"]; settings.deviceInfoModules=0; [controller configureTools];
        Check(deviceBlock.hidden,@"all modules off leaves no device section");
        settings.autoCloseSeconds=1; [controller setValue:@0 forKey:@"shownAt"]; [controller tick];
        Check(![[controller valueForKey:@"showing"] boolValue],@"monotonic auto-close still hides capsule");
        printf("CapsuleLayoutTests checks=%lu failures=%lu\n",(unsigned long)checks,(unsigned long)failures);
        return failures ? 1 : 0;
    }
}

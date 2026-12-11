#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 一个条目的下一次上海日历日；date 为该日的上海零点。
@interface QTFestivalEntry : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, strong) NSDate *date;
@property (nonatomic, readonly) NSInteger daysAway;
@property (nonatomic, readonly, copy) NSString *dateText;
/// 传统节日、公历节日、纪念日或节气；清明节只列一项，归入节气。
@property (nonatomic, readonly, copy) NSString *categoryText;
@end

/// 纯 Foundation、离线、无持久化、可重入的节日计算。
@interface QTFestivalCalendar : NSObject
/// 返回精选的 80 项：15 项传统节日、19 项公历/国际节日、22 项纪念日、24 节气。
/// 不是全世界所有节日，不表示法定放假或调休；日期采用常见中国习惯。
/// 北方/南方小年分别按腊月廿三/廿四，感恩节按美国十一月第四个星期四。
/// 每项仅取最近一次（包含今天），按日期升序；同日依固定清单顺序保留全部。
/// 原八个核心节日的名称及同日相对顺序不变，firstObject 可作为最近条目。
/// 农历使用上海时区的 Chinese calendar，排除闰月；除夕取春节前一日。
/// 二十四节气求解太阳视黄经（VSOP87、章动、光行差、TT/UT 校正），
/// 不是固定近似日期；历史/远期日期仍受系统历法及 ΔT 预测限制。
/// 无效（nil、非有限、无法表示的公元）日期抛出 NSInvalidArgumentException。
+ (NSArray<QTFestivalEntry *> *)upcomingFromDate:(NSDate *)date;
/// 上海农历月日，如“农历正月初一”“农历闰六月初一”；十一/十二月写作冬月/腊月。
/// 与 upcomingFromDate: 采用相同输入检查；不读取当前时间，无共享可变历法。
+ (NSString *)lunarDateTextForDate:(NSDate *)date;
@end

NS_ASSUME_NONNULL_END

#import "QTDiagnostics.h"
#import "QTCommon.h"
#import <UIKit/UIKit.h>
#import <notify.h>
#import <sys/utsname.h>
#ifndef QT_PACKAGE_VERSION
#define QT_PACKAGE_VERSION "test"
#endif
static CFStringRef QTDiagnosticDomain(void) { return CFSTR("com.mowang.quicktimefestival.diagnostics"); }
static id QTDiagnosticRead(NSString *key) {
    CFPreferencesAppSynchronize(QTDiagnosticDomain());
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,QTDiagnosticDomain()));
}
static void QTDiagnosticWrite(NSString *key,id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,QTDiagnosticDomain());
    CFPreferencesAppSynchronize(QTDiagnosticDomain());
}
NSString *QTRequestDiagnosticReport(void) {
    NSString *request=NSUUID.UUID.UUIDString;
    QTDiagnosticWrite(@"request",request);
    notify_post(QT_DIAGNOSTIC_REQUEST);
    return request;
}
NSDictionary *QTReadDiagnosticReport(void) {
    id report=QTDiagnosticRead(@"report");
    return [report isKindOfClass:NSDictionary.class] ? report : @{};
}
NSString *QTDiagnosticReportText(NSDictionary *report) {
    if (!report.count) return @"尚无报告。点击开始采集，返回桌面复现问题，15秒后回到此页查看。若一直无响应，请检查插件是否启用注入并重新启动桌面。";
    NSData *data=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"报告格式错误，请重新采集。";
}
void QTStartDiagnosticListener(NSDictionary *(^provider)(void)) {
    static int token; static dispatch_once_t once;
    dispatch_once(&once, ^{
        __block BOOL collecting=NO;
        notify_register_dispatch(QT_DIAGNOSTIC_REQUEST,&token,dispatch_get_main_queue(),^(int t) {
            if (collecting) return;
            id request=QTDiagnosticRead(@"request");
            if (![request isKindOfClass:NSString.class]) return;
            collecting=YES;
            struct utsname machine; uname(&machine);
            NSMutableDictionary *report=[@{@"request":request,@"version":@QT_PACKAGE_VERSION,@"build":@APELIN_BUILD_ID,
                @"iOS":UIDevice.currentDevice.systemVersion,@"model":[NSString stringWithUTF8String:machine.machine],
                @"screen":NSStringFromCGRect(UIScreen.mainScreen.bounds),@"scale":@(UIScreen.mainScreen.scale),
                @"started":@([NSDate date].timeIntervalSince1970),@"complete":@NO,
                @"note":@"仅状态栏几何与插件状态；未发现风险不代表显示正常。第三方插件冲突需另行复现对比。"} mutableCopy];
            NSMutableArray *samples=[NSMutableArray new];
            [samples addObject:provider() ?: @{}]; report[@"samples"]=samples;
            QTDiagnosticWrite(@"report",report);
            NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
            NSTimer *timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
                [samples addObject:provider() ?: @{}];
                NSTimeInterval elapsed=NSProcessInfo.processInfo.systemUptime-start;
                if (elapsed<15) return;
                [timer invalidate]; report[@"complete"]=@YES; report[@"duration"]=@(elapsed);
                QTDiagnosticWrite(@"report",report); collecting=NO;
                os_log(QTLog(),"ClockDiagnostic complete samples=%lu",(unsigned long)samples.count);
            }];
            [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        });
    });
}

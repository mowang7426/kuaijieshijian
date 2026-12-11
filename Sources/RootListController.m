#import <Preferences/PSListController.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/runtime.h>
#import "QTCommon.h"
#import "QTFestival.h"
#import "QTDiagnostics.h"

@interface QTClockDiagnosticController : PSViewController
@property(nonatomic,strong) UITextView *reportView;
@property(nonatomic,strong) UILabel *statusLabel;
@property(nonatomic,strong) NSTimer *pollTimer;
@property(nonatomic,copy) NSString *requestID;
@property(nonatomic) NSTimeInterval requestedAt;
@property(nonatomic,copy) NSString *reportText;
@end
@implementation QTClockDiagnosticController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"时钟诊断";
    self.view.backgroundColor=UIColor.systemBackgroundColor;
    UILabel *help=[UILabel new]; help.numberOfLines=0; help.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    help.text=@"开始后返回桌面复现时间异常，等待15秒再回来。仅采集机型、系统版本、时钟设置与几何状态，不含通知内容、序列号、网络地址；不自动上传。复制报告后可发给开发者。";
    self.statusLabel=[UILabel new]; self.statusLabel.numberOfLines=0; self.statusLabel.font=help.font;
    UIButton *start=[UIButton buttonWithType:UIButtonTypeSystem]; [start setTitle:@"开始15秒采集" forState:UIControlStateNormal];
    [start addTarget:self action:@selector(startReport) forControlEvents:UIControlEventTouchUpInside];
    UIButton *copy=[UIButton buttonWithType:UIButtonTypeSystem]; [copy setTitle:@"复制报告" forState:UIControlStateNormal];
    [copy addTarget:self action:@selector(copyReport) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *buttons=[[UIStackView alloc] initWithArrangedSubviews:@[start,copy]]; buttons.distribution=UIStackViewDistributionFillEqually;
    self.reportView=[UITextView new]; self.reportView.editable=NO;
    self.reportView.font=[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.reportView.accessibilityIdentifier=@"qt.diagnostic.report";
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[help,buttons,self.statusLabel,self.reportView]];
    stack.axis=UILayoutConstraintAxisVertical; stack.spacing=12; stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:stack]; UILayoutGuide *guide=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-12]]];
    [self refreshReport];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; [self refreshReport];
    __weak typeof(self) weak=self;
    self.pollTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){ [weak refreshReport]; }];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.pollTimer invalidate]; self.pollTimer=nil; }
- (void)startReport {
    self.requestID=QTRequestDiagnosticReport(); self.requestedAt=NSProcessInfo.processInfo.systemUptime;
    [self refreshReport];
}
- (void)refreshReport {
    NSDictionary *report=QTReadDiagnosticReport();
    BOOL matches=!self.requestID || [report[@"request"] isEqual:self.requestID];
    if (!matches) {
        self.statusLabel.text=NSProcessInfo.processInfo.systemUptime-self.requestedAt>22 ? @"未收到响应。请检查插件注入并重新启动桌面后重试；当前不显示旧报告。" : @"等待桌面响应…请返回桌面复现问题。";
        self.reportText=nil; self.reportView.text=@""; return;
    }
    BOOL complete=[report[@"complete"] boolValue];
    self.statusLabel.text=!report.count ? @"尚未采集" : complete ? @"采集完成，可复制报告" : @"正在采集，请返回桌面复现问题…";
    if (report.count && !complete && [NSDate.date timeIntervalSince1970]-[report[@"started"] doubleValue]>30)
        self.statusLabel.text=@"采集未完成，桌面可能已重启，请重新采集。";
    self.reportText=complete ? QTDiagnosticReportText(report) : nil;
    NSString *text=QTDiagnosticReportText(report);
    if (![self.reportView.text isEqualToString:text]) self.reportView.text=text;
}
- (void)copyReport {
    [self refreshReport];
    if (!self.reportText.length) { self.statusLabel.text=@"请等待本次采集完成后复制"; return; }
    UIPasteboard.generalPasteboard.string=self.reportText; self.statusLabel.text=@"报告已复制";
}
@end

static char QTColorPreferenceKey;

@interface QTToolsListController : PSListController
@end

@implementation QTToolsListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:@"Tools" target:self];
    return _specifiers;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"更多工具";
}
@end

@interface QTFestivalListController : UITableViewController
@property(nonatomic,copy) NSArray<QTFestivalEntry *> *entries;
@end
@implementation QTFestivalListController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"节日与节气预览";
    self.tableView.accessibilityIdentifier=@"qt.settings.festivals";
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.entries=[QTFestivalCalendar upcomingFromDate:NSDate.date]; [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.entries.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"festival"];
    if (!cell) cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"festival"];
    QTFestivalEntry *entry=self.entries[indexPath.row];
    UIListContentConfiguration *content=[cell defaultContentConfiguration];
    content.text=[NSString stringWithFormat:@"%@   %@",entry.name,entry.daysAway==0 ? @"就是今天" : [NSString stringWithFormat:@"还有 %ld 天",(long)entry.daysAway]];
    content.secondaryText=[NSString stringWithFormat:@"%@ · %@",entry.dateText,entry.categoryText];
    content.image=[UIImage systemImageNamed:@"calendar"];
    cell.contentConfiguration=content; cell.selectionStyle=UITableViewCellSelectionStyleNone;
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",content.text,entry.dateText];
    return cell;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"以 Asia/Shanghai 日历日计算，包含传统节日、公历节日、常见纪念日和二十四节气。农历节日不含闰月；同日的不同节日分别列出。\n不是全球所有节日，倒计时不代表国务院调休放假安排。";
}
@end

@interface QTRootListController : PSListController <UIColorPickerViewControllerDelegate>
@end
@implementation QTRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
- (void)viewDidLoad { [super viewDidLoad]; self.title=@"快捷时间 · 节日版"; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadSpecifiers]; }
- (void)chooseStartColor:(id)sender { [self showClockColorPickerForKey:@"ClockGradientStartHex" title:@"选择渐变起始色（左）"]; }
- (void)chooseEndColor:(id)sender { [self showClockColorPickerForKey:@"ClockGradientEndHex" title:@"选择渐变结束色（右）"]; }
- (void)showClockColorPickerForKey:(NSString *)key title:(NSString *)title {
    UIColorPickerViewController *picker=[UIColorPickerViewController new];
    picker.delegate=self; picker.supportsAlpha=NO; picker.title=title;
    objc_setAssociatedObject(picker,&QTColorPreferenceKey,key,OBJC_ASSOCIATION_COPY_NONATOMIC);
    NSString *hex=CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,(__bridge CFStringRef)QT_DOMAIN));
    if (![hex isKindOfClass:NSString.class]) hex=[key isEqualToString:@"ClockGradientEndHex"] ? @"#C45CFF" : @"#4F8CFF";
    unsigned int rgb=0;
    [[NSScanner scannerWithString:[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]] scanHexInt:&rgb];
    picker.selectedColor=[UIColor colorWithRed:((rgb>>16)&0xFF)/255.0 green:((rgb>>8)&0xFF)/255.0 blue:(rgb&0xFF)/255.0 alpha:1.0];
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController { [self saveColorFromPicker:viewController]; }
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController { [self saveColorFromPicker:viewController]; }
- (void)saveColorFromPicker:(UIColorPickerViewController *)picker {
    NSString *key=objc_getAssociatedObject(picker,&QTColorPreferenceKey);
    if (![key isKindOfClass:NSString.class]) return;
    UIColor *color=[picker.selectedColor resolvedColorWithTraitCollection:self.traitCollection];
    CGFloat red=0,green=0,blue=0,alpha=0;
    if (![color getRed:&red green:&green blue:&blue alpha:&alpha]) return;
    NSString *hex=[NSString stringWithFormat:@"#%02X%02X%02X",(unsigned int)lrint(red*255),(unsigned int)lrint(green*255),(unsigned int)lrint(blue*255)];
    CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFStringRef)hex,(__bridge CFStringRef)QT_DOMAIN);
    CFPreferencesAppSynchronize((__bridge CFStringRef)QT_DOMAIN);
    notify_post(QT_CHANGED);
}
- (void)showFestivals:(id)sender {
    [self.navigationController pushViewController:[QTFestivalListController new] animated:YES];
}
@end

#import "QTCapsule.h"
#import "QTCommon.h"
#import "QTSettings.h"
#import "QTNetworkMeter.h"
#import "QTFestival.h"
#import "QTWeather.h"
#import "QTDiagnostics.h"
#import "QTStatusBarClock.h"
#import <objc/message.h>
#import <dlfcn.h>

@interface CALayer (QTHitTesting)
- (void)setHitTestsAsOpaque:(BOOL)opaque;
@end
@interface UIWindow (QTContext)
- (unsigned int)_contextId;
- (instancetype)_initWithFrame:(CGRect)frame debugName:(NSString *)name scene:(id)scene attached:(BOOL)attached;
@end
@interface NSObject (QTWindowHosting)
- (void)registerWindowWithContextID:(unsigned int)context atLevel:(double)level;
- (void)unregisterWindowWithContextID:(unsigned int)context;
@end
#import <notify.h>
#import <QuartzCore/QuartzCore.h>

static BOOL QTViewVisible(UIView *view) {
    return view.window && QTStatusBarHostVisible(view);
}
#if QT_CAPSULE_TESTING
static BOOL QTTestLocked;
void QTTestCapsuleSetLocked(BOOL locked) { QTTestLocked=locked; }
#endif
static BOOL QTDeviceLocked(void) {
#if QT_CAPSULE_TESTING
    return QTTestLocked;
#endif
    Class cls=NSClassFromString(@"SBLockScreenManager");
    SEL shared=NSSelectorFromString(@"sharedInstance");
    SEL locked=NSSelectorFromString(@"isUILocked");
    if (![cls respondsToSelector:shared]) return YES;
    id manager=((id(*)(id,SEL))objc_msgSend)(cls, shared);
    return [manager respondsToSelector:locked] ? ((BOOL(*)(id,SEL))objc_msgSend)(manager, locked) : YES;
}
static BOOL QTColorIsActivity(UIColor *color) {
    CGFloat r=0,g=0,b=0,a=0;
    if (![color getRed:&r green:&g blue:&b alpha:&a] || a<0.2) return NO;
    CGFloat high=MAX(r,MAX(g,b)),low=MIN(r,MIN(g,b));
    return high-low>0.25 && high>0.38;
}
static BOOL QTHasActivity(UIView *view, UIView *window, CGRect clock, NSUInteger depth) {
    if ([view.accessibilityIdentifier isEqualToString:@"qt.clock.cards"]) return NO;
    if (depth>12 || view.hidden || view.alpha<0.05) return NO;
    CGRect frame=[view convertRect:view.bounds toView:window];
    if (!CGRectIntersectsRect(frame,clock)) return NO;
    NSString *name=NSStringFromClass(view.class);
    if ([name containsString:@"Pill"] || [name containsString:@"Background"]) {
        if (QTColorIsActivity(view.backgroundColor)) return YES;
        if (view.layer.backgroundColor && QTColorIsActivity([UIColor colorWithCGColor:view.layer.backgroundColor])) return YES;
        for (CALayer *layer in view.layer.sublayers) {
            if (layer.backgroundColor && layer.opacity>0.1 && !layer.hidden && QTColorIsActivity([UIColor colorWithCGColor:layer.backgroundColor])) return YES;
        }
    }
    if ([view isKindOfClass:UILabel.class] && QTColorIsActivity([(UILabel *)view textColor])) return YES;
    for (UIView *child in view.subviews) if (QTHasActivity(child,window,clock,depth+1)) return YES;
    return NO;
}

#if QT_ACTIVITY_TESTING
BOOL QTTestHasActivity(UIView *view, UIView *window, CGRect clock) {
    return QTHasActivity(view,window,clock,0);
}
#endif

@class QTOverlayWindow, QTGlassSurface;
@interface QTCapsuleController () <UIGestureRecognizerDelegate>
@property(nonatomic,strong) QTOverlayWindow *overlay;
@property(nonatomic,weak) UIView *foreground;
@property(nonatomic,strong) QTSettings *settings;
@property(nonatomic,strong) QTWeatherProvider *weather;
@property(nonatomic,strong) QTNetworkMeter *meter;
@property(nonatomic,strong) QTDeviceInfoProvider *deviceInfo;
@property(nonatomic,strong) UIStackView *deviceBlock;
@property(nonatomic,strong) UIView *deviceSeparator;
@property(nonatomic,strong) UIStackView *speedBlock;
@property(nonatomic,copy) NSString *deviceCopyValue;
@property(nonatomic) BOOL samplingSpeed;
- (void)configureTools;
- (void)updateDeviceInfo;
@property(nonatomic,strong) NSTimer *maintenance;
@property(nonatomic,strong) NSTimer *ticker;
@property(nonatomic) CFTimeInterval shownAt;
@property(nonatomic,strong) UIButton *hotspot;
@property(nonatomic,strong) UITapGestureRecognizer *clockTap;
@property(nonatomic,strong) UIButton *dismissArea;
@property(nonatomic,strong) id windowHost;
@property(nonatomic) unsigned int hostedContext;
- (void)updateWindowHosting;
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIVisualEffectView *material;
@property(nonatomic,strong) QTGlassSurface *glass;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UILabel *dateLabel;
@property(nonatomic,strong) UILabel *lunarLabel;
@property(nonatomic,strong) UILabel *timeLabel;
@property(nonatomic,strong) UILabel *uploadLabel;
@property(nonatomic,strong) UILabel *downloadLabel;
@property(nonatomic,strong) UIView *weatherSeparator;
@property(nonatomic,strong) UIStackView *weatherBlock;
@property(nonatomic,strong) UILabel *weatherCity;
@property(nonatomic,strong) UILabel *weatherMain;
@property(nonatomic,strong) UIImageView *weatherIcon;
@property(nonatomic,strong) UILabel *weatherRange;
@property(nonatomic,strong) UILabel *weatherSummary;
@property(nonatomic,strong) UILabel *weatherHourly;
@property(nonatomic,strong) UILabel *weatherUpdated;
@property(nonatomic,strong) UIStackView *weatherForecasts;
@property(nonatomic,strong) UIView *festivalSeparator;
@property(nonatomic,strong) UIButton *festivalButton;
@property(nonatomic,strong) UIStackView *festivalList;
@property(nonatomic,strong) UIStackView *festivalPreview;
@property(nonatomic,copy) NSArray<QTFestivalEntry *> *festivals;
@property(nonatomic,copy) NSString *festivalDay;
@property(nonatomic,strong) NSDateFormatter *dateFormatter;
@property(nonatomic,strong) NSDateFormatter *timeFormatter;
@property(nonatomic,strong) NSDateFormatter *dayFormatter;
@property(nonatomic) CGRect clockRect;
@property(nonatomic) BOOL hasAnchor;
@property(nonatomic) BOOL activity;
@property(nonatomic) BOOL showing;
@property(nonatomic) BOOL expanded;
@property(nonatomic) BOOL anchorRefreshQueued;
@property(nonatomic) BOOL started;
- (BOOL)acceptsPoint:(CGPoint)point;
- (void)refreshAnchor;
- (void)hideCapsule;
@end
@interface QTOverlayWindow : UIWindow
@property(nonatomic,weak) QTCapsuleController *capsule;
@property(nonatomic) NSUInteger touchCount;
@end
@implementation QTOverlayWindow
// This independent system window must not inherit the status-bar scene's
// restricted event region. Its context is hosted only while the card is visible.
+ (BOOL)_isSystemWindow { return YES; }
- (BOOL)_wantsSceneAssociation { return NO; }
- (void)sendEvent:(UIEvent *)event {
    for (UITouch *touch in event.allTouches) if (touch.phase==UITouchPhaseBegan) _touchCount++;
    [super sendEvent:event];
}
- (BOOL)_canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    BOOL accepted=[self.capsule acceptsPoint:point];
    UIView *result=accepted ? [super hitTest:point withEvent:event] : nil;
#if QT_DIAGNOSTICS
    if (accepted && event) os_log(QTLog(),"OverlayHitTest point=%{public}@ result=%{public}@",NSStringFromCGPoint(point),NSStringFromClass(result.class));
#endif
    return result;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [self.capsule acceptsPoint:point] && [super pointInside:point withEvent:event];
}
// Never make this window key. Keyboard and app focus remain with the app.
- (BOOL)canBecomeKeyWindow { return NO; }
@end

// Decorative surfaces never participate in stack sizing or hit testing.
@interface QTGlassSurface : UIView
@property(nonatomic,strong) CAGradientLayer *wash;
@end
@implementation QTGlassSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO;
        self.layer.cornerRadius=16; self.layer.cornerCurve=kCACornerCurveContinuous;
        self.layer.borderWidth=0;
        self.backgroundColor=[UIColor colorWithWhite:1 alpha:0.045];
        self.clipsToBounds=YES;
        _wash=[CAGradientLayer layer];
        _wash.colors=@[(id)[UIColor colorWithRed:0.40 green:0.63 blue:0.74 alpha:0.06].CGColor,
                       (id)[UIColor colorWithRed:0.16 green:0.21 blue:0.28 alpha:0.02].CGColor,
                       (id)[UIColor colorWithRed:0.24 green:0.31 blue:0.42 alpha:0.04].CGColor];
        _wash.locations=@[@0,@0.5,@1]; _wash.startPoint=CGPointMake(0,0); _wash.endPoint=CGPointMake(1,1);
        [self.layer addSublayer:_wash];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES]; _wash.frame=self.bounds; [CATransaction commit];
}
@end
static void QTGlassSection(UIView *section) {
    if ([section isKindOfClass:UIStackView.class]) {
        UIStackView *stack=(UIStackView *)section;
        stack.layoutMargins=UIEdgeInsetsMake(6,8,6,8);
        stack.layoutMarginsRelativeArrangement=YES;
    }
    QTGlassSurface *surface=[[QTGlassSurface alloc] initWithFrame:section.bounds];
    surface.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [section insertSubview:surface atIndex:0];
}

static UILabel *QTLabel(CGFloat size, UIFontWeight weight) {
    UILabel *l=[UILabel new]; l.font=[UIFont systemFontOfSize:size weight:weight];
    l.textColor=[UIColor colorWithRed:0.97 green:0.98 blue:1 alpha:1]; l.numberOfLines=0;
    return l;
}
static UIStackView *QTStack(UILayoutConstraintAxis axis, CGFloat spacing) {
    UIStackView *s=[UIStackView new]; s.axis=axis; s.spacing=spacing; s.alignment=UIStackViewAlignmentFill;
    return s;
}
static UIView *QTSeparator(void) {
    UIView *v=[UIView new]; v.backgroundColor=[UIColor colorWithWhite:1 alpha:0.18];
    [v.heightAnchor constraintEqualToConstant:0.5].active=YES; return v;
}

@interface QTTemperatureTrack : UIView
@property(nonatomic) double low, high, scaleLow, scaleHigh;
@end
@implementation QTTemperatureTrack
- (CGSize)intrinsicContentSize { return CGSizeMake(65,6); }
- (void)drawRect:(CGRect)rect {
    CGRect track=CGRectMake(0,(CGRectGetHeight(self.bounds)-5)/2,CGRectGetWidth(self.bounds),5);
    [[UIColor colorWithWhite:1 alpha:0.16] setFill]; [[UIBezierPath bezierPathWithRoundedRect:track cornerRadius:2.5] fill];
    if (!isfinite(_low) || !isfinite(_high) || _high<_low || _scaleHigh<=_scaleLow) return;
    CGFloat start=MAX(0,MIN(1,(_low-_scaleLow)/(_scaleHigh-_scaleLow)));
    CGFloat end=MAX(start,MIN(1,(_high-_scaleLow)/(_scaleHigh-_scaleLow)));
    CGRect fill=CGRectMake(start*track.size.width,track.origin.y,MAX(4,(end-start)*track.size.width),5);
    fill=CGRectIntersection(fill,track);
    CGContextRef context=UIGraphicsGetCurrentContext(); CGContextSaveGState(context);
    [[UIBezierPath bezierPathWithRoundedRect:fill cornerRadius:2.5] addClip];
    NSArray *colors=@[(id)UIColor.systemGreenColor.CGColor,(id)UIColor.systemYellowColor.CGColor];
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,NULL);
    CGContextDrawLinearGradient(context,gradient,CGPointMake(0,0),CGPointMake(track.size.width,0),0);
    CGGradientRelease(gradient); CGColorSpaceRelease(space); CGContextRestoreGState(context);
}
@end

@implementation QTCapsuleController
+ (instancetype)shared {
    static QTCapsuleController *controller;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controller=[self new]; }); return controller;
}
- (void)loadView { self.view=[UIView new]; self.view.backgroundColor=UIColor.clearColor; }
- (void)start {
    if (_started) return; _started=YES;
    _weather=[QTWeatherProvider new]; _meter=[QTNetworkMeter new];
    _deviceInfo=[QTDeviceInfoProvider new];
    __weak typeof(self) deviceOwner=self;
    _deviceInfo.onUpdate=^{
        QTCapsuleController *s=deviceOwner;
        if (s.showing) { [s updateDeviceInfo]; [s layoutCardAnimated:NO]; }
    };
    _dateFormatter=[NSDateFormatter new]; _dateFormatter.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    _dateFormatter.calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    _dateFormatter.dateFormat=@"M月d日 EEE";
    _dateFormatter.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    _timeFormatter=[NSDateFormatter new]; _timeFormatter.dateFormat=@"HH:mm:ss";
    _timeFormatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    _dayFormatter=[NSDateFormatter new]; _dayFormatter.calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    _dayFormatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    _dayFormatter.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; _dayFormatter.dateFormat=@"yyyy-MM-dd";
    __weak typeof(self) weak=self;
    _weather.onUpdate=^{
        QTCapsuleController *s=weak;
        if (s.showing) { [s updateWeather]; [s layoutCardAnimated:NO]; }
    };
    [self reloadSettings];
    int token;
    notify_register_dispatch(QT_CHANGED,&token,dispatch_get_main_queue(),^(int t){ [weak reloadSettings]; });
    notify_register_dispatch("com.apple.springboard.lockstate",&token,dispatch_get_main_queue(),^(int t){ [weak refreshAnchor]; });
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(timeChanged:) name:UIApplicationSignificantTimeChangeNotification object:nil];
    [center addObserver:self selector:@selector(timeChanged:) name:NSSystemTimeZoneDidChangeNotification object:nil];
    _maintenance=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){ [weak refreshAnchor]; }];
    _maintenance.fireDate=[NSDate dateWithTimeIntervalSinceNow:1-fmod(NSDate.date.timeIntervalSince1970,1)];
    _maintenance.tolerance=0.03;
    [[NSRunLoop mainRunLoop] addTimer:_maintenance forMode:NSRunLoopCommonModes];
    [self refreshAnchor];
#if !QT_CAPSULE_TESTING
    __weak typeof(self) diagnosticSelf=self;
    QTStartDiagnosticListener(^NSDictionary *{
        QTCapsuleController *s=diagnosticSelf;
        if (!s) return @{};
        UIView *clock=QTFindStatusBarClock(s.foreground);
        return @{@"locked":@(QTDeviceLocked()),@"foregroundVisible":@(QTViewVisible(s.foreground)),
            @"foregroundClass":s.foreground ? NSStringFromClass(s.foreground.class) : @"none",
            @"windowClass":s.foreground.window ? NSStringFromClass(s.foreground.window.class) : @"none",
            @"windowHasScene":@(s.foreground.window.windowScene!=nil),
            @"windowLevel":@(s.foreground.window.windowLevel),
            @"activity":@(s.activity),@"anchor":@(s.hasAnchor),
            @"clockEnabled":@(s.settings.statusBarClockEnabled),@"bubbleEnabled":@(s.settings.enabled),
            @"style":s.settings.clockStyle,@"fontSize":@(s.settings.clockFontSize),
            @"clock":QTStatusBarClockDiagnostic(clock)};
    });
#endif
}
- (void)reloadSettings {
    _settings=[QTSettings readCurrent];
    [_weather configureWithEnabled:(_settings.enabled && _settings.weatherEnabled) city:_settings.weatherCity refreshMode:_settings.weatherMode interval:_settings.weatherInterval];
    if (!_settings.enabled) [self hideCapsule];
    [self configureTools];
    if (_showing) { [self updateWeather]; [self refreshFestivals:YES]; [self layoutCardAnimated:NO]; }
    [self refreshAnchor];
}
- (void)timeChanged:(NSNotification *)note {
    _festivalDay=nil; _dateFormatter.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; _timeFormatter.timeZone=NSTimeZone.localTimeZone;
    if (_showing) { [self tick]; [self layoutCardAnimated:NO]; }
    [self refreshAnchor];
}
- (void)updateWindowHosting {
    BOOL capturesOutside=_showing && _settings.bubbleDismissMode==0;
    if ([_dismissArea.layer respondsToSelector:@selector(setHitTestsAsOpaque:)])
        [_dismissArea.layer setHitTestsAsOpaque:capturesOutside];
#if !QT_CAPSULE_TESTING
    unsigned int context=(_showing && !_overlay.hidden && [_overlay respondsToSelector:@selector(_contextId)]) ? [_overlay _contextId] : 0;
    if (context==_hostedContext) return;
    if (_hostedContext) [_windowHost unregisterWindowWithContextID:_hostedContext];
    _hostedContext=0;
    if (!context) return;
    if (!_windowHost) {
        static void *framework;
        if (!framework) framework=dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",RTLD_LAZY);
        Class host=NSClassFromString(@"SBSAccessibilityWindowHostingController");
        if ([host instancesRespondToSelector:@selector(registerWindowWithContextID:atLevel:)] &&
            [host instancesRespondToSelector:@selector(unregisterWindowWithContextID:)]) _windowHost=[host new];
    }
    if (_windowHost) {
        [_windowHost registerWindowWithContextID:context atLevel:_overlay.windowLevel];
        _hostedContext=context;
        os_log(QTLog(),"CapsuleWindowHosted");
    }
#endif
}
- (void)ensureWindow {
    if (!_foreground.window) return;
    if (_overlay) return;
    if ([QTOverlayWindow instancesRespondToSelector:@selector(_initWithFrame:debugName:scene:attached:)])
        _overlay=[[QTOverlayWindow alloc] _initWithFrame:UIScreen.mainScreen.bounds debugName:@"QT capsule" scene:nil attached:NO];
    else _overlay=[[QTOverlayWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    _overlay.capsule=self; _overlay.backgroundColor=UIColor.clearColor;
    _overlay.windowLevel=UIWindowLevelStatusBar+20; _overlay.rootViewController=self;
    _overlay.accessibilityIdentifier=@"qt.overlay";
    self.view.frame=_overlay.bounds;
    self.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _hotspot=[UIButton buttonWithType:UIButtonTypeCustom];
    _hotspot.backgroundColor=UIColor.clearColor;
    _hotspot.accessibilityLabel=@"快捷时间"; _hotspot.accessibilityHint=@"显示日期、网速和节日倒计时";
    _hotspot.accessibilityIdentifier=@"qt.clock";
    [_hotspot addTarget:self action:@selector(toggleCapsule) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_hotspot];
    _dismissArea=[UIButton buttonWithType:UIButtonTypeCustom]; _dismissArea.frame=self.view.bounds;
    _dismissArea.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _dismissArea.backgroundColor=UIColor.clearColor; _dismissArea.hidden=YES;
    _dismissArea.accessibilityLabel=@"关闭快捷时间"; _dismissArea.accessibilityIdentifier=@"qt.dismiss";
    [_dismissArea addTarget:self action:@selector(hideCapsule) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_dismissArea];
    _overlay.hidden=YES;
}
- (void)statusBarLaidOut:(UIView *)foreground {
    if (!QTViewVisible(foreground) || !QTFindStatusBarClock(foreground)) return;
    _foreground=foreground;
    if (_anchorRefreshQueued) return; _anchorRefreshQueued=YES;
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        QTCapsuleController *s=weak; s.anchorRefreshQueued=NO; if (s.started) [s refreshAnchor];
    });
}
- (void)attachClockTapToWindow:(UIWindow *)window {
    if (!_clockTap) {
        _clockTap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(clockTapped:)];
        _clockTap.delegate=self; _clockTap.cancelsTouchesInView=NO;
        _clockTap.delaysTouchesBegan=NO; _clockTap.delaysTouchesEnded=NO;
    }
    if (_clockTap.view!=window) {
        [_clockTap.view removeGestureRecognizer:_clockTap];
        [window addGestureRecognizer:_clockTap];
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (gesture!=_clockTap || !_settings.enabled || !_hasAnchor || QTDeviceLocked() || (_activity && _settings.avoidActivity)) return NO;
    UIWindow *source=[gesture.view isKindOfClass:UIWindow.class] ? (UIWindow *)gesture.view : nil;
    if (!source || !touch.view.window || touch.view.window!=source || !QTViewVisible(_foreground)) return NO;
    CGPoint point=[source convertPoint:[touch locationInView:source] toWindow:_overlay];
    return CGRectContainsPoint(_clockRect,point);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture==_clockTap || other==_clockTap;
}
- (void)clockTapped:(UITapGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateRecognized) return;
    os_log(QTLog(),"ClockTapReceived");
    [self toggleCapsule];
}
- (void)refreshAnchor {
    if (!_started) return;
#if !QT_CAPSULE_TESTING
    static NSTimeInterval lastWindowHealth;
    NSTimeInterval healthNow=NSProcessInfo.processInfo.systemUptime;
    if (healthNow-lastWindowHealth>=2) {
        lastWindowHealth=healthNow;
        os_log(QTLog(),"CapsuleHealth showing=%d mode=%ld hosted=%d scene=%d bounds=%{public}@ touches=%lu",_showing,(long)_settings.bubbleDismissMode,_hostedContext!=0,_overlay.windowScene!=nil,NSStringFromCGRect(_overlay.bounds),(unsigned long)_overlay.touchCount);
    }
#endif
#if QT_DIAGNOSTICS
    static NSTimeInterval lastDiagnostic;
    NSTimeInterval now=NSDate.timeIntervalSinceReferenceDate;
    if (now-lastDiagnostic>8) {
        lastDiagnostic=now;
        os_log(QTLog(),"AnchorState locked=%d enabled=%d foreground=%{public}@ visible=%d anchor=%d overlay=%d overlayHidden=%d sceneMatches=%d activity=%d rect=%{public}@",QTDeviceLocked(),_settings.enabled,NSStringFromClass(_foreground.class),QTViewVisible(_foreground),_hasAnchor,_overlay!=nil,_overlay.hidden,_overlay.windowScene==_foreground.window.windowScene,_activity,NSStringFromCGRect(_hotspot.frame));
    }
#endif
    BOOL needsForeground=_settings.enabled || _settings.statusBarClockEnabled;
    if (!QTDeviceLocked() && needsForeground) {
        // iOS 16 SpringBoard can keep its home-screen status bar outside any
        // connected UIWindowScene. Re-evaluate windows on every maintenance tick
        // so a still-alive App host cannot pin the clock after returning home.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        NSMutableArray<UIWindow *> *windows=[UIApplication.sharedApplication.windows mutableCopy] ?: [NSMutableArray new];
#pragma clang diagnostic pop
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows)
                if (![windows containsObject:window]) [windows addObject:window];
        }
        UIView *candidate=QTFindStatusBarForegroundInWindows(windows,_overlay);
        if (candidate) _foreground=candidate;
        else if (!QTViewVisible(_foreground) || !QTFindStatusBarClock(_foreground)) _foreground=nil;
    }
    if (QTDeviceLocked() || !needsForeground || !QTViewVisible(_foreground)) {
        QTUpdateStatusBarSeconds(nil,NO,_settings.clockGradientStartHex,_settings.clockGradientEndHex,_settings.clockFontSize,_settings.clockStyle);
        _hasAnchor=NO; _clockTap.enabled=NO; [self hideCapsule]; _overlay.hidden=YES; return;
    }
    UIView *clock=QTFindStatusBarClock(_foreground);
    if (!clock) {
        QTUpdateStatusBarSeconds(nil,NO,_settings.clockGradientStartHex,_settings.clockGradientEndHex,_settings.clockFontSize,_settings.clockStyle);
        _hasAnchor=NO; _clockTap.enabled=NO; [self hideCapsule]; _overlay.hidden=YES; return;
    }
    CGRect activityRect=[clock convertRect:clock.bounds toView:_foreground.window];
    _activity=QTHasActivity(_foreground,_foreground.window,activityRect,0);
    QTUpdateStatusBarSeconds(clock,_settings.statusBarClockEnabled && !_activity,_settings.clockGradientStartHex,_settings.clockGradientEndHex,_settings.clockFontSize,_settings.clockStyle);
    if (!_settings.enabled) {
        _hasAnchor=NO; _clockTap.enabled=NO; [self hideCapsule]; _overlay.hidden=YES; return;
    }
    [self attachClockTapToWindow:_foreground.window];
    [self ensureWindow]; if (!_overlay) return;
    CGRect rect=[clock convertRect:clock.bounds toView:_overlay];
    CGFloat width=CGRectGetWidth(self.view.bounds);
    _hasAnchor=CGRectGetWidth(rect)>12 && CGRectGetHeight(rect)>8 && CGRectGetMaxY(rect)<110 && CGRectGetMinX(rect)<width*0.5 && CGRectGetMaxX(rect)>0;
    if (!_hasAnchor) { _clockTap.enabled=NO; [self hideCapsule]; _overlay.hidden=YES; return; }
    _clockRect=CGRectIntersection(CGRectInset(rect,-12,-10),self.view.bounds);
    _activity=QTHasActivity(_foreground,_overlay,rect,0);
    if (_activity && _settings.avoidActivity) [self hideCapsule];
    _clockTap.enabled=(!_showing || _settings.bubbleDismissMode==1) && !(_activity && _settings.avoidActivity);
    _hotspot.frame=_clockRect; _hotspot.hidden=YES;
    _overlay.hidden=!_showing;
    [self updateWindowHosting];
    if (_showing) [self layoutCardAnimated:NO];
}
- (BOOL)acceptsPoint:(CGPoint)point {
    if (!_settings.enabled || !_hasAnchor || QTDeviceLocked() || (_activity && _settings.avoidActivity)) return NO;
    if (!_showing) return NO;
    if (_settings.bubbleDismissMode==1) return !_card.hidden && CGRectContainsPoint(_card.frame,point);
    return YES;
}
- (void)toggleCapsule {
#if QT_DIAGNOSTICS
    os_log(QTLog(),"TimeButtonTapped showing=%d anchor=%d activity=%d locked=%d enabled=%d",_showing,_hasAnchor,_activity,QTDeviceLocked(),_settings.enabled);
#endif
    if (_showing) [self hideCapsule]; else [self showCapsule];
}
- (void)buildCard {
    _card=[UIView new]; _card.accessibilityIdentifier=@"qt.capsule";
    _card.layer.shadowColor=[UIColor colorWithRed:0.08 green:0.12 blue:0.29 alpha:1].CGColor; _card.layer.shadowOpacity=0.32;
    _card.layer.shadowRadius=20; _card.layer.shadowOffset=CGSizeMake(0,7);
    _card.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    _card.tintColor=[UIColor colorWithRed:0.67 green:0.88 blue:1 alpha:1];
    _material=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    [_card addSubview:_material];
    _material.contentView.backgroundColor=[UIColor colorWithRed:0.065 green:0.085 blue:0.12 alpha:0.93];
    _glass=[[QTGlassSurface alloc] initWithFrame:CGRectZero];
    _glass.layer.cornerRadius=0; _glass.layer.borderWidth=0;
    [_material.contentView addSubview:_glass];
    _scroll=[UIScrollView new]; _scroll.alwaysBounceVertical=NO; _scroll.showsVerticalScrollIndicator=YES; _scroll.accessibilityIdentifier=@"qt.scroll";
    [_material.contentView addSubview:_scroll];
    _stack=QTStack(UILayoutConstraintAxisVertical,6); [_scroll addSubview:_stack];
    UIStackView *dateRow=QTStack(UILayoutConstraintAxisHorizontal,8); dateRow.alignment=UIStackViewAlignmentCenter;
    _dateLabel=QTLabel(12,UIFontWeightMedium); _dateLabel.textColor=[UIColor colorWithWhite:1 alpha:0.76];
    _dateLabel.accessibilityIdentifier=@"qt.date";
    _lunarLabel=QTLabel(12,UIFontWeightMedium); _lunarLabel.textColor=[UIColor colorWithWhite:1 alpha:0.76];
    _lunarLabel.accessibilityIdentifier=@"qt.lunar";
    [_lunarLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [_dateLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [dateRow addArrangedSubview:_dateLabel]; [dateRow addArrangedSubview:_lunarLabel]; [_stack addArrangedSubview:dateRow];
    UIStackView *timeRow=QTStack(UILayoutConstraintAxisHorizontal,8); timeRow.alignment=UIStackViewAlignmentCenter;
    _timeLabel=QTLabel(26,UIFontWeightLight); _timeLabel.font=[UIFont monospacedDigitSystemFontOfSize:26 weight:UIFontWeightLight];
    _timeLabel.textAlignment=NSTextAlignmentLeft;
    _timeLabel.numberOfLines=1; _timeLabel.accessibilityIdentifier=@"qt.time";
    [timeRow addArrangedSubview:_timeLabel];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor=[UIColor colorWithWhite:1 alpha:0.56]; close.accessibilityLabel=@"关闭快捷时间";
    close.accessibilityIdentifier=@"qt.close";
    [close.widthAnchor constraintEqualToConstant:30].active=YES;
    [close.heightAnchor constraintEqualToConstant:30].active=YES;
    [close addTarget:self action:@selector(hideCapsule) forControlEvents:UIControlEventTouchUpInside];
    [timeRow addArrangedSubview:close]; [_stack addArrangedSubview:timeRow];
    UISwipeGestureRecognizer *swipe=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(hideCapsule)];
    swipe.direction=UISwipeGestureRecognizerDirectionUp; [timeRow addGestureRecognizer:swipe];
    _speedBlock=QTStack(UILayoutConstraintAxisHorizontal,6); _speedBlock.distribution=UIStackViewDistributionFillEqually;
    _speedBlock.accessibilityIdentifier=@"qt.speed";
    _uploadLabel=QTLabel(12,UIFontWeightMedium); _downloadLabel=QTLabel(12,UIFontWeightMedium);
    _uploadLabel.font=_downloadLabel.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _uploadLabel.textColor=[UIColor colorWithWhite:1 alpha:0.76]; _downloadLabel.textColor=[UIColor colorWithWhite:1 alpha:0.76];
    [_speedBlock addArrangedSubview:_uploadLabel]; [_speedBlock addArrangedSubview:_downloadLabel]; [_stack addArrangedSubview:_speedBlock];
    _deviceSeparator=QTSeparator(); [_stack addArrangedSubview:_deviceSeparator];
    _deviceBlock=QTStack(UILayoutConstraintAxisVertical,8); _deviceBlock.accessibilityIdentifier=@"qt.device";
    [_stack addArrangedSubview:_deviceBlock];
    _deviceBlock.hidden=_deviceSeparator.hidden=YES;
    _weatherSeparator=QTSeparator(); [_stack addArrangedSubview:_weatherSeparator];
    _weatherBlock=QTStack(UILayoutConstraintAxisVertical,4);
    _weatherCity=QTLabel(13,UIFontWeightSemibold); [_weatherBlock addArrangedSubview:_weatherCity];
    UIStackView *weatherRow=QTStack(UILayoutConstraintAxisHorizontal,8); weatherRow.alignment=UIStackViewAlignmentCenter;
    _weatherIcon=[UIImageView new]; _weatherIcon.contentMode=UIViewContentModeScaleAspectFit; _weatherIcon.tintColor=UIColor.systemOrangeColor;
    [_weatherIcon.widthAnchor constraintEqualToConstant:30].active=YES; [_weatherIcon.heightAnchor constraintEqualToConstant:30].active=YES;
    [weatherRow addArrangedSubview:_weatherIcon];
    _weatherMain=QTLabel(28,UIFontWeightMedium); _weatherMain.accessibilityIdentifier=@"qt.weather";
    [weatherRow addArrangedSubview:_weatherMain];
    UIStackView *weatherDetail=QTStack(UILayoutConstraintAxisVertical,3);
    _weatherSummary=QTLabel(14,UIFontWeightSemibold); _weatherSummary.textAlignment=NSTextAlignmentRight;
    _weatherRange=QTLabel(11,UIFontWeightRegular); _weatherRange.textColor=[UIColor colorWithWhite:1 alpha:0.76]; _weatherRange.textAlignment=NSTextAlignmentRight;
    [weatherDetail addArrangedSubview:_weatherSummary];
    [weatherRow addArrangedSubview:weatherDetail]; [_weatherBlock addArrangedSubview:weatherRow];
    _weatherRange.textAlignment=NSTextAlignmentLeft;
    [_weatherBlock addArrangedSubview:_weatherRange];
    _weatherHourly=QTLabel(11,UIFontWeightRegular); _weatherHourly.textColor=[UIColor colorWithWhite:1 alpha:0.76];
    [_weatherBlock addArrangedSubview:_weatherHourly];
    _weatherUpdated=QTLabel(10,UIFontWeightRegular); _weatherUpdated.textColor=[UIColor colorWithWhite:1 alpha:0.56];
    _weatherUpdated.textAlignment=NSTextAlignmentRight;
    _weatherForecasts=QTStack(UILayoutConstraintAxisVertical,6); _weatherForecasts.accessibilityIdentifier=@"qt.weather.forecasts";
    [_weatherBlock addArrangedSubview:_weatherForecasts]; [_weatherBlock addArrangedSubview:_weatherUpdated];
    [_stack addArrangedSubview:_weatherBlock];
    QTGlassSection(_weatherBlock);
    _festivalSeparator=QTSeparator(); [_stack addArrangedSubview:_festivalSeparator];
    _festivalButton=[UIButton buttonWithType:UIButtonTypeSystem]; _festivalButton.accessibilityIdentifier=@"qt.festival.toggle";
    [_festivalButton addTarget:self action:@selector(toggleFestivals) forControlEvents:UIControlEventTouchUpInside];
    [_stack addArrangedSubview:_festivalButton];
    _festivalList=QTStack(UILayoutConstraintAxisVertical,11); _festivalList.accessibilityIdentifier=@"qt.festival.list";
    [_stack addArrangedSubview:_festivalList];
    _festivalPreview=QTStack(UILayoutConstraintAxisVertical,5);
    _festivalPreview.userInteractionEnabled=NO;
    _festivalPreview.translatesAutoresizingMaskIntoConstraints=NO;
    [_festivalButton addSubview:_festivalPreview];
    [NSLayoutConstraint activateConstraints:@[
        [_festivalPreview.leadingAnchor constraintEqualToAnchor:_festivalButton.leadingAnchor],
        [_festivalPreview.trailingAnchor constraintEqualToAnchor:_festivalButton.trailingAnchor],
        [_festivalPreview.topAnchor constraintEqualToAnchor:_festivalButton.topAnchor constant:4],
        [_festivalPreview.bottomAnchor constraintEqualToAnchor:_festivalButton.bottomAnchor constant:-4]
    ]];
    for (UIView *section in [_stack.arrangedSubviews copy]) [_stack removeArrangedSubview:section];
    for (UIView *section in @[dateRow,timeRow,_festivalButton,_festivalList,_weatherSeparator,_weatherBlock,_deviceSeparator,_deviceBlock,_speedBlock]) [_stack addArrangedSubview:section];
    _festivalSeparator.hidden=YES;
    _uploadLabel.textAlignment=_downloadLabel.textAlignment=NSTextAlignmentCenter;
    [self.view addSubview:_card];
}
- (void)showCapsule {
    [self refreshAnchor]; if (!_hasAnchor || (_activity && _settings.avoidActivity)) return;
    _showing=YES; _shownAt=CACurrentMediaTime(); _expanded=NO; _overlay.hidden=NO; _clockTap.enabled=NO;
    if (!_card) [self buildCard];
    _dismissArea.hidden=NO; _card.hidden=NO;
    [self configureTools]; [self refreshFestivals:YES]; [self updateWeather]; [self tick];
    [self layoutCardAnimated:NO];
    [self updateWindowHosting];
    [_weather bubbleDidShow];
    __weak typeof(self) weak=self;
    [_ticker invalidate]; _ticker=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){ [weak tick]; }];
    [[NSRunLoop mainRunLoop] addTimer:_ticker forMode:NSRunLoopCommonModes];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        _card.alpha=0; _card.transform=CGAffineTransformMakeTranslation(0,-5);
        [UIView animateWithDuration:0.22 animations:^{ self.card.alpha=1; self.card.transform=CGAffineTransformIdentity; }];
    }
    os_log(QTLog(),"CapsuleShown %{public}s",APELIN_BUILD_ID);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,_dateLabel);
}
- (void)hideCapsule {
    if (!_showing) return;
    _showing=NO; [_ticker invalidate]; _ticker=nil;
    [self configureTools];
    [_card.layer removeAllAnimations]; _card.alpha=1; _card.transform=CGAffineTransformIdentity;
    _card.hidden=YES; _dismissArea.hidden=YES; _expanded=NO; _overlay.hidden=YES;
    [self updateWindowHosting];
    _clockTap.enabled=_settings.enabled && _hasAnchor && !(_activity && _settings.avoidActivity) && !QTDeviceLocked();
    [_weather bubbleDidHide];
    os_log(QTLog(),"CapsuleHidden %{public}s",APELIN_BUILD_ID);
}
- (void)tick {
    if (!_showing) return;
    if (QTDeviceLocked()) { [self refreshAnchor]; return; }
    NSTimeInterval timeout=_settings.autoCloseSeconds;
    if (timeout>0 && CACurrentMediaTime()-_shownAt>=timeout) { [self hideCapsule]; return; }
    NSDate *now=NSDate.date; _dateLabel.text=[_dateFormatter stringFromDate:now]; _timeLabel.text=[_timeFormatter stringFromDate:now];
    if (_samplingSpeed) {
        NSDictionary *rates=[_meter sample];
        _uploadLabel.text=[@"↑ 上传  " stringByAppendingString:rates[@"upload"] ?: @"—"];
        _downloadLabel.text=[@"↓ 下载  " stringByAppendingString:rates[@"download"] ?: @"—"];
    }
    [_deviceInfo refresh];
    [self refreshFestivals:NO];
}
- (void)configureTools {
    BOOL active=_showing && _settings.enabled;
    BOOL speed=active && _settings.networkSpeedEnabled;
    if (speed && !_samplingSpeed) [_meter reset];
    _samplingSpeed=speed; _speedBlock.hidden=!_settings.networkSpeedEnabled;
    if (!speed) { _uploadLabel.text=nil; _downloadLabel.text=nil; }
    _dismissArea.hidden=!active || _settings.bubbleDismissMode==1;
    _clockTap.enabled=_settings.enabled && _hasAnchor && (!active || _settings.bubbleDismissMode==1) && !(_activity && _settings.avoidActivity) && !QTDeviceLocked();
    if (active && _settings.deviceInfoModules) [_deviceInfo startWithModules:_settings.deviceInfoModules];
    else [_deviceInfo stop];
    [self updateDeviceInfo];
}
- (void)updateDeviceInfo {
    for (UIView *row in [_deviceBlock.arrangedSubviews copy]) {
        [_deviceBlock removeArrangedSubview:row]; [row removeFromSuperview];
    }
    _deviceCopyValue=nil;
    BOOL visible=_showing && _settings.enabled && (_settings.deviceInfoModules & QTDeviceInfoAll);
    _deviceBlock.hidden=_deviceSeparator.hidden=!visible;
    if (!visible) return;
    NSArray<QTDeviceInfoRow *> *rows=_deviceInfo.rows;
    if (!rows.count) {
        UILabel *pending=QTLabel(12,UIFontWeightRegular); pending.text=@"设备信息采样中…";
        [_deviceBlock addArrangedSubview:pending]; return;
    }
    UIStackView *powerPair=nil;
    for (QTDeviceInfoRow *info in rows) {
        BOOL power=[info.identifier isEqualToString:@"charging"] || [info.identifier isEqualToString:@"battery"];
        if (info.fields.count && ![info.identifier isEqualToString:@"cpu"]) {
            UIStackView *section=QTStack(UILayoutConstraintAxisVertical,5);
            section.accessibilityIdentifier=[@"qt.device." stringByAppendingString:info.identifier];
            UILabel *heading=QTLabel(12,UIFontWeightSemibold); heading.text=info.title;
            heading.textColor=[UIColor colorWithRed:0.58 green:0.81 blue:0.87 alpha:1];
            [section addArrangedSubview:heading];
            for (NSDictionary<NSString *,NSString *> *field in info.fields) {
                UIStackView *line=QTStack(UILayoutConstraintAxisHorizontal,10);
                line.alignment=UIStackViewAlignmentTop;
                UILabel *name=QTLabel(11,UIFontWeightRegular); name.text=field[@"label"]; name.textColor=[UIColor colorWithWhite:1 alpha:0.56];
                BOOL bluetooth=[info.identifier isEqualToString:@"bluetooth"];
                if (!bluetooth) [name.widthAnchor constraintEqualToConstant:power ? 82 : 45].active=YES;
                else {
                    name.numberOfLines=1;
                    name.lineBreakMode=NSLineBreakByTruncatingTail;
                    [name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
                }
                UILabel *value=QTLabel(power ? 10 : 11,UIFontWeightMedium); value.text=field[@"value"]; value.textAlignment=NSTextAlignmentRight;
                if (power) {
                    NSDictionary *notes=@{@"（电池侧）":@" · 电池侧",@"（适配器额定）":@" · 额定",@"（电池）":@" · 电池",@"（容量比估算）":@" · 估算",@"（满充/设计）":@" · 满充/设计"};
                    for (NSString *suffix in notes) if ([value.text containsString:suffix]) {
                        name.text=[name.text stringByAppendingString:notes[suffix]];
                        value.text=[value.text stringByReplacingOccurrencesOfString:suffix withString:@""];
                    }
                    value.numberOfLines=1; value.adjustsFontSizeToFitWidth=YES; value.minimumScaleFactor=0.8;
                }
                if (bluetooth) {
                    value.numberOfLines=1;
                    value.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
                    value.textColor=[UIColor colorWithRed:0.64 green:0.86 blue:0.79 alpha:1];
                    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
                    [value setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
                } else [value setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
                [line addArrangedSubview:name]; [line addArrangedSubview:value]; [section addArrangedSubview:line];
            }
            if (power) {
                if (!powerPair) {
                    powerPair=QTStack(UILayoutConstraintAxisVertical,6);
                    powerPair.accessibilityIdentifier=@"qt.device.power";
                    QTGlassSection(powerPair);
                    [_deviceBlock addArrangedSubview:powerPair];
                }
                if (powerPair.arrangedSubviews.count) [powerPair addArrangedSubview:QTSeparator()];
                [powerPair addArrangedSubview:section];
            } else { QTGlassSection(section); [_deviceBlock addArrangedSubview:section]; }
            continue;
        }
        UIStackView *row=QTStack(UILayoutConstraintAxisVertical,3);
        row.accessibilityIdentifier=[@"qt.device." stringByAppendingString:info.identifier];
        UIStackView *line=QTStack(UILayoutConstraintAxisHorizontal,7); line.alignment=UIStackViewAlignmentTop;
        UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:info.symbolName]];
        icon.tintColor=[UIColor colorWithWhite:1 alpha:0.76]; icon.contentMode=UIViewContentModeScaleAspectFit;
        [icon.widthAnchor constraintEqualToConstant:15].active=YES;
        [icon.heightAnchor constraintEqualToConstant:17].active=YES;
        NSDictionary *names=@{@"charging":@"充电",@"battery":@"电池",@"cpu":@"CPU",@"memory":@"内存",@"storage":@"存储",@"thermal":@"温控",@"networkIP":@"本地 IP",@"uptime":@"运行"};
        UILabel *title=QTLabel(12,UIFontWeightSemibold); title.text=names[info.identifier] ?: info.title; title.textColor=[UIColor colorWithWhite:1 alpha:0.76];
        [title.widthAnchor constraintEqualToConstant:48].active=YES;
        UILabel *detail=QTLabel(12,UIFontWeightMedium); detail.text=info.detail;
        detail.textAlignment=NSTextAlignmentRight;
        BOOL compact=[@[@"cpu",@"memory",@"storage",@"thermal",@"uptime"] containsObject:info.identifier];
        if (compact) {
            detail.text=[info.detail stringByReplacingOccurrencesOfString:@" / 总计 " withString:@" / "];
            detail.numberOfLines=1;
            detail.adjustsFontSizeToFitWidth=YES;
            detail.minimumScaleFactor=0.75;
            detail.lineBreakMode=NSLineBreakByTruncatingTail;
        } else detail.lineBreakMode=NSLineBreakByCharWrapping;
        [detail setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [line addArrangedSubview:icon]; [line addArrangedSubview:title]; [line addArrangedSubview:detail];
        [row addArrangedSubview:line];
        if ([info.identifier isEqualToString:@"networkIP"] && info.copyValue.length) {
            _deviceCopyValue=info.copyValue;
            UIButton *copy=[UIButton buttonWithType:UIButtonTypeSystem];
            [copy setTitle:@"复制本地 IP" forState:UIControlStateNormal];
            copy.accessibilityIdentifier=@"qt.device.copyIP";
            [copy addTarget:self action:@selector(copyLocalIP:) forControlEvents:UIControlEventTouchUpInside];
            [row addArrangedSubview:copy];
        }
        [_deviceBlock addArrangedSubview:row];
    }
    // Group plain device rows under the same inset surface as the other modules.
    UIStackView *system=QTStack(UILayoutConstraintAxisVertical,7);
    system.accessibilityIdentifier=@"qt.device.system";
    NSArray<UIView *> *sections=[_deviceBlock.arrangedSubviews copy];
    NSUInteger insertion=NSNotFound;
    for (UIView *section in sections) {
        if ([section.accessibilityIdentifier isEqualToString:@"qt.device.power"] ||
            [section.accessibilityIdentifier isEqualToString:@"qt.device.bluetooth"]) continue;
        if (insertion==NSNotFound) insertion=[_deviceBlock.arrangedSubviews indexOfObject:section];
        [_deviceBlock removeArrangedSubview:section]; [section removeFromSuperview];
        [system addArrangedSubview:section];
    }
    if (system.arrangedSubviews.count) {
        QTGlassSection(system);
        [_deviceBlock insertArrangedSubview:system atIndex:MIN(insertion,_deviceBlock.arrangedSubviews.count)];
    }
    sections=[_deviceBlock.arrangedSubviews copy];
    for (NSUInteger i=1;i<sections.count;i++) {
        UIView *separator=QTSeparator(); separator.accessibilityIdentifier=@"qt.device.separator";
        [_deviceBlock insertArrangedSubview:separator atIndex:[_deviceBlock.arrangedSubviews indexOfObject:sections[i]]];
    }
}
- (void)copyLocalIP:(UIButton *)sender {
    if (!_showing || !(_settings.deviceInfoModules & QTDeviceInfoNetworkIP) || !_deviceCopyValue.length) return;
    UIPasteboard.generalPasteboard.string=_deviceCopyValue;
    [sender setTitle:@"已复制本地 IP" forState:UIControlStateNormal];
}
- (void)updateWeather {
    _weatherSeparator.hidden=_weatherBlock.hidden=!_settings.weatherEnabled;
    if (!_settings.weatherEnabled) {
        for (UIView *view in [_weatherForecasts.arrangedSubviews copy]) { [_weatherForecasts removeArrangedSubview:view]; [view removeFromSuperview]; }
        _weatherForecasts.hidden=YES;
        return;
    }
    _weatherCity.text=[NSString stringWithFormat:@"⌖ %@",_weather.cityTitle.length ? _weather.cityTitle : _settings.weatherCity];
    _weatherMain.text=_weather.hasData ? _weather.temperatureText : @"—";
    _weatherSummary.text=_weather.summary;
    _weatherHourly.text=_weather.hourlySummaryText; _weatherHourly.hidden=!_weather.hasData || !_weatherHourly.text.length;
    _weatherIcon.image=[UIImage systemImageNamed:_weather.symbolName.length ? _weather.symbolName : @"cloud"];
    _weatherRange.text=[@[_weather.rangeText ?: @"",_weather.airQualityText ?: @""] componentsJoinedByString:@"\n"];
    _weatherRange.hidden=!_weather.hasData;
    _weatherUpdated.text=[NSString stringWithFormat:@"%@ · Open-Meteo",_weather.updatedText.length ? _weather.updatedText : @"天气服务"];
    for (UIView *view in [_weatherForecasts.arrangedSubviews copy]) { [_weatherForecasts removeArrangedSubview:view]; [view removeFromSuperview]; }
    NSInteger days=MAX(0,MIN(3,_settings.weatherForecastDays));
    _weatherForecasts.hidden=!_weather.hasData || days==0;
    if (_weatherForecasts.hidden) return;
    NSCalendar *calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    NSDate *now=NSDate.date;
    NSString *today=[_dayFormatter stringFromDate:now];
    NSString *cutoff=[_dayFormatter stringFromDate:[calendar dateByAddingUnit:NSCalendarUnitDay value:days toDate:now options:0]];
    double scaleLow=INFINITY, scaleHigh=-INFINITY;
    for (QTWeatherDayForecast *item in _weather.dailyForecasts) {
        if ([item.dateText compare:today]!=NSOrderedDescending || [item.dateText compare:cutoff]==NSOrderedDescending) continue;
        if (isfinite(item.minimumTemperature) && isfinite(item.maximumTemperature)) {
            scaleLow=MIN(scaleLow,item.minimumTemperature); scaleHigh=MAX(scaleHigh,item.maximumTemperature);
        }
    }
    if (scaleHigh==scaleLow) { scaleLow-=1; scaleHigh+=1; }
    NSDateFormatter *weekday=[NSDateFormatter new]; weekday.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    weekday.timeZone=calendar.timeZone; weekday.dateFormat=@"EEE";
    NSUInteger count=0;
    for (QTWeatherDayForecast *forecast in _weather.dailyForecasts) {
        if ([forecast.dateText compare:today]!=NSOrderedDescending || [forecast.dateText compare:cutoff]==NSOrderedDescending) continue;
        if (count>=3) break;
        UIStackView *row=QTStack(UILayoutConstraintAxisHorizontal,7); row.alignment=UIStackViewAlignmentCenter;
        row.accessibilityIdentifier=[@"qt.weather.forecast." stringByAppendingString:forecast.dateText];
        NSDate *forecastDate=[_dayFormatter dateFromString:forecast.dateText];
        if (!forecastDate) continue;
        NSInteger distance=[[calendar components:NSCalendarUnitDay fromDate:[calendar startOfDayForDate:now] toDate:forecastDate options:0] day];
        NSString *dayTitle=distance==1 ? @"明天" : [weekday stringFromDate:forecastDate];
        UILabel *day=QTLabel(11,UIFontWeightMedium); day.text=dayTitle;
        [day.widthAnchor constraintEqualToConstant:42].active=YES;
        UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:forecast.symbolName]];
        icon.contentMode=UIViewContentModeScaleAspectFit; icon.tintColor=[UIColor colorWithWhite:1 alpha:0.76];
        [icon.widthAnchor constraintEqualToConstant:18].active=YES; [icon.heightAnchor constraintEqualToConstant:18].active=YES;
        UILabel *low=QTLabel(11,UIFontWeightMedium), *high=QTLabel(11,UIFontWeightMedium);
        low.text=isfinite(forecast.minimumTemperature) ? [NSString stringWithFormat:@"%.0f°",forecast.minimumTemperature] : @"—";
        high.text=isfinite(forecast.maximumTemperature) ? [NSString stringWithFormat:@"%.0f°",forecast.maximumTemperature] : @"—";
        low.textAlignment=high.textAlignment=NSTextAlignmentRight;
        low.font=high.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
        [low.widthAnchor constraintEqualToConstant:30].active=YES; [high.widthAnchor constraintEqualToConstant:30].active=YES;
        QTTemperatureTrack *track=[QTTemperatureTrack new]; track.backgroundColor=UIColor.clearColor;
        track.low=forecast.minimumTemperature; track.high=forecast.maximumTemperature; track.scaleLow=scaleLow; track.scaleHigh=scaleHigh;
        [track.widthAnchor constraintGreaterThanOrEqualToConstant:50].active=YES;
        [track.heightAnchor constraintEqualToConstant:8].active=YES;
        [row addArrangedSubview:day]; [row addArrangedSubview:icon]; [row addArrangedSubview:low];
        [row addArrangedSubview:track]; [row addArrangedSubview:high];
        row.isAccessibilityElement=YES; row.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，%@，%@",dayTitle,forecast.dateText,forecast.summary,forecast.rangeText];
        [_weatherForecasts addArrangedSubview:row]; count++;
    }
    if (!count) {
        UILabel *empty=QTLabel(11,UIFontWeightRegular); empty.text=@"未来预报暂不可用"; empty.textColor=[UIColor colorWithWhite:1 alpha:0.76];
        [_weatherForecasts addArrangedSubview:empty];
    }
}
- (void)refreshFestivals:(BOOL)force {
    NSDate *now=NSDate.date;
    NSString *day=[_dayFormatter stringFromDate:now];
    BOOL dayChanged=![_festivalDay isEqualToString:day];
    if (!force && !dayChanged) return;
    if (dayChanged || !_festivals) {
        _festivalDay=day;
        _festivals=[QTFestivalCalendar upcomingFromDate:now];
    }
    // Settings may prewarm festival data before the card and labels are constructed.
    _dateLabel.text=[_dateFormatter stringFromDate:now];
    _lunarLabel.text=[QTFestivalCalendar lunarDateTextForDate:now];
    _festivalSeparator.hidden=YES; _festivalButton.hidden=!_settings.festivalEnabled;
    _festivalList.hidden=!_settings.festivalEnabled || !_expanded;
    for (UIView *view in [_festivalPreview.arrangedSubviews copy]) { [_festivalPreview removeArrangedSubview:view]; [view removeFromSuperview]; }
    NSMutableArray *spoken=[NSMutableArray array];
    for (NSUInteger index=0; index<MIN((NSUInteger)4,_festivals.count); index+=2) {
        UIStackView *pair=QTStack(UILayoutConstraintAxisHorizontal,8); pair.distribution=UIStackViewDistributionFillEqually;
        for (NSUInteger column=index; column<MIN(index+2,_festivals.count); column++) {
            QTFestivalEntry *entry=_festivals[column];
            NSString *text=[NSString stringWithFormat:@"%@ %@",entry.name,entry.daysAway==0 ? @"今天" : [NSString stringWithFormat:@"%ld天后",(long)entry.daysAway]];
            UILabel *label=QTLabel(12,UIFontWeightMedium); label.text=text; label.textAlignment=NSTextAlignmentCenter;
            [pair addArrangedSubview:label]; [spoken addObject:text];
        }
        [_festivalPreview addArrangedSubview:pair];
    }
    UILabel *hint=QTLabel(10,UIFontWeightRegular); hint.text=_expanded ? @"收起节日列表 ↑" : @"更多节日与节气 ›";
    hint.textAlignment=NSTextAlignmentCenter; hint.textColor=[UIColor colorWithWhite:1 alpha:0.56];
    [_festivalPreview addArrangedSubview:hint];
    _festivalButton.accessibilityLabel=[spoken componentsJoinedByString:@"，"];
    _festivalButton.accessibilityHint=_expanded ? @"收起节日与节气列表" : [NSString stringWithFormat:@"展开 %lu 项节日、纪念日与节气的倒计时",(unsigned long)_festivals.count];
    for (UIView *view in [_festivalList.arrangedSubviews copy]) { [_festivalList removeArrangedSubview:view]; [view removeFromSuperview]; }
    if (_expanded && _settings.festivalEnabled) {
        for (QTFestivalEntry *entry in _festivals) {
            UIStackView *row=QTStack(UILayoutConstraintAxisHorizontal,8); row.alignment=UIStackViewAlignmentCenter;
            UIStackView *names=QTStack(UILayoutConstraintAxisVertical,2);
            UILabel *name=QTLabel(13,UIFontWeightMedium); name.text=entry.name; [names addArrangedSubview:name];
            UILabel *category=QTLabel(10,UIFontWeightRegular); category.text=entry.categoryText; category.textColor=[UIColor colorWithWhite:1 alpha:0.56];
            [names addArrangedSubview:category];
            UILabel *detail=QTLabel(11,UIFontWeightRegular); detail.textAlignment=NSTextAlignmentRight;
            detail.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular]; detail.textColor=[UIColor colorWithWhite:1 alpha:0.76];
            NSString *count=entry.daysAway==0 ? @"就是今天" : [NSString stringWithFormat:@"还有 %ld 天",(long)entry.daysAway];
            detail.text=[NSString stringWithFormat:@"%@\n%@",count,entry.dateText];
            [detail setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addArrangedSubview:names]; [row addArrangedSubview:detail];
            row.isAccessibilityElement=YES; row.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，%@，%@",entry.name,entry.categoryText,count,entry.dateText];
            [_festivalList addArrangedSubview:row];
        }
        UILabel *note=QTLabel(10,UIFontWeightRegular); note.textColor=[UIColor colorWithWhite:1 alpha:0.56];
        note.text=@"按上海日历日计算，包含常见节日、纪念日和二十四节气；不代表调休放假安排。"; [_festivalList addArrangedSubview:note];
    }
    [self updateWeather];
    if (_showing && !force) [self layoutCardAnimated:NO];
}
- (void)toggleFestivals {
    if (!_settings.festivalEnabled) return;
    _expanded=!_expanded; [self refreshFestivals:YES]; [self layoutCardAnimated:YES];
    os_log(QTLog(),"FestivalList expanded=%d count=%lu",_expanded,(unsigned long)_festivals.count);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,_expanded ? _festivalList : _festivalButton);
}
- (void)layoutCardAnimated:(BOOL)animated {
    if (!_card || !_showing) return;
    CGFloat available=CGRectGetWidth(self.view.bounds), width=MIN(270,available-24);
    CGFloat x=MAX(12,MIN(CGRectGetMidX(_clockRect)-width*0.17,available-width-12));
    CGFloat y=MAX(CGRectGetMaxY(_clockRect)+3,self.view.safeAreaInsets.top+3);
    CGFloat inner=width-30;
    CGFloat maxHeight=MAX(120,CGRectGetHeight(self.view.bounds)-y-MAX(18,self.view.safeAreaInsets.bottom));
    CGFloat scale=1;
    CGSize fit=CGSizeZero;
    for (NSInteger pass=0;pass<30;pass++) {
        fit=[_stack systemLayoutSizeFittingSize:CGSizeMake(inner/scale,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (_expanded || ceil(fit.height)*scale<=maxHeight-38) break;
        scale*=MIN(0.96,(maxHeight-38)/(ceil(fit.height)*scale));
    }
    CGFloat contentHeight=ceil(fit.height)*scale+28;
    CGFloat height=MIN(contentHeight+10,maxHeight);
    CGRect frame=CGRectMake(x,y,width,height);
    void (^layout)(void)=^{
        self.card.frame=frame; self.material.frame=self.card.bounds;
        self.glass.frame=self.material.contentView.bounds;
        self.scroll.frame=CGRectMake(0,10,width,height-10);
        self.stack.transform=CGAffineTransformIdentity;
        self.stack.bounds=CGRectMake(0,0,inner/scale,ceil(fit.height));
        self.stack.center=CGPointMake(width/2,14+ceil(fit.height)*scale/2);
        self.stack.transform=CGAffineTransformMakeScale(scale,scale);
        self.scroll.contentSize=CGSizeMake(width,contentHeight);
        self.scroll.scrollEnabled=self.expanded && contentHeight>height-10;
        CGFloat tip=MAX(23,MIN(width-23,CGRectGetMidX(self.clockRect)-x));
        UIBezierPath *shape=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,10,width,height-10) cornerRadius:22];
        [shape moveToPoint:CGPointMake(tip-8,11)]; [shape addLineToPoint:CGPointMake(tip,0)];
        [shape addLineToPoint:CGPointMake(tip+8,11)]; [shape closePath];
        CAShapeLayer *mask=[CAShapeLayer layer]; mask.path=shape.CGPath; self.material.layer.mask=mask;
        self.card.layer.shadowPath=shape.CGPath;
        [self.stack layoutIfNeeded];
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) [UIView animateWithDuration:0.23 animations:layout]; else layout();
    if (!_expanded) [_scroll setContentOffset:CGPointZero animated:NO];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; _dismissArea.frame=self.view.bounds;
    if (_showing) [self layoutCardAnimated:NO];
}
@end

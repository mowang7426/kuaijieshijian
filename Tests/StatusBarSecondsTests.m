#import <UIKit/UIKit.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import "QTStatusBarClock.h"
@interface UIView (QTClockTestUpdate)
- (void)updateTimeText:(NSString *)text;
@end

@interface QTTestClockWindow : UIView
@property(nonatomic) CGFloat windowLevel;
@property(nonatomic) BOOL testVisible;
@end
@implementation QTTestClockWindow
- (BOOL)isHidden { return !self.testVisible; }
@end

@interface QTTestStatusBarForegroundView : UIView
@end
@implementation QTTestStatusBarForegroundView
@end

@interface QTCountingClockLabel : UILabel
@property(nonatomic) NSUInteger attributedWrites;
@end
@implementation QTCountingClockLabel
- (void)setAttributedText:(NSAttributedString *)text {
    self.attributedWrites++;
    [super setAttributedText:text];
}
@end

static BOOL QTUsesFixedSizes(UILabel *clock, CGFloat size) {
    UIFont *mainFont=[clock.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    UIFont *secondsFont=[clock.attributedText attribute:NSFontAttributeName atIndex:clock.text.length-1 effectiveRange:NULL];
    return fabs(mainFont.pointSize-size)<0.001 && fabs(secondsFont.pointSize-MAX(8,size*0.6))<0.001 && !clock.adjustsFontSizeToFitWidth;
}

int main(void) {
    @autoreleasepool {
        UILabel *clock=[[UILabel alloc] initWithFrame:CGRectMake(0,0,72,20)];
        clock.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        clock.adjustsFontSizeToFitWidth=YES;
        clock.minimumScaleFactor=0.25;
        clock.text=@"23:59";
        NSAttributedString *original=[[NSAttributedString alloc] initWithString:clock.text attributes:@{NSFontAttributeName:clock.font,NSForegroundColorAttributeName:UIColor.whiteColor}];
        clock.attributedText=original;
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
        NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"^(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$" options:0 error:NULL];
        if (![pattern firstMatchInString:clock.text options:0 range:NSMakeRange(0,clock.text.length)]) return 1;
        if (QTFindStatusBarClock(clock)!=clock) return 2;
        if (!QTUsesFixedSizes(clock,20)) return 3;
        UIColor *gradientColor=[clock.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
        if (![gradientColor isKindOfClass:UIColor.class]) return 8;
        for (NSNumber *width in @[@24,@44,@72,@120]) {
            clock.bounds=CGRectMake(0,0,width.doubleValue,20);
            for (CGFloat size=16; size<=24; size+=1) {
                // Simulate UIKit restoring its own fit flag during a layout pass.
                clock.adjustsFontSizeToFitWidth=YES;
                QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",size,@"system");
                if (!QTUsesFixedSizes(clock,size)) {
                    fprintf(stderr,"fixed clock size changed: requested=%.1f width=%.1f\n",size,width.doubleValue);
                    return 7;
                }
                if (fabs(clock.minimumScaleFactor-0.25)>0.001 || fabs(clock.bounds.size.width-width.doubleValue)>0.001) return 9;
            }
        }
        clock.bounds=CGRectMake(0,0,24,20);
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",24,@"system");
        if (clock.attributedText.size.width<=clock.bounds.size.width) return 10;
        NSString *first=clock.text;
        NSDate *until=[NSDate dateWithTimeIntervalSinceNow:1.1];
        [NSThread sleepUntilDate:until];
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
        if ([first isEqualToString:clock.text]) return 4;
        if (!QTUsesFixedSizes(clock,20)) return 11;
        QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,@"system");
        if (![clock.attributedText isEqualToAttributedString:original] || !clock.adjustsFontSizeToFitWidth) return 5;
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
        clock.attributedText=[[NSAttributedString alloc] initWithString:@"00:00" attributes:[original attributesAtIndex:0 effectiveRange:NULL]];
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
        QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,@"system");
        if (![clock.text isEqualToString:@"00:00"] || !clock.adjustsFontSizeToFitWidth) return 6;
        clock.adjustsFontSizeToFitWidth=NO;
        QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
        UILabel *replacement=[[UILabel alloc] initWithFrame:CGRectMake(0,0,44,20)];
        replacement.text=@"12:34";
        replacement.adjustsFontSizeToFitWidth=YES;
        QTUpdateStatusBarSeconds(replacement,YES,@"#4F8CFF",@"#C45CFF",24,@"system");
        if (clock.adjustsFontSizeToFitWidth || ![clock.text isEqualToString:@"00:00"] || !QTUsesFixedSizes(replacement,24)) return 12;
        QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,@"system");
        if (![replacement.text isEqualToString:@"12:34"] || !replacement.adjustsFontSizeToFitWidth) return 13;
        for (NSString *style in @[@"flap",@"reel",@"system"]) {
            QTUpdateStatusBarSeconds(replacement,YES,@"#4F8CFF",@"#C45CFF",20,@"system");
            QTUpdateStatusBarSeconds(replacement,YES,@"#4F8CFF",@"#C45CFF",20,style);
            CAAnimation *animation=[replacement.layer animationForKey:@"qt.clock.transition"];
            if (animation) return 14;
            UIView *cards=nil;
            for (UIView *child in replacement.subviews) if ([NSStringFromClass(child.class) isEqualToString:@"QTClockCardsView"]) cards=child;
            if ([style isEqualToString:@"system"] ? cards!=nil : cards==nil) return 15;
            if (cards) {
                if (cards.userInteractionEnabled || ![replacement.text isEqualToString:@"12:34"] || ![pattern firstMatchInString:[cards valueForKey:@"timeText"] options:0 range:NSMakeRange(0,8)]) return 16;
                for (CGFloat size=16;size<=24;size++) {
                    QTUpdateStatusBarSeconds(replacement,YES,@"#4F8CFF",@"#C45CFF",size,style);
                    [(id)cards updateTimeText:@"23:59:59"];
                    NSArray<UILabel *> *digits=[cards valueForKey:@"digitLabels"];
                    NSArray<UILabel *> *backings=[cards valueForKey:@"componentCards"];
                    CGFloat edge=0;
                    for (NSUInteger j=0;j<3;j++) {
                        UILabel *digit=digits[j], *backing=backings[j];
                        CGFloat needed=[digit.text sizeWithAttributes:@{NSFontAttributeName:digit.font}].width;
                        if (needed>digit.bounds.size.width || CGRectGetMinX(backing.frame)<edge || CGRectGetMaxX(backing.frame)>cards.bounds.size.width) return 23;
                        if (fabs(CGColorGetAlpha(backing.backgroundColor.CGColor)-0.72)>0.001) return 24;
                        if (fabs(CGRectGetMaxY(backing.frame)-cards.bounds.size.height)>0.001) return 25;
                        edge=CGRectGetMaxX(backing.frame);
                    }
                }
                QTUpdateStatusBarSeconds(replacement,YES,@"#4F8CFF",@"#C45CFF",20,style);
                NSArray *sequence=@[@"12:34:58",@"12:34:59",@"12:35:00",@"13:00:00",@"00:00:00",@"00:00:00"];
                NSArray *expected=@[@[],@[@2],@[@1,@2],@[@0,@1],@[@0],@[]];
                for (NSUInteger i=0;i<sequence.count;i++) {
                    if (i==0) [cards setValue:nil forKey:@"timeText"];
                    [(id)cards updateTimeText:sequence[i]];
                    if (![[cards valueForKey:@"lastChangedComponents"] isEqual:expected[i]]) return 19;
                    NSArray<UILabel *> *components=[cards valueForKey:@"digitLabels"];
                    if (components.count!=3) return 20;
                    NSArray *parts=[sequence[i] componentsSeparatedByString:@":"];
                    for (NSUInteger j=0;j<3;j++) {
                        UILabel *digit=components[j];
                        if (![digit.text isEqualToString:parts[j]]) return 21;
                        CGFloat required=[digit.text sizeWithAttributes:@{NSFontAttributeName:digit.font}].width;
                        if (required>digit.bounds.size.width) {
                            fprintf(stderr,"clipped component %lu: needs %.2f has %.2f\n",(unsigned long)j,required,digit.bounds.size.width);
                            return 22;
                        }
                    }
                }
            }
            if ([style isEqualToString:@"system"] && !QTUsesFixedSizes(replacement,20)) return 17;
            QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,style);
            if ([replacement.layer animationForKey:@"qt.clock.transition"] || ![replacement.text isEqualToString:@"12:34"] || !replacement.adjustsFontSizeToFitWidth) return 18;
        }
        for (NSString *style in @[@"flap",@"reel"]) {
            QTCountingClockLabel *host=[[QTCountingClockLabel alloc] initWithFrame:CGRectMake(37.6667,13,73,24)];
            host.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
            host.text=@"12:34";
            NSAttributedString *native=[host.attributedText copy];
            QTUpdateStatusBarSeconds(host,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if (![host.text isEqualToString:native.string] || host.attributedText.size.width!=native.size.width) return 26;
            NSUInteger writes=host.attributedWrites;
            NSUInteger changes=[QTStatusBarClockDiagnostic(host)[@"renderChanges"] unsignedIntegerValue];
            [NSThread sleepForTimeInterval:1.1];
            QTUpdateStatusBarSeconds(host,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if (host.attributedWrites!=writes || [QTStatusBarClockDiagnostic(host)[@"renderChanges"] unsignedIntegerValue]<=changes) return 27;
            // A system minute update must replace the saved native value, not be lost.
            host.attributedText=[[NSAttributedString alloc] initWithString:@"12:35" attributes:[native attributesAtIndex:0 effectiveRange:NULL]];
            QTUpdateStatusBarSeconds(host,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if (![host.text isEqualToString:@"12:35"]) return 28;
            QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,style);
            if (![host.text isEqualToString:@"12:35"] || CGColorGetAlpha([[host.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] CGColor])<0.99) return 29;
        }
        // Scene-less windows model the legacy home-screen status-bar route.
        QTTestClockWindow *home=[[QTTestClockWindow alloc] initWithFrame:CGRectMake(0,0,428,926)];
        QTTestClockWindow *app=[[QTTestClockWindow alloc] initWithFrame:home.frame];
        home.testVisible=YES; app.testVisible=YES;
        home.windowLevel=UIWindowLevelStatusBar; app.windowLevel=UIWindowLevelNormal;
        QTTestStatusBarForegroundView *homeBar=[[QTTestStatusBarForegroundView alloc] initWithFrame:CGRectMake(0,0,428,47)];
        QTTestStatusBarForegroundView *appBar=[[QTTestStatusBarForegroundView alloc] initWithFrame:homeBar.frame];
        UILabel *homeTime=[[UILabel alloc] initWithFrame:CGRectMake(32,10,73,24)]; homeTime.text=@"20:15";
        UILabel *appTime=[[UILabel alloc] initWithFrame:homeTime.frame]; appTime.text=@"20:15";
        [home addSubview:homeBar]; [homeBar addSubview:homeTime];
        [app addSubview:appBar]; [appBar addSubview:appTime];
        if (QTFindStatusBarForegroundInWindows((id)@[app,home],nil)!=homeBar) return 30;
        home.testVisible=NO;
        if (QTFindStatusBarForegroundInWindows((id)@[home,app],nil)!=appBar) return 31;
        home.testVisible=YES; app.testVisible=NO;
        if (QTFindStatusBarForegroundInWindows((id)@[app,home],nil)!=homeBar) return 32;
        if (QTFindStatusBarForegroundInWindows((id)@[home],(id)home)!=nil) return 33;
        homeTime.frame=CGRectMake(32,300,73,24);
        if (QTFindStatusBarForegroundInWindows((id)@[home],nil)!=nil) return 34;
        // A foreground subtree can remain alive while its enclosing status bar fades out.
        homeTime.frame=CGRectMake(32,10,73,24);
        app.testVisible=YES;
        UIView *wrapper=[[UIView alloc] initWithFrame:home.bounds];
        [homeBar removeFromSuperview]; [home addSubview:wrapper]; [wrapper addSubview:homeBar];
        for (NSString *style in @[@"flap",@"reel",@"system"]) {
            wrapper.alpha=1;
            QTUpdateStatusBarSeconds(homeTime,YES,@"#4F8CFF",@"#C45CFF",20,style);
            wrapper.alpha=0;
            if (QTStatusBarHostVisible(homeTime) || QTFindStatusBarClock(homeBar) || QTFindStatusBarForeground(homeBar)) return 35;
            if (QTFindStatusBarForegroundInWindows((id)@[home,app],nil)!=appBar) return 36;
            QTUpdateStatusBarSeconds(homeTime,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if ([QTStatusBarClockDiagnostic(homeTime)[@"applied"] boolValue] || ![homeTime.text isEqualToString:@"20:15"]) return 37;
            UIColor *restored=[homeTime.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
            if (CGColorGetAlpha(restored.CGColor)<0.99) return 38;
            wrapper.alpha=1;
            QTUpdateStatusBarSeconds(homeTime,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if (![QTStatusBarClockDiagnostic(homeTime)[@"applied"] boolValue]) return 39;
            QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,style);
        }
        wrapper.hidden=YES;
        if (QTFindStatusBarClock(homeBar) || QTStatusBarHostVisible(homeTime)) return 40;
        wrapper.hidden=NO; wrapper.alpha=0.1; homeBar.alpha=0.1;
        if (QTStatusBarHostVisible(homeTime)) return 41;
        wrapper.alpha=1; homeBar.alpha=1;
        if (QTFindStatusBarForegroundInWindows((id)@[home,app],nil)!=homeBar) return 42;
        printf("StatusBarSecondsTests: passed, including hidden ancestors, restoration, scene-less home/App selection and native metrics\n");
        return 0;
    }
}

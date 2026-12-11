#import <UIKit/UIKit.h>
#import "QTStatusBarClock.h"
#include <stdio.h>

@interface QTFixtureStatusBarStringView : UIView
@property(nonatomic,copy) NSString *text;
@end
@implementation QTFixtureStatusBarStringView
@end
@interface QTFixtureAttributedStatusBarStringView : UIView
@property(nonatomic,copy) NSAttributedString *attributedText;
@end
@implementation QTFixtureAttributedStatusBarStringView
@end
@interface QTFixtureSTUIStatusBarForegroundView : UIView
@end
@implementation QTFixtureSTUIStatusBarForegroundView
@end
static int checks;
static void Check(BOOL pass,const char *message) {
    checks++; if (!pass) { fprintf(stderr,"FAIL: %s\n",message); exit(1); }
}
int main(void) {
    @autoreleasepool {
        // Offscreen views only. No UIWindow, UIApplication, visible UI or input.
        UIView *root=[UIView new];
        QTFixtureSTUIStatusBarForegroundView *foreground=[QTFixtureSTUIStatusBarForegroundView new];
        [root addSubview:foreground];
        QTFixtureStatusBarStringView *clock=[QTFixtureStatusBarStringView new];
        clock.text=@"22:29"; [foreground addSubview:clock];
        Check(![clock isKindOfClass:UILabel.class],"fixture reproduces STUI non-UILabel clock");
        Check(QTFindStatusBarClock(foreground)==clock,"STUI time view detected");
        Check(QTFindStatusBarForeground(root)==foreground,"STUI foreground discovered without layout hook");
        clock.hidden=YES;
        Check(!QTFindStatusBarClock(foreground),"hidden clock ignored");
        clock.hidden=NO; foreground.alpha=0;
        Check(!QTFindStatusBarClock(foreground),"transparent foreground ignored");
        foreground.alpha=1;
        NSArray *valid=@[@"0:00",@"9:05",@"23:59",@" 22:29 ",@"22：29",@"22:29:01"];
        for (NSString *text in valid) { clock.text=text; Check(QTFindStatusBarClock(foreground)==clock,"valid clock format detected"); }
        NSArray *invalid=@[@"24:00",@"29:00",@"22:60",@"Wi-Fi",@"5G",@"",@"22:29:60"];
        for (NSString *text in invalid) { clock.text=text; Check(!QTFindStatusBarClock(foreground),"non-clock and invalid time ignored"); }
        [clock removeFromSuperview];
        UILabel *legacy=[UILabel new]; legacy.text=@"22:31"; [foreground addSubview:legacy];
        Check(QTFindStatusBarClock(foreground)==legacy,"legacy UILabel clock still detected");
        [legacy removeFromSuperview];
        QTFixtureAttributedStatusBarStringView *attributed=[QTFixtureAttributedStatusBarStringView new];
        attributed.attributedText=[[NSAttributedString alloc] initWithString:@"22:32"];
        [foreground addSubview:attributed];
        Check(QTFindStatusBarClock(foreground)==attributed,"attributed STUI clock detected");
        foreground.hidden=YES;
        Check(!QTFindStatusBarForeground(root),"hidden status bar cannot create a hotspot");
        printf("StatusBarClockTests: %d checks passed (offscreen only)\n",checks);
    }
    return 0;
}

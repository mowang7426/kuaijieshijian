#import <UIKit/UIKit.h>
#import "QTStatusBarClock.h"
extern BOOL QTTestHasActivity(UIView *, UIView *, CGRect);
int main(void) {
    @autoreleasepool {
        UIView *root=[[UIView alloc] initWithFrame:CGRectMake(0,0,160,40)];
        UILabel *clock=[[UILabel alloc] initWithFrame:CGRectMake(10,5,90,28)];
        clock.text=@"12:34"; clock.textColor=UIColor.whiteColor;
        [root addSubview:clock];
        for (NSString *style in @[@"flap",@"reel",@"system"]) {
            QTUpdateStatusBarSeconds(clock,YES,@"#4F8CFF",@"#C45CFF",20,style);
            if (QTTestHasActivity(root,root,clock.frame)) {
                fprintf(stderr,"FAIL: own clock mistaken for activity (%s)\n",style.UTF8String);
                return 1;
            }
        }
        UILabel *activity=[[UILabel alloc] initWithFrame:clock.frame];
        activity.text=@"00:12"; activity.textColor=UIColor.greenColor;
        [root addSubview:activity];
        if (!QTTestHasActivity(root,root,clock.frame)) return 2;
        activity.hidden=YES;
        if (QTTestHasActivity(root,root,clock.frame)) return 3;
        QTUpdateStatusBarSeconds(nil,NO,@"#4F8CFF",@"#C45CFF",20,@"flap");
        if (![clock.text isEqualToString:@"12:34"]) return 4;
        puts("ClockActivityTests: own cards excluded; real activity detected; restoration passed");
    }
    return 0;
}

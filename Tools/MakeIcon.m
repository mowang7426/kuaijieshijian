#import <UIKit/UIKit.h>
int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc!=2) return 2;
        NSString *directory=@(argv[1]);
        for (int scale=1;scale<=3;++scale) {
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(29,29),NO,scale);
            [[UIColor colorWithRed:0.12 green:0.36 blue:0.90 alpha:1] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,29,29) cornerRadius:6.5] fill];
            UIBezierPath *dial=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(5,4.7,19,19)];
            [UIColor.whiteColor setStroke]; dial.lineWidth=1.6; [dial stroke];
            UIBezierPath *hands=[UIBezierPath bezierPath]; [hands moveToPoint:CGPointMake(14.5,8.3)];
            [hands addLineToPoint:CGPointMake(14.5,14.2)]; [hands addLineToPoint:CGPointMake(18.4,16.6)];
            hands.lineWidth=1.8; hands.lineCapStyle=kCGLineCapRound; hands.lineJoinStyle=kCGLineJoinRound; [hands stroke];
            [[UIColor colorWithRed:1 green:0.65 blue:0.2 alpha:1] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(19.5,19.5,7,7)] fill];
            UIImage *image=UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
            NSString *name=scale==1 ? @"icon.png" : [NSString stringWithFormat:@"icon@%dx.png",scale];
            if (![UIImagePNGRepresentation(image) writeToFile:[directory stringByAppendingPathComponent:name] atomically:YES]) return 3;
        }
    }
    return 0;
}

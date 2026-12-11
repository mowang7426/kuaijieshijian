#pragma once
#import <UIKit/UIKit.h>
@interface QTCapsuleController : UIViewController
+ (instancetype)shared;
- (void)start;
- (void)statusBarLaidOut:(UIView *)foreground;
@end

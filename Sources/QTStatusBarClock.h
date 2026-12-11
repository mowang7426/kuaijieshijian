#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// iOS has both UILabel-based and STUI/_UIStatusBarStringView-based clocks.
FOUNDATION_EXPORT UIView * _Nullable QTFindStatusBarClock(UIView *root);
FOUNDATION_EXPORT UIView * _Nullable QTFindStatusBarForeground(UIView *root);
FOUNDATION_EXPORT BOOL QTStatusBarHostVisible(UIView *view);
// Includes legacy, scene-less SpringBoard windows supplied by the caller.
FOUNDATION_EXPORT UIView * _Nullable QTFindStatusBarForegroundInWindows(NSArray<UIWindow *> *windows, UIWindow * _Nullable excluded);
// Call on the main thread; restores the system text when inactive.
FOUNDATION_EXPORT void QTUpdateStatusBarSeconds(UIView * _Nullable clock, BOOL enabled, NSString *gradientStartHex, NSString *gradientEndHex, CGFloat clockFontSize, NSString *clockStyle);
FOUNDATION_EXPORT NSDictionary *QTStatusBarClockDiagnostic(UIView * _Nullable clock);
NS_ASSUME_NONNULL_END

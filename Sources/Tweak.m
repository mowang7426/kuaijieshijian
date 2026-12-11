#import <UIKit/UIKit.h>
#import <substrate.h>
#import "QTCommon.h"
#import "QTCapsule.h"
#import "QTStatusBarClock.h"

static void (*QTOriginalLaunch)(id,SEL,id);
static void QTLaunch(id self,SEL cmd,id application) {
    if (QTOriginalLaunch) QTOriginalLaunch(self,cmd,application);
    dispatch_async(dispatch_get_main_queue(), ^{ [[QTCapsuleController shared] start]; });
}
static void (*QTOriginalForegroundLayout)(id,SEL);
static void QTForegroundLayout(id self,SEL cmd) {
    if (QTOriginalForegroundLayout) QTOriginalForegroundLayout(self,cmd);
    [[QTCapsuleController shared] statusBarLaidOut:self];
}
static void (*QTOriginalSTForegroundLayout)(id,SEL);
static void QTSTForegroundLayout(id self,SEL cmd) {
    if (QTOriginalSTForegroundLayout) QTOriginalSTForegroundLayout(self,cmd);
    [[QTCapsuleController shared] statusBarLaidOut:self];
}
static void (*QTOriginalStatusBarLayout)(id,SEL);
static void QTStatusBarLayout(id self,SEL cmd) {
    if (QTOriginalStatusBarLayout) QTOriginalStatusBarLayout(self,cmd);
    UIView *foreground=QTFindStatusBarForeground(self);
    if (foreground) [[QTCapsuleController shared] statusBarLaidOut:foreground];
}
__attribute__((constructor)) static void QTInitialize(void) {
    os_log(QTLog(),"ApelinLoaded %{public}s in %{public}s",APELIN_BUILD_ID,getprogname());
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    Class sb=objc_getClass("SpringBoard");
    if (sb && class_getInstanceMethod(sb,@selector(applicationDidFinishLaunching:)))
        MSHookMessageEx(sb,@selector(applicationDidFinishLaunching:),(IMP)QTLaunch,(IMP *)&QTOriginalLaunch);
    Class statusBar=objc_getClass("_UIStatusBar");
    if (statusBar && class_getInstanceMethod(statusBar,@selector(layoutSubviews)))
        MSHookMessageEx(statusBar,@selector(layoutSubviews),(IMP)QTStatusBarLayout,(IMP *)&QTOriginalStatusBarLayout);
    Class foreground=objc_getClass("_UIStatusBarForegroundView");
    Class st=objc_getClass("STUIStatusBarForegroundView");
    if (foreground && class_getInstanceMethod(foreground,@selector(layoutSubviews)))
        MSHookMessageEx(foreground,@selector(layoutSubviews),(IMP)QTForegroundLayout,(IMP *)&QTOriginalForegroundLayout);
    // A subclass inherits the first hook; do not install a second one over it.
    if (st && st!=foreground && ![st isSubclassOfClass:foreground] && class_getInstanceMethod(st,@selector(layoutSubviews)))
        MSHookMessageEx(st,@selector(layoutSubviews),(IMP)QTSTForegroundLayout,(IMP *)&QTOriginalSTForegroundLayout);
}

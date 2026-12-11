#import "QTCommon.h"
#import "QTStatusBarClock.h"
#import "QTSettings.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

static CGFloat QTComponentWidth(CGFloat size) {
    UIFont *font=[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightSemibold];
    return ceil([@"00" sizeWithAttributes:@{NSFontAttributeName:font}].width)+4;
}

// Each time component owns a translucent card; only a changed component flips.
@interface QTClockCardsView : UIView
@property(nonatomic,copy) NSString *timeText;
@property(nonatomic,copy) NSString *style;
@property(nonatomic,strong) UIColor *startColor;
@property(nonatomic,strong) UIColor *endColor;
@property(nonatomic) CGFloat digitSize;
@property(nonatomic,strong) NSArray<UILabel *> *componentCards;
@property(nonatomic,strong) NSArray<UIView *> *seams;
@property(nonatomic,strong) NSArray<UILabel *> *digitLabels;
@property(nonatomic,copy) NSArray<NSNumber *> *lastChangedComponents;
- (void)updateTimeText:(NSString *)text;
@end
@implementation QTClockCardsView
- (void)updateTimeText:(NSString *)text {
    NSArray<NSString *> *parts=[text componentsSeparatedByString:@":"];
    if (parts.count!=3) return;
    if (!self.componentCards) {
        NSMutableArray *cards=[NSMutableArray new], *seams=[NSMutableArray new], *digits=[NSMutableArray new];
        for (NSUInteger i=0;i<3;i++) {
            UILabel *card=[UILabel new];
            card.textAlignment=NSTextAlignmentCenter;
            card.backgroundColor=[UIColor colorWithRed:0.10 green:0.11 blue:0.14 alpha:0.72];
            card.layer.cornerRadius=4;
            card.layer.borderWidth=0.5;
            card.layer.borderColor=[UIColor colorWithWhite:1 alpha:0.16].CGColor;
            card.clipsToBounds=YES;
            card.userInteractionEnabled=NO;
            [self addSubview:card];
            [cards addObject:card];
            UILabel *digit=[UILabel new];
            digit.textAlignment=NSTextAlignmentCenter;
            digit.backgroundColor=UIColor.clearColor;
            digit.userInteractionEnabled=NO;
            [card addSubview:digit];
            [digits addObject:digit];
            UIView *seam=[UIView new];
            seam.backgroundColor=[UIColor colorWithWhite:0 alpha:0.65];
            seam.userInteractionEnabled=NO;
            [card addSubview:seam];
            [seams addObject:seam];
        }
        self.componentCards=cards;
        self.seams=seams;
        self.digitLabels=digits;
    }
    NSArray *previous=[self.timeText componentsSeparatedByString:@":"];
    NSMutableArray *changed=[NSMutableArray new];
    CGFloat x=0;
    for (NSUInteger i=0;i<3;i++) {
        UILabel *card=self.componentCards[i];
        UILabel *digit=self.digitLabels[i];
        CGFloat size=i==2 ? MAX(8,self.digitSize*0.6) : self.digitSize;
        CGFloat width=QTComponentWidth(size);
        CGFloat height=size*1.12;
        CGRect frame=CGRectMake(x,self.bounds.size.height-height,width,height);
        BOOL layoutChanged=!CGRectEqualToRect(card.frame,frame) || fabs(card.font.pointSize-size)>0.01;
        card.frame=frame;
        card.font=[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightSemibold];
        card.textColor=i==2 ? [UIColor colorWithRed:0.66 green:0.82 blue:1 alpha:1] : [UIColor colorWithRed:0.98 green:0.96 blue:0.91 alpha:1];
        self.seams[i].frame=CGRectMake(1,CGRectGetHeight(frame)/2,width-2,0.5);
        self.seams[i].backgroundColor=[UIColor colorWithWhite:0 alpha:0.18];
        self.seams[i].hidden=![self.style isEqualToString:@"flap"];
        digit.frame=card.bounds;
        digit.font=card.font;
        digit.textColor=card.textColor;
        BOOL valueChanged=previous.count==3 && ![previous[i] isEqualToString:parts[i]];
        if (valueChanged) [changed addObject:@(i)];
        if (valueChanged && !layoutChanged && self.window) {
            // Animate only the glyph layer on its stationary backing,
            // and avoid UIKit's whole-view snapshot transition/visibility changes.
            digit.text=parts[i];
            CABasicAnimation *flip=[CABasicAnimation animationWithKeyPath:@"transform.rotation.x"];
            flip.fromValue=@(-0.85);
            flip.toValue=@0;
            flip.duration=0.24;
            flip.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [digit.layer addAnimation:flip forKey:@"qt.digit.flip"];
        } else if (![digit.text isEqualToString:parts[i]]) {
            [digit.layer removeAnimationForKey:@"qt.digit.flip"];
            digit.text=parts[i];
        }
        x+=width+2;
    }
    self.lastChangedComponents=changed;
    self.timeText=text;
}
@end

@interface QTSecondsState : NSObject
@property(nonatomic,strong) QTClockCardsView *cards;
@property(nonatomic,copy) NSAttributedString *original;
@property(nonatomic,copy) NSAttributedString *rendered;
@property(nonatomic,copy) NSString *gradientStartHex;
@property(nonatomic,copy) NSString *gradientEndHex;
@property(nonatomic) CGSize gradientSize;
@property(nonatomic,strong) UIColor *gradientTextColor;
@property(nonatomic,copy) NSString *clockStyle;
@property(nonatomic) CGFloat clockFontSize;
@property(nonatomic) NSUInteger renderChanges;
@property(nonatomic,copy) NSString *lastTimeText;
@property(nonatomic) BOOL hasOriginalFontSizeAdjustment;
@property(nonatomic) BOOL originalAdjustsFontSizeToFitWidth;
@end
@implementation QTSecondsState
@end
static char QTSecondsKey;
#if QT_DIAGNOSTICS
static NSUInteger QTCardCreates, QTCardRemoves, QTCardFlips;
#endif
static __weak UIView *QTSecondsClock;

static NSAttributedString *QTClockAttributedText(UIView *clock) {
    if ([clock respondsToSelector:@selector(attributedText)]) {
        id value=((id(*)(id,SEL))objc_msgSend)(clock,@selector(attributedText));
        if ([value isKindOfClass:NSAttributedString.class]) return value;
    }
    if ([clock isKindOfClass:UILabel.class]) {
        UILabel *label=(UILabel *)clock;
        return [[NSAttributedString alloc] initWithString:label.text ?: @"" attributes:@{NSFontAttributeName:label.font,NSForegroundColorAttributeName:label.textColor}];
    }
    return nil;
}
static UIColor *QTClockColorFromHex(NSString *hex) {
    unsigned int value=0;
    NSScanner *scanner=[NSScanner scannerWithString:[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]];
    if (![scanner scanHexInt:&value]) return UIColor.whiteColor;
    return [UIColor colorWithRed:((value>>16)&0xFF)/255.0 green:((value>>8)&0xFF)/255.0 blue:(value&0xFF)/255.0 alpha:1.0];
}
static UIColor *QTClockGradientPattern(NSString *startHex, NSString *endHex, CGSize size) {
    CGSize imageSize=CGSizeMake(MAX(1,ceil(size.width)),MAX(1,ceil(size.height)));
    UIGraphicsBeginImageContextWithOptions(imageSize,NO,0);
    CGContextRef context=UIGraphicsGetCurrentContext();
    UIColor *start=QTClockColorFromHex(startHex), *end=QTClockColorFromHex(endHex);
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    NSArray *colors=@[(__bridge id)start.CGColor,(__bridge id)end.CGColor];
    CGFloat locations[]={0,1};
    CGGradientRef gradient=space ? CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,locations) : NULL;
    if (context && gradient) CGContextDrawLinearGradient(context,gradient,CGPointZero,CGPointMake(imageSize.width,0),0);
    if (gradient) CGGradientRelease(gradient);
    if (space) CGColorSpaceRelease(space);
    UIImage *image=UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image ? [UIColor colorWithPatternImage:image] : start;
}
static void QTRestoreClock(UIView *clock) {
    QTSecondsState *state=objc_getAssociatedObject(clock,&QTSecondsKey);
    NSAttributedString *current=QTClockAttributedText(clock);
    if (state.rendered && [current isEqualToAttributedString:state.rendered] && state.original)
        ((void(*)(id,SEL,id))objc_msgSend)(clock,@selector(setAttributedText:),state.original);
    if (state.hasOriginalFontSizeAdjustment && [clock respondsToSelector:@selector(setAdjustsFontSizeToFitWidth:)])
        ((void(*)(id,SEL,BOOL))objc_msgSend)(clock,@selector(setAdjustsFontSizeToFitWidth:),state.originalAdjustsFontSizeToFitWidth);
    [state.cards removeFromSuperview];
#if QT_DIAGNOSTICS
    if (state.cards) QTCardRemoves++;
#endif
    [clock.layer removeAnimationForKey:@"qt.clock.transition"];
    objc_setAssociatedObject(clock,&QTSecondsKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void QTUpdateStatusBarSeconds(UIView *clock, BOOL enabled, NSString *gradientStartHex, NSString *gradientEndHex, CGFloat clockFontSize, NSString *clockStyle) {
    enabled=enabled && QTStatusBarHostVisible(clock);
    UIView *previous=QTSecondsClock;
    if (previous && (previous!=clock || !enabled)) {
        QTRestoreClock(previous);
        QTSecondsClock=nil;
    }
    if (!enabled || !clock || ![clock respondsToSelector:@selector(setAttributedText:)]) return;
    NSAttributedString *current=QTClockAttributedText(clock);
    if (!current.length || clock.bounds.size.width<20) return;
    QTSecondsState *state=objc_getAssociatedObject(clock,&QTSecondsKey);
    if (!state) {
        state=[QTSecondsState new];
        state.hasOriginalFontSizeAdjustment=[clock respondsToSelector:@selector(adjustsFontSizeToFitWidth)] && [clock respondsToSelector:@selector(setAdjustsFontSizeToFitWidth:)];
        if (state.hasOriginalFontSizeAdjustment)
            state.originalAdjustsFontSizeToFitWidth=((BOOL(*)(id,SEL))objc_msgSend)(clock,@selector(adjustsFontSizeToFitWidth));
        objc_setAssociatedObject(clock,&QTSecondsKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.hasOriginalFontSizeAdjustment)
        ((void(*)(id,SEL,BOOL))objc_msgSend)(clock,@selector(setAdjustsFontSizeToFitWidth:),NO);
    if (![current isEqualToAttributedString:state.rendered]) state.original=current;
    NSString *style=QTNormalizeClockStyle(clockStyle);
    CGFloat size=MIN(24,MAX(16,clockFontSize));
    CGSize gradientSize=clock.bounds.size;
    if (![state.gradientStartHex isEqualToString:gradientStartHex] || ![state.gradientEndHex isEqualToString:gradientEndHex] || !CGSizeEqualToSize(state.gradientSize,gradientSize)) {
        state.gradientStartHex=[gradientStartHex copy]; state.gradientEndHex=[gradientEndHex copy]; state.gradientSize=gradientSize;
        state.gradientTextColor=QTClockGradientPattern(gradientStartHex,gradientEndHex,gradientSize);
    }
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter=[NSDateFormatter new];
        formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat=@"HH:mm:ss";
    });
    formatter.timeZone=NSTimeZone.localTimeZone;
    NSString *text=[formatter stringFromDate:NSDate.date];
    NSMutableDictionary *attributes=[[state.original attributesAtIndex:0 effectiveRange:NULL] mutableCopy];
    UIFont *font=attributes[NSFontAttributeName] ?: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    // Keep the selected size fixed; time components animate independently.
    UIFont *displayFont=font;
    if (![style isEqualToString:@"system"]) displayFont=[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightSemibold];
    else displayFont=[font fontWithSize:size];
    NSRange seconds=NSMakeRange(text.length-3,3);
    attributes[NSFontAttributeName]=displayFont;
    attributes[NSForegroundColorAttributeName]=state.gradientTextColor;
    NSMutableAttributedString *rendered=[[NSMutableAttributedString alloc] initWithString:text attributes:attributes];
    [rendered addAttribute:NSFontAttributeName value:[displayFont fontWithSize:MAX(8,size*0.6)] range:seconds];
    [rendered addAttribute:NSKernAttributeName value:@(-0.35) range:NSMakeRange(0,text.length)];
    [clock.layer removeAnimationForKey:@"qt.clock.transition"];
    if (![style isEqualToString:@"system"]) {
        if (!state.cards) {
#if QT_DIAGNOSTICS
            QTCardCreates++;
#endif
            state.cards=[[QTClockCardsView alloc] initWithFrame:clock.bounds];
            state.cards.backgroundColor=UIColor.clearColor;
            state.cards.accessibilityIdentifier=@"qt.clock.cards";
            state.cards.userInteractionEnabled=NO;
            state.cards.isAccessibilityElement=NO;
            [clock addSubview:state.cards];
        }
        // Keep the selected font size; the drawing canvas may exceed the original label.
        CGFloat width=QTComponentWidth(size)*2+QTComponentWidth(MAX(8,size*0.6))+4;
        state.cards.frame=CGRectMake((clock.bounds.size.width-width)/2,(clock.bounds.size.height-size*1.12)/2,width,size*1.12);
        state.cards.style=style;
        state.cards.digitSize=size;
        state.cards.startColor=QTClockColorFromHex(gradientStartHex);
        state.cards.endColor=QTClockColorFromHex(gradientEndHex);
        [clock bringSubviewToFront:state.cards];
        [state.cards updateTimeText:text];
#if QT_DIAGNOSTICS
        QTCardFlips+=state.cards.lastChangedComponents.count;
        static CFTimeInterval lastReport;
        CFTimeInterval now=CACurrentMediaTime();
        if (now-lastReport>=2) {
            lastReport=now;
            os_log(QTLog(),"ClockHealth creates=%lu removes=%lu changes=%lu attached=%d",(unsigned long)QTCardCreates,(unsigned long)QTCardRemoves,(unsigned long)QTCardFlips,state.cards.window!=nil);
        }
#endif
        // Keep the system's HH:mm text and metrics intact. Updating it to HH:mm:ss
        // every second invalidates iOS 16 status-bar sizing and can churn hosts.
        // Only our independent digit layers need the seconds string.
        rendered=[state.original mutableCopy];
        [rendered addAttribute:NSForegroundColorAttributeName value:UIColor.clearColor range:NSMakeRange(0,rendered.length)];
    } else {
        [state.cards removeFromSuperview];
        state.cards=nil;
    }
    state.clockStyle=style;
    state.clockFontSize=size;
    if (![state.lastTimeText isEqualToString:text]) state.renderChanges++;
    state.lastTimeText=text;
    state.rendered=rendered;
    QTSecondsClock=clock;
    if (![current isEqualToAttributedString:state.rendered])
        ((void(*)(id,SEL,id))objc_msgSend)(clock,@selector(setAttributedText:),state.rendered);
}

static NSString *QTClockText(UIView *view) {
    BOOL candidate=[view isKindOfClass:UILabel.class] || [NSStringFromClass(view.class) containsString:@"StatusBarStringView"];
    if (!candidate) return nil;
    id text=nil;
    if ([view respondsToSelector:@selector(text)]) text=((id(*)(id,SEL))objc_msgSend)(view,@selector(text));
    if (![text isKindOfClass:NSString.class] && [view respondsToSelector:@selector(attributedText)]) {
        id attributed=((id(*)(id,SEL))objc_msgSend)(view,@selector(attributedText));
        if ([attributed isKindOfClass:NSAttributedString.class]) text=[attributed string];
    }
    if (![text isKindOfClass:NSString.class]) return nil;
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
BOOL QTStatusBarHostVisible(UIView *view) {
    if (!view) return NO;
    CGFloat opacity=1;
    for (UIView *node=view;node;node=node.superview) {
        if (node.hidden) return NO;
        opacity*=node.alpha;
        if (opacity<0.02) return NO;
    }
    return YES;
}
static UIView *QTFindClock(UIView *view, NSUInteger depth) {
    if (!view || depth>16 || !QTStatusBarHostVisible(view)) return nil;
    NSString *text=QTClockText(view);
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex=[NSRegularExpression regularExpressionWithPattern:@"^(?:[01]?[0-9]|2[0-3])[:：][0-5][0-9](?:[:：][0-5][0-9])?$" options:0 error:nil];
    });
    if (text.length && [regex firstMatchInString:text options:0 range:NSMakeRange(0,text.length)]) return view;
    for (UIView *child in view.subviews) {
        UIView *clock=QTFindClock(child,depth+1);
        if (clock) return clock;
    }
    return nil;
}
NSDictionary *QTStatusBarClockDiagnostic(UIView *clock) {
    if (!clock) return @{@"clockFound":@NO};
    QTSecondsState *state=objc_getAssociatedObject(clock,&QTSecondsKey);
    NSAttributedString *text=QTClockAttributedText(clock);
    CGSize needed=state.cards ? state.cards.bounds.size : text.size;
    NSMutableArray *parents=[NSMutableArray new];
    CGRect content=state.cards ? [state.cards convertRect:state.cards.bounds toView:clock] : CGRectMake((clock.bounds.size.width-needed.width)/2,(clock.bounds.size.height-needed.height)/2,needed.width,needed.height);
    BOOL clipping=NO;
    for (UIView *v=clock;v && parents.count<8;v=v.superview) {
        CGRect projected=[clock convertRect:content toView:v];
        BOOL clips=v.clipsToBounds && !CGRectContainsRect(CGRectInset(v.bounds,-0.5,-0.5),projected);
        clipping|=clips;
        [parents addObject:@{@"class":NSStringFromClass(v.class),@"bounds":NSStringFromCGRect(v.bounds),@"hidden":@(v.hidden),@"alpha":@(v.alpha),@"clips":@(v.clipsToBounds),@"contentClipped":@(clips)}];
    }
    // Never include the label's text: another tweak may replace it with private content.
    return @{@"clockFound":@YES,@"class":NSStringFromClass(clock.class),@"frame":NSStringFromCGRect(clock.frame),
        @"applied":@(state.rendered!=nil),@"setterAvailable":@([clock respondsToSelector:@selector(setAttributedText:)]),
        @"expectedSize":NSStringFromCGSize(needed),@"widthOverflow":@(needed.width>clock.bounds.size.width+0.5),
        @"clippingRisk":@(clipping),@"cardsAttached":@(state.cards.window!=nil),
        @"renderMatches":@(state.rendered && [text isEqualToAttributedString:state.rendered]),
        @"renderChanges":@(state.renderChanges),@"parents":parents};
}
UIView *QTFindStatusBarClock(UIView *root) { return QTFindClock(root,0); }

static UIView *QTFindForeground(UIView *view, NSUInteger depth) {
    if (!view || depth>20 || !QTStatusBarHostVisible(view)) return nil;
    if ([NSStringFromClass(view.class) containsString:@"StatusBarForegroundView"] && QTFindStatusBarClock(view)) return view;
    for (UIView *child in view.subviews) {
        UIView *foreground=QTFindForeground(child,depth+1);
        if (foreground) return foreground;
    }
    return nil;
}
UIView *QTFindStatusBarForeground(UIView *root) { return QTFindForeground(root,0); }
UIView *QTFindStatusBarForegroundInWindows(NSArray<UIWindow *> *windows, UIWindow *excluded) {
    UIView *best=nil;
    CGFloat bestLevel=-CGFLOAT_MAX;
    for (UIWindow *window in windows) {
        if (window==excluded || window.hidden || window.alpha<0.02) continue;
        UIView *candidate=QTFindStatusBarForeground(window);
        if (!candidate) continue;
        UIView *clock=QTFindStatusBarClock(candidate);
        CGRect rect=[clock convertRect:clock.bounds toView:window];
        if (CGRectGetWidth(rect)<20 || CGRectGetHeight(rect)<8 || CGRectGetMaxY(rect)>110 ||
            CGRectGetMinX(rect)>=CGRectGetWidth(window.bounds)*0.5 || CGRectGetMaxX(rect)<=0) continue;
        if (!best || window.windowLevel>bestLevel) { best=candidate; bestLevel=window.windowLevel; }
    }
    return best;
}

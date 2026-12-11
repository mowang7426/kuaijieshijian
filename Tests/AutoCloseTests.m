#import <Foundation/Foundation.h>
#import "QTSettings.h"
#include <stdio.h>
#include <math.h>

int main(void) {
    @autoreleasepool {
        struct { id value; double expected; } cases[] = {
            {@(0),0}, {@(10),10}, {@(30),30}, {@(60),60}, {@(120),120},
            {nil,30}, { @"60",60 }, { @(-10),30 }, { @(45),45 }, { @(30.5),30 },
            { @"7",7 }, { @"0",0 }, { @" 15\n",15 }, { @"86400",86400 },
            { @"86401",30 }, { @"",30 }, { @"abc",30 }, { @"1.5",30 },
            { @"-1",30 }, { @"1e2",30 }, { @(INFINITY),30 }, { @(NAN),30 },
            { NSNull.null,30 }, { @(1),1 },
        };
        for (NSUInteger i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
            double actual=QTNormalizeAutoCloseSeconds(cases[i].value);
            if (actual!=cases[i].expected) {
                fprintf(stderr,"case %lu: expected %.0f, got %.0f\n",(unsigned long)i,cases[i].expected,actual);
                return (int)i+1;
            }
        }
        struct { id value; NSString *fallback; NSString *expected; } colors[]={
            {@"#abcdef",@"#4F8CFF",@"#ABCDEF"}, {@"123456",@"#C45CFF",@"#123456"},
            {@" #a1B2c3 ",@"#4F8CFF",@"#A1B2C3"}, {@"#FFF",@"#4F8CFF",@"#4F8CFF"},
            {@"GGGGGG",@"#C45CFF",@"#C45CFF"}, {@(123),@"#4F8CFF",@"#4F8CFF"},
            {nil,@"#C45CFF",@"#C45CFF"}, {@"#000000",@"bad",@"#000000"},
        };
        for (NSUInteger i=0;i<sizeof(colors)/sizeof(colors[0]);i++) {
            NSString *actual=QTNormalizeHexColor(colors[i].value,colors[i].fallback);
            if (![actual isEqualToString:colors[i].expected]) {
                fprintf(stderr,"color case %lu: expected %s, got %s\n",(unsigned long)i,colors[i].expected.UTF8String,actual.UTF8String);
                return 100+(int)i;
            }
        }
        struct { id value; double expected; } fontSizes[]={
            {@(16),16}, {@(20),20}, {@(24),24}, {@(15),20}, {@(25),20}, {@(20.5),20},
            {@(INFINITY),20}, {nil,20}, {NSNull.null,20},
        };
        for (NSUInteger i=0;i<sizeof(fontSizes)/sizeof(fontSizes[0]);i++) {
            double actual=QTNormalizeClockFontSize(fontSizes[i].value);
            if (actual!=fontSizes[i].expected) {
                fprintf(stderr,"font-size case %lu: expected %.0f, got %.1f\n",(unsigned long)i,fontSizes[i].expected,actual);
                return 200+(int)i;
            }
        }
        struct { id value; NSString *expected; } styles[]={
            {@"system",@"system"}, {@"flap",@"flap"}, {@"reel",@"reel"},
            {@"unknown",@"system"}, {@(1),@"system"}, {nil,@"system"},
        };
        for (NSUInteger i=0;i<sizeof(styles)/sizeof(styles[0]);i++) {
            NSString *actual=QTNormalizeClockStyle(styles[i].value);
            if (![actual isEqualToString:styles[i].expected]) {
                fprintf(stderr,"clock-style case %lu failed\n",(unsigned long)i);
                return 300+(int)i;
            }
        }
        printf("AutoCloseTests: %lu seconds, %lu colors, %lu font-size and %lu style checks passed\n",(unsigned long)(sizeof(cases)/sizeof(cases[0])),(unsigned long)(sizeof(colors)/sizeof(colors[0])),(unsigned long)(sizeof(fontSizes)/sizeof(fontSizes[0])),(unsigned long)(sizeof(styles)/sizeof(styles[0])));
        return 0;
    }
}

#pragma once
#import <Foundation/Foundation.h>
@interface QTNetworkMeter : NSObject
- (void)reset;
- (NSDictionary<NSString *,NSString *> *)sample;
@end

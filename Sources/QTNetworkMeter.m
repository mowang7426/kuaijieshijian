#import "QTNetworkMeter.h"
#import <ifaddrs.h>
#import <net/if.h>
#import <net/if_dl.h>
#import <time.h>
#import <math.h>

static NSString *QTFormatRate(double bytes) {
    if (!isfinite(bytes) || bytes<0) bytes=0;
    if (bytes>=1024*1024) return [NSString stringWithFormat:@"%.2f MB/s",bytes/(1024*1024)];
    if (bytes>=1024) return [NSString stringWithFormat:@"%.1f KB/s",bytes/1024];
    return [NSString stringWithFormat:@"%.0f B/s",bytes];
}
@implementation QTNetworkMeter {
    uint64_t _incoming, _outgoing;
    NSTimeInterval _lastTime;
}
- (void)reset { _incoming=0; _outgoing=0; _lastTime=0; }
- (NSDictionary<NSString *,NSString *> *)sample {
    struct ifaddrs *head=NULL;
    uint64_t incoming=0, outgoing=0;
    if (getifaddrs(&head)!=0) return @{@"upload":@"—",@"download":@"—"};
    for (struct ifaddrs *p=head; p; p=p->ifa_next) {
        if (!p->ifa_addr || p->ifa_addr->sa_family!=AF_LINK || !p->ifa_data || !(p->ifa_flags&IFF_UP) || (p->ifa_flags&IFF_LOOPBACK)) continue;
        // Count physical Wi-Fi / cellular only, avoiding utun/VPN double counting.
        NSString *name=@(p->ifa_name);
        if (![name hasPrefix:@"en"] && ![name hasPrefix:@"pdp_ip"]) continue;
        const struct if_data *data=p->ifa_data;
        incoming+=(uint64_t)data->ifi_ibytes;
        outgoing+=(uint64_t)data->ifi_obytes;
    }
    freeifaddrs(head);
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    NSTimeInterval now=(NSTimeInterval)ts.tv_sec+(NSTimeInterval)ts.tv_nsec/1e9;
    double down=0,up=0,elapsed=now-_lastTime;
    if (_lastTime>0 && elapsed>0 && incoming>=_incoming && outgoing>=_outgoing) {
        down=(incoming-_incoming)/elapsed; up=(outgoing-_outgoing)/elapsed;
    }
    _incoming=incoming; _outgoing=outgoing; _lastTime=now;
    return @{@"upload":QTFormatRate(up),@"download":QTFormatRate(down)};
}
@end

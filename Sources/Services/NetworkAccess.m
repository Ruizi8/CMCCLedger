#import "NetworkAccess.h"
#import <dlfcn.h>

// CoreTelephony 私有符号类型
typedef void *(*CTServerConnectionCreateFunc)(CFAllocatorRef allocator, CFStringRef name, CFStringRef version);
typedef int (*CTServerConnectionCopyPolicyFunc)(void *connection, CFStringRef bundleID, CFDictionaryRef *policy);
typedef int (*CTServerConnectionSetPolicyFunc)(void *connection, CFStringRef bundleID, CFDictionaryRef policy);

static NSString *const kCellularKey = @"kCTCellularDataUsagePolicy";
static NSString *const kWiFiKey = @"kCTWiFiDataUsagePolicy";
static NSString *const kAlwaysAllow = @"kCTCellularDataUsagePolicyAlwaysAllow";

@implementation NetworkAccess

+ (NSString *)allowNetworkAccess {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    if (bundleID.length == 0) {
        return @"bundleIdentifier 为空";
    }

    void *handle = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_NOW);
    if (!handle) {
        return @"无法打开 CoreTelephony";
    }

    CTServerConnectionCreateFunc create =
        (CTServerConnectionCreateFunc)dlsym(handle, "_CTServerConnectionCreate");
    CTServerConnectionCopyPolicyFunc copy =
        (CTServerConnectionCopyPolicyFunc)dlsym(handle, "_CTServerConnectionCopyCellularUsagePolicy");
    CTServerConnectionSetPolicyFunc set =
        (CTServerConnectionSetPolicyFunc)dlsym(handle, "_CTServerConnectionSetCellularUsagePolicy");
    if (!create || !copy || !set) {
        return @"CoreTelephony 私有符号不可用";
    }

    void *connection = create(kCFAllocatorDefault, NULL, NULL);
    if (!connection) {
        return @"CoreTelephony 连接创建失败";
    }

    CFDictionaryRef copied = NULL;
    int readResult = copy(connection, (__bridge CFStringRef)bundleID, &copied);
    NSDictionary *policy = nil;
    if (readResult == 0 && copied) {
        policy = (__bridge_transfer NSDictionary *)copied;
    }

    if (policy[kCellularKey] && policy[kWiFiKey] &&
        [policy[kCellularKey] isEqual:kAlwaysAllow] &&
        [policy[kWiFiKey] isEqual:kAlwaysAllow]) {
        return nil; // 已经是允许状态
    }

    NSDictionary *wanted = @{
        kCellularKey: kAlwaysAllow,
        kWiFiKey: kAlwaysAllow,
    };
    int written = set(connection, (__bridge CFStringRef)bundleID, (__bridge CFDictionaryRef)wanted);
    if (written != 0) {
        return [NSString stringWithFormat:@"策略写入失败（%d）", written];
    }
    return @"已允许 Wi-Fi 与蜂窝数据";
}

@end

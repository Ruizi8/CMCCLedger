#import "SharedCapture.h"
#import "JBRoot.h"

static NSString *const kSharedBase = @"/var/mobile/Library/CMCCLedger";

@implementation SharedCapture

/// RootHide 下越狱文件在随机命名的 jbroot 里，必须经 jbroot() 换算。
+ (NSString *)sharedDirectory {
    NSString *base = [JBRoot path:kSharedBase] ?: kSharedBase;
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([fm fileExistsAtPath:base isDirectory:&isDir] && isDir) {
        return base;
    }
    if ([fm createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil]) {
        return base;
    }
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return docs ?: NSTemporaryDirectory();
}

+ (NSString *)captureDirectory {
    NSString *dir = [[self sharedDirectory] stringByAppendingPathComponent:@"captures"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return dir;
}

+ (NSString *)sourcesPath {
    return [[self sharedDirectory] stringByAppendingPathComponent:@"sources.plist"];
}

+ (BOOL)writeCapture:(NSDictionary *)requestInfo responseBody:(NSString *)body {
    if (body.length == 0) {
        return NO;
    }
    NSString *url = [requestInfo[@"url"] description] ?: @"";
    // 只保留看起来是卡券/权益相关的响应，减少噪声。
    NSString *lower = body.lowercaseString;
    BOOL interesting = [lower containsString:@"coupon"] || [lower containsString:@"card"] ||
                       [lower containsString:@"voucher"] || [lower containsString:@"flow"] ||
                       [lower containsString:@"traffic"] || [lower containsString:@"话费"] ||
                       [lower containsString:@"流量"] || [lower containsString:@"权益"];
    if (!interesting) {
        return NO;
    }

    NSDictionary *payload = @{
        @"url": url,
        @"method": requestInfo[@"method"] ?: @"GET",
        @"headers": requestInfo[@"headers"] ?: @{},
        @"requestBody": requestInfo[@"requestBody"] ?: @"",
        @"body": body,
        @"capturedAt": @([[NSDate date] timeIntervalSince1970]),
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!data) {
        return NO;
    }
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyyMMdd-HHmmss-SSS";
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    static NSUInteger counter = 0;
    NSString *name = [NSString stringWithFormat:@"capture-%@-%lu.json",
                                                [formatter stringFromDate:[NSDate date]],
                                                (unsigned long)(counter++ % 1000)];
    NSString *path = [[self captureDirectory] stringByAppendingPathComponent:name];
    if (![data writeToFile:path atomically:YES]) {
        return NO;
    }

    [self rememberSourceForURL:url
                        method:requestInfo[@"method"] ?: @"GET"
                       headers:requestInfo[@"headers"] ?: @{}
                   requestBody:requestInfo[@"requestBody"] ?: @""];
    return YES;
}

/// 记住每个接口地址出现过的请求方式/头/体，供后续静默刷新重放。
+ (void)rememberSourceForURL:(NSString *)url
                      method:(NSString *)method
                     headers:(NSDictionary *)headers
                 requestBody:(NSString *)requestBody {
    if (url.length == 0) return;
    NSMutableDictionary *sources = [NSMutableDictionary dictionaryWithContentsOfFile:[self sourcesPath]];
    if (!sources) sources = [NSMutableDictionary dictionary];
    sources[url] = @{
        @"method": method ?: @"GET",
        @"headers": headers ?: @{},
        @"requestBody": requestBody ?: @"",
        @"lastSeen": @([[NSDate date] timeIntervalSince1970]),
    };
    [sources writeToFile:[self sourcesPath] atomically:YES];
}

@end

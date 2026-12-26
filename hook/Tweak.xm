// CMCCLedgerHook —— 注入中国移动 App，采集卡券/权益接口的原始 JSON。
// 数据写到 jbroot:/var/mobile/Library/CMCCLedger/captures/，
// CMCCLedger App 打开时读取解析（格式与 SharedCapture 一致）。

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <roothide.h>

static NSString *const kCapturesSubdir = @"/var/mobile/Library/CMCCLedger/captures";

/// 写一条抓取记录；返回是否成功。
static BOOL CMCCWriteCapture(NSString *url, NSString *body) {
    if (body.length == 0) return NO;
    NSString *dir = jbroot(kCapturesSubdir);
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:dir]) {
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]) {
            return NO;
        }
    }
    NSDictionary *payload = @{
        @"url": url ?: @"cmccapp://json",
        @"method": @"GET",
        @"headers": @{},
        @"requestBody": @"",
        @"body": body,
        @"capturedAt": @([[NSDate date] timeIntervalSince1970]),
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!data) return NO;
    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yyyyMMdd-HHmmss-SSS";
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    static NSUInteger counter = 0;
    NSString *name = [NSString stringWithFormat:@"capture-%@-%lu.json",
                      [fmt stringFromDate:[NSDate date]], (unsigned long)(counter++ % 1000)];
    NSString *path = [dir stringByAppendingPathComponent:name];
    return [data writeToFile:path atomically:YES];
}

/// 判断 JSON 里是否出现卡券/权益相关关键词。
static BOOL CMCCLooksInteresting(id object, NSInteger depth) {
    if (depth > 6 || object == nil) return NO;
    if ([object isKindOfClass:[NSDictionary class]]) {
        for (id key in (NSDictionary *)object) {
            NSString *lower = [[key description] lowercaseString];
            if ([lower containsString:@"coupon"] || [lower containsString:@"voucher"] ||
                [lower containsString:@"card"] || [lower containsString:@"权益"] ||
                [lower containsString:@"卡券"] || [lower containsString:@"话费券"] ||
                [lower containsString:@"流量券"] || [lower containsString:@"优惠券"]) {
                return YES;
            }
            if (CMCCLooksInteresting([(NSDictionary *)object objectForKey:key], depth + 1)) return YES;
        }
    } else if ([object isKindOfClass:[NSArray class]]) {
        for (id value in (NSArray *)object) {
            if (CMCCLooksInteresting(value, depth + 1)) return YES;
        }
    }
    return NO;
}

/// 从 NSURLRequest / NSURL 里拿 url 字符串。
static NSString *CMCCURLString(id object) {
    if ([object isKindOfClass:[NSURL class]]) return [(NSURL *)object absoluteString];
    if ([object isKindOfClass:[NSURLRequest class]]) return [(NSURLRequest *)object URL].absoluteString;
    return @"";
}

%hook NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id result = %orig;
    @try {
        if (result && CMCCLooksInteresting(result, 0)) {
            NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (text.length > 0) {
                CMCCWriteCapture(@"cmccapp://json", text);
            }
        }
    } @catch (NSException *e) {}
    return result;
}

%end

%hook NSURLSession

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    NSString *url = CMCCURLString(request);
    void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try {
            if (data.length > 0 && !error) {
                NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                if (text.length > 0) {
                    NSString *lower = text.lowercaseString;
                    BOOL interesting = [lower containsString:@"coupon"] || [lower containsString:@"voucher"] ||
                                       [lower containsString:@"权益"] || [lower containsString:@"卡券"] ||
                                       [lower containsString:@"话费券"] || [lower containsString:@"流量券"];
                    if (interesting) CMCCWriteCapture(url, text);
                }
            }
        } @catch (NSException *e) {}
        if (completionHandler) completionHandler(data, response, error);
    };
    return %orig(request, wrapped);
}

- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url
                        completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    NSString *urlString = CMCCURLString(url);
    void (^wrapped)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        @try {
            if (data.length > 0 && !error) {
                NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                if (text.length > 0) {
                    NSString *lower = text.lowercaseString;
                    BOOL interesting = [lower containsString:@"coupon"] || [lower containsString:@"voucher"] ||
                                       [lower containsString:@"权益"] || [lower containsString:@"卡券"] ||
                                       [lower containsString:@"话费券"] || [lower containsString:@"流量券"];
                    if (interesting) CMCCWriteCapture(urlString, text);
                }
            }
        } @catch (NSException *e) {}
        if (completionHandler) completionHandler(data, response, error);
    };
    return %orig(url, wrapped);
}

%end

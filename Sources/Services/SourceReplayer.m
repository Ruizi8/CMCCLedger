#import "SourceReplayer.h"
#import "SharedCapture.h"
#import <WebKit/WebKit.h>

@implementation SourceReplayer

+ (NSDictionary *)sources {
    NSDictionary *sources = [NSDictionary dictionaryWithContentsOfFile:[SharedCapture sourcesPath]];
    return [sources isKindOfClass:[NSDictionary class]] ? sources : @{};
}

+ (NSInteger)sourceCount {
    return [self sources].count;
}

/// 取默认 WKWebsiteDataStore 里的全部 Cookie，拼成请求头，同时落盘一份。
+ (void)cookieHeaderWithCompletion:(void (^)(NSString *cookieHeader))completion {
    WKWebsiteDataStore *store = [WKWebsiteDataStore defaultDataStore];
    [store.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        NSMutableArray<NSString *> *pairs = [NSMutableArray array];
        NSMutableArray<NSDictionary *> *exported = [NSMutableArray array];
        for (NSHTTPCookie *cookie in cookies) {
            if (cookie.name.length > 0 && cookie.value.length > 0) {
                [pairs addObject:[NSString stringWithFormat:@"%@=%@", cookie.name, cookie.value]];
                [exported addObject:@{
                    @"name": cookie.name,
                    @"value": cookie.value,
                    @"domain": cookie.domain ?: @"",
                    @"path": cookie.path ?: @"/",
                    @"expires": @(cookie.expiresDate ? [cookie.expiresDate timeIntervalSince1970] : 0),
                }];
            }
        }
        if (exported.count > 0) {
            NSString *cookiePath = [[SharedCapture sharedDirectory] stringByAppendingPathComponent:@"cookies.plist"];
            [exported writeToFile:cookiePath atomically:YES];
            // 同时落一份纯文本 Cookie 头，供越狱后台守护脚本用 curl 重放。
            NSString *txtPath = [[SharedCapture sharedDirectory] stringByAppendingPathComponent:@"cookie.txt"];
            [[pairs componentsJoinedByString:@"; "] writeToFile:txtPath
                                                    atomically:YES
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil];
        }
        completion([pairs componentsJoinedByString:@"; "]);
    }];
}

/// 根据 url 猜一个 Referer，很多移动接口会校验来源。
+ (NSString *)refererForURL:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return @"https://wap.10086.cn/";
    NSString *scheme = url.scheme ?: @"https";
    NSString *host = url.host ?: @"wap.10086.cn";
    return [NSString stringWithFormat:@"%@://%@/", scheme, host];
}

+ (void)replayAllWithCompletion:(void (^)(NSInteger, NSInteger))completion {
    NSDictionary *sources = [self sources];
    NSArray<NSString *> *urls = sources.allKeys;
    if (urls.count == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(0, 0); });
        return;
    }

    __block NSInteger succeeded = 0;
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);

    for (NSString *urlString in urls) {
        NSDictionary *info = sources[urlString];
        NSString *method = [info[@"method"] description] ?: @"GET";
        NSString *requestBody = [info[@"requestBody"] description] ?: @"";
        NSDictionary *savedHeaders = [info[@"headers"] isKindOfClass:[NSDictionary class]]
                                         ? info[@"headers"]
                                         : @{};

        dispatch_group_enter(group);
        [self cookieHeaderWithCompletion:^(NSString *cookieHeader) {
            NSURL *url = [NSURL URLWithString:urlString];
            if (!url) {
                dispatch_group_leave(group);
                return;
            }
            NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
            request.HTTPMethod = [method.uppercaseString isEqualToString:@"POST"] ? @"POST" : @"GET";
            request.timeoutInterval = 15.0;
            [request setValue:cookieHeader forHTTPHeaderField:@"Cookie"];
            [request setValue:[self refererForURL:urlString] forHTTPHeaderField:@"Referer"];
            [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 17_3 like Mac OS X) AppleWebKit/605.1.15 "
                              @"(KHTML, like Gecko) Version/17.3 Mobile/15E148 Safari/604.1"
                   forHTTPHeaderField:@"User-Agent"];
            for (NSString *key in savedHeaders) {
                NSString *lower = key.lowercaseString;
                if ([lower isEqualToString:@"cookie"] || [lower isEqualToString:@"host"] ||
                    [lower isEqualToString:@"content-length"]) {
                    continue;
                }
                [request setValue:[savedHeaders[key] description] forHTTPHeaderField:key];
            }
            if ([request.HTTPMethod isEqualToString:@"POST"] && requestBody.length > 0) {
                request.HTTPBody = [requestBody dataUsingEncoding:NSUTF8StringEncoding];
                if (!savedHeaders[@"Content-Type"] && !savedHeaders[@"content-type"]) {
                    [request setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
                }
            }

            NSURLSessionDataTask *task =
                [[NSURLSession sharedSession] dataTaskWithRequest:request
                                               completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                if (!error && data.length > 0) {
                    NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
                    BOOL ok = [http isKindOfClass:[NSHTTPURLResponse class]] ? (http.statusCode < 400) : YES;
                    if (ok && body.length > 0 && [SharedCapture writeCapture:@{
                            @"url": urlString,
                            @"method": request.HTTPMethod,
                            @"headers": savedHeaders,
                            @"requestBody": requestBody,
                        } responseBody:body]) {
                        @synchronized (self) {
                            succeeded++;
                        }
                    }
                }
                dispatch_group_leave(group);
            }];
            [task resume];
        }];
    }

    dispatch_group_notify(group, queue, ^{
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion((NSInteger)urls.count, succeeded);
            });
        }
    });
}

@end

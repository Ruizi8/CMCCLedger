#import <Foundation/Foundation.h>

/// 把 WebView 里截到的接口请求/响应落到共享目录。
@interface SharedCapture : NSObject

/// 写入一条抓取：请求信息 + 响应原文。返回是否成功。
+ (BOOL)writeCapture:(NSDictionary *)requestInfo responseBody:(NSString *)body;

/// 共享目录（越狱下 /var/mobile/Library/CMCCLedger，否则 App 沙盒 Documents）。
+ (NSString *)sharedDirectory;
+ (NSString *)captureDirectory;
+ (NSString *)sourcesPath;

@end

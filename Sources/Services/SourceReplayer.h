#import <Foundation/Foundation.h>

/// 静默刷新：用 WKWebView 持久化的 Cookie 重放已记住的数据源接口。
/// 采集过一次后，后续刷新不需要再打开 H5 页面。
@interface SourceReplayer : NSObject

/// 读取 sources.plist 并逐个重放。completion 在汇总后回调（主线程）。
+ (void)replayAllWithCompletion:(void (^)(NSInteger replayed, NSInteger succeeded))completion;

/// 已知数据源数量。
+ (NSInteger)sourceCount;

@end

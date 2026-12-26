#import <Foundation/Foundation.h>

/// 越狱安装的 App 默认被 CoreTelephony 拒绝数据访问，所有请求返回
/// NSURLErrorNotConnectedToInternet (-1009) / "offline"。
/// 这里调用 CoreTelephony 私有 API，把本 bundle 的 Wi-Fi 与蜂窝数据策略
/// 设为 always allow。需要 entitlements 里的
/// com.apple.CommCenter.fine-grained（spi / data-allowed-write）。
@interface NetworkAccess : NSObject

/// 同步执行一次策略设置；返回可读的结果描述（nil 表示无需修改）。
+ (NSString *)allowNetworkAccess;

@end

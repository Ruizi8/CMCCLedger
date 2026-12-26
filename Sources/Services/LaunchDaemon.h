#import <Foundation/Foundation.h>

/// 越狱环境下的后台定时刷新：写一个 launchd plist，定时用 curl 重放已记录的数据源。
@interface LaunchDaemon : NSObject

/// 是否已安装后台守护。
+ (BOOL)isInstalled;

/// 安装 / 卸载后台守护。失败返回 NO 并填充 error。
+ (BOOL)installWithError:(NSError **)error;
+ (BOOL)uninstallWithError:(NSError **)error;

@end

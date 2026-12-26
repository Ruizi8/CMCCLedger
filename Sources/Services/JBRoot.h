#import <Foundation/Foundation.h>

/// 自己解析越狱根（jbroot），不依赖 libroothide。
/// RootHide 下越狱根是随机命名的目录（.jbroot-XXXXXXXX），
/// 从 App 可执行文件路径里能直接读出来，不需要额外动态库。
@interface JBRoot : NSObject

/// 越狱根的真实路径；找不到时返回 nil。
+ (NSString *)root;

/// 把 jbroot 内的路径（如 /var/mobile/Library/CMCCLedger）换算成真实路径。
+ (NSString *)path:(NSString *)jbrootPath;

@end

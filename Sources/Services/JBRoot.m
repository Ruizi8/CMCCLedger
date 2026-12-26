#import "JBRoot.h"

@implementation JBRoot

+ (NSString *)root {
    static NSString *root;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];

        // 1) 可执行文件或 bundle 路径里带 .jbroot-XXXXXXXX 组件
        NSArray<NSString *> *candidates = @[
            NSBundle.mainBundle.executablePath ?: @"",
            NSBundle.mainBundle.bundlePath ?: @"",
        ];
        for (NSString *path in candidates) {
            if (path.length == 0) continue;
            for (NSString *part in path.pathComponents) {
                if ([part hasPrefix:@".jbroot-"]) {
                    NSRange range = [path rangeOfString:part];
                    if (range.location != NSNotFound) {
                        root = [path substringToIndex:range.location + range.length];
                        return;
                    }
                }
            }
        }

        // 2) bundle 目录里的 .jbroot 符号链接（RootHide 的 dpkg 会创建）
        NSString *link = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@".jbroot"];
        NSString *target = [fm destinationOfSymbolicLinkAtPath:link error:nil];
        if (target.length > 0) {
            root = target;
            return;
        }

        // 3) rootless 的固定路径
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:@"/var/jb" isDirectory:&isDir] && isDir) {
            root = @"/var/jb";
            return;
        }

        root = nil;
    });
    return root;
}

+ (NSString *)path:(NSString *)jbrootPath {
    NSString *base = [self root];
    if (base.length == 0 || jbrootPath.length == 0) {
        return nil;
    }
    if (![jbrootPath hasPrefix:@"/"]) {
        jbrootPath = [@"/" stringByAppendingString:jbrootPath];
    }
    return [base stringByAppendingPathComponent:jbrootPath];
}

@end

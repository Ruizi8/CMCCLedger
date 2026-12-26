#import "LaunchDaemon.h"
#import "SharedCapture.h"

static NSString *const kLabel = @"com.dsh.cmcc-ledger.refresh";

@implementation LaunchDaemon

/// RootHide / Dopamine rootless：优先 /var/jb/Library/LaunchDaemons，回退 /Library/LaunchDaemons。
+ (NSString *)launchDaemonDirectory {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *candidates = @[
        @"/var/jb/Library/LaunchDaemons",
        @"/Library/LaunchDaemons",
    ];
    for (NSString *dir in candidates) {
        if ([fm isWritableFileAtPath:dir]) {
            return dir;
        }
    }
    return @"/var/jb/Library/LaunchDaemons";
}

+ (NSString *)plistPath {
    return [[self launchDaemonDirectory] stringByAppendingPathComponent:
                [kLabel stringByAppendingPathExtension:@"plist"]];
}

+ (NSString *)scriptPath {
    return [[SharedCapture sharedDirectory] stringByAppendingPathComponent:@"refresh.sh"];
}

+ (BOOL)isInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self plistPath]];
}

/// 生成重放脚本：读 sources.plist 里每个 URL，用保存的 cookie.txt 逐个 curl，
/// 把响应体写到 captures/ 下，App 打开时解析。
/// RootHide 环境下 curl/plutil 都在 /var/jb/usr/bin。
+ (NSString *)scriptBody {
    return @"#!/bin/sh\n"
           "export PATH=/var/jb/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin\n"
           "DIR=/var/mobile/Library/CMCCLedger\n"
           "COOKIE=$(cat \"$DIR/cookie.txt\" 2>/dev/null)\n"
           "[ -z \"$COOKIE\" ] && exit 0\n"
           "PLIST=\"$DIR/sources.plist\"\n"
           "[ -f \"$PLIST\" ] || exit 0\n"
           "URLS=$(plutil -p \"$PLIST\" 2>/dev/null | grep -o 'https\\?://[^\" ]*' | sort -u)\n"
           "for u in $URLS; do\n"
           "  out=\"$DIR/captures/daemon-$(date +%s)-$$.json\"\n"
           "  curl -sL --max-time 20 -H \"Cookie: $COOKIE\" -H \"User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 17_3 like Mac OS X) AppleWebKit/605.1.15\" -o \"$out\" \"$u\"\n"
           "done\n"
           "exit 0\n";
}

+ (BOOL)installWithError:(NSError **)error {
    NSString *dir = [self launchDaemonDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm isWritableFileAtPath:dir]) {
        if (error) {
            *error = [NSError errorWithDomain:@"CMCCLedger" code:1
                                     userInfo:@{NSLocalizedDescriptionKey:
                                         [NSString stringWithFormat:@"没有写入 %@ 的权限（需要 root 或越狱文件管理授权）", dir]}];
        }
        return NO;
    }

    NSString *script = [self scriptBody];
    [script writeToFile:[self scriptPath] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [fm setAttributes:@{NSFilePosixPermissions: @0755}
         ofItemAtPath:[self scriptPath] error:nil];

    NSDictionary *plist = @{
        @"Label": kLabel,
        @"ProgramArguments": @[@"/bin/sh", [self scriptPath]],
        @"StartInterval": @(6 * 60 * 60),
        @"RunAtLoad": @NO,
        @"StandardOutPath": @"/var/mobile/Library/CMCCLedger/daemon.log",
        @"StandardErrorPath": @"/var/mobile/Library/CMCCLedger/daemon.err",
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                              format:NSPropertyListXMLFormat_v1_0
                                                             options:0
                                                               error:error];
    if (!data) {
        return NO;
    }
    return [data writeToFile:[self plistPath] atomically:YES];
}

+ (BOOL)uninstallWithError:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:[self plistPath]]) {
        if (![fm removeItemAtPath:[self plistPath] error:error]) {
            return NO;
        }
    }
    if ([fm fileExistsAtPath:[self scriptPath]]) {
        [fm removeItemAtPath:[self scriptPath] error:nil];
    }
    return YES;
}

@end

#import "LaunchDaemon.h"
#import "SharedCapture.h"

static NSString *const kPlistPath = @"/Library/LaunchDaemons/com.dsh.cmcc-ledger.refresh.plist";
static NSString *const kScriptPath = @"/var/mobile/Library/CMCCLedger/refresh.sh";

@implementation LaunchDaemon

+ (BOOL)isInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:kPlistPath];
}

/// 生成重放脚本：读 sources.plist 里每个 URL，用保存的 cookie.txt 逐个 curl，
/// 把响应体写到 captures/ 下，App 打开时解析。
+ (NSString *)scriptBody {
    return @"#!/bin/sh\n"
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
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm isWritableFileAtPath:@"/Library/LaunchDaemons"]) {
        if (error) {
            *error = [NSError errorWithDomain:@"CMCCLedger" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"没有写入 /Library/LaunchDaemons 的权限"}];
        }
        return NO;
    }

    NSString *script = [self scriptBody];
    [script writeToFile:kScriptPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0755}
                                     ofItemAtPath:kScriptPath error:nil];

    NSDictionary *plist = @{
        @"Label": @"com.dsh.cmcc-ledger.refresh",
        @"ProgramArguments": @[@"/bin/sh", kScriptPath],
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
    return [data writeToFile:kPlistPath atomically:YES];
}

+ (BOOL)uninstallWithError:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:kPlistPath]) {
        if (![fm removeItemAtPath:kPlistPath error:error]) {
            return NO;
        }
    }
    if ([fm fileExistsAtPath:kScriptPath]) {
        [fm removeItemAtPath:kScriptPath error:nil];
    }
    return YES;
}

@end

#import "AppDelegate.h"
#import "LedgerViewController.h"
#import "LedgerStore.h"
#import "SourceReplayer.h"
#import "NetworkAccess.h"
#import <BackgroundTasks/BackgroundTasks.h>

static NSString *const kRefreshTaskID = @"com.dsh.cmcc-ledger.refresh";

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // 越狱安装的 App 默认没有数据访问权限，先打开本 bundle 的网络策略。
    NSLog(@"[CMCCLedger] network: %@", [NetworkAccess allowNetworkAccess] ?: @"already allowed");

    // 启动时先吃掉后台抓到的抓取文件。
    [[LedgerStore shared] ingestSharedCaptures];

    if (@available(iOS 13.0, *)) {
        [[BGTaskScheduler sharedScheduler] registerForTaskWithIdentifier:kRefreshTaskID
                                                              usingQueue:nil
                                                           launchHandler:^(BGTask *task) {
            [self handleAppRefresh:(BGAppRefreshTask *)task];
        }];
    }

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    LedgerViewController *root = [[LedgerViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    if (@available(iOS 13.0, *)) {
        BGAppRefreshTaskRequest *request = [[BGAppRefreshTaskRequest alloc] initWithIdentifier:kRefreshTaskID];
        request.earliestBeginDate = [NSDate dateWithTimeIntervalSinceNow:6 * 60 * 60];
        NSError *error = nil;
        [[BGTaskScheduler sharedScheduler] submitTaskRequest:request error:&error];
        if (error) {
            NSLog(@"[CMCCLedger] BGTask submit failed: %@", error);
        }
    }
}

- (void)handleAppRefresh:(BGAppRefreshTask *)task {
    task.expirationHandler = ^{};
    if ([SourceReplayer sourceCount] > 0) {
        [SourceReplayer replayAllWithCompletion:^(NSInteger replayed, NSInteger succeeded) {
            [[LedgerStore shared] ingestSharedCaptures];
            [task setTaskCompletedWithSuccess:succeeded > 0];
        }];
    } else {
        [[LedgerStore shared] ingestSharedCaptures];
        [task setTaskCompletedWithSuccess:YES];
    }
}

@end

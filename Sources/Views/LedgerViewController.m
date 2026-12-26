#import "LedgerViewController.h"
#import <math.h>
#import "LedgerStore.h"
#import "Models.h"
#import "CMCCWebViewController.h"
#import "DetailViewController.h"
#import "SourceReplayer.h"
#import "SharedCapture.h"
#import "LaunchDaemon.h"

@implementation LedgerViewController {
    NSArray<MonthlySummary *> *_summaries;
    NSArray<CouponRecord *> *_records;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"移动权益账本";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"采集"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openCapture)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"更多"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(showMore)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.refreshControl = [[UIRefreshControl alloc] init];
    [self.refreshControl addTarget:self action:@selector(pullToRefresh) forControlEvents:UIControlEventValueChanged];
    [self reloadData];

    // 打开即看：如果之前采集过，启动时静默重放一次数据源。
    if ([SourceReplayer sourceCount] > 0) {
        [self silentRefresh];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadData];
}

- (void)reloadData {
    LedgerStore *store = [LedgerStore shared];
    [store ingestSharedCaptures];
    _records = [store records];
    _summaries = [store monthlySummaries];
    [self.tableView reloadData];
}

- (void)refresh {
    [self silentRefresh];
}

- (void)pullToRefresh {
    [self silentRefresh];
}

/// 静默刷新：用持久化 Cookie 重放已知数据源，再解析。
- (void)silentRefresh {
    if ([SourceReplayer sourceCount] == 0) {
        [self.refreshControl endRefreshing];
        [self reloadData];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [SourceReplayer replayAllWithCompletion:^(NSInteger replayed, NSInteger succeeded) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf reloadData];
        [strongSelf.refreshControl endRefreshing];
        if (succeeded == 0) {
            // Cookie 可能过期：提示重新登录采集一次。
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"刷新失败"
                                                                           message:@"登录态可能已过期，请点「采集」重新登录一次。"
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
            [strongSelf presentViewController:alert animated:YES completion:nil];
        }
    }];
}

- (void)openCapture {
    CMCCWebViewController *web = [[CMCCWebViewController alloc] init];
    __weak typeof(self) weakSelf = self;
    web.onCapture = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf reloadData];
        });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:web];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 更多菜单

- (void)showMore {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"立即刷新" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self silentRefresh];
    }]];
    NSString *daemonTitle = [LaunchDaemon isInstalled] ? @"关闭后台定时刷新" : @"开启后台定时刷新（每6小时）";
    [sheet addAction:[UIAlertAction actionWithTitle:daemonTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self toggleDaemon];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"导出 CSV 到共享目录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self exportCSV];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"清空全部数据" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"清空全部数据？"
                                                                         message:@"历史记录会全部删除，无法恢复。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [[LedgerStore shared] clearAll];
            [self reloadData];
        }]];
        [self presentViewController:confirm animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad) {
        sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)toggleDaemon {
    NSError *error = nil;
    BOOL ok = [LaunchDaemon isInstalled] ? [LaunchDaemon uninstallWithError:&error]
                                         : [LaunchDaemon installWithError:&error];
    NSString *title = ok ? ([LaunchDaemon isInstalled] ? @"后台刷新已开启" : @"后台刷新已关闭")
                         : @"操作失败";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:ok ? nil : error.localizedDescription
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)exportCSV {
    NSMutableString *csv = [NSMutableString stringWithString:@"\uFEFF领取时间,名称,类型,面额/流量,状态,来源\n"];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    for (CouponRecord *record in _records) {
        NSString *time = record.claimTime ? [formatter stringFromDate:record.claimTime] : @"";
        NSString *value = record.kind == RecordKindFee
                              ? [NSString stringWithFormat:@"%.2f元", record.amountFen / 100.0]
                              : (record.kind == RecordKindTraffic
                                     ? [NSString stringWithFormat:@"%.0fMB", record.trafficMB]
                                     : @"");
        [csv appendFormat:@"%@,%@,%@,%@,%@,%@\n",
                          time,
                          record.name ?: @"",
                          [record kindText],
                          value,
                          [record stateText],
                          record.source ?: @""];
    }
    NSString *path = [[SharedCapture sharedDirectory] stringByAppendingPathComponent:@"ledger-export.csv"];
    NSError *error = nil;
    [csv writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:error ? @"导出失败" : @"已导出"
                                                                   message:error ? error.localizedDescription : path
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 汇总数字

- (double)totalFeeFen {
    double total = 0;
    for (CouponRecord *record in _records) {
        if (record.kind == RecordKindFee) total += record.amountFen;
    }
    return total;
}

- (double)totalTrafficMB {
    double total = 0;
    for (CouponRecord *record in _records) {
        if (record.kind == RecordKindTraffic) total += record.trafficMB;
    }
    return total;
}

- (NSString *)formatFee:(double)fen {
    if (fen <= 0) return @"0 元";
    if (fabs(fen - round(fen)) < 0.001) {
        return [NSString stringWithFormat:@"%.0f 元", fen / 100.0];
    }
    return [NSString stringWithFormat:@"%.2f 元", fen / 100.0];
}

- (NSString *)formatTraffic:(double)mb {
    if (mb <= 0) return @"0 MB";
    if (mb >= 1024.0) {
        return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
    }
    return [NSString stringWithFormat:@"%.0f MB", mb];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    return MAX(_summaries.count, 1);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"累计";
    return @"按月汇总";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1 && _summaries.count == 0) {
        return @"还没有数据。点右上角「采集」，在中国移动页面完成登录并进入卡券/权益页。";
    }
    if (section == 1) {
        LedgerStore *store = [LedgerStore shared];
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm";
        NSString *time = store.lastSyncDate ? [formatter stringFromDate:store.lastSyncDate] : @"从未";
        return [NSString stringWithFormat:@"共 %lu 条记录 · 上次同步 %@", (unsigned long)_records.count, time];
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
    }
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];

    if (indexPath.section == 0) {
        cell.textLabel.text = [NSString stringWithFormat:@"话费券 %@ · 流量 %@",
                                                         [self formatFee:[self totalFeeFen]],
                                                         [self formatTraffic:[self totalTrafficMB]]];
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 条记录", (unsigned long)_records.count];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    if (_summaries.count == 0) {
        cell.textLabel.text = @"暂无数据";
        cell.detailTextLabel.text = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    MonthlySummary *summary = _summaries[indexPath.row];
    cell.textLabel.text = summary.month;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"话费券 %@ · 流量 %@ · %ld 条",
                                                           [self formatFee:summary.feeFen],
                                                           [self formatTraffic:summary.trafficMB],
                                                           (long)summary.count];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 1 || _summaries.count == 0) {
        return;
    }
    MonthlySummary *summary = _summaries[indexPath.row];
    DetailViewController *detail = [[DetailViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    detail.month = summary.month;
    [self.navigationController pushViewController:detail animated:YES];
}

@end

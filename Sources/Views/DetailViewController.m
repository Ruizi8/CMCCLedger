#import "DetailViewController.h"
#import "LedgerStore.h"
#import "Models.h"

@implementation DetailViewController {
    NSArray<CouponRecord *> *_records;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.month ?: @"明细";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    _records = [[LedgerStore shared] recordsInMonth:self.month ?: @""];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _records.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"detail"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"detail"];
    }
    CouponRecord *record = _records[indexPath.row];
    cell.textLabel.text = record.name;
    cell.textLabel.numberOfLines = 0;

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"MM-dd HH:mm";
    NSString *time = record.claimTime ? [formatter stringFromDate:record.claimTime] : @"时间未知";

    NSString *amount = @"";
    if (record.kind == RecordKindFee && record.amountFen > 0) {
        amount = [NSString stringWithFormat:@"%.2f 元 · ", record.amountFen / 100.0];
    } else if (record.kind == RecordKindTraffic && record.trafficMB > 0) {
        amount = record.trafficMB >= 1024.0
                     ? [NSString stringWithFormat:@"%.2f GB · ", record.trafficMB / 1024.0]
                     : [NSString stringWithFormat:@"%.0f MB · ", record.trafficMB];
    }
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@%@ · %@", time, amount, record.kindText, record.stateText];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

@end

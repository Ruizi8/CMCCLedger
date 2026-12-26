#import "LedgerStore.h"
#import "CaptureParser.h"
#import "SharedCapture.h"

@implementation LedgerStore {
    NSMutableDictionary<NSString *, CouponRecord *> *_byID;
    NSDate *_lastSyncDate;
    NSInteger _captureFileCount;
}

+ (instancetype)shared {
    static LedgerStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [[LedgerStore alloc] init]; });
    return store;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _byID = [NSMutableDictionary dictionary];
        [self reload];
    }
    return self;
}

#pragma mark - 路径

- (NSString *)ledgerPath {
    NSString *dir = [SharedCapture sharedDirectory];
    if (dir.length > 0) {
        return [dir stringByAppendingPathComponent:@"ledger.plist"];
    }
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"ledger.plist"];
}

- (NSString *)captureDir {
    return [[SharedCapture sharedDirectory] stringByAppendingPathComponent:@"captures"];
}

#pragma mark - 读写

- (void)reload {
    NSString *path = [self ledgerPath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) {
        return;
    }
    @try {
        id root = [NSKeyedUnarchiver unarchivedObjectOfClasses:
                       [NSSet setWithObjects:[NSArray class], [NSDictionary class], [CouponRecord class], [NSDate class], [NSString class], [NSNumber class], nil]
                                                      fromData:data
                                                         error:nil];
        if (!root) {
            root = [NSKeyedUnarchiver unarchiveObjectWithFile:path];
        }
        if ([root isKindOfClass:[NSDictionary class]]) {
            NSDictionary *dict = (NSDictionary *)root;
            NSArray *records = dict[@"records"];
            _lastSyncDate = dict[@"lastSync"];
            _byID = [NSMutableDictionary dictionary];
            for (CouponRecord *record in records) {
                if ([record isKindOfClass:[CouponRecord class]] && record.recordID.length > 0) {
                    _byID[record.recordID] = record;
                }
            }
        }
    } @catch (NSException *exception) {
        NSLog(@"[CMCCLedger] reload failed: %@", exception);
    }
}

- (void)save {
    NSString *path = [self ledgerPath];
    NSDictionary *dict = @{
        @"records": [_byID allValues] ?: @[],
        @"lastSync": _lastSyncDate ?: [NSDate date],
    };
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:dict
                                         requiringSecureCoding:NO
                                                         error:&error];
    if (data) {
        [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        [data writeToFile:path atomically:YES];
    } else {
        NSLog(@"[CMCCLedger] archive failed: %@", error);
    }
}

#pragma mark - 合并

- (NSInteger)ingestRecords:(NSArray<CouponRecord *> *)records {
    NSInteger added = 0;
    for (CouponRecord *incoming in records) {
        if (![incoming isKindOfClass:[CouponRecord class]] || incoming.recordID.length == 0) {
            continue;
        }
        CouponRecord *existing = _byID[incoming.recordID];
        if (!existing) {
            _byID[incoming.recordID] = incoming;
            added++;
            continue;
        }
        // 同一条记录再次出现：用更完整的字段覆盖，状态以最新为准。
        if (incoming.name.length > 0) existing.name = incoming.name;
        if (incoming.amountFen > 0) existing.amountFen = incoming.amountFen;
        if (incoming.trafficMB > 0) existing.trafficMB = incoming.trafficMB;
        if (incoming.kind != RecordKindUnknown) existing.kind = incoming.kind;
        if (incoming.state != RecordStateUnknown) existing.state = incoming.state;
        if (incoming.stateRaw.length > 0) existing.stateRaw = incoming.stateRaw;
        if (incoming.claimTime && !existing.claimTime) existing.claimTime = incoming.claimTime;
        if (incoming.expireTime) existing.expireTime = incoming.expireTime;
        if (incoming.source.length > 0) existing.source = incoming.source;
        if (incoming.rawAmount.length > 0) existing.rawAmount = incoming.rawAmount;
        if (incoming.rawAmountKey.length > 0) existing.rawAmountKey = incoming.rawAmountKey;
    }
    if (added > 0 || records.count > 0) {
        _lastSyncDate = [NSDate date];
        [self save];
    }
    return added;
}

- (NSInteger)ingestSharedCaptures {
    NSString *dir = [self captureDir];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    if (files.count == 0) {
        return 0;
    }
    NSInteger added = 0;
    for (NSString *file in files) {
        if (![file.pathExtension isEqualToString:@"json"]) {
            continue;
        }
        NSString *path = [dir stringByAppendingPathComponent:file];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) {
            continue;
        }
        id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![root isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSString *body = root[@"body"];
        NSString *url = root[@"url"] ?: @"";
        if (![body isKindOfClass:[NSString class]]) {
            body = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:root options:0 error:nil]
                                         encoding:NSUTF8StringEncoding];
        }
        NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
        id json = [CaptureParser JSONObjectFromData:bodyData];
        if (!json) {
            continue;
        }
        NSArray<CouponRecord *> *records = [CaptureParser recordsFromJSONObject:json sourceURL:url];
        added += [self ingestRecords:records];
        // 处理过的抓取文件改名归档，避免重复解析。
        NSString *done = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"done"];
        [[NSFileManager defaultManager] moveItemAtPath:path toPath:done error:nil];
    }
    _captureFileCount = files.count;
    return added;
}

#pragma mark - 查询

- (NSArray<CouponRecord *> *)records {
    return [[_byID allValues] sortedArrayUsingComparator:^NSComparisonResult(CouponRecord *a, CouponRecord *b) {
        NSDate *da = a.claimTime ?: [NSDate distantPast];
        NSDate *db = b.claimTime ?: [NSDate distantPast];
        return [db compare:da];
    }];
}

- (NSDate *)lastSyncDate {
    return _lastSyncDate;
}

- (NSInteger)captureFileCount {
    return _captureFileCount;
}

- (NSString *)monthKeyForDate:(NSDate *)date {
    if (!date) {
        return @"未知";
    }
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyy-MM";
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    @synchronized (formatter) {
        return [formatter stringFromDate:date];
    }
}

- (NSArray<MonthlySummary *> *)monthlySummaries {
    NSMutableDictionary<NSString *, MonthlySummary *> *map = [NSMutableDictionary dictionary];
    for (CouponRecord *record in _byID.allValues) {
        NSString *month = [self monthKeyForDate:record.claimTime];
        MonthlySummary *summary = map[month];
        if (!summary) {
            summary = [[MonthlySummary alloc] init];
            summary.month = month;
            map[month] = summary;
        }
        if (record.kind == RecordKindFee) {
            summary.feeFen += record.amountFen;
        } else if (record.kind == RecordKindTraffic) {
            summary.trafficMB += record.trafficMB;
        }
        summary.count += 1;
    }
    return [map.allValues sortedArrayUsingComparator:^NSComparisonResult(MonthlySummary *a, MonthlySummary *b) {
        return [b.month compare:a.month];
    }];
}

- (NSArray<CouponRecord *> *)recordsInMonth:(NSString *)month {
    NSMutableArray *result = [NSMutableArray array];
    for (CouponRecord *record in [self records]) {
        if ([[self monthKeyForDate:record.claimTime] isEqualToString:month]) {
            [result addObject:record];
        }
    }
    return result;
}

- (void)clearAll {
    [_byID removeAllObjects];
    _lastSyncDate = nil;
    [[NSFileManager defaultManager] removeItemAtPath:[self ledgerPath] error:nil];
    // 同时清掉抓取文件，避免旧的垃圾数据被重新解析回来。
    NSString *dir = [self captureDir];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    for (NSString *f in files) {
        if ([f.pathExtension isEqualToString:@"json"] || [f.pathExtension isEqualToString:@"done"]) {
            [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
        }
    }
}

@end

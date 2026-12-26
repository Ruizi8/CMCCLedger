#import <Foundation/Foundation.h>
#import "Models.h"

/// 账本存储：去重合并、按月汇总、落盘。
@interface LedgerStore : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) NSArray<CouponRecord *> *records;
@property (nonatomic, readonly) NSDate *lastSyncDate;
@property (nonatomic, readonly) NSInteger captureFileCount;

/// 合并一批记录（按 recordID 去重，同 ID 以状态更新的为准）。返回新增条数。
- (NSInteger)ingestRecords:(NSArray<CouponRecord *> *)records;

/// 读取越狱环境下 tweak 落下的抓取文件（/var/mobile/Library/CMCCLedger/captures/*.json）。
- (NSInteger)ingestSharedCaptures;

/// 按月汇总，倒序。
- (NSArray<MonthlySummary *> *)monthlySummaries;

/// 某个 yyyy-MM 下的明细，倒序。
- (NSArray<CouponRecord *> *)recordsInMonth:(NSString *)month;

- (void)clearAll;
- (void)reload;

@end

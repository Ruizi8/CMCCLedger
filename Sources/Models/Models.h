#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, RecordKind) {
    RecordKindFee = 0,      // 话费券
    RecordKindTraffic = 1,  // 流量
    RecordKindUnknown = 2,
};

typedef NS_ENUM(NSInteger, RecordState) {
    RecordStateUnused = 0,   // 未使用 / 可使用
    RecordStateUsed = 1,     // 已使用 / 已兑换
    RecordStateExpired = 2,  // 已过期 / 已失效
    RecordStateUnknown = 3,
};

/// 一条卡券/权益记录（来自账号接口的真实返回）
@interface CouponRecord : NSObject <NSCoding>

@property (nonatomic, copy) NSString *recordID;      // 去重主键
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) RecordKind kind;
@property (nonatomic, assign) double amountFen;      // 话费券面额，单位分
@property (nonatomic, assign) double trafficMB;      // 流量，单位 MB
@property (nonatomic, assign) RecordState state;
@property (nonatomic, copy) NSString *stateRaw;      // 接口原始状态文本
@property (nonatomic, strong) NSDate *claimTime;     // 领取时间
@property (nonatomic, strong) NSDate *expireTime;    // 失效时间
@property (nonatomic, copy) NSString *source;        // 来源接口 URL
@property (nonatomic, copy) NSString *rawAmount;     // 接口原始面额文本，便于核对
@property (nonatomic, copy) NSString *rawAmountKey;  // 面额字段名

- (NSString *)kindText;
- (NSString *)stateText;
@end

/// 按月汇总
@interface MonthlySummary : NSObject
@property (nonatomic, copy) NSString *month;   // yyyy-MM
@property (nonatomic, assign) double feeFen;
@property (nonatomic, assign) double trafficMB;
@property (nonatomic, assign) NSInteger count;
@end

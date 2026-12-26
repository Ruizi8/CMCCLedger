#import "Models.h"

@implementation CouponRecord

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.recordID forKey:@"recordID"];
    [coder encodeObject:self.name forKey:@"name"];
    [coder encodeInteger:self.kind forKey:@"kind"];
    [coder encodeDouble:self.amountFen forKey:@"amountFen"];
    [coder encodeDouble:self.trafficMB forKey:@"trafficMB"];
    [coder encodeInteger:self.state forKey:@"state"];
    [coder encodeObject:self.stateRaw forKey:@"stateRaw"];
    [coder encodeObject:self.claimTime forKey:@"claimTime"];
    [coder encodeObject:self.expireTime forKey:@"expireTime"];
    [coder encodeObject:self.source forKey:@"source"];
    [coder encodeObject:self.rawAmount forKey:@"rawAmount"];
    [coder encodeObject:self.rawAmountKey forKey:@"rawAmountKey"];
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (self) {
        _recordID = [[coder decodeObjectForKey:@"recordID"] copy];
        _name = [[coder decodeObjectForKey:@"name"] copy];
        _kind = [coder decodeIntegerForKey:@"kind"];
        _amountFen = [coder decodeDoubleForKey:@"amountFen"];
        _trafficMB = [coder decodeDoubleForKey:@"trafficMB"];
        _state = [coder decodeIntegerForKey:@"state"];
        _stateRaw = [[coder decodeObjectForKey:@"stateRaw"] copy];
        _claimTime = [coder decodeObjectForKey:@"claimTime"];
        _expireTime = [coder decodeObjectForKey:@"expireTime"];
        _source = [[coder decodeObjectForKey:@"source"] copy];
        _rawAmount = [[coder decodeObjectForKey:@"rawAmount"] copy];
        _rawAmountKey = [[coder decodeObjectForKey:@"rawAmountKey"] copy];
    }
    return self;
}

- (NSString *)kindText {
    switch (self.kind) {
        case RecordKindFee: return @"话费券";
        case RecordKindTraffic: return @"流量";
        default: return @"其他";
    }
}

- (NSString *)stateText {
    if (self.stateRaw.length > 0) {
        return self.stateRaw;
    }
    switch (self.state) {
        case RecordStateUnused: return @"未使用";
        case RecordStateUsed: return @"已使用";
        case RecordStateExpired: return @"已过期";
        default: return @"未知";
    }
}

@end

@implementation MonthlySummary
@end

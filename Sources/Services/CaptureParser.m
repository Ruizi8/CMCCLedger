#import "CaptureParser.h"

/// 字段名关键字（小写匹配）
static NSArray<NSString *> *kIDKeys(void) {
    return @[@"id", @"couponid", @"cardid", @"voucherid", @"orderid", @"seqno", @"instid", @"recordid"];
}
static NSArray<NSString *> *kNameKeys(void) {
    return @[@"name", @"title", @"couponname", @"cardname", @"vouchername", @"productname", @"goodsname", @"desc", @"description", @"activityname"];
}
static NSArray<NSString *> *kStateKeys(void) {
    return @[@"status", @"state", @"usestatus", @"cardstatus", @"couponstatus", @"statusdesc", @"statename"];
}
static NSArray<NSString *> *kTimeKeys(void) {
    return @[@"claimtime", @"receivetime", @"gettime", @"createtime", @"collecttime", @"issuedtime", @"starttime", @"begintime", @"effecttime", @"expiretime", @"endtime", @"validend", @"invalidtime", @"expiredtime", @"usetime"];
}
static NSArray<NSString *> *kAmountKeys(void) {
    return @[@"amount", @"value", @"facevalue", @"denomination", @"money", @"fee", @"price", @"balance", @"couponamount", @"discountamount", @"yuan"];
}

static BOOL DSHContainsAny(NSString *haystack, NSArray<NSString *> *needles) {
    NSString *lower = haystack.lowercaseString;
    for (NSString *needle in needles) {
        if ([lower containsString:needle]) return YES;
    }
    return NO;
}

static BOOL DSHLooksLikeRecordDictionary(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]] || dict.count == 0) {
        return NO;
    }
    BOOL hasName = NO, hasState = NO, hasID = NO, hasAmount = NO;
    for (NSString *key in dict.allKeys) {
        if (![key isKindOfClass:[NSString class]]) continue;
        if (DSHContainsAny(key, kNameKeys())) hasName = YES;
        if (DSHContainsAny(key, kStateKeys())) hasState = YES;
        if (DSHContainsAny(key, kIDKeys())) hasID = YES;
        if (DSHContainsAny(key, kAmountKeys())) hasAmount = YES;
    }
    // 必须同时有名称和状态/金额；仅 id+title 的新闻条目不算。
    if (hasName && (hasState || hasAmount)) return YES;
    if (hasID && hasName && hasState) return YES;
    return NO;
}

/// 记录文本必须带卡券/流量语义，排除新闻、公告、菜单等。
static BOOL DSHLooksLikeBenefit(NSString *name) {
    if (name.length == 0) return NO;
    NSString *lower = name.lowercaseString;
    NSArray<NSString *> *keys = @[@"券", @"权益", @"流量", @"话费", @"充值", @"红包", @"礼包",
                                  @"优惠", @"折扣", @"立减", @"话费券", @"流量包", @"流量券",
                                  @"coupon", @"voucher", @"流量包", @"积分"];
    for (NSString *k in keys) {
        if ([lower containsString:k]) return YES;
    }
    return NO;
}

static NSDate *DSHParseDate(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        double number = [value doubleValue];
        // 秒 / 毫秒 时间戳
        if (number > 1000000000000.0) number /= 1000.0;
        if (number > 1000000000.0 && number < 2500000000.0) {
            return [NSDate dateWithTimeIntervalSince1970:number];
        }
        return nil;
    }
    if (![value isKindOfClass:[NSString class]]) {
        return nil;
    }
    NSString *string = [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (string.length == 0) {
        return nil;
    }
    static NSArray<NSString *> *formats;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formats = @[@"yyyy-MM-dd HH:mm:ss", @"yyyy/MM/dd HH:mm:ss", @"yyyy-MM-dd", @"yyyy/MM/dd",
                    @"yyyyMMddHHmmss", @"yyyyMMdd", @"yyyy-MM-dd'T'HH:mm:ssZ"];
    });
    for (NSString *format in formats) {
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = format;
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone localTimeZone];
        NSDate *date = [formatter dateFromString:string];
        if (date) return date;
    }
    return nil;
}

/// 解析面额：返回分。支持 "10元" "10.5" "¥10" "1000分" 以及分/角/元字段。
static double DSHParseAmountFen(NSString *rawValue, NSString *key) {
    if (rawValue.length == 0) return 0;
    NSString *lowerKey = key.lowercaseString;
    BOOL isFen = [lowerKey containsString:@"fen"] || [lowerKey containsString:@"cent"] ||
                 [lowerKey containsString:@"point"] || [lowerKey containsString:@"score"];
    BOOL isJiao = [lowerKey containsString:@"jiao"];
    BOOL isMB = [lowerKey containsString:@"mb"] || [lowerKey containsString:@"flow"] ||
                [lowerKey containsString:@"data"] || [lowerKey containsString:@"traffic"];
    if (isMB) return 0;

    NSString *numberString = rawValue;
    // 抽取第一个数值（含小数）
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"[0-9]+(?:\\.[0-9]+)?" options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:rawValue options:0 range:NSMakeRange(0, rawValue.length)];
    if (!match) return 0;
    numberString = [rawValue substringWithRange:match.range];
    double number = [numberString doubleValue];

    BOOL hasYuan = [rawValue containsString:@"元"] || [rawValue containsString:@"¥"] || [rawValue containsString:@"￥"];
    BOOL hasFen = [rawValue containsString:@"分"];
    if (isFen || hasFen) return number;
    if (isJiao) return number * 10.0;
    if (hasYuan || !isFen) {
        // 字段名里带 yuan/amount/value 且没有“分”字样，按元处理
        return number * 100.0;
    }
    return number;
}

/// 解析流量：返回 MB。支持 "500MB" "1GB" "1024M" "5G"。
static double DSHParseTrafficMB(NSString *rawValue) {
    if (rawValue.length == 0) return 0;
    NSString *upper = rawValue.uppercaseString;
    // 必须带流量单位，否则不认（避免把 "5G-A" 当 5GB）
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"([0-9]+(?:\\.[0-9]+)?)\\s*(GB|G|MB|M)(?![A-Z0-9])" options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:upper options:0 range:NSMakeRange(0, upper.length)];
    if (!match) return 0;
    double number = [[upper substringWithRange:[match rangeAtIndex:1]] doubleValue];
    NSString *unit = [upper substringWithRange:[match rangeAtIndex:2]];
    if ([unit isEqualToString:@"GB"] || [unit isEqualToString:@"G"]) return number * 1024.0;
    return number; // MB
}

static RecordKind DSHClassifyKind(NSString *text) {
    NSString *lower = text.lowercaseString;
    if ([lower containsString:@"流量"] || [lower containsString:@"flow"] || [lower containsString:@"data"] ||
        [lower containsString:@"gb"] || [lower containsString:@"mb"]) {
        return RecordKindTraffic;
    }
    if ([lower containsString:@"话费"] || [lower containsString:@"充值"] || [lower containsString:@"fee"] ||
        [lower containsString:@"yuan"] || [lower containsString:@"元"]) {
        return RecordKindFee;
    }
    return RecordKindUnknown;
}

static RecordState DSHClassifyState(NSString *text) {
    NSString *lower = text.lowercaseString;
    if ([lower containsString:@"已使用"] || [lower containsString:@"已兑换"] || [lower containsString:@"已领取"] ||
        [lower containsString:@"used"] || [lower containsString:@"redeem"]) {
        return RecordStateUsed;
    }
    if ([lower containsString:@"过期"] || [lower containsString:@"失效"] || [lower containsString:@"作废"] ||
        [lower containsString:@"expire"] || [lower containsString:@"invalid"]) {
        return RecordStateExpired;
    }
    if ([lower containsString:@"未使用"] || [lower containsString:@"可使用"] || [lower containsString:@"可用"] ||
        [lower containsString:@"未领取"] || [lower containsString:@"unused"] || [lower containsString:@"available"] ||
        [lower containsString:@"valid"]) {
        return RecordStateUnused;
    }
    return RecordStateUnknown;
}

@implementation CaptureParser

+ (id)JSONObjectFromData:(NSData *)data {
    if (data.length == 0) return nil;
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (root) return root;
    // 兼容 JSONP：callback({...});
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length > 0) {
        NSRange open = [text rangeOfString:@"("];
        NSRange close = [text rangeOfString:@")" options:NSBackwardsSearch];
        if (open.location != NSNotFound && close.location != NSNotFound && close.location > open.location) {
            NSString *inner = [text substringWithRange:NSMakeRange(open.location + 1, close.location - open.location - 1)];
            NSData *innerData = [inner dataUsingEncoding:NSUTF8StringEncoding];
            return [NSJSONSerialization JSONObjectWithData:innerData options:0 error:nil];
        }
    }
    return nil;
}

+ (CouponRecord *)recordFromDictionary:(NSDictionary *)dict sourceURL:(NSString *)url {
    if (![dict isKindOfClass:[NSDictionary class]] || !DSHLooksLikeRecordDictionary(dict)) {
        return nil;
    }

    NSString *identifier = nil;
    NSString *name = nil;
    NSString *stateRaw = nil;
    NSDate *claimTime = nil;
    NSDate *expireTime = nil;
    double amountFen = 0;
    double trafficMB = 0;
    NSString *rawAmount = nil;
    NSString *rawAmountKey = nil;
    RecordKind kind = RecordKindUnknown;

    for (NSString *key in dict.allKeys) {
        if (![key isKindOfClass:[NSString class]]) continue;
        id value = dict[key];
        NSString *lower = key.lowercaseString;

        if (!identifier && DSHContainsAny(lower, kIDKeys())) {
            NSString *stringValue = [value description];
            if (stringValue.length > 0 && ![stringValue isEqualToString:@"(null)"]) {
                identifier = stringValue;
            }
        }
        if (!name && DSHContainsAny(lower, kNameKeys())) {
            if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
                name = value;
            }
        }
        if (DSHContainsAny(lower, kStateKeys())) {
            NSString *stateString = [value description];
            if (stateString.length > 0 && ![stateString isEqualToString:@"(null)"]) {
                if (!stateRaw) stateRaw = stateString;
            }
        }
        if (DSHContainsAny(lower, kTimeKeys())) {
            NSDate *date = DSHParseDate(value);
            if (date) {
                BOOL isExpire = [lower containsString:@"expire"] || [lower containsString:@"end"] ||
                                [lower containsString:@"invalid"] || [lower containsString:@"use"];
                if (isExpire && !expireTime) expireTime = date;
                if (!isExpire && !claimTime) claimTime = date;
            }
        }
        if ([value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]]) {
            NSString *stringValue = [value description];
            if (DSHContainsAny(lower, kAmountKeys()) && amountFen == 0) {
                double parsed = DSHParseAmountFen(stringValue, key);
                if (parsed > 0) {
                    amountFen = parsed;
                    rawAmount = stringValue;
                    rawAmountKey = key;
                }
            }
            if ([lower containsString:@"mb"] || [lower containsString:@"gb"] || [lower containsString:@"flow"] ||
                [lower containsString:@"traffic"] || [lower containsString:@"data"]) {
                if (trafficMB == 0) {
                    double parsed = DSHParseTrafficMB(stringValue);
                    if (parsed > 0) trafficMB = parsed;
                }
            }
        }
    }

    if (name.length == 0 && identifier.length == 0) {
        return nil;
    }
    if (!DSHLooksLikeBenefit(name ?: @"")) {
        return nil;
    }

    // 用名称 + 字段语义判断类型
    NSString *kindText = [NSString stringWithFormat:@"%@ %@", name ?: @"", rawAmountKey ?: @""];
    if (trafficMB > 0) {
        kind = RecordKindTraffic;
    } else if (amountFen > 0) {
        kind = DSHClassifyKind(kindText);
        if (kind == RecordKindUnknown) kind = RecordKindFee;
    } else {
        kind = DSHClassifyKind(name ?: @"");
        if (kind == RecordKindTraffic) {
            trafficMB = DSHParseTrafficMB(name ?: @"");
        }
    }

    CouponRecord *record = [[CouponRecord alloc] init];
    record.recordID = identifier.length > 0 ? identifier : [NSString stringWithFormat:@"%@|%@", name ?: @"", rawAmount ?: @""];
    record.name = name ?: @"未命名权益";
    record.kind = kind;
    record.amountFen = amountFen;
    record.trafficMB = trafficMB;
    record.state = DSHClassifyState(stateRaw ?: @"");
    record.stateRaw = stateRaw;
    record.claimTime = claimTime;
    record.expireTime = expireTime;
    record.source = url;
    record.rawAmount = rawAmount;
    record.rawAmountKey = rawAmountKey;
    return record;
}

+ (void)collectRecords:(NSMutableArray<CouponRecord *> *)out
            fromObject:(id)object
             sourceURL:(NSString *)url
                depth:(NSInteger)depth {
    if (depth > 8 || object == nil) return;
    if ([object isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = object;
        CouponRecord *record = [self recordFromDictionary:dict sourceURL:url];
        if (record) {
            [out addObject:record];
            return; // 已识别为记录，不再下钻它的子字段
        }
        for (id value in dict.allValues) {
            [self collectRecords:out fromObject:value sourceURL:url depth:depth + 1];
        }
    } else if ([object isKindOfClass:[NSArray class]]) {
        for (id value in (NSArray *)object) {
            [self collectRecords:out fromObject:value sourceURL:url depth:depth + 1];
        }
    }
}

+ (NSArray<CouponRecord *> *)recordsFromJSONObject:(id)json sourceURL:(NSString *)url {
    NSMutableArray<CouponRecord *> *records = [NSMutableArray array];
    [self collectRecords:records fromObject:json sourceURL:url depth:0];

    // 同一批里按 recordID 去重
    NSMutableDictionary<NSString *, CouponRecord *> *byID = [NSMutableDictionary dictionary];
    for (CouponRecord *record in records) {
        if (record.recordID.length > 0) byID[record.recordID] = record;
    }
    return byID.allValues;
}

@end

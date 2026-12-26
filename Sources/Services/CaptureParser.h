#import <Foundation/Foundation.h>
#import "Models.h"

/// 把任意卡券接口返回的 JSON 归一化成 CouponRecord。
/// 不依赖固定字段名：按关键字扫描字段，兼容多套接口结构。
@interface CaptureParser : NSObject

+ (id)JSONObjectFromData:(NSData *)data;
+ (NSArray<CouponRecord *> *)recordsFromJSONObject:(id)json sourceURL:(NSString *)url;

/// 单条字典 -> 记录；识别不了返回 nil。
+ (CouponRecord *)recordFromDictionary:(NSDictionary *)dict sourceURL:(NSString *)url;

@end

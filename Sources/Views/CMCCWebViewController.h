#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

/// 内嵌中国移动 H5 的登录/采集页。注入脚本截获 fetch/XHR 的原始响应并回传。
@interface CMCCWebViewController : UIViewController <WKNavigationDelegate, WKScriptMessageHandler>

@property (nonatomic, copy) void (^onCapture)(void);

- (void)loadURLString:(NSString *)urlString;

@end

#import "CMCCWebViewController.h"
#import "SharedCapture.h"
#import "NetworkAccess.h"

/// 注入脚本：在页面加载前挂 fetch / XHR，把请求信息 + 响应原文 post 给 native。
static NSString *const kCaptureJS = @"(function(){\n"
"  try {\n"
"  if (window.__dshHookInstalled) return;\n"
"  window.__dshHookInstalled = true;\n"
"  function post(info, body) {\n"
"    try {\n"
"      if (!body || typeof body !== 'string' || body.length < 20) return;\n"
"      window.webkit.messageHandlers.capture.postMessage({\n"
"        url: String(info.url || ''),\n"
"        method: String(info.method || 'GET'),\n"
"        headers: info.headers || {},\n"
"        requestBody: info.body || '',\n"
"        body: body\n"
"      });\n"
"    } catch (e) {}\n"
"  }\n"
"  function headersToObject(h) {\n"
"    var out = {};\n"
"    try {\n"
"      if (!h) return out;\n"
"      if (h instanceof Headers) { h.forEach(function(v,k){ out[k] = v; }); }\n"
"      else if (Array.isArray(h)) { h.forEach(function(p){ out[p[0]] = p[1]; }); }\n"
"      else if (typeof h === 'object') { for (var k in h) out[k] = h[k]; }\n"
"    } catch (e) {}\n"
"    return out;\n"
"  }\n"
"  var origFetch = window.fetch;\n"
"  if (origFetch) {\n"
"    window.fetch = function(input, init) {\n"
"      var url = (typeof input === 'string') ? input : (input && input.url) || '';\n"
"      var method = (init && init.method) || (input && input.method) || 'GET';\n"
"      var headers = headersToObject((init && init.headers) || (input && input.headers));\n"
"      var reqBody = '';\n"
"      try { if (init && typeof init.body === 'string') reqBody = init.body; } catch (e) {}\n"
"      return origFetch.apply(this, arguments).then(function(resp) {\n"
"        try {\n"
"          var clone = resp.clone();\n"
"          clone.text().then(function(text){ post({url:url, method:method, headers:headers, body:reqBody}, text); }).catch(function(){});\n"
"        } catch (e) {}\n"
"        return resp;\n"
"      });\n"
"    };\n"
"  }\n"
"  var origOpen = XMLHttpRequest.prototype.open;\n"
"  var origSend = XMLHttpRequest.prototype.send;\n"
"  var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;\n"
"  XMLHttpRequest.prototype.open = function(method, url) {\n"
"    this.__dshURL = url;\n"
"    this.__dshMethod = method || 'GET';\n"
"    this.__dshHeaders = {};\n"
"    return origOpen.apply(this, arguments);\n"
"  };\n"
"  XMLHttpRequest.prototype.setRequestHeader = function(k, v) {\n"
"    try { this.__dshHeaders[k] = v; } catch (e) {}\n"
"    return origSetHeader.apply(this, arguments);\n"
"  };\n"
"  XMLHttpRequest.prototype.send = function(body) {\n"
"    var xhr = this;\n"
"    var reqBody = (typeof body === 'string') ? body : '';\n"
"    xhr.addEventListener('load', function() {\n"
"      try {\n"
"        var type = xhr.responseType;\n"
"        if (type === '' || type === 'text') {\n"
"          post({url:xhr.__dshURL, method:xhr.__dshMethod, headers:xhr.__dshHeaders, body:reqBody}, xhr.responseText);\n"
"        } else if (type === 'json' && xhr.response) {\n"
"          post({url:xhr.__dshURL, method:xhr.__dshMethod, headers:xhr.__dshHeaders, body:reqBody}, JSON.stringify(xhr.response));\n"
"        }\n"
"      } catch (e) {}\n"
"    });\n"
"    return origSend.apply(this, arguments);\n"
"  };\n"
"  } catch (e) {}\n"
"})();";

/// 手机 Safari 的 UA，避免 H5 识别出内嵌 WebView 后拒绝渲染。
static NSString *const kMobileSafariUA =
    @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_3 like Mac OS X) AppleWebKit/605.1.15 "
    @"(KHTML, like Gecko) Version/17.3 Mobile/15E148 Safari/604.1";

@implementation CMCCWebViewController {
    WKWebView *_webView;
    UIProgressView *_progressView;
    UILabel *_errorLabel;
    NSString *_currentURL;
    NSString *_networkNote;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    // 越狱安装的 App 默认被 CoreTelephony 拒绝数据访问，所有请求报 -1009 offline。
    // 这里把本 bundle 的蜂窝/Wi-Fi 数据策略设为 always allow。
    _networkNote = [NetworkAccess allowNetworkAccess] ?: @"已允许（无需修改）";
    NSLog(@"[CMCCLedger] network access: %@", _networkNote);

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    // /Applications 下的系统安装没有数据容器，defaultDataStore 不可用；
    // 没有容器时退回内存存储，否则 WebContent 进程拿不到存储而报 offline。
    NSString *homeDir = NSHomeDirectory() ?: @"";
    if ([homeDir containsString:@"/Containers/Data/Application/"]) {
        config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    } else {
        config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    }
    config.preferences.javaScriptCanOpenWindowsAutomatically = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;

    WKUserContentController *controller = config.userContentController;
    WKUserScript *script = [[WKUserScript alloc] initWithSource:kCaptureJS
                                                    injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                 forMainFrameOnly:NO];
    [controller addUserScript:script];
    [controller addScriptMessageHandler:self name:@"capture"];

    _webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    _webView.translatesAutoresizingMaskIntoConstraints = NO;
    _webView.navigationDelegate = self;
    _webView.allowsBackForwardNavigationGestures = YES;
    _webView.customUserAgent = kMobileSafariUA;
    [self.view addSubview:_webView];

    _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    _progressView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_progressView];

    _errorLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _errorLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _errorLabel.numberOfLines = 0;
    _errorLabel.textAlignment = NSTextAlignmentCenter;
    _errorLabel.font = [UIFont systemFontOfSize:14];
    _errorLabel.textColor = [UIColor secondaryLabelColor];
    _errorLabel.hidden = YES;
    [self.view addSubview:_errorLabel];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                      target:self
                                                      action:@selector(reloadTapped)];

    // 底部工具条：几个常用入口 + 打开系统 Safari
    UIBarButtonItem *home = [[UIBarButtonItem alloc] initWithTitle:@"官网"
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(openHome)];
    UIBarButtonItem *wap = [[UIBarButtonItem alloc] initWithTitle:@"触屏版"
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(openWap)];
    UIBarButtonItem *addr = [[UIBarButtonItem alloc] initWithTitle:@"地址"
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(enterAddress)];
    UIBarButtonItem *caps = [[UIBarButtonItem alloc] initWithTitle:@"抓包"
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(showCaptures)];
    UIBarButtonItem *safari = [[UIBarButtonItem alloc] initWithTitle:@"Safari"
                                                               style:UIBarButtonItemStylePlain
                                                              target:self
                                                              action:@selector(openInSafari)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
                                                                          target:nil
                                                                          action:nil];
    self.toolbarItems = @[home, wap, addr, caps, flex, safari];
    self.navigationController.toolbarHidden = NO;

    [NSLayoutConstraint activateConstraints:@[
        [_webView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_progressView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_progressView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_progressView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_errorLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_errorLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_errorLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [_errorLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
    ]];

    [_webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];
    [self loadURLString:@"https://wap.10086.cn/"];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.toolbarHidden = NO;
}

- (void)dealloc {
    @try {
        [_webView removeObserver:self forKeyPath:@"estimatedProgress"];
    } @catch (NSException *exception) {}
    [_webView.configuration.userContentController removeScriptMessageHandlerForName:@"capture"];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        _progressView.progress = _webView.estimatedProgress;
        _progressView.hidden = _webView.estimatedProgress >= 1.0;
    }
}

#pragma mark - 导航

- (void)loadURLString:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    _currentURL = urlString;
    _errorLabel.hidden = YES;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:20.0];
    [request setValue:kMobileSafariUA forHTTPHeaderField:@"User-Agent"];
    [_webView loadRequest:request];
}

- (void)openHome { [self loadURLString:@"https://www.10086.cn/"]; }
- (void)openWap { [self loadURLString:@"https://wap.10086.cn/"]; }

- (void)showCaptures {
    NSString *dir = [SharedCapture captureDirectory];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray<NSString *> *jsonFiles = [NSMutableArray array];
    for (NSString *f in files) {
        if ([f.pathExtension isEqualToString:@"json"]) [jsonFiles addObject:f];
    }
    [jsonFiles sortUsingSelector:@selector(compare:)];
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"目录：%@\n共 %lu 个抓取文件\n\n", dir, (unsigned long)jsonFiles.count];
    NSInteger limit = MIN((NSInteger)jsonFiles.count, 20);
    for (NSInteger i = jsonFiles.count - limit; i < (NSInteger)jsonFiles.count; i++) {
        NSString *path = [dir stringByAppendingPathComponent:jsonFiles[i]];
        NSData *data = [NSData dataWithContentsOfFile:path];
        id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *url = [root isKindOfClass:[NSDictionary class]] ? root[@"url"] : @"?";
        NSNumber *at = [root isKindOfClass:[NSDictionary class]] ? root[@"capturedAt"] : nil;
        NSString *body = [root isKindOfClass:[NSDictionary class]] ? [root[@"body"] description] : @"";
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"HH:mm:ss";
        NSString *when = at ? [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:[at doubleValue]]] : @"?";
        [text appendFormat:@"%@  %@\n%@\n\n", when, url ?: @"?",
                                body.length > 120 ? [body substringToIndex:120] : body];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"抓包结果"
                                                                   message:text
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)enterAddress {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"打开地址"
                                                                   message:@"输入中国移动卡券/权益页面的完整网址"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"https://...";
        field.text = self->_currentURL ?: @"";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *text = alert.textFields.firstObject.text;
        text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length > 0 && ![text hasPrefix:@"http"]) {
            text = [@"https://" stringByAppendingString:text];
        }
        if (text.length > 0) [self loadURLString:text];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

/// 用原生 NSURLSession 探测网络，区分「WebView 被沙箱拦」还是「App 整体没网」。
- (void)probeNativeNetwork:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:10.0];
    [request setValue:kMobileSafariUA forHTTPHeaderField:@"User-Agent"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request
                                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSString *msg;
        if (error) {
            msg = [NSString stringWithFormat:@"原生网络探测失败：%@ (code %ld)", error.localizedDescription, (long)error.code];
        } else {
            msg = [NSString stringWithFormat:@"原生网络探测成功：HTTP %ld，%lu 字节", (long)http.statusCode, (unsigned long)data.length];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showError:[NSString stringWithFormat:@"%@\n%@\n\nWebView 错误：%@", msg, urlString, self->_errorLabel.text ?: @""]];
        });
    }] resume];
}

- (void)openInSafari {
    NSURL *url = [NSURL URLWithString:_currentURL ?: @"https://wap.10086.cn/"];
    if (url) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

- (void)reloadTapped {
    if (_currentURL.length > 0) {
        [self loadURLString:_currentURL];
    } else {
        [_webView reload];
    }
}

- (void)showError:(NSString *)message {
    _errorLabel.text = message;
    _errorLabel.hidden = (message.length == 0);
}

#pragma mark - WKScriptMessageHandler

- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"capture"]) {
        return;
    }
    id payload = message.body;
    if (![payload isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSString *body = [payload[@"body"] description] ?: @"";
    NSDictionary *requestInfo = @{
        @"url": [payload[@"url"] description] ?: @"",
        @"method": [payload[@"method"] description] ?: @"GET",
        @"headers": payload[@"headers"] ?: @{},
        @"requestBody": [payload[@"requestBody"] description] ?: @"",
    };
    if ([SharedCapture writeCapture:requestInfo responseBody:body]) {
        if (self.onCapture) {
            dispatch_async(dispatch_get_main_queue(), self.onCapture);
        }
    }
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    [self showError:nil];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.title = webView.title.length > 0 ? webView.title : @"中国移动";
    [self showError:nil];
    NSLog(@"[CMCCLedger] loaded %@ title=%@", webView.URL.absoluteString, webView.title);
}

- (void)webView:(WKWebView *)webView
    didFailProvisionalNavigation:(WKNavigation *)navigation
                       withError:(NSError *)error {
    NSLog(@"[CMCCLedger] provisional failure: %@", error);
    NSString *text = [NSString stringWithFormat:@"加载失败：%@\n%@\n点右上角刷新重试，或点底部 Safari 用系统浏览器打开。\n\n诊断：\nHome=%@\nBundle=%@\nDataStore=%@\nNet=%@",
                                                error.localizedDescription,
                                                _currentURL ?: @"",
                                                NSHomeDirectory() ?: @"?",
                                                NSBundle.mainBundle.bundlePath ?: @"?",
                                                [WKWebsiteDataStore defaultDataStore] == _webView.configuration.websiteDataStore ? @"persistent" : @"nonPersistent",
                                                _networkNote ?: @"?"];
    [self showError:text];
    [self probeNativeNetwork:_currentURL];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"[CMCCLedger] navigation failure: %@", error);
    // -999 是用户主动取消，忽略
    if (error.code == NSURLErrorCancelled) return;
    [self showError:[NSString stringWithFormat:@"加载失败：%@", error.localizedDescription]];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    NSLog(@"[CMCCLedger] web content process terminated, reloading");
    [webView reload];
}

@end

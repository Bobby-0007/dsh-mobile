#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

static NSString *DocsDir(void) {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

@class Bridge;

@interface WebVC : UIViewController
- (instancetype)initWithURL:(NSURL *)url bridge:(id)bridge;
@end

#pragma mark - Bridge

@interface Bridge : NSObject <WKScriptMessageHandler, UIDocumentPickerDelegate>
@property (nonatomic, weak) WKWebView *web;
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, copy) NSString *pickMid;
@end

@implementation Bridge

- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *msg = message.body;
    NSString *mid = [NSString stringWithFormat:@"%@", msg[@"id"] ?: @""];
    NSString *op = [NSString stringWithFormat:@"%@", msg[@"op"] ?: @""];
    id args = msg[@"args"] ?: @{};
    if (![args isKindOfClass:[NSDictionary class]]) args = @{};

    if ([op isEqualToString:@"http"])       { [self opHttp:mid args:args]; return; }
    if ([op isEqualToString:@"pick"])       { [self opPick:mid]; return; }
    if ([op isEqualToString:@"defaults.get"]) { [self reply:mid ok:[self defaultsGet:args[@"key"]]]; return; }
    if ([op isEqualToString:@"defaults.set"]) { [self defaultsSet:args[@"key"] value:args[@"value"]]; [self reply:mid ok:@YES]; return; }
    if ([op isEqualToString:@"fs.list"])    { [self reply:mid ok:[self fsList:args[@"path"]]]; return; }
    if ([op isEqualToString:@"fs.read"])    { [self reply:mid ok:[self fsRead:args[@"path"]]]; return; }
    if ([op isEqualToString:@"fs.write"])   { [self reply:mid ok:[self fsWrite:args[@"path"] data:args[@"data"]]]; return; }
    if ([op isEqualToString:@"share"])      { [self opShare:args[@"text"]]; [self reply:mid ok:@YES]; return; }
    if ([op isEqualToString:@"openurl"])    { [self opOpenURL:args[@"url"]]; [self reply:mid ok:@YES]; return; }
    if ([op isEqualToString:@"closeurl"])   { [self opCloseURL]; [self reply:mid ok:@YES]; return; }
    if ([op isEqualToString:@"info"])       { [self reply:mid ok:[self info]]; return; }
    [self replyErr:mid msg:[NSString stringWithFormat:@"unknown op %@", op]];
}

- (void)opPick:(NSString *)mid {
    self.pickMid = mid;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    UIDocumentPickerViewController *p =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.item"]
                                                              inMode:UIDocumentPickerModeImport];
#pragma clang diagnostic pop
    p.delegate = self;
    p.allowsMultipleSelection = NO;
    UIViewController *host = [self topMost];
    if (!host) { if (mid) [self replyErr:mid msg:@"无法打开文件选择器"]; return; }
    [host presentViewController:p animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *mid = self.pickMid;
    self.pickMid = nil;
    NSURL *u = urls.firstObject;
    if (!u) { if (mid) [self replyErr:mid msg:@"未选择文件"]; return; }
    BOOL scoped = [u startAccessingSecurityScopedResource];
    NSData *d = [NSData dataWithContentsOfURL:u];
    if (scoped) [u stopAccessingSecurityScopedResource];
    if (!d) { if (mid) [self replyErr:mid msg:@"读取文件失败"]; return; }
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    r[@"name"] = u.lastPathComponent ?: @"file";
    r[@"size"] = @(d.length);
    if (d.length <= 3 * 1024 * 1024) r[@"b64"] = [d base64EncodedStringWithOptions:0];
    if (mid) [self reply:mid ok:r];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)c {
    NSString *mid = self.pickMid;
    self.pickMid = nil;
    if (mid) [self replyErr:mid msg:@"已取消"];
}

- (void)reply:(NSString *)mid ok:(id)result {    NSDictionary *env = @{@"id": mid ?: @"", @"ok": result ?: [NSNull null]};
    NSData *d = [NSJSONSerialization dataWithJSONObject:env options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__dshResolve && window.__dshResolve(%@);", json];
    dispatch_async(dispatch_get_main_queue(), ^{ [self.web evaluateJavaScript:js completionHandler:nil]; });
}

- (void)replyErr:(NSString *)mid msg:(NSString *)m {
    NSDictionary *env = @{@"id": mid ?: @"", @"err": m ?: @"error"};
    NSData *d = [NSJSONSerialization dataWithJSONObject:env options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    NSString *js = [NSString stringWithFormat:@"window.__dshResolve && window.__dshResolve(%@);", json];
    dispatch_async(dispatch_get_main_queue(), ^{ [self.web evaluateJavaScript:js completionHandler:nil]; });
}

#pragma mark http

- (void)opHttp:(NSString *)mid args:(NSDictionary *)a {
    NSString *urlStr = a[@"url"];
    if (![urlStr isKindOfClass:[NSString class]] || urlStr.length == 0) { [self replyErr:mid msg:@"url required"]; return; }
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { [self replyErr:mid msg:@"bad url"]; return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    NSString *method = [a[@"method"] isKindOfClass:[NSString class]] ? a[@"method"] : @"GET";
    req.HTTPMethod = [method uppercaseString];
    double t = [a[@"timeout"] doubleValue];
    req.timeoutInterval = t > 0 ? t : 60.0;

    NSDictionary *hdrs = a[@"headers"];
    if ([hdrs isKindOfClass:[NSDictionary class]]) {
        for (NSString *k in hdrs) [req setValue:hdrs[k] forHTTPHeaderField:k];
    }
    id body = a[@"body"];
    if ([body isKindOfClass:[NSString class]]) {
        req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
        if (!hdrs[@"Content-Type"]) [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = req.timeoutInterval;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [session finishTasksAndInvalidate];
        if (err) { [self replyErr:mid msg:[NSString stringWithFormat:@"%@ (%ld)", err.localizedDescription, (long)err.code]]; return; }
        NSInteger code = 0;
        NSString *ctype = @"";
        if ([resp isKindOfClass:[NSHTTPURLResponse class]]) {
            code = ((NSHTTPURLResponse *)resp).statusCode;
            ctype = ((NSHTTPURLResponse *)resp).allHeaderFields[@"Content-Type"] ?: @"";
        }
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        out[@"status"] = @(code);
        out[@"contentType"] = ctype;
        if (text) out[@"text"] = text;
        else out[@"b64"] = [data base64EncodedStringWithOptions:0];
        [self reply:mid ok:out];
    }] resume];
}

#pragma mark defaults

- (id)defaultsGet:(id)key {
    if (![key isKindOfClass:[NSString class]] || [key length] == 0) return [NSNull null];
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return v ?: [NSNull null];
}

- (void)defaultsSet:(id)key value:(id)value {
    if (![key isKindOfClass:[NSString class]] || [key length] == 0) return;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (value == nil || value == [NSNull null]) [d removeObjectForKey:key];
    else [d setObject:value forKey:key];
    [d synchronize];
}

#pragma mark fs

- (NSString *)abs:(NSString *)rel {
    if (![rel isKindOfClass:[NSString class]]) return DocsDir();
    NSString *p = [rel stringByStandardizingPath];
    while ([p hasPrefix:@"/"]) p = [p substringFromIndex:1];
    if ([p hasPrefix:@".."]) p = @"";
    return [DocsDir() stringByAppendingPathComponent:p];
}

- (id)fsList:(id)rel {
    NSError *e = nil;
    NSString *dir = [self abs:rel];
    NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:&e];
    if (!items) return @{@"error": e.localizedDescription ?: @"list failed"};
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *name in items) {
        NSString *full = [dir stringByAppendingPathComponent:name];
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:full error:nil];
        [out addObject:@{
            @"name": name,
            @"size": attr[NSFileSize] ?: @0,
            @"dir": @([attr[NSFileType] isEqualToString:NSFileTypeDirectory])
        }];
    }
    return out;
}

- (id)fsRead:(id)rel {
    NSString *p = [self abs:rel];
    NSData *d = [NSData dataWithContentsOfFile:p];
    if (!d) return @{@"error": @"read failed"};
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (s) return @{@"text": s, @"size": @(d.length)};
    return @{@"b64": [d base64EncodedStringWithOptions:0], @"size": @(d.length)};
}

- (id)fsWrite:(id)rel data:(id)data {
    if (![data isKindOfClass:[NSString class]]) return @{@"error": @"data required"};
    NSString *p = [self abs:rel];
    [[NSFileManager defaultManager] createDirectoryAtPath:[p stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *out = nil;
    if ([data hasPrefix:@"data:"] || [data length] % 4 == 0) out = [[NSData alloc] initWithBase64EncodedString:data options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!out) out = [data dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok = [out writeToFile:p atomically:YES];
    return @{@"ok": @(ok), @"path": p, @"size": @(out.length)};
}

#pragma mark misc

- (id)info {
    UIDevice *d = [UIDevice currentDevice];
    return @{
        @"model": d.model ?: @"",
        @"name": d.name ?: @"",
        @"system": [NSString stringWithFormat:@"%@ %@", d.systemName ?: @"", d.systemVersion ?: @""],
        @"docs": DocsDir() ?: @""
    };
}

- (void)opShare:(id)text {
    if (![text isKindOfClass:[NSString class]]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
        UIViewController *top = self.host;
        if (!top) return;
        if (vc.popoverPresentationController) {
            vc.popoverPresentationController.sourceView = top.view;
            vc.popoverPresentationController.sourceRect = CGRectMake(top.view.bounds.size.width/2, top.view.bounds.size.height/2, 1, 1);
        }
        [top presentViewController:vc animated:YES completion:nil];
    });
}

- (UIViewController *)topMost {
    UIViewController *vc = self.host;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)opOpenURL:(id)urlStr {
    if (![urlStr isKindOfClass:[NSString class]]) return;
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        WebVC *w = [[WebVC alloc] initWithURL:u bridge:self];
        w.modalPresentationStyle = UIModalPresentationFullScreen;
        [[self topMost] presentViewController:w animated:YES completion:nil];
    });
}

- (void)opCloseURL {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = [self topMost];
        if (top != self.host && top.presentingViewController) [top dismissViewControllerAnimated:YES completion:nil];
    });
}

@end

#pragma mark - WebVC

@implementation WebVC {
    WKWebView *_web;
    NSURL *_url;
    __weak Bridge *_bridge;
}

- (instancetype)initWithURL:(NSURL *)url bridge:(id)bridge {
    if ((self = [super init])) { _url = url; _bridge = bridge; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor whiteColor];

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    _web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:cfg];
    _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _web.allowsBackForwardNavigationGestures = YES;
    [self.view addSubview:_web];
    [_web loadRequest:[NSURLRequest requestWithURL:_url]];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    close.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    close.layer.cornerRadius = 17;
    close.frame = CGRectMake(self.view.bounds.size.width - 78, 52, 62, 34);
    close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [close addTarget:self action:@selector(doClose) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];

    UILabel *bar = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 46)];
    bar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.96];
    bar.textAlignment = NSTextAlignmentCenter;
    bar.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    bar.textColor = [UIColor colorWithWhite:0.11 alpha:1];
    bar.text = @"网页";
    bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:bar];
}

- (void)doClose { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

#pragma mark - AppDelegate

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) Bridge *bridge;
@property (nonatomic, strong) WKWebView *web;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = [UIColor colorWithRed:0.976 green:0.976 blue:0.980 alpha:1.0];

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    Bridge *bridge = [Bridge new];
    bridge.host = root;
    self.bridge = bridge;
    [cfg.userContentController addScriptMessageHandler:bridge name:@"dsh"];

    WKUserScript *shim = [[WKUserScript alloc] initWithSource:
        @"window.__dshSeq=0;window.__dshWait={};"
         "window.__dshResolve=function(env){var w=window.__dshWait[env.id];if(w){delete window.__dshWait[env.id];w(env);}};"
         "window.native=function(op,args){return new Promise(function(res,rej){"
         "var id=String(++window.__dshSeq);window.__dshWait[id]=function(env){"
         "if(env.err)rej(new Error(env.err));else res(env.ok);};"
         "try{window.webkit.messageHandlers.dsh.postMessage({id:id,op:op,args:args||{}});}"
         "catch(e){rej(e);}});};"
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES];
    [cfg.userContentController addUserScript:shim];

    WKWebView *web = [[WKWebView alloc] initWithFrame:root.view.bounds configuration:cfg];
    web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    web.opaque = NO;
    web.backgroundColor = [UIColor clearColor];
    web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    web.scrollView.bounces = NO;
    bridge.web = web;
    self.web = web;
    [root.view addSubview:web];

    NSURL *idx = [[NSBundle mainBundle] URLForResource:@"index" withExtension:@"html"];
    if (idx) [web loadFileURL:idx allowingReadAccessToURL:[idx URLByDeletingLastPathComponent]];
    else {
        NSString *html = @"<meta name=viewport content='width=device-width,initial-scale=1'><body style='font:17px -apple-system;padding:40px'>index.html 缺失</body>";
        [web loadHTMLString:html baseURL:nil];
    }

    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}

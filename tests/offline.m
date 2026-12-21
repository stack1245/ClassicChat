#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <assert.h>

extern void classicchat_install_recovery(void *);

@interface Probe : NSObject <WKURLSchemeHandler, WKNavigationDelegate>
@property(nonatomic) BOOL sawFailure;
@property(nonatomic) BOOL retry;
@property(nonatomic) BOOL done;
@end

@implementation Probe
- (void)webView:(WKWebView *)view startURLSchemeTask:(id<WKURLSchemeTask>)task {
    NSURL *url = task.request.URL;
    NSLog(@"Bundle request %@",url.path);
    BOOL css = [url.path isEqualToString:@"/offline.css"];
    BOOL js = [url.path isEqualToString:@"/offline.js"];
    assert(css || js || [url.path isEqualToString:@"/offline.html"]);
    NSData *data = [NSData dataWithContentsOfFile:[@"ui" stringByAppendingString:url.path]];
    assert(data.length > 0);
    NSURLResponse *response = [[NSURLResponse alloc] initWithURL:url MIMEType:css ? @"text/css" : js ? @"text/javascript" : @"text/html"
        expectedContentLength:data.length textEncodingName:@"UTF-8"];
    [task didReceiveResponse:response];
    [task didReceiveData:data];
    [task didFinish];
}
- (void)webView:(WKWebView *)view stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSLog(@"Navigation policy %@",action.request.URL.host);
    if ([action.request.URL.absoluteString isEqualToString:@"https://chatgpt.com/g/g-test/c/qa-123"]) {
        assert(self.sawFailure && self.retry);
        decide(WKNavigationActionPolicyCancel);
        self.done = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp stop:nil]; [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:YES]; });
        return;
    }
    decide(WKNavigationActionPolicyAllow);
}
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"Navigation failure %@ %ld", error.domain, (long)error.code);
    self.sawFailure = YES;
}
- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation {
    assert([view.URL.absoluteString isEqualToString:@"tauri://localhost/offline.html#/g/g-test/c/qa-123"]);
    [view evaluateJavaScript:@"getComputedStyle(document.body).display === 'grid' && document.querySelector('a').textContent==='Try again'"
        completionHandler:^(id result, NSError *error) {
            assert(!error && [result boolValue]);
            self.retry = YES;
            [view evaluateJavaScript:@"document.querySelector('a').click()" completionHandler:nil];
        }];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in addr = {.sin_len = sizeof(addr), .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        socklen_t length = sizeof(addr);
        assert(fd >= 0 && bind(fd, (struct sockaddr *)&addr, length) == 0);
        assert(getsockname(fd, (struct sockaddr *)&addr, &length) == 0);
        // Accept a local request and close before sending HTTP headers. WebKit
        // can wait for connectivity indefinitely when no listener exists.
        assert(listen(fd,4)==0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            for (int attempt=0;attempt<4;attempt++) {
                int client=accept(fd,NULL,NULL);
                if(client<0) break;
                char bytes[512];
                ssize_t received=recv(client,bytes,sizeof bytes,0);
                close(client);
                if(received>0) NSLog(@"Closed loopback request before response");
            }
        });
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/g/g-test/c/qa-123/?temporary=1#pos", ntohs(addr.sin_port)]];
        Probe *probe = [Probe new];
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        [config setURLSchemeHandler:probe forURLScheme:@"tauri"];
        __attribute__((objc_precise_lifetime)) WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0,0,440,572) configuration:config];
        view.navigationDelegate = probe;
        classicchat_install_recovery((__bridge void *)view);
        classicchat_install_recovery((__bridge void *)view);
        [view loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:5]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 35*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            NSLog(@"Timeout: loading %d, failure %d, retry %d",view.loading,probe.sawFailure,probe.retry);
            exit(2);
        });
        [NSApp run];
        close(fd);
        assert(probe.done);
        NSLog(@"PASS WKWebView failure, bundled retry page and original navigation policy");
    }
    return 0;
}

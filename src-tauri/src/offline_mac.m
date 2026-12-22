#import <WebKit/WebKit.h>
#import <objc/runtime.h>

void classicchat_logout(void *ptr) {
    WKWebView *view = (__bridge WKWebView *)ptr;
    WKWebsiteDataStore *store = view.configuration.websiteDataStore;
    [view stopLoading];
    [store removeDataOfTypes:WKWebsiteDataStore.allWebsiteDataTypes
               modifiedSince:NSDate.distantPast
           completionHandler:^{
        NSURL *url = [NSURL URLWithString:@"https://chatgpt.com/auth/logout"];
        [view loadRequest:[NSURLRequest requestWithURL:url]];
    }];
}

// WKWebView holds a weak delegate. Wry owns the original policy delegate and
// the view retains this adapter, which never retains the view.
@interface ClassicChatRecovery : NSObject <WKNavigationDelegate>
@property(nonatomic, weak) id<WKNavigationDelegate> original;
@end

@implementation ClassicChatRecovery
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.original respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector {
    id original = self.original;
    return [original respondsToSelector:selector] ? original : [super forwardingTargetForSelector:selector];
}
- (void)recover:(WKWebView *)view error:(NSError *)error {
    if (![error.domain isEqualToString:NSURLErrorDomain]) return;
    switch (error.code) {
        case NSURLErrorCannotFindHost:
        case NSURLErrorCannotConnectToHost:
        case NSURLErrorDNSLookupFailed:
        case NSURLErrorTimedOut:
        case NSURLErrorNetworkConnectionLost:
        case NSURLErrorNotConnectedToInternet:
            break;
        default: return;
    }
    NSURL *url = error.userInfo[NSURLErrorFailingURLErrorKey];
    if (![url isKindOfClass:NSURL.class]) return;
    BOOL chat = [url.scheme isEqualToString:@"https"] &&
        [url.host.lowercaseString isEqualToString:@"chatgpt.com"] &&
        (!url.port || url.port.integerValue == 443);
#ifdef CLASSICCHAT_LOCAL_TEST
    chat = chat || ([url.scheme isEqualToString:@"http"] && [url.host isEqualToString:@"127.0.0.1"]);
#endif
    if (!chat) return;
    NSString *local = @"tauri://localhost/offline.html";
    NSString *path = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].percentEncodedPath;
    NSString *pattern = @"^/(auth/logout|(g/[A-Za-z0-9_-]+/)?c/[A-Za-z0-9_-]+)/?$";
    if (!url.user && !url.password && path.length &&
        [path rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound) {
        if ([path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
        local = [local stringByAppendingFormat:@"#%@", path];
    }
    NSURL *page = [NSURL URLWithString:local];
    [view loadRequest:[NSURLRequest requestWithURL:page]];
}
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    id<WKNavigationDelegate> original = self.original;
    if ([original respondsToSelector:_cmd]) [original webView:view didFailProvisionalNavigation:navigation withError:error];
    [self recover:view error:error];
}
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    id<WKNavigationDelegate> original = self.original;
    if ([original respondsToSelector:_cmd]) [original webView:view didFailNavigation:navigation withError:error];
    [self recover:view error:error];
}
@end

void classicchat_install_recovery(void *pointer) {
    static char key;
    WKWebView *view = (__bridge WKWebView *)pointer;
    if (!view || objc_getAssociatedObject(view, &key)) return;
    ClassicChatRecovery *adapter = [ClassicChatRecovery new];
    adapter.original = view.navigationDelegate;
    objc_setAssociatedObject(view, &key, adapter, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.navigationDelegate = adapter;
}

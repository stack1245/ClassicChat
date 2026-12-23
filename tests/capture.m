#import "../src-tauri/src/capture_mac.m"
#include <stdio.h>
#include <stdlib.h>

// Preserve the failing expression in hosted logs even when abort terminates the test.

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "::error file=tests/capture.m,line=%d::%s\n", __LINE__, #expr); fflush(stderr); abort(); } } while (0)

@interface ComposerNavigation : NSObject <WKNavigationDelegate>
@property(nonatomic, strong) WKNavigation *finished;
@end
@implementation ComposerNavigation
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.finished = navigation;
}
@end

static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end
                                             inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
        [NSApp updateWindows];
    }
}

static id js(WKWebView *web, NSString *code) {
    __block id result;
    [web evaluateJavaScript:code completionHandler:^(id value, NSError *error){
        CHECK(!error);
        result = value;
    }];
    for (int i=0; i<100 && !result; ++i) spin(.05);
    CHECK(result);
    return result;
}

static void beginSelection(WKWebView *web) {
    __block BOOL ready = NO;
    checkComposer(web, YES, ^(id value, NSError *error) {
        CHECK(!error && [value isEqual:@YES]);
        ready = YES;
    });
    for (int i=0; i<100 && !ready; ++i) spin(.05);
    CHECK(ready);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,600,400)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        WKWebView *web = [[WKWebView alloc] initWithFrame:window.contentView.bounds];
        window.contentView = web;
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        ComposerNavigation *observer = [ComposerNavigation new];
        web.navigationDelegate = observer;
        void (^loadComposer)(void) = ^{
            WKNavigation *requested = [web loadHTMLString:@"<div id='prompt-textarea' contenteditable='true'>draft</div>"
                "<script>let count=0;onpaste=e=>{e.preventDefault();count+=e.clipboardData.files.length}</script>"
                baseURL:[NSURL URLWithString:@"https://chatgpt.com/"]];
            CHECK(requested);
            for (int i=0; i<300 && (observer.finished != requested || web.loading || !window.keyWindow); ++i) spin(.05);
            CHECK(observer.finished == requested && !web.loading && window.keyWindow);
            [window makeFirstResponder:web];
            js(web, @"document.querySelector('div').focus(); true");
            for (int i=0; i<50 && ![js(web, composer) boolValue]; ++i) spin(.05);
            CHECK([js(web, composer) boolValue]);
        };
        loadComposer();
        NSLog(@"URL %@ key %d responder %@ focus %@", web.URL, window.keyWindow,
              window.firstResponder.class, js(web, composer));
        CHECK(eligible(web, web.URL));
        CHECK(!eligible(web, [NSURL URLWithString:@"https://chatgpt.com/c/other"]));
        NSData *png = [[NSData alloc] initWithBase64EncodedString:
            @"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=" options:0];
        NSPasteboard *board = NSPasteboard.generalPasteboard;
        NSInteger before = board.changeCount;
        attach(web, web.URL, nil, before);
        attach(web, web.URL, png, before-1);
        CHECK(board.changeCount == before);
        attach(web, nil, png, before);
        spin(.3);
        CHECK([js(web, @"count") intValue] == 0);
        beginSelection(web);
        js(web, @"const old=document.querySelector('div'); const fresh=old.cloneNode(true);"
                "old.replaceWith(fresh); fresh.focus(); true");
        CHECK([js(web, composer) boolValue]);
        attach(web, web.URL, png, board.changeCount);
        spin(.5);
        CHECK([js(web, @"count") intValue] == 0);
        NSLog(@"PASS replaced composer refused at same URL");
        beginSelection(web);
        NSURL *sameURL = web.URL;
        loadComposer();
        CHECK(eligible(web, sameURL) && [js(web, composer) boolValue]);
        attach(web, sameURL, png, board.changeCount);
        spin(.5);
        CHECK([js(web, @"count") intValue] == 0);
        NSLog(@"PASS reloaded composer refused at same URL");
        for (NSString *attribute in @[@"aria-disabled", @"aria-readonly", @"aria-hidden", @"hidden", @"inert"]) {
            beginSelection(web);
            js(web, [NSString stringWithFormat:
                @"document.body.setAttribute('%@','true'); true", attribute]);
            CHECK(![js(web, composer) boolValue]);
            attach(web, web.URL, png, board.changeCount);
            spin(.5);
            CHECK([js(web, @"count") intValue] == 0);
            js(web, [NSString stringWithFormat:
                @"document.body.removeAttribute('%@'); document.querySelector('div').focus(); true", attribute]);
            CHECK([js(web, composer) boolValue]);
            attach(web, web.URL, png, board.changeCount);
            spin(.5);
            CHECK([js(web, @"count") intValue] == 0);
            NSLog(@"PASS unavailable composer and stale retry refused for %@", attribute);
        }
        js(web, @"const text=document.querySelector('div').firstChild;"
                "getSelection().setBaseAndExtent(text,1,text,4); true");
        CHECK([js(web, @"getSelection().toString()==='raf'") boolValue]);
        beginSelection(web);
        attach(web, web.URL, png, board.changeCount);
        spin(1);
        CHECK([js(web, @"count===1 && document.querySelector('div').innerText==='draft'") boolValue]);
        CHECK([js(web, @"getSelection().toString()==='raf'") boolValue]);
        NSLog(@"PASS one PNG, draft retained, cancelled and mismatched targets skipped");
    }
}

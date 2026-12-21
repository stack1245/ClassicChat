#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

static BOOL eligible(WKWebView *view, NSURL *original) {
    NSURL *url = view.URL;
    return [url isEqual:original] && [url.scheme isEqual:@"https"] &&
        [url.host isEqual:@"chatgpt.com"] && (!url.port || url.port.integerValue == 443) &&
        !url.user && !url.password && !view.loading && view.window.isKeyWindow &&
        view.window.isVisible;
}

// Only inspect focus. Image bytes never enter an evaluated script.
static NSString *const composer =
    @"document.activeElement?.id === 'prompt-textarea' && "
     "document.activeElement.matches('textarea:not(:disabled):not([readonly]),[contenteditable=true]')";

// A private world keeps the identity check independent of page scripts. The
// weak set neither retains a detached editor nor survives a document reload.
static void checkComposer(WKWebView *view, BOOL begin, void (^done)(id, NSError *)) {
    NSString *script = [NSString stringWithFormat:
        @"(()=>{const editor=document.activeElement; const ok=(%@);"
         "const previous=globalThis.selectionTarget;"
         "globalThis.selectionTarget=%@ && ok ? new WeakSet([editor]) : null;"
         "return !!(ok && (%@ || previous?.has(editor)));})()",
        composer, begin ? @"true" : @"false", begin ? @"true" : @"false"];
    [view evaluateJavaScript:script inFrame:nil
              inContentWorld:[WKContentWorld worldWithName:@"ClassicChatSelection"]
           completionHandler:done];
}

static void attach(WKWebView *view, NSURL *original, NSData *png, NSInteger generation) {
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    if (!png.length || generation != board.changeCount) return;
    [board clearContents];
    if (![board setData:png forType:NSPasteboardTypePNG] || !eligible(view, original)) return;
    NSInteger written = board.changeCount;
    checkComposer(view, NO, ^(id focused, NSError *error) {
        if (error || ![focused isEqual:@YES] || !eligible(view, original) ||
            board.changeCount != written) return;
        NSResponder *target = view.window.firstResponder;
        if ([target isKindOfClass:NSView.class] && [(NSView *)target isDescendantOf:view]) {
            [NSApp sendAction:@selector(paste:) to:target from:view];
        }
    });
}

void classicchat_capture(void *ptr) {
    static BOOL choosing;
    if (choosing) return;
    WKWebView *view = (__bridge WKWebView *)ptr;
    NSURL *original = view.URL;
    choosing = YES;
    checkComposer(view, YES, ^(id focused, NSError *error) {
        BOOL canPaste = !error && [focused isEqual:@YES] && eligible(view, original);
        NSInteger generation = NSPasteboard.generalPasteboard.changeCount;
        __weak WKWebView *source = view;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSFileManager *files = NSFileManager.defaultManager;
            NSURL *dir = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
            NSData *image = nil;
            if ([files createDirectoryAtURL:dir withIntermediateDirectories:NO
                                attributes:@{NSFilePosixPermissions:@0700} error:NULL]) {
                NSURL *file = [dir URLByAppendingPathComponent:@"selection.png"];
                NSTask *task = [NSTask new];
                task.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
                task.arguments = @[@"-i", @"-t", @"png", file.path];
                if ([task launchAndReturnError:NULL]) {
                    [task waitUntilExit];
                    if (!task.terminationStatus) image = [NSData dataWithContentsOfURL:file];
                }
                [files removeItemAtURL:dir error:NULL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                choosing = NO;
                attach(source, canPaste ? original : nil, image, generation);
            });
        });
    });
}

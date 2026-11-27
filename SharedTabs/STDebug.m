// Temporary probes (removed in Task 10). Window menu items that write findings to the debug log.
// - "Shared Tabs: Log Content Views": the page area's view tree, to find Dia's white "open in another window" overlay.
// - "Shared Tabs: Test Move to Top": moves the current tab with Group Tabs' scratch-group trick, to see whether a pinned
//   tab can be placed at a chosen position (needed for the new-tab position setting).
#import "STDia.h"
#import "STLog.h"
#import "Commands/GroupTabs/GroupTabs.h"
#import <objc/message.h>

static void STLogTree(NSView *view, int depth, int *budget) {
    if (!view || depth > 9 || *budget <= 0) return;
    (*budget)--;
    NSString *pad = [@"" stringByPaddingToLength:(NSUInteger)depth * 2 withString:@" " startingAtIndex:0];
    NSString *extra = @"";
    if ([view isKindOfClass:NSTextField.class]) extra = [NSString stringWithFormat:@" text='%@'", ((NSTextField *)view).stringValue];
    if (view.layer.backgroundColor) extra = [extra stringByAppendingFormat:@" bg=%@", [NSColor colorWithCGColor:view.layer.backgroundColor]];
    STLog(@"%@%@ %@%@%@ alpha=%.2f%@", pad, NSStringFromClass(view.class), NSStringFromRect(view.frame), view.hidden ? @" HIDDEN" : @"",
          view.layer.contents ? @" (image)" : @"", view.alphaValue, extra);
    for (NSView *sub in view.subviews) STLogTree(sub, depth + 1, budget);
}

static void STLogContentViews(void) {
    NSWindow *window = NSApp.mainWindow;
    STLog(@"---- content views of %@", window.title);
    int budget = 250;
    for (NSView *container in DPFindViews(DPDiaContentContainer))
        if (container.window == window) STLogTree(container, 0, &budget);
}

static NSString *STDescribeOrder(id browser) {
    NSMutableArray *parts = [NSMutableArray array];
    for (id contents in DPTrackedContents(browser)) {
        NSString *url = DPText(DPMsg(contents, @selector(url)));
        [parts addObject:[NSString stringWithFormat:@"%lld=%@", DPSessionOf(contents), url.length > 40 ? [url substringToIndex:40] : url]];
    }
    return [parts componentsJoinedByString:@" | "];
}

static void STTestMoveToTop(void) {
    NSWindow *window = NSApp.mainWindow;
    id browser = DPBrowserOfWindow(window);
    id delegate = browser ? DPGroupingDelegate(browser) : nil;
    long long sid = browser ? DPActiveSession(browser) : 0;
    STLog(@"---- test move: browser=%@ delegate=%@ active session=%lld", browser, delegate, sid);
    STLog(@"before: %@", browser ? STDescribeOrder(browser) : @"-");
    if (!delegate || sid <= 0) return STLog(@"test move: missing browser, delegate or session");
    DPMoveTab(delegate, browser, @(sid), 0,
        ^{
            STLog(@"test move: done");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STLog(@"after: %@", STDescribeOrder(browser)); });
        },
        ^{ STLog(@"test move: failed"); });
}

void STInstallDebug(void) {
    DPOnLaunch(^{
        DPAddMenuItem(@"Window", @"Shared Tabs: Log Content Views", ^{ STLogContentViews(); });
        DPAddMenuItem(@"Window", @"Shared Tabs: Test Move to Top", ^{ STTestMoveToTop(); });
    });
}

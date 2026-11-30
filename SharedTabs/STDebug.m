// Temporary probes (removed in Task 10). Window menu items that write findings to the debug log.
// - "Shared Tabs: Test Move to Top": moves the current tab with Group Tabs' scratch-group trick, to see whether a pinned
//   tab can be placed at a chosen position (needed for the new-tab position setting).
#import "STDia.h"
#import "STLog.h"
#import "Commands/GroupTabs/GroupTabs.h"
#import <objc/message.h>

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
        DPAddMenuItem(@"Window", @"Shared Tabs: Test Move to Top", ^{ STTestMoveToTop(); });
    });
}

// Task 4: every normal tab becomes a shared tab.
// Event-driven: a page changing visibility, a sidebar row appearing, or a window becoming key schedules one sweep.
// A sweep reads cheap row state; it builds a context menu only for a row it is about to pin.
#import "STDia.h"
#import "STLog.h"

static BOOL STSweepPending;
static NSMutableSet<NSString *> *STPinning;  // tab IDs with a pin in flight
static NSMutableSet<NSString *> *STLogged;   // tab IDs already logged as having no Pin as Tab, so the log stays short
static int STPinFailures;                    // web-page rows in a row whose menu had no usable Pin as Tab

void STShareRow(NSView *row, NSWindow *window, int tries);
BOOL STIsClosing(NSString *tabID);
void STScheduleDividerUpdate(void);
int STRowSharedState(NSView *row);
int STRowGroupState(NSView *row);
BOOL STKeptNormal(NSView *row);
BOOL STLifecycleBusy(void);
void STShareNormalGroups(NSWindow *window);

static void STFinishShare(NSString *tabID, int tries) {
    NSView *row = nil;
    for (NSWindow *window in STBrowserWindows())
        if ((row = STRowForTabID(window, tabID))) break;
    if (row && STPinnedStateOfRow(row) == 1) {
        BOOL replaced = STRunMenuItem(row, STReplaceTitle);
        [STSharedRegistry() addTabID:tabID at:[NSDate date]];
        [STPinning removeObject:tabID];
        STLog(@"shared %@ (replaced pinned URL: %d)", tabID, replaced);
        return;
    }
    if (tries <= 0) {
        [STPinning removeObject:tabID];
        STLog(@"gave up waiting for %@ to show as pinned; it stays a normal tab", tabID);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{ STFinishShare(tabID, tries - 1); });
}

void STShareRow(NSView *row, NSWindow *window, int tries) {
    NSString *tabID = STTabIDForRow(row);
    if (!tabID || !STActive() || [STPinning containsObject:tabID] || [STSharedRegistry() containsTabID:tabID]) return;
    [STPinning addObject:tabID];
    if (!STRunMenuItem(row, STPinTitle)) {
        [STPinning removeObject:tabID];
        if (![STLogged containsObject:tabID]) STLog(@"Pin as Tab not available for %@; will retry on a later event", tabID);
        [STLogged addObject:tabID];
        // DiaTweaks runs .verify only in its test harness, so Shared Tabs notices a renamed menu item itself.
        if (++STPinFailures >= 3 && STDiaHealthy()) {
            STSetDiaHealthy(NO);
            STLog(@"Pin as Tab missing on 3 web pages in a row: Shared Tabs stops acting until relaunch");
        }
        return;
    }
    STPinFailures = 0;
    STFinishShare(tabID, tries);
}

static void STSweep(void) {
    STSweepPending = NO;
    if (!STActive() || STLifecycleBusy()) return;
    STRegistry *registry = STSharedRegistry();
    for (NSWindow *window in STBrowserWindows()) {
        for (NSView *row in STRowsIn(window)) {
            NSString *tabID = STTabIDForRow(row);
            if (!tabID || [STPinning containsObject:tabID] || STIsClosing(tabID)) continue;
            int state = STPinnedStateOfRow(row);
            BOOL registered = [registry containsTabID:tabID];
            if (state == 0 && registered) {
                // Unpinned behind our back (moved into a group, dragged out, or Dia's Unpin): it is a normal tab again.
                [registry removeTabID:tabID];
                registered = NO;
                STLog(@"%@ is a normal tab again; registry updated", tabID);
            }
            if (state == 1) {
                // The registry follows the line: a tab dragged below it (or inside a shared folder) is shared,
                // one dragged above it is a real pinned tab that cleanup must never close.
                int shared = STRowSharedState(row);
                if (shared == 1 && !registered) {
                    [registry addTabID:tabID at:[NSDate date]];
                    STLog(@"%@ is below the line: shared", tabID);
                } else if (shared == 0 && registered) {
                    [registry removeTabID:tabID];
                    STLog(@"%@ is above the line: a real pinned tab", tabID);
                }
                continue;
            }
            if (registered || state != 0) continue;  // shared, favourite, or no page yet
            int grouped = STRowGroupState(row);      // Dia's outline; the cell check only when that is unknown
            if (grouped == 1 || (grouped < 0 && STRowInGroup(row))) continue;  // its group is shared whole, below
            if (STKeptNormal(row)) continue;         // unshared by "Unshare All Tabs"
            STShareRow(row, window, 20);
        }
        STShareNormalGroups(window);
        NSView *selected = STSelectedRow(window);
        NSString *selectedID = STTabIDForRow(selected);
        NSString *windowID = STWindowID(window);
        if (selectedID && windowID && [registry containsTabID:selectedID])
            [registry noteSelected:selectedID window:windowID at:[NSDate date]];
    }
    STScheduleDividerUpdate();  // rows that just appeared can move the line
}

void STScheduleSweep(void) {
    if (STSweepPending || !STActive()) return;
    STSweepPending = YES;
    // After Dia has shown the tab, and coalescing bursts such as a restore.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{ STSweep(); });
}

static void STPage_setVisibility(id self, SEL _cmd, NSInteger visibility) {
    DPCallOriginal(STPage_setVisibility, self, visibility);
    STScheduleSweep();
}

static void STRow_viewDidMoveToWindow(NSView *self, SEL _cmd) {
    DPCallOriginal(STRow_viewDidMoveToWindow, self);
    if (self.window) STScheduleSweep();
}

void STInstallNewTabs(void) {
    STPinning = [NSMutableSet set];
    STLogged = [NSMutableSet set];
    DPHook(DPDiaWebContents, @selector(setVisibility:), (IMP)STPage_setVisibility);
    DPOnLaunch(^{
        DPHook(DPDiaTabView, @selector(viewDidMoveToWindow), (IMP)STRow_viewDidMoveToWindow);
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) { STScheduleSweep(); }];
        STScheduleSweep();
    });
}

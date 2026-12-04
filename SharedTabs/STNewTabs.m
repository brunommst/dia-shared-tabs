// Task 4: every normal tab becomes a shared tab.
// Event-driven: a page changing visibility, a sidebar row appearing, or a window becoming key schedules one sweep.
// A sweep reads cheap row state; it builds a context menu only for a row it is about to pin.
#import "STDia.h"
#import "STLog.h"

static BOOL STSweepPending;
static NSMutableSet<NSString *> *STPinning;  // tab IDs with a pin in flight
static NSMutableSet<NSString *> *STNoPin;    // tab IDs whose menu has no Pin as Tab at all: left normal this launch
static NSMutableSet<NSString *> *STMissing;  // such tabs since the last successful pin (3 = Dia probably renamed it)
static NSMutableDictionary<NSString *, NSArray *> *STNoted;  // tab ID -> @[date, window ID] last written as selected
static NSMutableSet<NSString *> *STExplained;  // debug log: what each row looked like, once per row state
static NSMutableDictionary<NSString *, NSDate *> *STGreyed;  // tab ID -> when its Pin as Tab was last greyed out

void STShareRow(NSView *row, NSWindow *window, int tries);
BOOL STIsClosing(NSString *tabID);
void STScheduleDividerUpdate(void);
void STScheduleSweep(void);
int STRowSharedState(NSView *row);
int STRowGroupState(NSView *row);
void STNoteOwnPin(NSString *key);
NSString *STKeyOfView(NSView *view);
void STBeginSweepCache(void);
void STEndSweepCache(void);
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

static BOOL STMenuHasTitle(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray)
        if ([item.title caseInsensitiveCompare:title] == NSOrderedSame || (item.submenu && STMenuHasTitle(item.submenu, title))) return YES;
    return NO;
}

void STShareRow(NSView *row, NSWindow *window, int tries) {
    NSString *tabID = STTabIDForRow(row);
    if (!tabID || !STActive() || STLifecycleBusy() || [STPinning containsObject:tabID] || [STNoPin containsObject:tabID] ||
        [STSharedRegistry() containsTabID:tabID])
        return;
    if (STGreyed[tabID] && -[STGreyed[tabID] timeIntervalSinceNow] < 3) return;  // a New Tab page: ask again later
    __attribute__((objc_precise_lifetime)) NSMenu *menu = STInternalMenu(row);
    NSMenuItem *pin = STShownItem(menu, STPinTitle);
    if (!pin) {
        if (STMenuHasTitle(menu, STPinTitle)) {  // greyed out while the page loads: try again on a later event
            STGreyed[tabID] = [NSDate date];
            return;
        }
        // No Pin as Tab at all (an internal page, say): leave this tab normal. Three different tabs like that with no
        // successful pin in between means Dia renamed the item: Shared Tabs stops acting until one works again.
        [STNoPin addObject:tabID];
        [STMissing addObject:tabID];
        STLog(@"Pin as Tab missing for %@; it stays a normal tab", tabID);
        if (STMissing.count >= 3 && STDiaHealthy()) {
            STSetDiaHealthy(NO);
            STLog(@"Pin as Tab missing on 3 tabs in a row: Shared Tabs pauses until Dia's menu has it again");
        }
        return;
    }
    [STMissing removeAllObjects];
    [STGreyed removeObjectForKey:tabID];
    [STPinning addObject:tabID];
    STNoteOwnPin(STKeyOfView(row));  // the line keeps it on the shared side whatever window is in front
    [pin.menu performActionForItemAtIndex:[pin.menu indexOfItem:pin]];
    STFinishShare(tabID, tries);
}

// While paused for a missing Pin as Tab: the window's selected tab shows Dia's pin items again, so act again.
static void STRecheckHealth(NSWindow *window) {
    if (STDiaHealthy() || !DPSharedTabs.on || !STIsNormalBrowserWindow(window)) return;
    NSView *row = STSelectedRow(window);
    __attribute__((objc_precise_lifetime)) NSMenu *menu = row ? STInternalMenu(row) : nil;
    if (!STShownItem(menu, STPinTitle) && !STShownItem(menu, STUnpinTitle)) return;
    [STMissing removeAllObjects];
    STSetDiaHealthy(YES);
    STLog(@"Dia's pin items are back: Shared Tabs acts again");
    STScheduleSweep();
}

static void STSweep(void) {
    STSweepPending = NO;
    if (!STActive() || STLifecycleBusy()) return;
    STRegistry *registry = STSharedRegistry();
    NSUInteger changes = 0;
    BOOL explain = [DPSettingsDefaults() boolForKey:@"sharedTabsDebug"];
    STBeginSweepCache();
    for (NSWindow *window in STBrowserWindows()) {
        for (NSView *row in STRowsIn(window)) {
            NSString *tabID = STTabIDForRow(row);
            // Debug log only: how Shared Tabs reads each row, so a Dia update that changes one of these shows up.
            NSString *seen = !explain ? nil : [NSString stringWithFormat:@"id=%@ pinned=%d group=%d key=%@", tabID ?: @"none",
                                                         STPinnedStateOfRow(row), STRowGroupState(row), STKeyOfView(row) ?: @"none"];
            if (seen && ![STExplained containsObject:seen]) {
                [STExplained addObject:seen];
                STLog(@"row in %@: %@", window.title, seen);
            }
            if (!tabID || [STPinning containsObject:tabID] || STIsClosing(tabID)) continue;
            int state = STPinnedStateOfRow(row);
            BOOL registered = [registry containsTabID:tabID];
            if (state == 0 && registered) {
                // Unpinned behind our back (moved into a group, dragged out, or Dia's Unpin): it is a normal tab again.
                [registry removeTabID:tabID];
                registered = NO;
                changes++;
                STLog(@"%@ is a normal tab again; registry updated", tabID);
            }
            if (state == 1) {
                // The registry follows the line: a tab dragged below it (or inside a shared folder) is shared,
                // one dragged above it is a real pinned tab that cleanup must never close.
                int shared = STRowSharedState(row);
                if (shared == 1 && !registered) {
                    changes++;
                    [registry addTabID:tabID at:[NSDate date]];
                    STLog(@"%@ is below the line: shared", tabID);
                } else if (shared == 0 && registered) {
                    changes++;
                    [registry removeTabID:tabID];
                    STLog(@"%@ is above the line: a real pinned tab", tabID);
                }
                continue;
            }
            if (registered || state != 0) continue;  // shared, favourite, or no page yet
            // Only a tab Dia's outline shows as loose: pinning a grouped tab alone would pull it out of its group,
            // so an unknown answer leaves the tab alone. Its group is shared whole, below.
            if (STRowGroupState(row) != 0) continue;
            if (STKeptNormal(row)) continue;         // unshared by "Unshare All Tabs"
            changes++;
            STShareRow(row, window, 20);
        }
        STShareNormalGroups(window);
        NSView *selected = STSelectedRow(window);
        NSString *selectedID = STTabIDForRow(selected);
        NSString *windowID = STWindowID(window);
        NSArray *noted = selectedID ? STNoted[selectedID] : nil;
        // Written when the tab or window changes, else at most every 5 minutes: cleanup counts in hours.
        BOOL stale = !noted || ![noted[1] isEqual:windowID] || -[noted[0] timeIntervalSinceNow] > 300;
        if (selectedID && windowID && stale && [registry containsTabID:selectedID]) {
            NSDate *now = [NSDate date];
            [registry noteSelected:selectedID window:windowID at:now];
            STNoted[selectedID] = @[ now, windowID ];
        }
    }
    STEndSweepCache();
    if (changes) STScheduleDividerUpdate();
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
    STNoPin = [NSMutableSet set];
    STMissing = [NSMutableSet set];
    STNoted = [NSMutableDictionary dictionary];
    STExplained = [NSMutableSet set];
    STGreyed = [NSMutableDictionary dictionary];
    DPHook(DPDiaWebContents, @selector(setVisibility:), (IMP)STPage_setVisibility);
    DPOnLaunch(^{
        DPHook(DPDiaTabView, @selector(viewDidMoveToWindow), (IMP)STRow_viewDidMoveToWindow);
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            STRecheckHealth(note.object);
            STScheduleSweep();
        }];
        STScheduleSweep();
    });
}

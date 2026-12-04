// Every normal tab becomes a shared tab. Event-driven: a page changing visibility, a sidebar row appearing, or a window
// becoming key schedules one sweep. A sweep reads cheap row state; it builds a context menu only for a row it pins.
#import "STDia.h"
#import "STLog.h"
static BOOL STSweepPending;
static NSMutableDictionary<NSString *, NSArray *> *STNoted;  // tab ID -> @[date, window ID] last written as selected
static NSMutableSet<NSString *> *STExplained;  // debug log: what each row looked like, once per row state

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
            if (!tabID || STIsPinning(tabID) || STIsClosing(tabID)) continue;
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
    STInstallShare();
    STNoted = [NSMutableDictionary dictionary];
    STExplained = [NSMutableSet set];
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

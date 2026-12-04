// Cleanup follows Dia's Clean Tabs setting: tabs this Mac shared and has not selected for that long close, through Dia, so they land in
// recently closed. At most once an hour, at most 20 closes a run, never a tab showing in a window, never a real pinned tab.
#import "STDia.h"
#import "STLog.h"
#import "STRules.h"

static NSString *const STLastCleanupKey = @"sharedTabs.lastCleanup";
static const NSUInteger STMaxClosesPerRun = 20;

static void STCloseNext(NSArray<NSString *> *tabIDs, NSUInteger index, NSUInteger closed) {
    if (index >= tabIDs.count || closed >= STMaxClosesPerRun || !STActive() || STLifecycleBusy()) {
        if (closed) STLog(@"cleanup: closed %lu unused shared tabs", (unsigned long)closed);
        return;
    }
    NSString *tabID = tabIDs[index];
    NSView *row = nil;
    for (NSWindow *window in STBrowserWindows())
        if ((row = STRowForTabID(window, tabID))) break;
    BOOL done = row && STCloseShared(row);  // refuses anything that is not a shared tab below the line
    if (!row) {
        // Closed long ago, or scrolled out of sight. Either way it is forgotten: a tab that still exists is noted again
        // (with a fresh date) as soon as its row shows, so nothing open is lost and old entries do not pile up.
        [STSharedRegistry() removeTabID:tabID];
        STLog(@"cleanup %@: not on screen; forgotten", tabID);
    } else {
        STLog(@"cleanup %@: %@", tabID, done ? @"closing" : @"not closable now");
    }
    if (!done) return STCloseNext(tabIDs, index + 1, closed);  // only a close needs time to finish
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 6 / 10), dispatch_get_main_queue(), ^{
        STCloseNext(tabIDs, index + 1, closed + 1);
    });
}

// Dia's Clean Tabs setting in seconds, or -1 when it is off. *raw gets the stored name.
static NSTimeInterval STDiaThreshold(NSString **raw) {
    NSUserDefaults *dia = NSUserDefaults.standardUserDefaults;
    NSString *name = [[dia stringForKey:@"autoCleanInactiveTabsThreshold"] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]];
    if (raw) *raw = name;
    return STCleanupThreshold([dia boolForKey:@"autoCleanInactiveTabsEnabled"], name);
}

static void STRunCleanupIfDue(void) {
    if (!STActive() || STLifecycleBusy()) return;
    NSDate *now = [NSDate date];
    if (!STCleanupDue([DPSettingsDefaults() objectForKey:STLastCleanupKey], now)) return;
    NSString *raw = nil;
    NSTimeInterval threshold = STDiaThreshold(&raw);
    if (threshold < 0) return;
    [DPSettingsDefaults() setObject:now forKey:STLastCleanupKey];
    NSMutableArray<NSString *> *due = [[STSharedRegistry() tabIDsSharedHereInactiveSince:[now dateByAddingTimeInterval:-threshold]] mutableCopy];
    for (NSWindow *window in STBrowserWindows()) {  // never the tab someone is looking at
        NSString *selected = STTabIDForRow(STSelectedRow(window));
        if (selected && [due containsObject:selected]) {
            [due removeObject:selected];
            STLog(@"cleanup: %@ is unused but showing in %@; left open", selected, window.title);
        }
    }
    STLog(@"cleanup: threshold %@ (%.0f s), %lu shared tabs unused that long", raw, threshold, (unsigned long)due.count);
    STCloseNext(due, 0, 0);
}

void STInstallLifecycle(void) {
    STInstallGroups();
    STInstallUnshare();
    DPOnLaunch(^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) { STRunCleanupIfDue(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STRunCleanupIfDue(); });
    });
}

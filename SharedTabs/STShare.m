// Sharing one tab: Dia's own "Pin as Tab", then the registry notes it. A tab whose menu has no Pin as Tab at all stays
// normal; three such tabs in a row with no pin in between means Dia renamed the item, and Shared Tabs pauses until
// Dia's pin items show again.
#import "STDia.h"
#import "STLog.h"
static NSMutableSet<NSString *> *STPinning;  // tab IDs with a pin in flight
static NSMutableSet<NSString *> *STNoPin;    // tab IDs whose menu has no Pin as Tab at all: left normal this launch
static NSMutableSet<NSString *> *STMissing;  // such tabs since the last successful pin (3 = Dia probably renamed it)
static NSMutableDictionary<NSString *, NSDate *> *STGreyed;  // tab ID -> when its Pin as Tab was last greyed out

BOOL STIsPinning(NSString *tabID) { return tabID && [STPinning containsObject:tabID]; }

static void STFinishShare(NSString *tabID, int tries) {
    NSView *row = nil;
    for (NSWindow *window in STBrowserWindows())
        if ((row = STRowForTabID(window, tabID))) break;
    if (row && STPinnedStateOfRow(row) == 1) {
        BOOL replaced = STRunMenuItem(row, STReplaceTitle);
        [STSharedRegistry() addTabID:tabID at:[NSDate date] sharedHere:YES];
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
void STRecheckHealth(NSWindow *window) {
    if (STDiaHealthy() || !DPSharedTabs.on || !STIsNormalBrowserWindow(window)) return;
    NSView *row = STSelectedRow(window);
    __attribute__((objc_precise_lifetime)) NSMenu *menu = row ? STInternalMenu(row) : nil;
    if (!STShownItem(menu, STPinTitle) && !STShownItem(menu, STUnpinTitle)) return;
    [STMissing removeAllObjects];
    STSetDiaHealthy(YES);
    STLog(@"Dia's pin items are back: Shared Tabs acts again");
    STScheduleSweep();
}

void STInstallShare(void) {
    STPinning = [NSMutableSet set];
    STNoPin = [NSMutableSet set];
    STMissing = [NSMutableSet set];
    STGreyed = [NSMutableDictionary dictionary];
}

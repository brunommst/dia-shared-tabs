// Task 9: switching Shared Tabs on and off, "Unshare All Tabs", whole tab groups, and cleanup of unused shared tabs.
// - On: every open tab is shared by the sweep; a normal tab group is shared whole with Dia's own group pin (a folder).
// - Off: every shared item is unpinned with Dia's own Unpin, a tab into the window where it was last shown. Nothing closes.
// - "Unshare All Tabs" does the same while Shared Tabs stays on; the tabs it unshared stay normal ("kept normal").
// - Cleanup follows Dia's Clean Tabs setting: shared tabs not selected for that long close, at most once an hour.
#import "STDia.h"
#import "STLog.h"
#import "STRules.h"
#import "Patches/CommandBar/Tabs.h"

NSArray<NSString *> *STSharedRootKeys(NSWindow *window);
NSArray<NSString *> *STNormalKeys(NSWindow *window, BOOL groupsOnly);
NSView *STViewForKey(NSWindow *window, NSString *key, BOOL scroll);
NSString *STKeyOfView(NSView *view);
BOOL STCloseShared(NSView *row);
void STScheduleSweep(void);
void STScheduleDividerUpdate(void);

static NSString *const STWasOnKey = @"sharedTabs.wasOn";
static NSString *const STKeptKey = @"sharedTabs.keptNormal";
static NSString *const STLastCleanupKey = @"sharedTabs.lastCleanup";
static const NSUInteger STMaxClosesPerRun = 20;

static BOOL STUnsharing, STUnsharePending;
static NSMenuItem *STUnshareItem;
static NSMutableSet<NSString *> *STGroupsWithoutPin;  // normal groups whose menu had no group pin (logged once)
static NSMutableSet<NSString *> *STGroupsPinning;     // group pins in flight
static NSMutableSet<NSString *> *STGroupsLogged;      // normal groups already logged as off screen

#pragma mark - Kept normal

static NSMutableOrderedSet<NSString *> *STKept;

static NSMutableOrderedSet<NSString *> *STKeptSet(void) {
    if (!STKept) STKept = [NSMutableOrderedSet orderedSetWithArray:[DPSettingsDefaults() arrayForKey:STKeptKey] ?: @[]];
    return STKept;
}

static void STSaveKept(void) {
    while (STKept.count > 1000) [STKept removeObjectAtIndex:0];
    [DPSettingsDefaults() setObject:STKept.array forKey:STKeptKey];
}

BOOL STKeptNormal(NSView *row) {
    if (!STKeptSet().count) return NO;
    NSString *key = STKeyOfView(row);
    return key && [STKeptSet() containsObject:key];
}

BOOL STLifecycleBusy(void) { return STUnsharing; }

#pragma mark - Menus

static NSMenuItem *STTopItem(NSMenu *menu, BOOL (^match)(NSString *title)) {
    for (NSMenuItem *item in menu.itemArray)  // top level only: submenus list group and profile names
        if (!item.hidden && item.enabled && item.target && match(item.title)) return item;
    return nil;
}

static NSString *STTitles(NSMenu *menu) {
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *item in menu.itemArray)
        if (!item.hidden && !item.separatorItem) [titles addObject:item.title];
    return [titles componentsJoinedByString:@" | "];
}

static BOOL STNotFavourite(NSString *lower) {
    return ![lower containsString:@"favorit"] && ![lower containsString:@"favourit"];
}

// Dia's item that pins a whole group into the pinned section. A bare "Pin" could mean Favourites, so it does not count.
static BOOL STIsGroupPin(NSString *title) {
    NSString *lower = title.lowercaseString;
    return [lower hasPrefix:@"pin"] && STNotFavourite(lower) && ![lower containsString:@"extension"] &&
           ([lower containsString:@"tab"] || [lower containsString:@"group"] || [lower containsString:@"folder"]);
}

static BOOL STIsGroupUnpin(NSString *title) {
    NSString *lower = title.lowercaseString;
    return [lower hasPrefix:@"unpin"] && STNotFavourite(lower);
}

// A group's menu: Dia may answer on the header or on a view around it (up to the list itself), so each is asked in
// turn with a right-click at the header's centre.
static NSMenu *STGroupMenu(NSView *header) {
    NSPoint point = [header convertPoint:NSMakePoint(NSMidX(header.bounds), NSMidY(header.bounds)) toView:nil];
    NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:point modifierFlags:0
                                       timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:header.window.windowNumber
                                         context:nil eventNumber:0 clickCount:1 pressure:1];
    for (NSView *view = header; view; view = view.superview) {
        NSMenu *menu = [view menuForEvent:click];
        if (menu.numberOfItems) return menu;
        if ([view isKindOfClass:NSCollectionView.class]) break;
    }
    return nil;
}

static BOOL STRun(NSMenuItem *item) {
    if (!item) return NO;
    [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    return YES;
}

#pragma mark - Whole groups

void STShareNormalGroups(NSWindow *window) {
    if (!STActive() || STUnsharing) return;
    for (NSString *key in STNormalKeys(window, YES)) {
        if ([STGroupsWithoutPin containsObject:key] || [STGroupsPinning containsObject:key] || [STKeptSet() containsObject:key]) continue;
        NSView *header = STViewForKey(window, key, NO);
        if (!header) {  // off screen: shared once it shows
            if (![STGroupsLogged containsObject:key]) STLog(@"group %@ in %@: header not on screen yet", key, window.title);
            [STGroupsLogged addObject:key];
            continue;
        }
        __attribute__((objc_precise_lifetime)) NSMenu *menu = STGroupMenu(header);
        NSMenuItem *pin = STTopItem(menu, ^BOOL(NSString *title) { return STIsGroupPin(title); });
        if (!pin) {
            [STGroupsWithoutPin addObject:key];
            STLog(@"group %@ stays normal: no group pin in its menu: %@", key, STTitles(menu));
            continue;
        }
        [STGroupsPinning addObject:key];
        STLog(@"sharing group %@ with Dia's '%@'", key, pin.title);
        DPWithoutAnimation(^{ STRun(pin); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [STGroupsPinning removeObject:key]; });
    }
}

#pragma mark - Unshare

static NSWindow *STFrontWindow(void) {
    NSWindow *key = NSApp.keyWindow;
    return key && STIsNormalBrowserWindow(key) ? key : STBrowserWindows().firstObject;
}

// A tab goes back to the window where it was last shown; a group, and any tab without one, to the front window.
static NSWindow *STHomeWindow(NSString *tabID, NSWindow *front) {
    NSString *windowID = tabID ? [STSharedRegistry() lastWindowForTabID:tabID] : nil;
    NSWindow *window = windowID ? STWindowForID(windowID) : nil;
    return window && STIsNormalBrowserWindow(window) ? window : front;
}

static void STFinishUnshare(BOOL keepNormal, NSUInteger done, NSUInteger total, void (^finished)(void)) {
    // Dia applies the last unpin a moment later; then the tabs now normal are noted, so the sweep leaves them.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        if (keepNormal) {
            for (NSWindow *window in STBrowserWindows()) [STKeptSet() addObjectsFromArray:STNormalKeys(window, NO)];
            STSaveKept();
        }
        STUnsharing = NO;
        STLog(@"unshare all: %lu of %lu items unshared", (unsigned long)done, (unsigned long)total);
        STScheduleDividerUpdate();
        if (finished) finished();
    });
}

static void STUnshareNext(NSArray<NSString *> *keys, NSUInteger index, NSUInteger done, BOOL keepNormal, void (^finished)(void)) {
    if (index >= keys.count) return STFinishUnshare(keepNormal, done, keys.count, finished);
    NSString *key = keys[index];
    NSWindow *front = STFrontWindow();
    BOOL group = [key hasPrefix:@"group:"];
    NSView *seen = front ? STViewForKey(front, key, YES) : nil;
    NSString *tabID = group || !seen ? nil : STTabIDForRow(seen);
    NSWindow *home = STHomeWindow(tabID, front);
    NSView *view = home == front ? seen : STViewForKey(home, key, YES);
    __block BOOL unpinned = NO;
    if (view) {
        DPWithoutAnimation(^{
            if (group) {
                __attribute__((objc_precise_lifetime)) NSMenu *menu = STGroupMenu(view);
                unpinned = STRun(STTopItem(menu, ^BOOL(NSString *title) { return STIsGroupUnpin(title); }));
                if (!unpinned) STLog(@"unshare %@: no group unpin in its menu: %@", key, STTitles(menu));
            } else {
                unpinned = STRunMenuItem(view, STUnpinTitle);
            }
        });
    }
    if (unpinned && tabID) [STSharedRegistry() removeTabID:tabID];
    STLog(@"unshare %@ into %@: %@", key, home.title, unpinned ? @"done" : view ? @"no Unpin in its menu" : @"not found");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        STUnshareNext(keys, index + 1, done + (unpinned ? 1 : 0), keepNormal, finished);
    });
}

// Bottom item first: Dia puts an unpinned tab at the top of the normal tabs, so the order comes out the same.
static void STUnshareAll(BOOL keepNormal, void (^finished)(void)) {
    if (STUnsharing) return;
    NSWindow *front = STFrontWindow();
    NSArray<NSString *> *keys = front ? STSharedRootKeys(front) : @[];
    STLog(@"unshare all (%@): %lu shared items", keepNormal ? @"command" : @"switched off", (unsigned long)keys.count);
    STUnsharing = YES;
    STUnshareNext(keys.reverseObjectEnumerator.allObjects, 0, 0, keepNormal, finished);
}

// Switched off while Dia was quitting or before windows exist: try again until a window list is there.
static void STUnshareWhenReady(int tries) {
    NSWindow *front = STFrontWindow();
    if ((!front || ![DPSettingsDefaults() boolForKey:@"sharedTabs.seeded"]) && tries > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STUnshareWhenReady(tries - 1); });
        return;
    }
    STUnsharePending = NO;
    if (DPSharedTabs.on) return;  // switched back on meanwhile
    STUnshareAll(NO, ^{
        if (!DPSharedTabs.on) [DPSettingsDefaults() setBool:NO forKey:STWasOnKey];
    });
}

// From .apply, and once at launch (DiaTweaks does not call .apply then). Acts only on a real change, so a launch with
// Shared Tabs off never touches pinned tabs, while one switched off during a quit still unshares.
void STLifecycleSwitched(BOOL on) {
    STUnshareItem.hidden = !on;
    BOOL was = [DPSettingsDefaults() boolForKey:STWasOnKey];
    if (on == was) return;
    if (on) {
        [DPSettingsDefaults() setBool:YES forKey:STWasOnKey];
        [STKeptSet() removeAllObjects];
        STSaveKept();
        [STGroupsWithoutPin removeAllObjects];
        STLog(@"switched on: sharing every open tab");
        STScheduleSweep();
    } else {
        if (STUnsharePending || STUnsharing) return;
        STUnsharePending = YES;
        STLog(@"switched off: unsharing every shared tab");
        STUnshareWhenReady(30);
    }
}

#pragma mark - Cleanup

static void STCloseNext(NSArray<NSString *> *tabIDs, NSUInteger index, NSUInteger closed) {
    if (index >= tabIDs.count || closed >= STMaxClosesPerRun || !STActive()) {
        if (closed) STLog(@"cleanup: closed %lu unused shared tabs", (unsigned long)closed);
        return;
    }
    NSString *tabID = tabIDs[index];
    NSView *row = nil;
    for (NSWindow *window in STBrowserWindows())
        if ((row = STRowForTabID(window, tabID))) break;
    BOOL done = row && STCloseShared(row);  // refuses anything that is not a shared tab below the line
    STLog(@"cleanup %@: %@", tabID, done ? @"closing" : row ? @"not closable now" : @"not on screen; next time");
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

// Drops registry entries for tabs that no longer exist (closed by Dia itself, or before Shared Tabs tracked closes).
// Dia's scripting tabs list every tab of a window. They are trusted only when every registered row on screen is among
// them, which also proves they use the same IDs as sidebar rows.
static void STPruneRegistry(void) {
    STRegistry *registry = STSharedRegistry();
    NSMutableSet<NSString *> *existing = [NSMutableSet set];
    for (NSWindow *window in STBrowserWindows())
        for (id tab in DPScriptTabs(DPScriptWindow(window)) ?: @[]) {
            NSString *tabID = DPTabID(tab).uppercaseString;
            if (tabID) [existing addObject:tabID];
        }
    NSUInteger proof = 0;
    for (NSWindow *window in STBrowserWindows())
        for (NSView *row in STRowsIn(window)) {
            NSString *tabID = STTabIDForRow(row);
            if (!tabID || ![registry containsTabID:tabID]) continue;
            if (![existing containsObject:tabID.uppercaseString]) return STLog(@"prune: skipped; scripting tabs miss %@, which is on screen", tabID);
            proof++;
        }
    if (!proof) return;
    NSUInteger dropped = 0;
    for (NSString *tabID in registry.allTabIDs)
        if (![existing containsObject:tabID.uppercaseString]) {
            [registry removeTabID:tabID];
            dropped++;
        }
    if (dropped) STLog(@"prune: dropped %lu entries for tabs that no longer exist", (unsigned long)dropped);
}

static void STRunCleanupIfDue(void) {
    if (!STActive() || STUnsharing) return;
    NSDate *now = [NSDate date];
    if (!STCleanupDue([DPSettingsDefaults() objectForKey:STLastCleanupKey], now)) return;
    NSString *raw = nil;
    NSTimeInterval threshold = STDiaThreshold(&raw);
    if (threshold < 0) return;
    [DPSettingsDefaults() setObject:now forKey:STLastCleanupKey];
    STPruneRegistry();
    NSMutableArray<NSString *> *due = [[STSharedRegistry() tabIDsInactiveSince:[now dateByAddingTimeInterval:-threshold]] mutableCopy];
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

#pragma mark - Install

void STInstallLifecycle(void) {
    STGroupsWithoutPin = [NSMutableSet set];
    STGroupsPinning = [NSMutableSet set];
    STGroupsLogged = [NSMutableSet set];
    DPOnLaunch(^{
        STUnshareItem = DPAddMenuItem(@"Window", @"Unshare All Tabs", ^{
            if (STActive()) STUnshareAll(YES, nil);
        });
        STUnshareItem.hidden = !DPSharedTabs.on;
        if (![DPSettingsDefaults() objectForKey:STWasOnKey]) [DPSettingsDefaults() setBool:DPSharedTabs.on forKey:STWasOnKey];
        else STLifecycleSwitched(DPSharedTabs.on);
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) { STRunCleanupIfDue(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STRunCleanupIfDue(); });
        if ([DPSettingsDefaults() boolForKey:@"sharedTabsDebug"])
            DPAddMenuItem(@"Window", @"Shared Tabs: Make Selected Tab Unused", ^{
                NSWindow *window = STFrontWindow();
                NSString *tabID = STTabIDForRow(STSelectedRow(window));
                NSTimeInterval threshold = STDiaThreshold(NULL);
                if (threshold < 0) return STLog(@"age: Clean Tabs is off in Dia, so nothing would be cleaned");
                if (!tabID || ![STSharedRegistry() containsTabID:tabID]) return STLog(@"age: the selected tab is not a shared tab");
                [STSharedRegistry() noteSelected:tabID window:STWindowID(window) ?: @"" at:[NSDate dateWithTimeIntervalSinceNow:-threshold - 3600]];
                [DPSettingsDefaults() removeObjectForKey:STLastCleanupKey];
                STLog(@"age: %@ last selected an hour past the Clean Tabs limit; cleanup runs at the next window switch", tabID);
            });
    });
}

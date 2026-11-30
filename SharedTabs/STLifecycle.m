// Task 9: switching Shared Tabs on and off, "Unshare All Tabs", whole tab groups, and cleanup of unused shared tabs.
// - On: every open tab is shared by the sweep; a normal tab group is shared whole with Dia's own group pin (a folder).
// - Off: every shared item is unpinned with Dia's own Unpin, a tab into the window where it was last shown. Nothing closes.
// - "Unshare All Tabs" does the same while Shared Tabs stays on; the tabs it unshared stay normal ("kept normal").
// - Cleanup follows Dia's Clean Tabs setting: shared tabs not selected for that long close, at most once an hour.
#import "STDia.h"
#import "STLog.h"
#import "STRules.h"

NSArray<NSString *> *STSharedRootKeys(NSWindow *window);
NSArray<NSString *> *STNormalKeys(NSWindow *window, BOOL groupsOnly);
NSView *STViewForKey(NSWindow *window, NSString *key, BOOL scroll);
NSString *STKeyOfView(NSView *view);
void STMarkAllRootsReal(void);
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

// Dia's item that pins a whole group into the pinned section. A bare "Pin" could mean Favourites and "Pin as Tab" acts
// on one tab, so the title must name the group or folder.
static BOOL STIsGroupPin(NSString *title) {
    NSString *lower = title.lowercaseString;
    return [lower hasPrefix:@"pin"] && STNotFavourite(lower) && ([lower containsString:@"group"] || [lower containsString:@"folder"]);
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

// Each step is @[key, window]: the item and a window whose sidebar shows it (windows of another profile have their own).
static void STUnshareNext(NSArray<NSArray *> *steps, NSUInteger index, NSUInteger done, BOOL keepNormal, void (^finished)(void)) {
    if (index >= steps.count) return STFinishUnshare(keepNormal, done, steps.count, finished);
    NSString *key = steps[index][0];
    NSWindow *owner = steps[index][1];
    BOOL group = [key hasPrefix:@"group:"];
    NSView *seen = STViewForKey(owner, key, YES);
    NSString *tabID = group || !seen ? nil : STTabIDForRow(seen);
    NSWindow *home = STHomeWindow(tabID, owner);
    NSView *view = home == owner ? seen : STViewForKey(home, key, YES);
    if (!view) {  // the home window belongs to another space: fall back to the window that showed the item
        home = owner;
        view = seen;
    }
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
        STUnshareNext(steps, index + 1, done + (unpinned ? 1 : 0), keepNormal, finished);
    });
}

// Every window's pinned list, each item once. Bottom item first: Dia puts an unpinned tab at the top of the normal
// tabs, so the order comes out the same.
static void STUnshareAll(BOOL keepNormal, void (^finished)(void)) {
    if (STUnsharing) return;
    NSMutableArray<NSArray *> *steps = [NSMutableArray array];
    NSMutableSet<NSString *> *queued = [NSMutableSet set];
    for (NSWindow *window in STBrowserWindows())
        for (NSString *key in STSharedRootKeys(window).reverseObjectEnumerator)
            if (![queued containsObject:key]) {
                [queued addObject:key];
                [steps addObject:@[ key, window ]];
            }
    STLog(@"unshare all (%@): %lu shared items", keepNormal ? @"command" : @"switched off", (unsigned long)steps.count);
    STUnsharing = YES;
    STUnshareNext(steps, 0, 0, keepNormal, finished);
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
    if (!front) return STLog(@"switched off with no browser window: unsharing at the next launch");
    STUnshareAll(NO, ^{
        if (!DPSharedTabs.on) [DPSettingsDefaults() setBool:NO forKey:STWasOnKey];
    });
}

// From .apply, and once at launch (DiaTweaks does not call .apply then). Acts only on a real change, so a launch with
// Shared Tabs off never touches pinned tabs, while one switched off during a quit still unshares.
void STLifecycleSwitched(BOOL on) {
    STUnshareItem.hidden = !on;
    // Pausing DiaTweaks turns the patch off but keeps the owner's setting on: shared tabs stay pinned (spec 5.9).
    if (!on && DPSavedOn(&DPSharedTabs)) return;
    BOOL was = [DPSettingsDefaults() boolForKey:STWasOnKey];
    if (on == was) return;
    if (on) {
        [DPSettingsDefaults() setBool:YES forKey:STWasOnKey];
        STMarkAllRootsReal();  // nothing is shared yet, so every pinned item now is the owner's own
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
    if (index >= tabIDs.count || closed >= STMaxClosesPerRun || !STActive() || STUnsharing) {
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
    if (!STActive() || STUnsharing) return;
    NSDate *now = [NSDate date];
    if (!STCleanupDue([DPSettingsDefaults() objectForKey:STLastCleanupKey], now)) return;
    NSString *raw = nil;
    NSTimeInterval threshold = STDiaThreshold(&raw);
    if (threshold < 0) return;
    [DPSettingsDefaults() setObject:now forKey:STLastCleanupKey];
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
    });
}

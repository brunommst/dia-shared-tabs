// Switching Shared Tabs on and off, and "Unshare All Tabs".
// - Off: every shared item is unpinned with Dia's own Unpin, a tab into the window where it was last shown. Nothing closes.
// - "Unshare All Tabs" does the same while Shared Tabs stays on; the tabs it unshared stay normal.
// - DiaTweaks calls .apply only on a change, not at launch, so the last state is saved and checked at launch too.
#import "STDia.h"
#import "STLog.h"
static NSString *const STWasOnKey = @"sharedTabs.wasOn";

static BOOL STUnsharing, STUnsharePending;
static NSMenuItem *STUnshareItem;

BOOL STLifecycleBusy(void) { return STUnsharing; }

NSWindow *STFrontWindow(void) {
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
        STForgetGroups();
        STLog(@"switched on: sharing every open tab");
        STScheduleSweep();
    } else {
        if (STUnsharePending || STUnsharing) return;
        STUnsharePending = YES;
        STLog(@"switched off: unsharing every shared tab");
        STUnshareWhenReady(30);
    }
}

void STInstallUnshare(void) {
    DPOnLaunch(^{
        STUnshareItem = DPAddMenuItem(@"Window", @"Unshare All Tabs", ^{
            if (STActive()) STUnshareAll(YES, nil);
        });
        STUnshareItem.hidden = !DPSharedTabs.on;
        if (![DPSettingsDefaults() objectForKey:STWasOnKey]) [DPSettingsDefaults() setBool:DPSharedTabs.on forKey:STWasOnKey];
        else STLifecycleSwitched(DPSharedTabs.on);
    });
}

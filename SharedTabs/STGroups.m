// Whole tab groups and "kept normal" tabs.
// - A normal tab group is shared whole with Dia's own group pin (a pinned folder). A bare "Pin" could mean Favourites,
//   so the item must name a group or folder; without one the group stays normal and its menu is logged.
// - Tabs "Unshare All Tabs" turned back into normal tabs are kept normal, so the sweep leaves them.
#import "STDia.h"
#import "STLog.h"
static NSString *const STKeptKey = @"sharedTabs.keptNormal";
static NSMutableSet<NSString *> *STGroupsWithoutPin;  // normal groups whose menu had no group pin (logged once)
static NSMutableSet<NSString *> *STGroupsPinning;     // group pins in flight
static NSMutableSet<NSString *> *STGroupsLogged;      // normal groups already logged as off screen

#pragma mark - Kept normal

static NSMutableOrderedSet<NSString *> *STKept;

NSMutableOrderedSet<NSString *> *STKeptSet(void) {
    if (!STKept) STKept = [NSMutableOrderedSet orderedSetWithArray:[DPSettingsDefaults() arrayForKey:STKeptKey] ?: @[]];
    return STKept;
}

void STSaveKept(void) {
    while (STKept.count > 1000) [STKept removeObjectAtIndex:0];
    [DPSettingsDefaults() setObject:STKept.array forKey:STKeptKey];
}

BOOL STKeptNormal(NSView *row) {
    if (!STKeptSet().count) return NO;
    NSString *key = STKeyOfView(row);
    return key && [STKeptSet() containsObject:key];
}


#pragma mark - Menus

NSMenuItem *STTopItem(NSMenu *menu, BOOL (^match)(NSString *title)) {
    for (NSMenuItem *item in menu.itemArray)  // top level only: submenus list group and profile names
        if (!item.hidden && item.enabled && item.target && match(item.title)) return item;
    return nil;
}

NSString *STTitles(NSMenu *menu) {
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

BOOL STIsGroupUnpin(NSString *title) {
    NSString *lower = title.lowercaseString;
    return [lower hasPrefix:@"unpin"] && STNotFavourite(lower);
}

// A group's menu: Dia may answer on the header or on a view around it (up to the list itself), so each is asked in
// turn with a right-click at the header's centre.
NSMenu *STGroupMenu(NSView *header) {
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

BOOL STRun(NSMenuItem *item) {
    if (!item) return NO;
    [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    return YES;
}

#pragma mark - Whole groups

void STShareNormalGroups(NSWindow *window) {
    if (!STActive() || STLifecycleBusy()) return;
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

void STForgetGroups(void) { [STGroupsWithoutPin removeAllObjects]; }

void STInstallGroups(void) {
    STGroupsWithoutPin = [NSMutableSet set];
    STGroupsPinning = [NSMutableSet set];
    STGroupsLogged = [NSMutableSet set];
}

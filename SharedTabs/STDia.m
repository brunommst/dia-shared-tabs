#import "STDia.h"
#import "Commands/GroupTabs/GroupTabs.h"
#import <objc/message.h>
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"

NSString *const STPinTitle = @"Pin as Tab";
NSString *const STUnpinTitle = @"Unpin";
NSString *const STReplaceTitle = @"Replace Pinned URL with Current";

static BOOL STHealthy = YES;
BOOL STDiaHealthy(void) { return STHealthy; }
void STSetDiaHealthy(BOOL healthy) { STHealthy = healthy; }
BOOL STActive(void) { return DPSharedTabs.on && STHealthy; }

STRegistry *STSharedRegistry(void) {
    static STRegistry *registry;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ registry = [[STRegistry alloc] initWithDefaults:DPSettingsDefaults() key:@"sharedTabs.registry"]; });
    return registry;
}

static id STBrowserOf(NSWindow *window) { return window ? DPBrowserOfWindow(window) : nil; }

BOOL STIsNormalBrowserWindow(NSWindow *window) {
    if (!window.isVisible || !DPIsKind(window, DPDiaWindow)) return NO;
    id browser = STBrowserOf(window);
    if (!browser) return NO;
    if ([browser respondsToSelector:@selector(type)] && ((NSInteger (*)(id, SEL))objc_msgSend)(browser, @selector(type)) != 0) return NO;
    id context = [browser respondsToSelector:@selector(context)] ? DPMsg(browser, @selector(context)) : nil;
    id contextID = [context respondsToSelector:@selector(id)] ? DPMsg(context, @selector(id)) : nil;
    if ([contextID respondsToSelector:@selector(isIncognito)] && DPMsgBool(contextID, @selector(isIncognito))) return NO;
    // Little Dia and other chrome-less windows have neither a sidebar tab list nor a top tab bar.
    return DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabList) || DPIsKind(view, DPDiaTabStripTabs); }) != nil;
}

NSArray<NSWindow *> *STBrowserWindows(void) {
    NSMutableArray *windows = [NSMutableArray array];
    for (NSWindow *window in NSApp.orderedWindows)
        if (STIsNormalBrowserWindow(window)) [windows addObject:window];
    return windows;
}

NSString *STWindowID(NSWindow *window) {
    id identifier = DPValueForKey(STBrowserOf(window), @"windowIdentifier");
    return [identifier isKindOfClass:NSString.class] ? identifier : nil;
}

NSWindow *STWindowForID(NSString *windowID) {
    if (!windowID) return nil;
    for (NSWindow *window in STBrowserWindows())
        if ([STWindowID(window) isEqualToString:windowID]) return window;
    return nil;
}

// Recycled cells stay in the view tree, hidden. A top bar counts up to the bar itself, so other spaces' bars (hidden)
// drop out while a bar hidden with the toolbar stays in.
static BOOL STRowShown(NSView *row) {
    for (NSView *view = row; view && ![view isKindOfClass:NSCollectionView.class]; view = view.superview) {
        if (view.hidden) return NO;
        if (DPIsKind(view, DPDiaTabStripTabs)) return YES;
    }
    return YES;
}

NSArray<NSView *> *STRowsIn(NSWindow *window) {
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    for (NSView *row in DPFindViews(DPDiaTabView))
        if (row.window == window && STRowShown(row)) [rows addObject:row];
    [rows sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        CGFloat ya = NSMaxY([a convertRect:a.bounds toView:nil]), yb = NSMaxY([b convertRect:b.bounds toView:nil]);
        return ya > yb ? NSOrderedAscending : ya < yb ? NSOrderedDescending : NSOrderedSame;  // window coordinates grow upwards
    }];
    return rows;
}

NSView *STSelectedRow(NSWindow *window) {
    for (NSView *row in STRowsIn(window))
        if (DPStateSelected(DPTabState(row))) return row;
    return nil;
}

NSString *STTabIDForRow(NSView *row) {
    id state = row ? DPTabState(row) : nil;
    if (!state) return nil;
    for (NSString *key in @[ @"id", @"tabID", @"itemID" ]) {
        NSString *found = DPUUIDsIn([DPSwiftValue(state, key) description]).firstObject;
        if (found) return found;
    }
    return DPUUIDsIn([state description]).firstObject;
}

NSView *STRowForTabID(NSWindow *window, NSString *tabID) {
    if (!tabID) return nil;
    for (NSView *row in STRowsIn(window))
        if ([STTabIDForRow(row) isEqualToString:tabID]) return row;
    return nil;
}

NSMenuItem *STShownItem(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.hidden) continue;
        if ([item.title caseInsensitiveCompare:title] == NSOrderedSame) return item.enabled && item.target ? item : nil;
        NSMenuItem *inner = item.submenu ? STShownItem(item.submenu, title) : nil;
        if (inner) return inner;
    }
    return nil;
}

BOOL STRunMenuItem(NSView *row, NSString *title) {
    __attribute__((objc_precise_lifetime)) NSMenu *menu = row ? STInternalMenu(row) : nil;
    NSMenuItem *item = STShownItem(menu, title);
    if (!item) return NO;
    [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    return YES;
}

int STListPinnedStateOfRow(NSView *row);

int STPinnedStateOfRow(NSView *row) {
    NSView *content = row ? DPFindView(row, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabContentView); }) : nil;
    __attribute__((objc_precise_lifetime)) id attributes = content ? DPAttributes(content) : nil;
    BOOL *pinned = attributes ? DPIvar(attributes, "isInFavoritesOrPinnedContainer") : NULL;
    if (pinned) return *pinned ? 1 : 0;
    // Dia 1.60 dropped that field: the sidebar list's section says it instead (pinned section or normal tabs).
    return STListPinnedStateOfRow(row);
}

#import "STDia.h"
#import <objc/message.h>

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

// Dia's browser object for each window, learnt as Dia attaches it (-[ArcBrowser setWindow:]).
static NSMapTable *STWindowOfBrowser;  // browser -> window, both weak

static void STBrowser_setWindow(id self, SEL _cmd, NSWindow *window) {
    DPCallOriginal(STBrowser_setWindow, self, window);
    if (window) [STWindowOfBrowser setObject:window forKey:self];
}

static id STBrowserOf(NSWindow *window) {
    for (id browser in STWindowOfBrowser.keyEnumerator)
        if (window && [STWindowOfBrowser objectForKey:browser] == window) return browser;
    return nil;
}

static id STMsg(id object, SEL selector) {
    return [object respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

void STInstallDia(void) {
    STWindowOfBrowser = [NSMapTable weakToWeakObjectsMapTable];
    DPHook(DPDiaBrowser, @selector(setWindow:), (IMP)STBrowser_setWindow);
}

BOOL STIsNormalBrowserWindow(NSWindow *window) {
    if (!window.isVisible || !DPIsKind(window, DPDiaWindow)) return NO;
    // Little Dia and private windows are left alone. A window whose browser was attached before Shared Tabs loaded is
    // judged by its tab list alone.
    id browser = STBrowserOf(window);
    if ([browser respondsToSelector:@selector(type)] && ((NSInteger (*)(id, SEL))objc_msgSend)(browser, @selector(type)) != 0) return NO;
    id contextID = STMsg(STMsg(browser, @selector(context)), @selector(id));
    if ([contextID respondsToSelector:@selector(isIncognito)] && ((BOOL (*)(id, SEL))objc_msgSend)(contextID, @selector(isIncognito))) return NO;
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
    if ([identifier isKindOfClass:NSString.class]) return identifier;
    return window.identifier.length ? window.identifier : nil;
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


// Whether the row sits among the pinned items of its sidebar list or top bar (Dia 1.60 has no per-tab flag for it).
int STPinnedStateOfRow(NSView *row) { return row ? STListPinnedStateOfRow(row) : -1; }

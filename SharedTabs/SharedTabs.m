#import "STDia.h"
#import "STLog.h"

extern DPPatch DPSharedTabs;
void STInstallNewTabs(void);
void STInstallClose(void);
void STInstallLine(void);
void STInstallQuirks(void);
void STInstallOverlay(void);
void STRefreshOverlays(void);
void STInstallDebug(void);
void STScheduleDividerUpdate(void);
void STScheduleSweep(void);

static NSMenu *STPlacementChoices(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"New tabs"];
    NSArray *choices = @[ @[ @"Bottom of shared tabs", @"bottom" ], @[ @"Top of shared tabs", @"top" ], @[ @"Next to current tab", @"nextToCurrent" ] ];
    for (NSArray *choice in choices) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:choice[0] action:nil keyEquivalent:@""];
        item.representedObject = choice[1];
        [menu addItem:item];
    }
    return menu;
}

static NSString *STItemInfo(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray) {
        if ([item.title isEqualToString:title])
            return [NSString stringWithFormat:@"%@(hidden=%d enabled=%d target=%@)", title, item.hidden, item.enabled, NSStringFromClass([item.target class])];
        NSString *inner = item.submenu ? STItemInfo(item.submenu, title) : nil;
        if (inner) return inner;
    }
    return [title stringByAppendingString:@"(absent)"];
}

static NSString *STAllTitles(NSMenu *menu) {
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *item in menu.itemArray) {
        if (item.isSeparatorItem || item.hidden) continue;
        [titles addObject:item.submenu ? [NSString stringWithFormat:@"%@ [%@]", item.title, STAllTitles(item.submenu)] : item.title];
    }
    return [titles componentsJoinedByString:@" | "];
}

// Temporary (removed in Task 10): logs what Shared Tabs sees in the front window.
static void STLogRows(void) {
    NSWindow *front = NSApp.mainWindow;
    STLog(@"---- rows in %@ normal=%d id=%@ browserWindows=%lu", front.title, STIsNormalBrowserWindow(front), STWindowID(front),
          (unsigned long)STBrowserWindows().count);
    for (NSView *row in STRowsIn(front)) {
        __attribute__((objc_precise_lifetime)) NSMenu *menu = STInternalMenu(row);
        id state = DPTabState(row);
        STLog(@"row kind=%ld id=%@ selected=%d registered=%d uuids=%@ %@ %@", (long)STKindOfRow(row), STTabIDForRow(row),
              DPStateSelected(state), [STSharedRegistry() containsTabID:STTabIDForRow(row) ?: @""],
              [DPUUIDsIn([state description]) componentsJoinedByString:@","], STItemInfo(menu, STPinTitle), STItemInfo(menu, STUnpinTitle));
        STLog(@"    pinnedState=%d inGroup=%d menu: %@", STPinnedStateOfRow(row), STRowInGroup(row), STAllTitles(menu));
    }
}

// Temporary: group headers' menus, to learn Dia's wording for pinning a whole group.
static void STLogGroups(void) {
    NSWindow *front = NSApp.mainWindow;
    for (NSView *header in DPFindViews(DPDiaTabGroupHeader)) {
        if (header.window != front || header.hiddenOrHasHiddenAncestor) continue;
        __attribute__((objc_precise_lifetime)) NSMenu *menu = DPTabContextMenu(header);
        STLog(@"group header %@ menu: %@", NSStringFromClass(header.class), STAllTitles(menu));
    }
}

static void STInstallSharedTabs(void) {
    STInstallNewTabs();
    STInstallClose();
    STInstallLine();
    STInstallQuirks();
    STInstallOverlay();
    STInstallDebug();
    DPOnLaunch(^{
        DPAddMenuItem(@"Window", @"Shared Tabs: Log Rows", ^{ STLogRows(); STLogGroups(); });
        STLog(@"Shared Tabs loaded, on=%d", DPSharedTabs.on);
    });
}

static NSString *STVerifySharedTabs(DPPatch *patch) {
    if (!patch->on) return nil;
    BOOL any = NO;
    for (NSWindow *window in STBrowserWindows()) {
        for (NSView *row in STRowsIn(window)) {
            any = YES;
            __attribute__((objc_precise_lifetime)) NSMenu *menu = STInternalMenu(row);
            if (STShownItem(menu, STPinTitle) || STShownItem(menu, STUnpinTitle)) {
                STSetDiaHealthy(YES);
                return nil;
            }
        }
    }
    if (!any) return nil;
    STSetDiaHealthy(NO);
    STLog(@"verify: Pin as Tab not found");
    return @"Pin as Tab not found";
}

// Switching on shares what is already open (spec 5.7); switching off is Task 9.
static void STApplySharedTabs(DPPatch *patch) {
    if (patch->on) STScheduleSweep();
    STScheduleDividerUpdate();
    STRefreshOverlays();
}

DP_PATCH(DPSharedTabs) {
    .key = @"sharedTabs",
    .defaultOn = NO,
    .title = @"Shared Tabs",
    .detail = @"Show every tab in every window, like pinned tabs: one live page that moves to the window you pick it in.",
    .symbol = @"rectangle.on.rectangle",
    .tint = @"systemBlueColor",
    .section = @"Sidebar & Tab Bar",
    .choice = @"sharedTabsNewTabPlacement",
    .defaultChoice = @"bottom",
    .choices = STPlacementChoices,
    .install = STInstallSharedTabs,
    .verify = STVerifySharedTabs,
    .apply = STApplySharedTabs,
};

// Task 8: shared tabs behave like normal tabs in their right-click menu.
// Dia's pinned-only items make no sense below the line: "Unpin" (Shared Tabs would pin it again) and "Edit Pinned Page"
// (a shared tab has no fixed address). They are hidden in menus the owner opens; Shared Tabs' own menu reads still see
// them, because closing a shared tab runs Dia's Unpin.
#import "STDia.h"
#import "STLog.h"

BOOL STRowIsShared(NSView *row);

static int STInternalMenus;  // > 0 while Shared Tabs itself builds a menu to read or run an item

NSMenu *STInternalMenu(NSView *row) {
    STInternalMenus++;
    NSMenu *menu = DPTabContextMenu(row);
    STInternalMenus--;
    return menu;
}

static void STHidePinnedOnlyItems(NSMenu *menu) {
    for (NSMenuItem *item in menu.itemArray) {
        NSString *title = item.title;
        if ([title isEqualToString:STUnpinTitle] || [title isEqualToString:@"Edit Pinned Page"] || [title isEqualToString:STReplaceTitle])
            item.hidden = YES;
    }
}

static NSMenu *STRow_menuForEvent(NSView *self, SEL _cmd, NSEvent *event) {
    NSMenu *menu = DPCallOriginal(STRow_menuForEvent, self, event);
    if (menu && !STInternalMenus && STActive() && STPinnedStateOfRow(self) == 1 && STRowIsShared(self)) STHidePinnedOnlyItems(menu);
    return menu;
}

void STInstallQuirks(void) {
    DPOnLaunch(^{ DPHook(DPDiaTabView, @selector(menuForEvent:), (IMP)STRow_menuForEvent); });
}

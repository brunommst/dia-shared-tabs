// Task 5: ⌘W or X on a shared tab closes it for real, in every window.
// Dia's own steps: Unpin (the tab becomes a normal tab in this window), then the normal tab's own close.
#import "STDia.h"
#import "STLog.h"
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"
#import <objc/message.h>

static NSMutableSet<NSString *> *STClosingIDs;
void STSettlePendingDrop(void);

BOOL STIsClosing(NSString *tabID) { return tabID && [STClosingIDs containsObject:tabID]; }

static void STForgetClosing(NSString *tabID) {
    // Kept a moment longer, so a sweep cannot re-pin the tab while Dia finishes closing it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [STClosingIDs removeObject:tabID]; });
}

static void STFinishClose(NSString *tabID, NSWindow *window, int tries) {
    NSView *row = STRowForTabID(window, tabID);
    NSView *content = row && STPinnedStateOfRow(row) == 0
        ? DPFindView(row, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabContentView); }) : nil;
    SEL clicked = NSSelectorFromString(@"closeButtonClicked");
    if ([content respondsToSelector:clicked]) {
        row.alphaValue = 0;  // the unpinned row would otherwise flash in the normal section
        DPWithoutAnimation(^{ ((void (*)(id, SEL))objc_msgSend)(content, clicked); });
        // Rows are recycled cells: show it again once Dia has removed this tab from it.
        __weak NSView *weakRow = row;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ weakRow.alphaValue = 1; });
        STLog(@"closed %@", tabID);
        return STForgetClosing(tabID);
    }
    if (tries <= 0) {
        // Not lost: it is a normal tab in this window now, and the next sweep shares it again.
        STLog(@"could not close %@ after unpinning; it stays open", tabID);
        return STForgetClosing(tabID);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 50), dispatch_get_main_queue(), ^{ STFinishClose(tabID, window, tries - 1); });
}

BOOL STCloseShared(NSView *row) {
    NSString *tabID = STTabIDForRow(row);
    if (!tabID || !STActive() || ![STSharedRegistry() containsTabID:tabID] || STIsClosing(tabID)) return NO;
    if (STPinnedStateOfRow(row) != 1) return NO;  // no longer pinned (grouped or dragged out): Dia's own close applies
    NSWindow *window = row.window;
    [STClosingIDs addObject:tabID];
    __block BOOL unpinned = NO;
    DPWithoutAnimation(^{ unpinned = STRunMenuItem(row, STUnpinTitle); });
    if (!unpinned) {
        [STClosingIDs removeObject:tabID];
        STLog(@"close %@: Unpin not available; nothing done", tabID);
        return YES;  // a pinned tab's ⌘W does nothing anyway
    }
    [STSharedRegistry() removeTabID:tabID];
    STFinishClose(tabID, window, 50);
    return YES;
}

static BOOL STIsCloseTabKey(NSEvent *event) {
    NSEventModifierFlags mods = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    return mods == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers isEqualToString:@"w"];
}

static void STContent_closeButtonClicked(NSView *self, SEL _cmd) {
    STSettlePendingDrop();
    NSView *row = DPEnclosingTab(self);
    NSString *tabID = STTabIDForRow(row);
    if (STActive() && tabID && [STSharedRegistry() containsTabID:tabID] && STCloseShared(row)) return;
    DPCallOriginal(STContent_closeButtonClicked, self);
}

void STInstallClose(void) {
    STClosingIDs = [NSMutableSet set];
    DPOnLaunch(^{
        DPHook(DPDiaTabContentView, NSSelectorFromString(@"closeButtonClicked"), (IMP)STContent_closeButtonClicked);
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if (!STActive() || !STIsCloseTabKey(event) || !STIsNormalBrowserWindow(event.window)) return event;
        STSettlePendingDrop();
        NSView *row = STSelectedRow(event.window);
        NSString *tabID = STTabIDForRow(row);
        if (!tabID || ![STSharedRegistry() containsTabID:tabID]) return event;
        if (event.isARepeat) return nil;
        return STCloseShared(row) ? nil : event;
    }];
}

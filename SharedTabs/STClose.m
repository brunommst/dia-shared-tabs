// Task 5: ⌘W or X on a shared tab closes it for real, in every window.
// Dia's own steps: Unpin (the tab becomes a normal tab in this window), then the normal tab's own close.
#import "STDia.h"
#import "STLog.h"
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"
#import <objc/message.h>

static NSMutableSet<NSString *> *STClosingIDs;
BOOL STRowIsShared(NSView *row);
NSString *STKeyOfView(NSView *view);
NSView *STViewForKey(NSWindow *window, NSString *key, BOOL scroll);

BOOL STIsClosing(NSString *tabID) { return tabID && [STClosingIDs containsObject:tabID]; }

static void STForgetClosing(NSString *tabID) {
    // Kept a moment longer, so a sweep cannot re-pin the tab while Dia finishes closing it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [STClosingIDs removeObject:tabID]; });
}

// The unpinned tab lands at the top of the normal tabs, which can be scrolled out of sight in a long list: then it is
// found by its list key (scrolling it into view) instead of among the rows on screen.
static NSView *STUnpinnedRow(NSString *tabID, NSString *key, NSWindow *window) {
    NSView *row = STRowForTabID(window, tabID);
    if (!row && key) row = STViewForKey(window, key, YES);
    return row;
}

static void STFinishClose(NSString *tabID, NSString *key, NSWindow *window, int tries) {
    NSView *row = STUnpinnedRow(tabID, key, window);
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 50), dispatch_get_main_queue(), ^{ STFinishClose(tabID, key, window, tries - 1); });
}

static void STUnpinThenClose(NSString *tabID, NSString *key, NSWindow *window, int tries) {
    NSView *row = STUnpinnedRow(tabID, key, window);
    __block BOOL unpinned = NO;
    if (row) DPWithoutAnimation(^{ unpinned = STRunMenuItem(row, STUnpinTitle); });
    if (unpinned) {
        [STSharedRegistry() removeTabID:tabID];
        STFinishClose(tabID, key, window, 50);
        return;
    }
    if (tries <= 0) {
        [STClosingIDs removeObject:tabID];
        STLog(@"close %@: Unpin never became available; nothing closed", tabID);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{ STUnpinThenClose(tabID, key, window, tries - 1); });
}

// A shared tab below the line: Unpin, then the normal tab's own close. A tab inside a shared group leaves the group first.
BOOL STCloseShared(NSView *row) {
    NSString *tabID = STTabIDForRow(row);
    if (!tabID || !STActive() || STIsClosing(tabID) || STPinnedStateOfRow(row) != 1 || !STRowIsShared(row)) return NO;
    NSWindow *window = row.window;
    NSString *key = STKeyOfView(row);  // a tab keeps its list key when Dia unpins it
    [STClosingIDs addObject:tabID];
    if (STRunMenuItem(row, STUnpinTitle)) {
        [STSharedRegistry() removeTabID:tabID];
        STFinishClose(tabID, key, window, 50);
        return YES;
    }
    if (STRunMenuItem(row, @"Remove from Group")) {
        STLog(@"close %@: left its group first", tabID);
        STUnpinThenClose(tabID, key, window, 10);
        return YES;
    }
    [STClosingIDs removeObject:tabID];
    STLog(@"close %@: neither Unpin nor Remove from Group available; Dia's own action runs", tabID);
    return NO;
}

static BOOL STIsCloseTabKey(NSEvent *event) {
    NSEventModifierFlags mods = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    return mods == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers isEqualToString:@"w"];
}

static void STContent_closeButtonClicked(NSView *self, SEL _cmd) {
    NSView *row = DPEnclosingTab(self);
    if (STActive() && row && STCloseShared(row)) return;
    DPCallOriginal(STContent_closeButtonClicked, self);
}

void STInstallClose(void) {
    STClosingIDs = [NSMutableSet set];
    DPOnLaunch(^{
        DPHook(DPDiaTabContentView, NSSelectorFromString(@"closeButtonClicked"), (IMP)STContent_closeButtonClicked);
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if (!STActive() || !STIsCloseTabKey(event) || !STIsNormalBrowserWindow(event.window)) return event;
        NSView *row = STSelectedRow(event.window);
        if (!row || STPinnedStateOfRow(row) != 1 || !STRowIsShared(row)) return event;
        if (event.isARepeat) return nil;
        return STCloseShared(row) ? nil : event;
    }];
}

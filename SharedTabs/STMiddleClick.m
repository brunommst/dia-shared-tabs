// Middle-click on a sidebar tab:
// - a shared tab (below the line) closes, as with ⌘W;
// - a real pinned tab (above the line) closes its page but stays pinned: Unload Tab (the Unload Tabs tweak), or Dia's own
//   "close page, keep tab" action (the minus button) when that item is missing.
// Normal tabs keep Dia's own middle-click. The tab is the one under the pointer at the press and at the release.
#import "STDia.h"
#import "STLog.h"
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"
#import <objc/message.h>

BOOL STRowIsShared(NSView *row);
BOOL STCloseShared(NSView *row);

static __weak NSView *STPressedRow;  // the tab under the pointer when the middle button went down, if Shared Tabs owns it

static NSView *STRowAt(NSEvent *event) {
    NSView *content = event.window.contentView;
    NSView *hit = [content hitTest:[content.superview convertPoint:event.locationInWindow fromView:nil]];
    while (hit && !DPIsKind(hit, DPDiaTabView)) hit = hit.superview;
    return hit;
}

// Only pinned rows: shared ones close, real ones unload.
static BOOL STHandles(NSView *row) {
    return row && STActive() && STIsNormalBrowserWindow(row.window) && STPinnedStateOfRow(row) == 1;
}

static void STUnloadPinned(NSView *row) {
    if (STRunMenuItem(row, @"Unload Tab")) return STLog(@"middle-click: unloaded a pinned tab");
    NSView *content = DPFindView(row, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabContentView); });
    SEL clicked = NSSelectorFromString(@"closeButtonClicked");
    BOOL done = [content respondsToSelector:clicked] &&
                DPClickKeepingTab(content, ^{ ((void (*)(id, SEL))objc_msgSend)(content, clicked); });
    STLog(@"middle-click: %@", done ? @"closed a pinned tab's page, keeping the tab" : @"could not unload the pinned tab");
}

static NSEvent *STMiddleClick(NSEvent *event) {
    if (event.buttonNumber != 2) return event;
    NSView *row = STRowAt(event);
    if (event.type == NSEventTypeOtherMouseDown) {
        STPressedRow = STHandles(row) ? row : nil;
        return STPressedRow ? nil : event;
    }
    NSView *pressed = STPressedRow;
    STPressedRow = nil;
    if (!pressed) return event;
    if (row != pressed) return nil;  // released elsewhere: nothing happens
    if (STRowIsShared(row)) {
        if (!STCloseShared(row)) STLog(@"middle-click: shared tab did not close");
    } else {
        STUnloadPinned(row);
    }
    return nil;
}

void STInstallMiddleClick(void) {
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskOtherMouseDown | NSEventMaskOtherMouseUp
                                          handler:^NSEvent *(NSEvent *event) { return STMiddleClick(event); }];
}

// Middle-click on a sidebar tab:
// - a shared tab (below the line) closes, as with ⌘W;
// - a real pinned tab (above the line) closes its page but stays pinned, with Unload Tab from DiaTweaks' Unload Tabs.
// Normal tabs keep Dia's own middle-click. The tab is the one under the pointer at the press and at the release.
#import "STDia.h"
#import "STLog.h"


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
    BOOL done = STRunMenuItem(row, @"Unload Tab");
    STLog(@"middle-click: %@", done ? @"unloaded a pinned tab" : @"no Unload Tab (is DiaTweaks' Unload Tabs on?)");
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

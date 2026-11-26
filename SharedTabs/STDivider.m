// Task 6: a thin line between real pinned tabs and shared tabs, and drags across it.
// The line moves only when Dia lays out the tab list; drags are reconciled once, after the drop.
#import "STDia.h"
#import "STLog.h"
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"
#import <objc/runtime.h>

static char STDividerKey;
static BOOL STDividerPending;
static NSString *STPressedTabID;  // the row under the last mouse-down: what a drag carries

static NSCollectionView *STCollectionOf(NSView *row) {
    for (NSView *view = row.superview; view; view = view.superview)
        if ([view isKindOfClass:NSCollectionView.class]) return (NSCollectionView *)view;
    return nil;
}

static NSView *STDividerIn(NSCollectionView *collection, BOOL create) {
    NSView *line = objc_getAssociatedObject(collection, &STDividerKey);
    if (line || !create) return line;
    line = [[NSView alloc] initWithFrame:NSZeroRect];
    line.wantsLayer = YES;
    line.layer.backgroundColor = NSColor.separatorColor.CGColor;
    objc_setAssociatedObject(collection, &STDividerKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [collection addSubview:line];
    return line;
}

// The first shared row with a real pinned row (or nothing that is a row) right above it.
static NSView *STFirstSharedRow(NSWindow *window) {
    STRegistry *registry = STSharedRegistry();
    NSView *previous = nil;
    for (NSView *row in STRowsIn(window)) {
        NSString *tabID = STTabIDForRow(row);
        BOOL shared = tabID && [registry containsTabID:tabID];
        if (shared && (!previous || ![registry containsTabID:STTabIDForRow(previous) ?: @""])) return row;
        if (shared) return nil;  // the true first shared row is scrolled out of view above
        previous = row;
    }
    return nil;
}

static void STUpdateDividers(void) {
    STDividerPending = NO;
    for (NSWindow *window in STBrowserWindows()) {
        NSView *first = STActive() ? STFirstSharedRow(window) : nil;
        NSCollectionView *collection = first ? STCollectionOf(first) : nil;
        for (NSView *row in STRowsIn(window)) {
            NSCollectionView *other = STCollectionOf(row);
            if (other && other != collection) STDividerIn(other, NO).hidden = YES;
        }
        if (!collection) continue;
        NSRect frame = [first convertRect:first.bounds toView:collection];
        CGFloat y = collection.isFlipped ? NSMinY(frame) - 2 : NSMaxY(frame) + 1;
        NSView *line = STDividerIn(collection, YES);
        DPWithoutAnimation(^{
            line.frame = NSMakeRect(NSMinX(frame) + 10, y, NSWidth(frame) - 20, 1);
            line.hidden = NO;
        });
    }
}

void STScheduleDividerUpdate(void) {
    if (STDividerPending) return;
    STDividerPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{ STUpdateDividers(); });
}

// A dropped tab becomes shared only with a shared row above it, and real pinned only with a real pinned row below it.
static void STReconcileDrop(NSString *tabID) {
    if (!tabID || !STActive()) return;
    STRegistry *registry = STSharedRegistry();
    for (NSWindow *window in STBrowserWindows()) {
        NSArray<NSView *> *rows = STRowsIn(window);
        NSUInteger index = [rows indexOfObjectPassingTest:^BOOL(NSView *row, NSUInteger i, BOOL *stop) {
            return [STTabIDForRow(row) isEqualToString:tabID];
        }];
        if (index == NSNotFound) continue;
        int state = STPinnedStateOfRow(rows[index]);
        if (state == 0) {
            [registry removeTabID:tabID];  // dragged out of the pinned list; the next sweep shares it again
            STLog(@"drop %@: now a normal tab", tabID);
            return;
        }
        if (state != 1) return;
        BOOL sharedAbove = NO, realBelow = NO;
        for (NSUInteger i = 0; i < rows.count; i++) {
            if (i == index || STPinnedStateOfRow(rows[i]) != 1) continue;
            BOOL shared = [registry containsTabID:STTabIDForRow(rows[i]) ?: @""];
            if (i < index && shared) sharedAbove = YES;
            if (i > index && !shared) realBelow = YES;
        }
        BOOL wasShared = [registry containsTabID:tabID];
        if (sharedAbove && !wasShared) {
            [registry addTabID:tabID at:[NSDate date]];
            STLog(@"drop %@: below the line, now shared", tabID);
        } else if (realBelow && wasShared) {
            [registry removeTabID:tabID];
            STLog(@"drop %@: above the line, now real pinned", tabID);
        }
        STScheduleDividerUpdate();
        return;
    }
}

static void STLayout_prepare(id self, SEL _cmd) {
    DPCallOriginal(STLayout_prepare, self);
    if (STActive()) STScheduleDividerUpdate();
}

static BOOL STTabList_perform(id self, SEL _cmd, id info) {
    BOOL result = DPCallOriginal(STTabList_perform, self, info);
    NSString *tabID = STPressedTabID;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ STReconcileDrop(tabID); });
    return result;
}

void STInstallDivider(void) {
    DPOnLaunch(^{
        DPHook(DPDiaTabListLayout, @selector(prepareLayout), (IMP)STLayout_prepare);
        DPHook(DPDiaTabList, @selector(performDragOperation:), (IMP)STTabList_perform);
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        if (!STActive() || !event.window) return event;
        NSView *hit = [event.window.contentView hitTest:[event.window.contentView convertPoint:event.locationInWindow fromView:nil]];
        NSView *row = DPEnclosingTab(hit);
        STPressedTabID = row ? STTabIDForRow(row) : nil;
        return event;
    }];
}

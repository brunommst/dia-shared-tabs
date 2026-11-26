// Task 6: a thin line between real pinned tabs and shared tabs, and drags across it.
// The line moves only when Dia lays out the tab list; drags are reconciled once, after the drop.
#import "STDia.h"
#import "STLog.h"
#import "Patches/PinnedTabCloseButton/PinnedTabs.h"
#import <objc/runtime.h>

static char STDividerKey;
static BOOL STDividerPending;
// The row under the last mouse-down, and where it was: a drag carries it, and it moves only if dropped elsewhere.
static NSString *STPressedTabID;
static NSUInteger STPressedIndex;
static __weak NSWindow *STPressedWindow;
static CFTimeInterval STPressedAt;
static BOOL STMoveCheckPending;
static int STMoveChecksLeft;
static NSMutableDictionary<NSValue *, NSNumber *> *STLastDividerState;  // per window, so the log only shows changes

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

static BOOL STRowIsShared(NSView *row) {
    NSString *tabID = STTabIDForRow(row);
    return tabID && STPinnedStateOfRow(row) == 1 && [STSharedRegistry() containsTabID:tabID];
}

// The first tab list item (a loose row, or a whole group) that holds shared rows and has no shared item above it.
// Rows off screen are not views, so with nothing shown above it the item counts as first only if the list is scrolled to
// the top, or something that is not a tab row (favourites, a folder or group header) shows above it.
static NSView *STFirstSharedItem(NSWindow *window) {
    NSView *previousItem = nil, *currentItem = nil;
    BOOL currentShared = NO;
    NSView *found = nil;
    BOOL foundHasPrevious = NO;
    for (NSView *row in STRowsIn(window)) {
        NSView *item = STItemViewOf(row);
        if (item != currentItem) {
            if (currentItem && currentShared) {
                found = currentItem;
                foundHasPrevious = previousItem != nil;
                break;
            }
            if (currentItem) previousItem = currentItem;
            currentItem = item;
            currentShared = NO;
        }
        currentShared |= STRowIsShared(row);
    }
    if (!found && currentItem && currentShared) {
        found = currentItem;
        foundHasPrevious = previousItem != nil;
    }
    if (!found) return nil;
    if (foundHasPrevious) return found;  // the item above holds real pinned or normal rows
    NSClipView *clip = found.enclosingScrollView.contentView;
    if (!clip) return found;
    NSRect inClip = [found convertRect:found.bounds toView:clip];
    CGFloat gapAbove = clip.isFlipped ? NSMinY(inClip) - NSMinY(clip.bounds) : NSMaxY(clip.bounds) - NSMaxY(inClip);
    CGFloat scrolled = clip.isFlipped ? NSMinY(clip.bounds) : 0;
    return (scrolled <= 1 || gapAbove > 8) ? found : nil;
}

// Dia's own thin line between pinned and normal tabs; hidden while Shared Tabs is on, so shared tabs read as normal tabs.
static void STHideDiaSeparator(NSWindow *window, BOOL hide) {
    NSView *separator = DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabListSeparator); });
    for (CALayer *layer in separator.layer.sublayers)
        if (NSHeight(layer.frame) <= 1.5 && NSWidth(layer.frame) > 20) layer.hidden = hide;
}

static void STUpdateDividers(void) {
    STDividerPending = NO;
    for (NSWindow *window in STBrowserWindows()) {
        STHideDiaSeparator(window, STActive());
        NSView *first = STActive() ? STFirstSharedItem(window) : nil;
        NSValue *key = [NSValue valueWithNonretainedObject:window];
        if (![STLastDividerState[key] isEqual:@(first != nil)]) {
            STLastDividerState[key] = @(first != nil);
            STLog(@"divider in %@: %@ (rows=%lu)", window.title, first ? NSStringFromClass(first.class) : @"none", (unsigned long)STRowsIn(window).count);
        }
        NSCollectionView *collection = first ? STCollectionOf(first) : nil;
        for (NSView *row in STRowsIn(window)) {
            NSCollectionView *other = STCollectionOf(row);
            if (other && other != collection) STDividerIn(other, NO).hidden = YES;
        }
        if (!collection) continue;
        NSRect frame = [first convertRect:first.bounds toView:collection];
        CGFloat y = collection.isFlipped ? NSMinY(frame) - 3 : NSMaxY(frame) + 1;
        NSView *line = STDividerIn(collection, YES);
        DPWithoutAnimation(^{
            line.frame = NSMakeRect(NSMinX(frame) + 10, y, NSWidth(frame) - 20, 2);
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

static NSUInteger STIndexOfTab(NSArray<NSView *> *rows, NSString *tabID) {
    return [rows indexOfObjectPassingTest:^BOOL(NSView *row, NSUInteger i, BOOL *stop) { return [STTabIDForRow(row) isEqualToString:tabID]; }];
}

// Dia's drop goes through its own collection view code, so watch for the pressed row landing somewhere new instead.
static void STCheckPressedMoved(void) {
    STMoveCheckPending = NO;
    NSWindow *window = STPressedWindow;
    NSString *tabID = STPressedTabID;
    if (!tabID || !window || CACurrentMediaTime() - STPressedAt > 15) return;
    if (NSEvent.pressedMouseButtons & 1) {  // still dragging: look again shortly
        STMoveCheckPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ STCheckPressedMoved(); });
        return;
    }
    NSUInteger index = STIndexOfTab(STRowsIn(window), tabID);
    STLog(@"drag check %@: index %lu -> %lu", tabID, (unsigned long)STPressedIndex, (unsigned long)index);
    if (index == NSNotFound || index == STPressedIndex) {
        // Dia may still be animating the drop into place: look a few more times.
        if (STMoveChecksLeft-- > 0) {
            STMoveCheckPending = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ STCheckPressedMoved(); });
        }
        return;
    }
    STPressedTabID = nil;
    STReconcileDrop(tabID);
}

// Called before ⌘W or X acts, so a tab dragged a moment ago is judged where it is now.
void STSettlePendingDrop(void) {
    NSWindow *window = STPressedWindow;
    NSString *tabID = STPressedTabID;
    if (!tabID || !window) return;
    NSUInteger index = STIndexOfTab(STRowsIn(window), tabID);
    if (index == NSNotFound || index == STPressedIndex) return;
    STPressedTabID = nil;
    STReconcileDrop(tabID);
}

static void STLayout_prepare(id self, SEL _cmd) {
    DPCallOriginal(STLayout_prepare, self);
    if (!STActive()) return;
    STScheduleDividerUpdate();
    if (STPressedTabID && !STMoveCheckPending) {
        STMoveCheckPending = YES;
        STMoveChecksLeft = 6;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ STCheckPressedMoved(); });
    }
}

void STInstallDivider(void) {
    STLastDividerState = [NSMutableDictionary dictionary];
    DPOnLaunch(^{
        DPHook(DPDiaTabListLayout, @selector(prepareLayout), (IMP)STLayout_prepare);
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        if (!STActive() || !event.window) return event;
        // Find the row by position: Dia's hosting views can sit above the row in hit testing.
        NSView *row = nil;
        for (NSView *candidate in STRowsIn(event.window))
            if (NSPointInRect(event.locationInWindow, [candidate convertRect:candidate.bounds toView:nil])) { row = candidate; break; }
        STPressedTabID = row ? STTabIDForRow(row) : nil;
        STPressedWindow = event.window;
        STPressedAt = CACurrentMediaTime();
        STPressedIndex = STPressedTabID ? STIndexOfTab(STRowsIn(event.window), STPressedTabID) : NSNotFound;
        return event;
    }];
}

// Task 6: the line between real pinned items and shared items, the gap around it, and drags across it.
//
// Dia's tab list is a collection view. Section 0 holds the pinned items (loose tabs and whole groups), and its last item
// is Dia's own thin pinned/normal separator. Shared items sit at the end of section 0, so the line goes above the first
// shared item: index B in section 0. Items at B and after (and every later section) move down by STGap to make room.
// B is worked out from the items on screen; off-screen items keep the answer they had when last seen.
// Dragging: the item you drop is shared if it lands below the line, and real pinned if above.
#import "STDia.h"
#import "STLog.h"
#import <objc/runtime.h>

static const CGFloat STGap = 14;  // extra space between real pinned and shared items
static const CGFloat STLineHeight = 2;

static char STLineKey, STBoundaryKey, STShiftKey, STAppliedKey, STStatusKey, STCountKey, STSeparatorKey;

typedef NS_ENUM(NSInteger, STItemStatus) { STItemUnknown, STItemReal, STItemShared };

typedef NSCollectionViewLayoutAttributes *(*STItemIMP)(id, SEL, NSIndexPath *);

static STItemIMP STDiaItemIMP(void) {
    static STItemIMP imp;
    if (!imp) imp = (STItemIMP)DPDiaIMP(objc_getClass(DPDiaTabListLayout), @selector(layoutAttributesForItemAtIndexPath:));
    return imp;
}

// Dia's cached attributes for an item, before any hook copies them.
static NSCollectionViewLayoutAttributes *STDiaItem(NSCollectionViewLayout *layout, NSInteger item, NSInteger section) {
    STItemIMP imp = STDiaItemIMP();
    return imp ? imp(layout, @selector(layoutAttributesForItemAtIndexPath:), [NSIndexPath indexPathForItem:item inSection:section]) : nil;
}

static CGFloat STApplied(NSCollectionViewLayoutAttributes *attributes) { return [DPGet(attributes, &STAppliedKey) doubleValue]; }

static NSRect STDiaFrame(NSCollectionViewLayoutAttributes *attributes) {
    NSRect frame = attributes.frame;
    frame.origin.y -= STApplied(attributes);
    return frame;
}

static NSInteger STPinnedCount(NSCollectionView *list) {
    if (!list.numberOfSections) return 0;
    return MAX(0, [list numberOfItemsInSection:0] - 1);  // the last item is Dia's separator
}

static NSArray<NSView *> *STRowsInItem(NSView *itemView) {
    NSMutableArray *rows = [NSMutableArray array];
    Class tab = objc_getClass(DPDiaTabView);
    NSMutableArray<NSView *> *stack = [NSMutableArray arrayWithObject:itemView];
    while (stack.count) {
        NSView *view = stack.lastObject;
        [stack removeLastObject];
        if (view.hidden) continue;
        if ([view isKindOfClass:tab]) [rows addObject:view];
        else [stack addObjectsFromArray:view.subviews];
    }
    return rows;
}

// Shared if any row is shared; real only when every row is known to be a pinned tab nobody shared.
// A row mid-update (no tab ID, or no page yet) makes the item unknown rather than real, so the line does not jump.
static STItemStatus STStatusOfItemView(NSView *itemView) {
    NSArray<NSView *> *rows = STRowsInItem(itemView);
    if (!rows.count) return STItemUnknown;
    STRegistry *registry = STSharedRegistry();
    BOOL allKnown = YES;
    for (NSView *row in rows) {
        NSString *tabID = STTabIDForRow(row);
        int state = STPinnedStateOfRow(row);
        if (tabID && state == 1 && [registry containsTabID:tabID]) return STItemShared;
        if (!tabID || state != 1) allKnown = NO;
    }
    return allKnown ? STItemReal : STItemUnknown;
}

// Index of the first shared item in section 0, or the pinned count when there is none (the line then sits at the end).
static NSInteger STComputeBoundary(NSCollectionView *list, NSCollectionViewLayout *layout) {
    NSInteger count = STPinnedCount(list);
    NSMutableDictionary<NSNumber *, NSNumber *> *statuses = DPGet(layout, &STStatusKey);
    if (!statuses || ![DPGet(layout, &STCountKey) isEqual:@(count)]) {
        statuses = [NSMutableDictionary dictionary];  // items were added or removed: old answers no longer line up
        DPSet(layout, &STStatusKey, statuses);
        DPSet(layout, &STCountKey, @(count));
    }
    for (NSIndexPath *path in list.indexPathsForVisibleItems) {
        if (path.section != 0 || path.item >= count) continue;
        NSView *view = [list itemAtIndexPath:path].view;
        STItemStatus status = view ? STStatusOfItemView(view) : STItemUnknown;
        if (status != STItemUnknown) statuses[@(path.item)] = @(status);
    }
    for (NSInteger i = 0; i < count; i++)
        if ([statuses[@(i)] integerValue] == STItemShared) return i;
    NSNumber *previous = DPGet(layout, &STBoundaryKey);
    // No shared item seen: keep the last answer if it still fits, else the end of the pinned list.
    if (previous && previous.integerValue < count && ![statuses[previous] isEqual:@(STItemReal)]) return previous.integerValue;
    return count;
}

// Dia's separator item (the last of section 0) is folded away, so normal tabs sit right under the shared ones.
static CGFloat STSeparatorHeight(NSCollectionViewLayout *layout) { return [DPGet(layout, &STSeparatorKey) doubleValue]; }

static BOOL STIsSeparator(NSCollectionViewLayout *layout, NSIndexPath *path) {
    return path.section == 0 && path.item == STPinnedCount(layout.collectionView);
}

static CGFloat STShiftFor(NSCollectionViewLayout *layout, NSIndexPath *path, NSInteger boundary) {
    if (path.section == 0) return path.item < boundary ? 0 : STGap;
    return STGap - STSeparatorHeight(layout);
}

static void STHideIfSeparator(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes, BOOL on) {
    if (!STIsSeparator(layout, attributes.indexPath)) return;
    attributes.alpha = on ? 0 : 1;
    attributes.hidden = on;
}

// Dia keeps its computed rows and reads them directly, so the shift goes into those cached objects, as Collapse Pinned does.
static void STAlign(NSCollectionViewLayout *layout, NSInteger boundary, BOOL on) {
    NSCollectionView *list = layout.collectionView;
    double *height = DPIvar(layout, "contentHeight");
    NSCollectionViewLayoutAttributes *first = STDiaItem(layout, 0, 0);
    BOOL aligned = first && DPGet(first, &STAppliedKey) != nil;  // a fresh cache from Dia carries no gap yet
    CGFloat before = aligned ? [DPGet(layout, &STShiftKey) doubleValue] : 0, now = on ? STGap - STSeparatorHeight(layout) : 0;
    for (NSInteger section = 0; section < list.numberOfSections; section++)
        for (NSInteger item = 0, count = [list numberOfItemsInSection:section]; item < count; item++) {
            NSCollectionViewLayoutAttributes *attributes = STDiaItem(layout, item, section);
            if (!attributes) continue;
            CGFloat want = on ? STShiftFor(layout, attributes.indexPath, boundary) : 0, applied = STApplied(attributes);
            if (want != applied) attributes.frame = NSOffsetRect(attributes.frame, 0, want - applied);
            DPSet(attributes, &STAppliedKey, @(want));
            STHideIfSeparator(layout, attributes, on);
        }
    if (height) *height = MAX(0, *height + now - before);
    DPSet(layout, &STShiftKey, @(now));
}

static NSView *STLineIn(NSCollectionView *list) {
    NSView *line = DPGet(list, &STLineKey);
    if (!line) {
        line = [[NSView alloc] initWithFrame:NSZeroRect];
        line.wantsLayer = YES;
        DPSet(list, &STLineKey, line);
    }
    if (line.superview != list) [list addSubview:line];
    return line;
}

static void STPlaceLine(NSCollectionViewLayout *layout, NSInteger boundary, BOOL on) {
    NSCollectionView *list = layout.collectionView;
    NSView *line = on ? STLineIn(list) : DPGet(list, &STLineKey);
    NSCollectionViewLayoutAttributes *below = on ? STDiaItem(layout, boundary, 0) : nil;
    if (!below) {
        line.hidden = YES;
        return;
    }
    // The line sits in the middle of the gap above item B (Dia's separator when no shared item exists).
    NSRect frame = STDiaFrame(below);
    CGFloat y = list.isFlipped ? NSMinY(frame) + STGap / 2 - STLineHeight / 2 : NSMaxY(frame) - STGap / 2 - STLineHeight / 2;
    [list.effectiveAppearance performAsCurrentDrawingAppearance:^{ line.layer.backgroundColor = NSColor.separatorColor.CGColor; }];
    DPWithoutAnimation(^{
        line.frame = NSMakeRect(12, y, NSWidth(list.bounds) - 24, STLineHeight);
        line.hidden = NO;
    });
}

// Dia's own thin line between pinned and normal tabs; hidden while Shared Tabs is on, so shared tabs read as normal tabs.
static void STHideDiaSeparator(NSCollectionView *list, BOOL hide) {
    NSView *separator = DPFindView(list, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabListSeparator); });
    for (CALayer *layer in separator.layer.sublayers)
        if (NSHeight(layer.frame) <= 1.5 && NSWidth(layer.frame) > 20) layer.hidden = hide;
}

void STRecordLayout(NSCollectionViewLayout *layout);

static void STLayout_prepare(NSCollectionViewLayout *self, SEL _cmd) {
    DPCallOriginal(STLayout_prepare, self);
    NSCollectionView *list = self.collectionView;
    if (!DPIsKind(list, DPDiaTabListCollection) || !STIsNormalBrowserWindow(list.window)) return;
    STRecordLayout(self);
    BOOL on = STActive();
    if (!on && !DPGet(self, &STShiftKey)) return;
    NSInteger boundary = on ? STComputeBoundary(list, self) : 0;
    NSCollectionViewLayoutAttributes *separator = STDiaItem(self, STPinnedCount(list), 0);
    CGFloat separatorHeight = separator ? NSHeight(STDiaFrame(separator)) : 0;
    DPSet(self, &STSeparatorKey, @(separatorHeight < 40 ? separatorHeight : 0));  // only a thin item is Dia's separator
    if (![DPGet(self, &STBoundaryKey) isEqual:@(boundary)])
        STLog(@"line in %@ at item %ld of %ld", list.window.title, (long)boundary, (long)STPinnedCount(list));
    DPSet(self, &STBoundaryKey, on ? @(boundary) : nil);
    STAlign(self, boundary, on);
    STPlaceLine(self, boundary, on);
    STHideDiaSeparator(list, on);
    if (!on) DPSet(self, &STShiftKey, nil);
}

static NSCollectionViewLayoutAttributes *STMoved(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes) {
    NSNumber *boundary = DPGet(layout, &STBoundaryKey);
    if (!attributes || !boundary) return attributes;
    CGFloat want = STShiftFor(layout, attributes.indexPath, boundary.integerValue), applied = STApplied(attributes);
    BOOL separator = STIsSeparator(layout, attributes.indexPath);
    if (want == applied && DPGet(attributes, &STAppliedKey) && !separator) return attributes;
    attributes = [attributes copy];
    attributes.frame = NSOffsetRect(attributes.frame, 0, want - applied);
    DPSet(attributes, &STAppliedKey, @(want));
    STHideIfSeparator(layout, attributes, YES);
    return attributes;
}

static NSCollectionViewLayoutAttributes *STLayout_item(NSCollectionViewLayout *self, SEL _cmd, NSIndexPath *path) {
    return STMoved(self, DPCallOriginal(STLayout_item, self, path));
}

static NSArray *STLayout_elements(NSCollectionViewLayout *self, SEL _cmd, NSRect rect) {
    if (!DPGet(self, &STBoundaryKey)) return DPCallOriginal(STLayout_elements, self, rect);
    NSMutableArray *moved = [NSMutableArray array];
    for (NSCollectionViewLayoutAttributes *attributes in DPCallOriginal(STLayout_elements, self, NSInsetRect(rect, 0, -STGap))) {
        NSCollectionViewLayoutAttributes *each = STMoved(self, attributes);
        if (NSIntersectsRect(each.frame, rect) && !each.hidden) [moved addObject:each];
    }
    return moved;
}

static NSCollectionView *STListIn(NSWindow *window) {
    return (NSCollectionView *)DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabListCollection); });
}

// Something may have changed which tabs are shared: lay the list out again, but only if the shared set really changed.
void STScheduleDividerUpdate(void) {
    static NSUInteger lastHash = NSUIntegerMax;
    NSUInteger hash = [STSharedRegistry() allTabIDs].hash ^ (NSUInteger)STActive();
    if (hash == lastHash) return;
    lastHash = hash;
    for (NSWindow *window in STBrowserWindows()) [STListIn(window).collectionViewLayout invalidateLayout];
}

#pragma mark - Drags

static NSArray<NSString *> *STPressedTabIDs;  // the tabs in the item under the last mouse-down
static __weak NSCollectionView *STPressedList;
static NSIndexPath *STPressedPath;
static NSInteger STPressedBoundary;  // the line's index when the drag began
static CFTimeInterval STPressedAt;
static BOOL STCheckPending;
static int STChecksLeft;

static NSArray<NSString *> *STTabIDsInItemView(NSView *itemView) {
    NSMutableArray *ids = [NSMutableArray array];
    for (NSView *row in STRowsInItem(itemView)) {
        NSString *tabID = STTabIDForRow(row);
        if (tabID) [ids addObject:tabID];
    }
    return ids;
}

static NSIndexPath *STPathOfTab(NSCollectionView *list, NSString *tabID) {
    for (NSIndexPath *path in list.indexPathsForVisibleItems) {
        NSView *view = [list itemAtIndexPath:path].view;
        if (view && [STTabIDsInItemView(view) containsObject:tabID]) return path;
    }
    return nil;
}

// The dropped item takes the side of the line it landed on.
static void STSettleDrop(NSCollectionView *list, NSArray<NSString *> *tabIDs, NSIndexPath *landed) {
    if (landed.section != 0 || landed.item >= STPinnedCount(list)) return;  // left the pinned list: the sweep handles it
    // Real items fill indexes below the line's old index whichever side the item came from, so landing at or past it is below.
    BOOL below = landed.item >= STPressedBoundary;
    STRegistry *registry = STSharedRegistry();
    for (NSString *tabID in tabIDs) {
        BOOL shared = [registry containsTabID:tabID];
        if (below && !shared) [registry addTabID:tabID at:[NSDate date]];
        if (!below && shared) [registry removeTabID:tabID];
    }
    STLog(@"drop of %lu tab(s) from item %ld to %ld (line at %ld): %@", (unsigned long)tabIDs.count, (long)STPressedPath.item,
          (long)landed.item, (long)STPressedBoundary, below ? @"shared" : @"real pinned");
    [list.collectionViewLayout invalidateLayout];
}

static void STCheckDrop(void) {
    STCheckPending = NO;
    NSCollectionView *list = STPressedList;
    NSArray *tabIDs = STPressedTabIDs;
    if (!list || !tabIDs.count || CACurrentMediaTime() - STPressedAt > 15) return;
    if (NSEvent.pressedMouseButtons & 1) {  // still dragging
        STCheckPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{ STCheckDrop(); });
        return;
    }
    NSIndexPath *now = STPathOfTab(list, tabIDs.firstObject);
    if (!now || [now isEqual:STPressedPath]) {
        if (STChecksLeft-- > 0) {  // Dia may still be animating the drop into place
            STCheckPending = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{ STCheckDrop(); });
        }
        return;
    }
    STPressedTabIDs = nil;
    STSettleDrop(list, tabIDs, now);
}

// Called before ⌘W or X acts, so an item dragged a moment ago is judged where it is now.
void STSettlePendingDrop(void) {
    if (STPressedTabIDs.count && !(NSEvent.pressedMouseButtons & 1)) {
        STChecksLeft = 0;
        STCheckDrop();
    }
}

static void STNoteMouseDown(NSEvent *event) {
    STPressedTabIDs = nil;
    if (!STActive() || !STIsNormalBrowserWindow(event.window)) return;
    NSCollectionView *list = STListIn(event.window);
    NSIndexPath *path = list ? [list indexPathForItemAtPoint:[list convertPoint:event.locationInWindow fromView:nil]] : nil;
    NSView *view = path ? [list itemAtIndexPath:path].view : nil;
    NSArray *tabIDs = view ? STTabIDsInItemView(view) : nil;
    if (!tabIDs.count) return;
    STPressedTabIDs = tabIDs;
    STPressedList = list;
    STPressedPath = path;
    NSNumber *boundary = DPGet(list.collectionViewLayout, &STBoundaryKey);
    STPressedBoundary = boundary ? boundary.integerValue : STPinnedCount(list);
    STPressedAt = CACurrentMediaTime();
    STChecksLeft = 8;
    if (!STCheckPending) {
        STCheckPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{ STCheckDrop(); });
    }
}

void STInstallDivider(void) {
    DPOnLaunch(^{
        Class layout = objc_getClass(DPDiaTabListLayout);
        DPHookClass(layout, @selector(prepareLayout), (IMP)STLayout_prepare);
        DPHookClass(layout, @selector(layoutAttributesForItemAtIndexPath:), (IMP)STLayout_item);
        DPHookClass(layout, @selector(layoutAttributesForElementsInRect:), (IMP)STLayout_elements);
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        STNoteMouseDown(event);
        return event;
    }];
}

// The line between real pinned items and shared items in the sidebar: one plan per list, rebuilt when Dia's list
// changes, and the hooks that apply it. The rules live in STLineState.m; drawing in STLineDraw.m.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>

static char STPlanKey, STOrderKey, STSignatureKey, STWantedKey;

@implementation STPlan
@end

static STPlan *STMakePlan(NSCollectionViewLayout *layout, NSCollectionView *list) {
    id impl = STImpl(list);
    if (!impl) return nil;
    NSInteger section = STPinnedSection(list, impl);
    if (section == NSNotFound) return nil;
    NSArray<NSString *> *roots = nil;
    NSDictionary *rootOf = STOutlineRoots(list, &roots);
    if (!rootOf) return nil;
    NSArray *previous = DPGet(layout, &STOrderKey);
    DPSet(layout, &STOrderKey, roots);
    NSSet *shared = STTrackRoots(previous, roots, list.window.isKeyWindow, ^int {
        CGFloat lineY = STLineMidY(list);
        NSPoint inList = [list convertPoint:[list.window convertPointFromScreen:NSEvent.mouseLocation] fromView:nil];
        if (!NSPointInRect(inList, list.visibleRect) || isnan(lineY)) return -1;
        return (list.isFlipped ? inList.y < lineY : inList.y > lineY) ? 1 : 0;
    });

    STPlan *plan = [STPlan new];
    plan.section = section;
    plan.roots = roots;
    plan.rootOf = rootOf;
    plan.sharedRoots = shared;
    NSInteger count = [list numberOfItemsInSection:section];
    plan.lineItem = NSNotFound;
    plan.separatorItem = NSNotFound;
    for (NSInteger i = 0; i < count; i++) {
        NSString *key = STItemKey(impl, [NSIndexPath indexPathForItem:i inSection:section]);
        if ([key isEqualToString:@"separator"]) { plan.separatorItem = i; continue; }
        NSString *root = key ? (rootOf[key] ?: key) : nil;
        if (plan.lineItem == NSNotFound && root && [shared containsObject:root]) plan.lineItem = i;
    }
    if (plan.lineItem == NSNotFound) plan.lineItem = plan.separatorItem != NSNotFound ? plan.separatorItem : count;
    NSCollectionViewLayoutAttributes *separator = plan.separatorItem != NSNotFound ? STCached(layout, plan.separatorItem, section) : nil;
    plan.separatorHeight = separator ? NSHeight(STDiaFrame(layout, separator)) : 0;
    return plan;
}

#pragma mark - Hooks

// Only a YES is remembered: a window can be laid out before it is shown.
static BOOL STListWanted(NSCollectionViewLayout *layout, NSCollectionView *list) {
    if (!DPIsKind(list, DPDiaTabListCollection) || !list.window) return NO;
    if (DPGet(layout, &STWantedKey) == list.window) return YES;
    if (!DPIsKind(list.window, DPDiaWindow) || !STIsNormalBrowserWindow(list.window)) return NO;
    DPSet(layout, &STWantedKey, list.window);
    return YES;
}

// Cheap fingerprint of the list: item counts, the pinned items' identity objects (Dia keeps the same objects until it
// applies a new list), and the real-set generation.
static NSString *STSignature(NSCollectionView *list) {
    id impl = STImpl(list);
    if (!impl) return nil;
    NSMutableString *signature = [NSMutableString stringWithFormat:@"g%lu", (unsigned long)STRealGeneration()];
    NSInteger pinned = STPinnedSection(list, impl);
    for (NSInteger s = 0; s < list.numberOfSections; s++) {
        NSInteger count = [list numberOfItemsInSection:s];
        [signature appendFormat:@"|%ld:", (long)count];
        for (NSInteger i = 0; i < count && s == pinned; i++)
            [signature appendFormat:@"%p,", ((id (*)(id, SEL, id))objc_msgSend)(impl, @selector(itemIdentifierForIndexPath:), [NSIndexPath indexPathForItem:i inSection:s])];
    }
    return signature;
}

static void STLayout_prepare(NSCollectionViewLayout *self, SEL _cmd) {
    DPCallOriginal(STLayout_prepare, self);
    NSCollectionView *list = self.collectionView;
    BOOL had = DPGet(self, &STPlanKey) != nil || STLayoutShifted(self);
    if (!STListWanted(self, list) || !STActive()) {
        if (had) {  // switched off: put everything back
            STApply(self, nil);
            DPSet(self, &STPlanKey, nil);
            STLayoutForget(self);
        }
        return;
    }
    STPlan *old = DPGet(self, &STPlanKey);
    NSString *signature = STSignature(list);
    BOOL same = old && signature && [DPGet(self, &STSignatureKey) isEqualToString:signature];
    STPlan *plan = same ? old : STMakePlan(self, list);
    DPSet(self, &STSignatureKey, same ? signature : STSignature(list));
    if (plan && (!old || old.lineItem != plan.lineItem || ![old.sharedRoots isEqualToSet:plan.sharedRoots] || ![old.roots isEqualToArray:plan.roots])) {
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *root in plan.roots)
            [names addObject:[NSString stringWithFormat:@"%@%@%@", [root hasPrefix:@"group"] ? @"G" : @"T",
                                                       [root substringWithRange:NSMakeRange([root rangeOfString:@":"].location + 1, 4)],
                                                       [plan.sharedRoots containsObject:root] ? @"s" : @"r"]];
        STLog(@"line in %@ above item %ld: %@", list.window.title, (long)plan.lineItem, [names componentsJoinedByString:@" "]);
    }
    DPSet(self, &STPlanKey, plan);
    STApply(self, plan);
}

// Dia sometimes rebuilds its cache without prepareLayout: if the first pinned object lost our frame, apply again.
static NSArray *STLayout_elements(NSCollectionViewLayout *self, SEL _cmd, NSRect rect) {
    STPlan *plan = DPGet(self, &STPlanKey);
    if (plan) {
        NSCollectionViewLayoutAttributes *probe = STCached(self, plan.lineItem, plan.section);
        NSArray *entry = probe ? [STLedger(self) objectForKey:probe] : nil;
        if (probe && (!entry || !NSEqualRects(probe.frame, [entry[0] rectValue]))) STApply(self, plan);
    }
    if (!plan) return DPCallOriginal(STLayout_elements, self, rect);
    // Rows moved down by the gap can sit just outside what Dia would match, and the folded separator stays out.
    NSMutableArray *shown = [NSMutableArray array];
    for (NSCollectionViewLayoutAttributes *a in DPCallOriginal(STLayout_elements, self, NSInsetRect(rect, 0, -STGap))) {
        BOOL separator = a.indexPath.section == plan.section && a.indexPath.item == plan.separatorItem;
        if (!separator && NSIntersectsRect(a.frame, rect)) [shown addObject:a];
    }
    return shown;
}

#pragma mark - Questions from other parts of Shared Tabs


static NSString *STRootOfRow(NSView *row, STPlan **planOut) {
    NSCollectionView *list = STListOf(row);
    STPlan *plan = list ? DPGet(list.collectionViewLayout, &STPlanKey) : nil;
    id impl = list ? STImpl(list) : nil;
    if (!plan || !impl) return nil;
    for (NSCollectionViewItem *item in list.visibleItems) {
        if (![row isDescendantOf:item.view]) continue;
        NSIndexPath *path = [list indexPathForItem:item];
        if (!path || path.section != plan.section) return nil;
        NSString *key = STItemKey(impl, path);
        if (planOut) *planOut = plan;
        return key ? (plan.rootOf[key] ?: key) : nil;
    }
    return nil;
}

// Below the line? Read outside layout, when cells are current.
BOOL STRowIsShared(NSView *row) {
    if (!STListOf(row) && STStripOf(row)) return STRowSharedState(row) == 1;
    STPlan *plan = nil;
    NSString *root = STRootOfRow(row, &plan);
    return root && [plan.sharedRoots containsObject:root];
}

// 1 below the line, 0 above it, -1 unknown (no plan yet, row not in the pinned list, or a root the plan has not seen).
int STRowSharedState(NSView *row) {
    if (!STListOf(row) && STStripOf(row)) return STStripSharedState(row);
    STPlan *plan = nil;
    NSString *root = STRootOfRow(row, &plan);
    if (!root || ![plan.roots containsObject:root]) return -1;
    return [plan.sharedRoots containsObject:root] ? 1 : 0;
}

void STScheduleDividerUpdate(void) {
    static BOOL pending;
    if (pending) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        for (NSView *list in DPFindViews(DPDiaTabListCollection)) [((NSCollectionView *)list).collectionViewLayout invalidateLayout];
        STScheduleStripUpdate();
    });
}


// First run only: roots above the first row Shared Tabs pinned are real; that row's root and everything after are shared.
static void STSeedFromCells(void) {
    if ([DPSettingsDefaults() boolForKey:@"sharedTabs.seeded"]) return;
    
    for (NSView *view in DPFindViews(DPDiaTabListCollection)) {
        NSCollectionView *list = (NSCollectionView *)view;
        STPlan *plan = DPGet(list.collectionViewLayout, &STPlanKey);
        if (!plan) continue;
        NSUInteger firstShared = NSNotFound;
        for (NSView *row in STRowsIn(list.window)) {
            if (![STSharedRegistry() containsTabID:STTabIDForRow(row) ?: @""]) continue;
            NSString *root = STRootOfRow(row, NULL);
            NSUInteger at = root ? [plan.roots indexOfObject:root] : NSNotFound;
            if (at != NSNotFound) firstShared = MIN(firstShared, at);
        }
        if (firstShared == NSNotFound) continue;
        for (NSUInteger i = firstShared; i < plan.roots.count; i++) [STRealRoots() removeObject:plan.roots[i]];
        STLog(@"seeded %@: %lu real, %lu shared", list.window.title, (unsigned long)firstShared, (unsigned long)(plan.roots.count - firstShared));
    }
    STSaveRootSets();
    [DPSettingsDefaults() setBool:YES forKey:@"sharedTabs.seeded"];
    STScheduleDividerUpdate();
}

void STInstallLine(void) {
    DPOnLaunch(^{
        Class layout = objc_getClass(DPDiaTabListLayout);
        DPHookClass(layout, @selector(prepareLayout), (IMP)STLayout_prepare);
        DPHookClass(layout, @selector(layoutAttributesForElementsInRect:), (IMP)STLayout_elements);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STSeedFromCells(); });
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        STSetPressedRoot(nil);
        NSView *hit = [event.window.contentView hitTest:[event.window.contentView convertPoint:event.locationInWindow fromView:nil]];
        NSCollectionView *list = hit ? STListOf(hit) : nil;
        STPlan *plan = list ? DPGet(list.collectionViewLayout, &STPlanKey) : nil;
        id impl = list ? STImpl(list) : nil;
        NSIndexPath *path = plan && impl ? [list indexPathForItemAtPoint:[list convertPoint:event.locationInWindow fromView:nil]] : nil;
        NSString *key = path && path.section == plan.section ? STItemKey(impl, path) : nil;
        STSetPressedRoot(key ? (plan.rootOf[key] ?: key) : (hit && !list ? STStripRootAt(hit) : nil));
        return event;
    }];
}

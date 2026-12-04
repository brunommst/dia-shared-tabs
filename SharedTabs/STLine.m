// The line between real pinned items and shared items (written from scratch; replaces STDivider.m).
//
// What it relies on (checked with the recorder in Dia 1.58.2):
// - The sidebar list's data source keeps Dia's own item list: dataSource._impl answers itemIdentifierForIndexPath:
//   and sectionIdentifiers, view-free. Pinned section items read ".tab(UUID)", ".tabGroupHeader(UUID)", and the last one
//   ".separator(... pinned)".
// - TabListView.appliedOutlineModel.indexPaths maps every tab and group to its root position (ancestorIndexInSection)
//   and its parent groups (groupAncestry), collapsed children included.
// - Sidebar cells cannot be trusted during layout, and their row IDs are a different kind of ID than the list's.
//
// The rule:
// - Root items are loose pinned tabs and whole groups. A group's tabs always follow the group.
// - "Real" roots are listed in one saved set. The line sits above the first root that is not real.
//   Everything below the line is shared, including anything new Dia adds to the pinned list.
// - Opening, closing or peeking a group never changes the roots, so the line cannot move for that.
// - When a root moves (a drag), it takes the side it landed on: its neighbours decide, and right at the line the
//   pointer decides (above or below the drawn line).
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>

// Tabs at the top (STStrip.m): the same questions, answered from the top bar when a window has no sidebar list.
NSView *STStripOf(NSView *view);
NSView *STStripIn(NSWindow *window);
NSString *STStripKeyOfView(NSView *view);
NSView *STStripViewForKey(NSWindow *window, NSString *key);
int STStripPinnedState(NSView *row);
int STStripGroupState(NSView *row);
int STStripSharedState(NSView *row);
NSString *STStripRootAt(NSView *hit);
NSArray<NSString *> *STStripPinnedRoots(NSWindow *window);
NSArray<NSString *> *STStripNormalRoots(NSWindow *window);
void STScheduleStripUpdate(void);

static const CGFloat STGap = 14;
static const CGFloat STLineHeight = 2;
static NSString *const STRealKey = @"sharedTabs.realRoots";
static NSString *const STKnownKey = @"sharedTabs.knownRoots";

static char STPlanKey, STLedgerKey, STHeightKey, STLineKey, STOrderKey, STSignatureKey, STWantedKey, STHiddenKey;

#pragma mark - Saved state

static NSMutableSet<NSString *> *STReal, *STKnown;
static NSUInteger STGeneration;  // bumped whenever the real set changes, so cached plans are rebuilt
static NSMutableSet<NSString *> *STOwnPins;  // list keys of tabs Shared Tabs pinned this launch: never real by default

static void STLoadSets(void) {
    if (STReal) return;
    STReal = [NSMutableSet setWithArray:[DPSettingsDefaults() arrayForKey:STRealKey] ?: @[]];
    STKnown = [NSMutableSet setWithArray:[DPSettingsDefaults() arrayForKey:STKnownKey] ?: @[]];
}

static void STSaveSets(void) {
    STGeneration++;
    [DPSettingsDefaults() setObject:STReal.allObjects forKey:STRealKey];
    [DPSettingsDefaults() setObject:STKnown.allObjects forKey:STKnownKey];
}

void STNoteOwnPin(NSString *key) {
    if (!key) return;
    if (!STOwnPins) STOwnPins = [NSMutableSet set];
    [STOwnPins addObject:key];
    STLoadSets();
    if ([STReal containsObject:key]) {  // a tab keeps its key when unpinned: an old "real" mark must not come back with it
        [STReal removeObject:key];
        STSaveSets();
    }
}


#pragma mark - Dia's item list

static id STImpl(NSCollectionView *list) {
    id source = list.dataSource;
    Ivar ivar = source ? class_getInstanceVariable(object_getClass(source), "_impl") : NULL;
    id impl = ivar ? object_getIvar(source, ivar) : nil;
    return [impl respondsToSelector:@selector(itemIdentifierForIndexPath:)] && [impl respondsToSelector:@selector(sectionIdentifiers)] ? impl : nil;
}

// "tab:UUID", "group:UUID", "separator", or nil.
static NSString *STKeyOfName(NSString *name) {
    if (!name) return nil;
    if ([name containsString:@".separator("]) return @"separator";
    NSString *uuid = DPUUIDsIn(name).firstObject;
    if (!uuid) return nil;
    if ([name containsString:@".tabGroupHeader("]) return [@"group:" stringByAppendingString:uuid];
    if ([name containsString:@".tab("]) return [@"tab:" stringByAppendingString:uuid];
    return nil;
}

static NSString *STItemKey(id impl, NSIndexPath *path) {
    id item = ((id (*)(id, SEL, id))objc_msgSend)(impl, @selector(itemIdentifierForIndexPath:), path);
    return STKeyOfName([item description]);
}

static NSInteger STPinnedSection(NSCollectionView *list, id impl) {
    NSArray *sections = ((NSArray * (*)(id, SEL)) objc_msgSend)(impl, @selector(sectionIdentifiers));
    for (NSUInteger s = 0; s < sections.count && (NSInteger)s < list.numberOfSections; s++) {
        NSString *name = [sections[s] description];
        if ([name containsString:@"tabSection("] && [name containsString:@"SectionID.pinned"]) return (NSInteger)s;
    }
    return NSNotFound;
}

static NSView *STTabListViewOf(NSView *view) {
    Class tabList = objc_getClass(DPDiaTabList);
    while (view && ![view isKindOfClass:tabList]) view = view.superview;
    return view;
}

// Each pinned tab or group key -> its root key, from Dia's outline model. Roots in order go to *roots.
static NSDictionary<NSString *, NSString *> *STOutlineRoots(NSCollectionView *list, NSArray<NSString *> **roots) {
    NSView *tabList = STTabListViewOf(list);
    id outline = tabList ? DPSwiftValue(tabList, @"appliedOutlineModel") : nil;
    return STParseOutline(outline ? [DPSwiftValue(outline, @"indexPaths") description] : nil, roots);
}

#pragma mark - Plan: where the line goes in one list

@interface STPlan : NSObject
@property (nonatomic) NSInteger section, lineItem, separatorItem;  // lineItem: flat index the line sits above
@property (nonatomic, copy) NSArray<NSString *> *roots;           // root keys in order
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *rootOf;
@property (nonatomic, copy) NSSet<NSString *> *sharedRoots;
@property (nonatomic) CGFloat separatorHeight;
@end
@implementation STPlan
@end

typedef NSCollectionViewLayoutAttributes *(*STItemIMP)(id, SEL, NSIndexPath *);

static NSCollectionViewLayoutAttributes *STCached(NSCollectionViewLayout *layout, NSInteger item, NSInteger section) {
    static STItemIMP imp;
    if (!imp) imp = (STItemIMP)DPDiaIMP(objc_getClass(DPDiaTabListLayout), @selector(layoutAttributesForItemAtIndexPath:));
    return imp ? imp(layout, @selector(layoutAttributesForItemAtIndexPath:), [NSIndexPath indexPathForItem:item inSection:section]) : nil;
}

static NSMapTable *STLedger(NSCollectionViewLayout *layout) {
    NSMapTable *ledger = DPGet(layout, &STLedgerKey);
    if (!ledger) DPSet(layout, &STLedgerKey, ledger = [NSMapTable weakToStrongObjectsMapTable]);
    return ledger;
}

// Dia's own frame for a cached object, without the shift Shared Tabs wrote into it.
static NSRect STDiaFrame(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes) {
    NSArray *entry = [STLedger(layout) objectForKey:attributes];
    NSRect frame = attributes.frame;
    if (entry && NSEqualRects(frame, [entry[0] rectValue])) frame.origin.y -= [entry[1] doubleValue];
    return frame;
}

static NSView *STLineView(NSCollectionView *list, BOOL create) {
    NSView *line = DPGet(list, &STLineKey);
    if (!line && create) {
        line = [[NSView alloc] initWithFrame:NSZeroRect];
        line.wantsLayer = YES;
        DPSet(list, &STLineKey, line);
    }
    if (line && create && line.superview != list) [list addSubview:line];
    return line;
}

static CGFloat STLineMidY(NSCollectionView *list) {
    NSView *line = STLineView(list, NO);
    return line && !line.hidden ? NSMidY(line.frame) : NAN;
}

static NSString *STPressedRoot;  // root under the last mouse-down, to break ties when two neighbours swap places

// A root moved between two passes: give it the side it landed on. pointerSide: 1 the pointer is on the real side of the
// drawn line, 0 on the shared side, -1 not over the list.
static void STDecideMove(NSString *moved, NSArray<NSString *> *roots, int (^pointerSide)(void)) {
    NSMutableSet *others = [STReal mutableCopy];
    [others removeObject:moved];  // its old status says nothing about where it is now
    STSide side = STSideByNeighbours(roots, moved, others);
    NSString *why = side == STSideShared ? @"shared item before it" : @"real item after it";
    if (side == STSideAtLine) {
        int pointer = pointerSide ? pointerSide() : -1;
        if (pointer < 0) {
            STLog(@"move %@: at the line, pointer not over the list; unchanged", moved);
            return;
        }
        side = pointer ? STSideReal : STSideShared;
        why = pointer ? @"at the line, pointer on the real side" : @"at the line, pointer on the shared side";
    }
    BOOL real = side == STSideReal, was = [STReal containsObject:moved];
    if (real) [STReal addObject:moved];
    else [STReal removeObject:moved];
    if (real != was) STSaveSets();
    STLog(@"move %@ -> %@ (%@)", moved, real ? @"real" : @"shared", why);
}

// One pass over a list's roots (sidebar or top bar): first sight, drag decisions, forgotten roots, the safe side.
// Decisions and the safe side are saved only in the window being used. Returns the shared roots.
NSSet<NSString *> *STTrackRoots(NSArray<NSString *> *previous, NSArray<NSString *> *roots, BOOL inUse, int (^pointerSide)(void)) {
    STLoadSets();
    // First sight of these roots (first run): everything is real until seeded; tabs Shared Tabs itself pinned stay shared.
    BOOL seen = NO;
    for (NSString *root in roots) seen |= [STKnown containsObject:root];
    if (!seen && roots.count) {
        for (NSString *root in roots)
            if (![STOwnPins containsObject:root]) [STReal addObject:root];
        [STKnown addObjectsFromArray:roots];
        STSaveSets();
        STLog(@"first sight of %lu roots: all real until seeded", (unsigned long)roots.count);
    }
    // A drag: the same roots in a new order. A root that appeared (a tab dragged out of a folder or in from the normal
    // tabs, a folder ungrouped) is placed the same way; a brand-new pin lands after the shared items.
    BOOL changed = NO;
    if (previous && inUse && ![previous isEqualToArray:roots]) {
        NSString *moved = STMovedRoot(previous, roots, STPressedRoot);
        if (moved) STDecideMove(moved, roots, pointerSide);
        else
            for (NSString *root in roots)
                if (![previous containsObject:root] && ![STOwnPins containsObject:root]) STDecideMove(root, roots, pointerSide);
        // Roots gone from this list (unpinned, closed, moved into a folder) are forgotten, so the same tab pinned again
        // later starts fresh. Only when the lists overlap: a list showing other items altogether is not a removal.
        NSMutableSet *gone = [NSMutableSet setWithArray:previous];
        [gone minusSet:[NSSet setWithArray:roots]];
        if (gone.count && gone.count < previous.count && ([STReal intersectsSet:gone] || [STKnown intersectsSet:gone])) {
            [STReal minusSet:gone];
            [STKnown minusSet:gone];
            changed = YES;
        }
    }
    for (NSString *root in roots)
        if (![STKnown containsObject:root]) {
            [STKnown addObject:root];
            changed = YES;
        }
    // Real roots stay one block first: anything not marked real but before a real root (a pin made while Shared Tabs
    // was off, one synced from another Mac, a reorder nobody could attribute) counts as real.
    NSArray *promote = inUse ? STRootsToMakeReal(roots, STReal) : @[];
    if (promote.count) {
        [STReal addObjectsFromArray:promote];
        changed = YES;
        STLog(@"%lu items before a real pinned item count as real: %@", (unsigned long)promote.count, promote);
    }
    if (changed) STSaveSets();
    // The line goes right after the last real root; everything from there on is shared.
    NSUInteger firstShared = STSharedStartIndex(roots, STReal);
    return [NSSet setWithArray:[roots subarrayWithRange:NSMakeRange(firstShared, roots.count - firstShared)]];
}

NSUInteger STRealGeneration(void) { return STGeneration; }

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

#pragma mark - Gap and line

static CGFloat STWant(STPlan *plan, NSIndexPath *path) {
    if (!plan || path.section < plan.section) return 0;
    if (path.section == plan.section) return path.item >= plan.lineItem ? STGap : 0;
    return STGap - plan.separatorHeight;  // Dia's separator is folded away, so normal tabs sit right under shared ones
}

// Shift Dia's cached attributes in place (Dia reads them directly). The ledger knows what Shared Tabs wrote, so a kept
// object is never shifted twice and a rebuilt one starts from Dia's frame.
static void STApply(NSCollectionViewLayout *layout, STPlan *plan) {
    NSCollectionView *list = layout.collectionView;
    NSMapTable *ledger = STLedger(layout);
    NSHashTable *hidden = DPGet(layout, &STHiddenKey);  // only what Shared Tabs hid is ever shown again
    if (!hidden) DPSet(layout, &STHiddenKey, hidden = [NSHashTable weakObjectsHashTable]);
    CGFloat bottomShift = 0;
    for (NSInteger s = 0; s < list.numberOfSections; s++) {
        for (NSInteger i = 0, count = [list numberOfItemsInSection:s]; i < count; i++) {
            NSCollectionViewLayoutAttributes *a = STCached(layout, i, s);
            if (!a) continue;
            NSRect base = STDiaFrame(layout, a);
            CGFloat want = STWant(plan, a.indexPath);
            BOOL separator = plan && s == plan.section && i == plan.separatorItem;
            NSRect frame = NSOffsetRect(base, 0, want);
            if (!NSEqualRects(a.frame, frame)) a.frame = frame;
            if (separator) {
                a.hidden = YES;
                a.alpha = 0;
                [hidden addObject:a];
            } else if ([hidden containsObject:a]) {
                a.hidden = NO;
                a.alpha = 1;
                [hidden removeObject:a];
            }
            [ledger setObject:@[ [NSValue valueWithRect:frame], @(want) ] forKey:a];
            bottomShift = want;
        }
    }
    double *height = DPIvar(layout, "contentHeight");
    if (height) {
        NSArray *written = DPGet(layout, &STHeightKey);
        double base = written && *height == [written[0] doubleValue] ? *height - [written[1] doubleValue] : *height;
        *height = MAX(0, base + bottomShift);
        DPSet(layout, &STHeightKey, @[ @(*height), @(bottomShift) ]);
    }

    NSView *line = STLineView(list, plan != nil);
    if (!plan) {
        line.hidden = YES;
        return;
    }
    NSCollectionViewLayoutAttributes *below = STCached(layout, plan.lineItem, plan.section);
    if (!below) {
        line.hidden = YES;
        return;
    }
    NSRect frame = STDiaFrame(layout, below);
    CGFloat y = list.isFlipped ? NSMinY(frame) + STGap / 2 - STLineHeight / 2 : NSMaxY(frame) - STGap / 2 - STLineHeight / 2;
    [list.effectiveAppearance performAsCurrentDrawingAppearance:^{ line.layer.backgroundColor = NSColor.separatorColor.CGColor; }];
    DPWithoutAnimation(^{
        line.frame = NSMakeRect(12, y, NSWidth(list.bounds) - 24, STLineHeight);
        line.hidden = NO;
    });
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
    NSMutableString *signature = [NSMutableString stringWithFormat:@"g%lu", (unsigned long)STGeneration];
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
    BOOL had = DPGet(self, &STPlanKey) != nil || DPGet(self, &STHeightKey) != nil;
    if (!STListWanted(self, list) || !STActive()) {
        if (had) {  // switched off: put everything back
            STApply(self, nil);
            DPSet(self, &STPlanKey, nil);
            DPSet(self, &STHeightKey, nil);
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

static NSCollectionView *STListOf(NSView *view) {
    for (NSView *v = view.superview; v; v = v.superview)
        if (DPIsKind(v, DPDiaTabListCollection)) return (NSCollectionView *)v;
    return nil;
}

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
int STRowSharedState(NSView *row);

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

#pragma mark - Dia's item list without the plan (works with Shared Tabs switched off)

NSString *STKeyOfView(NSView *view);

static NSCollectionView *STListIn(NSWindow *window) {
    NSCollectionView *hidden = nil;
    for (NSView *view in DPFindViews(DPDiaTabListCollection)) {
        if (view.window != window) continue;
        if (!view.isHiddenOrHasHiddenAncestor) return (NSCollectionView *)view;
        hidden = hidden ?: (NSCollectionView *)view;  // a collapsed sidebar still answers
    }
    return hidden;
}

static NSInteger STNormalSection(NSCollectionView *list, id impl) {
    NSArray *sections = ((NSArray * (*)(id, SEL)) objc_msgSend)(impl, @selector(sectionIdentifiers));
    for (NSUInteger s = 0; s < sections.count && (NSInteger)s < list.numberOfSections; s++) {
        NSString *name = [sections[s] description];
        if ([name containsString:@"tabSection("] && ![name containsString:@"SectionID.pinned"] && ![name containsString:@"SectionID.favorites"])
            return (NSInteger)s;
    }
    return NSNotFound;
}

// 1 when a visible row sits in the pinned section of its sidebar list, 0 in the normal tabs, -1 unknown.
int STListPinnedStateOfRow(NSView *row) {
    NSCollectionView *list = STListOf(row);
    if (!list && STStripOf(row)) return STStripPinnedState(row);
    id impl = list ? STImpl(list) : nil;
    if (!impl) return -1;
    for (NSCollectionViewItem *item in list.visibleItems) {
        if (![row isDescendantOf:item.view]) continue;
        NSIndexPath *path = [list indexPathForItem:item];
        if (!path) return -1;
        if (path.section == STPinnedSection(list, impl)) return 1;
        if (path.section == STNormalSection(list, impl)) return 0;
        return -1;
    }
    return -1;
}

// Shared roots in this window's list, top to bottom: from the first root that is not real, only roots the line has seen.
// Empty until the first run is seeded, so a fresh install never mistakes real pinned items for shared ones.
NSArray<NSString *> *STSharedRootKeys(NSWindow *window) {
    NSCollectionView *list = STListIn(window);
    NSArray<NSString *> *roots = nil;
    if (list) STOutlineRoots(list, &roots);
    else roots = STStripPinnedRoots(window);
    if (!roots.count || ![DPSettingsDefaults() boolForKey:@"sharedTabs.seeded"]) return @[];
    STLoadSets();
    NSMutableArray *shared = [NSMutableArray array];
    for (NSUInteger i = STSharedStartIndex(roots, STReal); i < roots.count; i++)
        if ([STKnown containsObject:roots[i]]) [shared addObject:roots[i]];
    return shared;
}

// Keys ("tab:UUID", "group:UUID") of the items in the normal tabs section; groupsOnly keeps only group headers.
NSArray<NSString *> *STNormalKeys(NSWindow *window, BOOL groupsOnly) {
    NSCollectionView *list = STListIn(window);
    if (!list) {
        NSMutableArray *keys = [NSMutableArray array];
        for (NSString *key in STStripNormalRoots(window))
            if (!groupsOnly || [key hasPrefix:@"group:"]) [keys addObject:key];
        return keys;
    }
    id impl = list ? STImpl(list) : nil;
    NSInteger section = impl ? STNormalSection(list, impl) : NSNotFound;
    if (section == NSNotFound) return @[];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSInteger i = 0, count = [list numberOfItemsInSection:section]; i < count; i++) {
        NSString *key = STItemKey(impl, [NSIndexPath indexPathForItem:i inSection:section]);
        if (key && (!groupsOnly || [key hasPrefix:@"group:"])) [keys addObject:key];
    }
    return keys;
}

// The sidebar row (tab key) or group header (group key) for a key. With scroll, an off-screen item is scrolled into view.
static NSString *STClassTree(NSView *view, int depth) {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:NSStringFromClass(view.class)];
    if (depth > 0)
        for (NSView *sub in view.subviews) [parts addObject:STClassTree(sub, depth - 1)];
    return parts.count == 1 ? parts[0] : [NSString stringWithFormat:@"%@[%@]", parts[0], [[parts subarrayWithRange:NSMakeRange(1, parts.count - 1)] componentsJoinedByString:@" "]];
}

static NSMutableSet<NSString *> *STLookupLogged;  // keys whose failed lookup was logged

// The sidebar row (tab key) or group header (group key) for a key. With scroll, an off-screen item is scrolled into view.
NSView *STViewForKey(NSWindow *window, NSString *key, BOOL scroll) {
    NSCollectionView *list = STListIn(window);
    if (!list) return key ? STStripViewForKey(window, key) : nil;
    id impl = list ? STImpl(list) : nil;
    if (!impl || !key) return nil;
    // A pinned folder's header is a HeaderView inside its TabGroupView; a normal group's header is a TabGroupCellView.
    BOOL group = [key hasPrefix:@"group:"];
    const char *cls = group ? DPDiaTabGroupHeader : DPDiaTabView;
    BOOL (^matches)(NSView *) = ^BOOL(NSView *v) { return DPIsKind(v, cls) || (group && DPIsKind(v, DPDiaTabGroupCell)); };
    NSIndexPath *found = nil;
    NSCollectionViewItem *item = nil;
    for (NSInteger s = 0; s < list.numberOfSections && !found; s++) {
        for (NSInteger i = 0, count = [list numberOfItemsInSection:s]; i < count; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:s];
            if (![STItemKey(impl, path) isEqualToString:key]) continue;
            found = path;
            item = [list itemAtIndexPath:path];
            if (!item && scroll) {
                [list scrollToItemsAtIndexPaths:[NSSet setWithObject:path] scrollPosition:NSCollectionViewScrollPositionCenteredVertically];
                [list layoutSubtreeIfNeeded];
                item = [list itemAtIndexPath:path];
            }
            break;
        }
    }
    if (!found) return nil;
    NSView *view = item ? DPFindView(item.view, ^BOOL(NSView *v) { return DPIsKind(v, cls); }) : nil;  // a HeaderView first
    if (!view && item) view = DPFindView(item.view, matches);
    if (view) return view;
    // Fallback: any matching view on screen in this list whose item carries the key.
    NSMutableArray *seen = [NSMutableArray array];
    NSArray *candidates = group ? [DPFindViews(cls) arrayByAddingObjectsFromArray:DPFindViews(DPDiaTabGroupCell)] : DPFindViews(cls);
    for (NSView *candidate in candidates) {
        if (candidate.window != window || STListOf(candidate) != list) continue;
        NSString *candidateKey = STKeyOfView(candidate);
        if ([candidateKey isEqualToString:key]) return candidate;
        [seen addObject:candidateKey ?: @"(no item)"];
    }
    if (![STLookupLogged containsObject:key]) {
        if (!STLookupLogged) STLookupLogged = [NSMutableSet set];
        [STLookupLogged addObject:key];
        STLog(@"lookup %@ failed: path %@, item %@, item view %@; %s views here: %@", key, found, item ? @"yes" : @"no",
              item ? STClassTree(item.view, 3) : @"-", cls, seen);
    }
    return nil;
}

static NSMapTable<NSView *, NSString *> *STOutlineTexts;  // one outline text per list or top bar, during a sweep only

void STBeginSweepCache(void) { STOutlineTexts = [NSMapTable weakToStrongObjectsMapTable]; }
void STEndSweepCache(void) { STOutlineTexts = nil; }
NSString *STSweepCachedText(NSView *owner) { return owner ? [STOutlineTexts objectForKey:owner] : nil; }
void STSweepCacheText(NSView *owner, NSString *text) {
    if (owner && text) [STOutlineTexts setObject:text forKey:owner];
}

// 1 when a visible row sits inside a tab group (normal or pinned), 0 when loose, -1 unknown. Read outside layout.
int STRowGroupState(NSView *row) {
    if (!STListOf(row) && STStripOf(row)) return STStripGroupState(row);
    NSString *key = STKeyOfView(row);
    NSCollectionView *list = [key hasPrefix:@"tab:"] ? STListOf(row) : nil;
    if (!list) return -1;
    NSString *text = [STOutlineTexts objectForKey:list];
    if (!text) {
        NSView *tabList = STTabListViewOf(list);
        id outline = tabList ? DPSwiftValue(tabList, @"appliedOutlineModel") : nil;
        text = outline ? [DPSwiftValue(outline, @"indexPaths") description] : nil;
        if (text) [STOutlineTexts setObject:text forKey:list];
    }
    return (int)STGroupStateInOutline(text, [key substringFromIndex:4]);
}

// The list key of the item that holds a visible row or header.
NSString *STKeyOfView(NSView *view) {
    NSCollectionView *list = STListOf(view);
    if (!list && STStripOf(view)) return STStripKeyOfView(view);
    id impl = list ? STImpl(list) : nil;
    if (!impl) return nil;
    for (NSCollectionViewItem *item in list.visibleItems) {
        if (![view isDescendantOf:item.view]) continue;
        NSIndexPath *path = [list indexPathForItem:item];
        return path ? STItemKey(impl, path) : nil;
    }
    return nil;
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


// At switch-on nothing is shared yet: every pinned item that exists now is the owner's own, so it is real.
void STMarkAllRootsReal(void) {
    STLoadSets();
    NSUInteger before = STReal.count;
    for (NSView *view in DPFindViews(DPDiaTabListCollection)) {
        NSArray<NSString *> *roots = nil;
        if (!STOutlineRoots((NSCollectionView *)view, &roots)) continue;
        [STReal addObjectsFromArray:roots];
        [STKnown addObjectsFromArray:roots];
    }
    for (NSWindow *window in STBrowserWindows())
        if (!STListIn(window)) {
            NSArray<NSString *> *roots = STStripPinnedRoots(window);
            [STReal addObjectsFromArray:roots];
            [STKnown addObjectsFromArray:roots];
        }
    STSaveSets();
    STLog(@"switch-on: %lu pinned items marked real", (unsigned long)(STReal.count - before));
}

// First run only: roots above the first row Shared Tabs pinned are real; that row's root and everything after are shared.
static void STSeedFromCells(void) {
    if ([DPSettingsDefaults() boolForKey:@"sharedTabs.seeded"]) return;
    STLoadSets();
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
        for (NSUInteger i = firstShared; i < plan.roots.count; i++) [STReal removeObject:plan.roots[i]];
        STLog(@"seeded %@: %lu real, %lu shared", list.window.title, (unsigned long)firstShared, (unsigned long)(plan.roots.count - firstShared));
    }
    STSaveSets();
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
        STPressedRoot = nil;
        NSView *hit = [event.window.contentView hitTest:[event.window.contentView convertPoint:event.locationInWindow fromView:nil]];
        NSCollectionView *list = hit ? STListOf(hit) : nil;
        STPlan *plan = list ? DPGet(list.collectionViewLayout, &STPlanKey) : nil;
        id impl = list ? STImpl(list) : nil;
        NSIndexPath *path = plan && impl ? [list indexPathForItemAtPoint:[list convertPoint:event.locationInWindow fromView:nil]] : nil;
        NSString *key = path && path.section == plan.section ? STItemKey(impl, path) : nil;
        STPressedRoot = key ? (plan.rootOf[key] ?: key) : (hit && !list ? STStripRootAt(hit) : nil);
        return event;
    }];
}

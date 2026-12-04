// The line's saved state, shared by the sidebar (STLinePlan.m) and the top bar (STStripLine.m).
// - "Real" roots are the owner's own pinned items, in one saved set; every other root is shared.
// - Real roots stay one block first. When a root moves (a drag), it takes the side it landed on: its neighbours decide,
//   and right at the line the pointer decides.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *const STRealKey = @"sharedTabs.realRoots";
static NSString *const STKnownKey = @"sharedTabs.knownRoots";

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


void STSetPressedRoot(NSString *root) { STPressedRoot = root; }

NSMutableSet<NSString *> *STRealRoots(void) {
    STLoadSets();
    return STReal;
}

NSMutableSet<NSString *> *STKnownRoots(void) {
    STLoadSets();
    return STKnown;
}

void STSaveRootSets(void) { STSaveSets(); }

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


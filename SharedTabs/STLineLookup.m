// Questions other parts of Shared Tabs ask about a window's tab list, without the line's plan: keys, views, sections,
// groups. A window with tabs at the top answers from its top bar (STStripData.m).
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>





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
    NSMutableArray *shared = [NSMutableArray array];
    for (NSUInteger i = STSharedStartIndex(roots, STRealRoots()); i < roots.count; i++)
        if ([STKnownRoots() containsObject:roots[i]]) [shared addObject:roots[i]];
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


// Temporary flight recorder (debug log only): what Dia's sidebar list really holds, each time it changes.
// It answers the open questions before the divider is rebuilt on Dia's own item list:
// - section and item identities from the diffable data source (_impl), view-free
// - whether a group header's frame spans its open children, peeked children included
// - whether visible cells match the snapshot during layout
// - whether TabListView.appliedOutlineModel and the layout's group geometry can be read
#import "STDia.h"
#import "STLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

static char STLastSignatureKey;

id STDataSourceImpl(NSCollectionView *list) {
    id source = list.dataSource;
    Ivar ivar = source ? class_getInstanceVariable(object_getClass(source), "_impl") : NULL;
    id impl = ivar ? object_getIvar(source, ivar) : nil;
    return [impl respondsToSelector:@selector(itemIdentifierForIndexPath:)] ? impl : nil;
}

NSString *STItemName(id impl, NSIndexPath *path) {
    id item = impl ? ((id (*)(id, SEL, id))objc_msgSend)(impl, @selector(itemIdentifierForIndexPath:), path) : nil;
    return item ? [item description] : nil;
}

// "T:89A1" root-ish tab, "G:2C11" group header, "|" separator, "H" section header, "+" new tab button, "?" other.
static NSString *STShortName(NSString *name) {
    if (!name) return @"nil";
    NSString *uuid = DPUUIDsIn(name).firstObject;
    NSString *tag = uuid ? [uuid substringToIndex:4] : @"";
    if ([name containsString:@".tabGroupHeader("]) return [@"G:" stringByAppendingString:tag];
    if ([name containsString:@".tab("]) return [@"T:" stringByAppendingString:tag];
    if ([name containsString:@".separator("]) return [name containsString:@"pinned"] ? @"|pinned" : @"|sep";
    if ([name containsString:@".sectionHeader("]) return @"H";
    if ([name containsString:@"newTab"]) return @"+";
    return [@"?" stringByAppendingString:[name substringToIndex:MIN((NSUInteger)24, name.length)]];
}

typedef NSCollectionViewLayoutAttributes *(*STRecItemIMP)(id, SEL, NSIndexPath *);

static NSCollectionViewLayoutAttributes *STRawItem(NSCollectionViewLayout *layout, NSIndexPath *path) {
    static STRecItemIMP imp;
    if (!imp) imp = (STRecItemIMP)DPDiaIMP(objc_getClass(DPDiaTabListLayout), @selector(layoutAttributesForItemAtIndexPath:));
    return imp ? imp(layout, @selector(layoutAttributesForItemAtIndexPath:), path) : nil;
}

static NSView *STTabListViewAbove(NSView *view) {
    Class tabList = objc_getClass(DPDiaTabList);
    while (view && ![view isKindOfClass:tabList]) view = view.superview;
    return view;
}

void STRecordLayout(NSCollectionViewLayout *layout) {
    if (![DPSettingsDefaults() boolForKey:@"sharedTabsDebug"]) return;
    NSCollectionView *list = layout.collectionView;
    id impl = STDataSourceImpl(list);
    if (!impl) {
        STLog(@"REC no _impl on %@", NSStringFromClass([list.dataSource class]));
        return;
    }
    // Signature: every item identity in every section. Only log when it changes.
    NSMutableString *signature = [NSMutableString string];
    NSMutableArray<NSString *> *sectionLines = [NSMutableArray array];
    NSArray *sections = [impl respondsToSelector:@selector(sectionIdentifiers)] ? ((NSArray * (*)(id, SEL)) objc_msgSend)(impl, @selector(sectionIdentifiers)) : nil;
    for (NSInteger s = 0; s < list.numberOfSections; s++) {
        NSInteger count = [list numberOfItemsInSection:s];
        NSMutableArray *names = [NSMutableArray array];
        for (NSInteger i = 0; i < count; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:s];
            NSString *shortName = STShortName(STItemName(impl, path));
            NSCollectionViewLayoutAttributes *a = STRawItem(layout, path);
            [names addObject:[NSString stringWithFormat:@"%ld:%@@%.0f+%.0f%@", (long)i, shortName, NSMinY(a.frame), NSHeight(a.frame), a.hidden ? @"h" : @""]];
            [signature appendFormat:@"%@,", shortName];
        }
        NSString *sectionName = s < (NSInteger)sections.count ? [sections[s] description] : @"?";
        NSRange dot = [sectionName rangeOfString:@"SectionID." options:NSBackwardsSearch];
        NSString *shortSection = dot.location != NSNotFound ? [sectionName substringFromIndex:NSMaxRange(dot)] : sectionName;
        [sectionLines addObject:[NSString stringWithFormat:@"  sec %ld (%@) n=%ld: %@", (long)s, shortSection, (long)count, [names componentsJoinedByString:@" "]]];
        [signature appendString:@"/"];
    }
    if ([DPGet(layout, &STLastSignatureKey) isEqualToString:signature]) return;
    DPSet(layout, &STLastSignatureKey, [signature copy]);

    BOOL *valid = DPIvar(layout, "hasValidGeometry");
    double *height = DPIvar(layout, "contentHeight");
    STLog(@"REC %@ layout=%p validGeometry=%d contentHeight=%.0f sections=%lu", list.window.title, layout, valid ? *valid : -1,
          height ? *height : -1, (unsigned long)sections.count);
    for (NSString *line in sectionLines) STLog(@"%@", line);

    // Cells versus snapshot, for visible items: proves or disproves stale-cell reads during layout.
    NSMutableArray *mismatches = [NSMutableArray array];
    for (NSIndexPath *path in list.indexPathsForVisibleItems) {
        NSView *view = [list itemAtIndexPath:path].view;
        NSView *row = view ? DPFindView(view, ^BOOL(NSView *v) { return DPIsKind(v, DPDiaTabView); }) : nil;
        NSString *cellTab = row ? STTabIDForRow(row) : nil;
        NSString *snapTab = DPUUIDsIn(STItemName(impl, path)).firstObject;
        if (cellTab && snapTab && ![cellTab isEqualToString:snapTab])
            [mismatches addObject:[NSString stringWithFormat:@"%ld.%ld cell=%@ snap=%@", (long)path.section, (long)path.item,
                                                             [cellTab substringToIndex:4], [snapTab substringToIndex:4]]];
    }
    if (mismatches.count) STLog(@"  MISMATCH %@", [mismatches componentsJoinedByString:@"; "]);

    // Dia's own group geometry and outline model, if readable.
    NSString *geometry = [DPSwiftValue(layout, @"expandedGroupGeometries") description];
    if (geometry.length) STLog(@"  groups geometry: %@", geometry.length > 600 ? [geometry substringToIndex:600] : geometry);
    NSView *tabList = STTabListViewAbove(list);
    id outline = tabList ? DPSwiftValue(tabList, @"appliedOutlineModel") : nil;
    id indexPaths = outline ? DPSwiftValue(outline, @"indexPaths") : nil;
    NSString *paths = [indexPaths description];
    STLog(@"  outline=%@ indexPaths=%@ (%lu chars)", outline ? NSStringFromClass([outline class]) : @"nil",
          indexPaths ? NSStringFromClass([indexPaths class]) : @"nil", (unsigned long)paths.length);
    if (paths.length) STLog(@"  indexPaths: %@", paths.length > 1500 ? [paths substringToIndex:1500] : paths);
    NSString *drag = [DPSwiftValue(layout, @"dragDropState") description];
    if (drag.length && ![drag isEqualToString:@"nil"]) STLog(@"  dragDropState: %@", drag.length > 400 ? [drag substringToIndex:400] : drag);
}

// Dia's sidebar item list, read without the line's plan (also with Shared Tabs switched off).
// - The list's data source keeps Dia's own item list: dataSource._impl answers itemIdentifierForIndexPath: and
//   sectionIdentifiers, view-free. Items read ".tab(UUID)", ".tabGroupHeader(UUID)" and ".separator(... pinned)".
// - TabListView.appliedOutlineModel.indexPaths maps every tab and group to its root position and parent groups.
// - Sidebar cells cannot be trusted during layout, and their row IDs are a different kind of ID than the list's.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>

id STImpl(NSCollectionView *list) {
    id source = list.dataSource;
    Ivar ivar = source ? class_getInstanceVariable(object_getClass(source), "_impl") : NULL;
    id impl = ivar ? object_getIvar(source, ivar) : nil;
    return [impl respondsToSelector:@selector(itemIdentifierForIndexPath:)] && [impl respondsToSelector:@selector(sectionIdentifiers)] ? impl : nil;
}

// "tab:UUID", "group:UUID", "separator", or nil.
NSString *STKeyOfName(NSString *name) {
    if (!name) return nil;
    if ([name containsString:@".separator("]) return @"separator";
    NSString *uuid = DPUUIDsIn(name).firstObject;
    if (!uuid) return nil;
    if ([name containsString:@".tabGroupHeader("]) return [@"group:" stringByAppendingString:uuid];
    if ([name containsString:@".tab("]) return [@"tab:" stringByAppendingString:uuid];
    return nil;
}

NSString *STItemKey(id impl, NSIndexPath *path) {
    id item = ((id (*)(id, SEL, id))objc_msgSend)(impl, @selector(itemIdentifierForIndexPath:), path);
    return STKeyOfName([item description]);
}

NSInteger STPinnedSection(NSCollectionView *list, id impl) {
    NSArray *sections = ((NSArray * (*)(id, SEL)) objc_msgSend)(impl, @selector(sectionIdentifiers));
    for (NSUInteger s = 0; s < sections.count && (NSInteger)s < list.numberOfSections; s++) {
        NSString *name = [sections[s] description];
        if ([name containsString:@"tabSection("] && [name containsString:@"SectionID.pinned"]) return (NSInteger)s;
    }
    return NSNotFound;
}

NSView *STTabListViewOf(NSView *view) {
    Class tabList = objc_getClass(DPDiaTabList);
    while (view && ![view isKindOfClass:tabList]) view = view.superview;
    return view;
}

// Each pinned tab or group key -> its root key, from Dia's outline model. Roots in order go to *roots.
NSDictionary<NSString *, NSString *> *STOutlineRoots(NSCollectionView *list, NSArray<NSString *> **roots) {
    NSView *tabList = STTabListViewOf(list);
    id outline = tabList ? DPSwiftValue(tabList, @"appliedOutlineModel") : nil;
    return STParseOutline(outline ? [DPSwiftValue(outline, @"indexPaths") description] : nil, roots);
}

NSInteger STNormalSection(NSCollectionView *list, id impl) {
    NSArray *sections = ((NSArray * (*)(id, SEL)) objc_msgSend)(impl, @selector(sectionIdentifiers));
    for (NSUInteger s = 0; s < sections.count && (NSInteger)s < list.numberOfSections; s++) {
        NSString *name = [sections[s] description];
        if ([name containsString:@"tabSection("] && ![name containsString:@"SectionID.pinned"] && ![name containsString:@"SectionID.favorites"])
            return (NSInteger)s;
    }
    return NSNotFound;
}

NSCollectionView *STListOf(NSView *view) {
    for (NSView *v = view.superview; v; v = v.superview)
        if (DPIsKind(v, DPDiaTabListCollection)) return (NSCollectionView *)v;
    return nil;
}

NSCollectionView *STListIn(NSWindow *window) {
    NSCollectionView *hidden = nil;
    for (NSView *view in DPFindViews(DPDiaTabListCollection)) {
        if (view.window != window) continue;
        if (!view.isHiddenOrHasHiddenAncestor) return (NSCollectionView *)view;
        hidden = hidden ?: (NSCollectionView *)view;  // a collapsed sidebar still answers
    }
    return hidden;
}

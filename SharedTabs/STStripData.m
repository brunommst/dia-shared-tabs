// Tabs at the top: what Dia's top tab bar (TabStrip.TabStripContainerView, one per space) holds.
// - Which tabs are pinned, their order and their groups come from the bar's outline, the same model the sidebar uses.
// - Tab and group views come from the bar's own maps (tabViews, tabGroupViews), keyed by the same IDs.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>

NSView *STStripOf(NSView *view) {
    for (NSView *v = view; v; v = v.superview)
        if (DPIsKind(v, DPDiaTabStripTabs)) return v;
    return nil;
}

// The window's top bar for the current space. A bar hidden with the toolbar still counts; other spaces' bars do not.
NSView *STStripIn(NSWindow *window) {
    NSView *fallback = nil;
    for (NSView *strip in DPFindViews(DPDiaTabStripTabs)) {
        if (strip.window != window || strip.hidden) continue;
        if (!strip.isHiddenOrHasHiddenAncestor) return strip;
        fallback = fallback ?: strip;
    }
    return fallback;
}


NSString *STReadOutline(NSView *strip) {
    id outline = DPSwiftValue(DPSwiftValue(DPSwiftValue(strip, @"appliedLayoutAttributes"), @"model"), @"outline");
    return outline ? [DPSwiftValue(outline, @"indexPaths") description] : nil;
}

// Read fresh, or once per sweep while a sweep runs.
NSString *STStripOutline(NSView *strip) {
    NSString *text = STSweepCachedText(strip);
    if (text || !strip) return text;
    text = STReadOutline(strip);
    STSweepCacheText(strip, text);
    return text;
}

// UUID -> view from one of the bar's maps ("tabViews", "tabGroupViews").
static NSDictionary<NSString *, NSView *> *STViewsByUUID(NSView *strip, NSString *field) {
    NSDictionary *raw = DPSwiftValue(strip, field);
    if (![raw isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *views = [NSMutableDictionary dictionaryWithCapacity:raw.count];
    [raw enumerateKeysAndObjectsUsingBlock:^(id key, id view, BOOL *stop) {
        NSString *uuid = DPUUIDsIn([key description]).firstObject;
        if (uuid && [view isKindOfClass:NSView.class]) views[uuid] = view;
    }];
    return views;
}

NSView *STPinnedSeparator(NSView *strip) {
    NSDictionary *raw = DPSwiftValue(strip, @"separatorViews");
    if (![raw isKindOfClass:NSDictionary.class]) return nil;
    for (id key in raw)
        if ([[key description] containsString:@"pinned"] && [raw[key] isKindOfClass:NSView.class]) return raw[key];
    return nil;
}

NSString *STStripKeyOfView(NSView *view) {
    NSView *strip = STStripOf(view);
    if (!strip) return nil;
    for (NSString *field in @[ @"tabViews", @"tabGroupViews" ]) {
        NSDictionary<NSString *, NSView *> *views = STViewsByUUID(strip, field);
        for (NSString *uuid in views)
            if (view == views[uuid] || [view isDescendantOf:views[uuid]])
                return [([field isEqualToString:@"tabViews"] ? @"tab:" : @"group:") stringByAppendingString:uuid];
    }
    return nil;
}

NSView *STViewInStrip(NSView *strip, NSString *key) {
    NSRange colon = [key rangeOfString:@":"];
    if (!strip || colon.location == NSNotFound) return nil;
    NSString *uuid = [key substringFromIndex:colon.location + 1];
    return STViewsByUUID(strip, [key hasPrefix:@"group:"] ? @"tabGroupViews" : @"tabViews")[uuid];
}

NSView *STStripViewForKey(NSWindow *window, NSString *key) { return STViewInStrip(STStripIn(window), key); }

// 1 pinned, 0 normal, -1 unknown, from the bar's outline.
int STStripPinnedState(NSView *row) {
    NSString *key = STStripKeyOfView(row);
    NSString *section = [key hasPrefix:@"tab:"] ? STOutlineSectionOf(STStripOutline(STStripOf(row)), @"tab", [key substringFromIndex:4]) : nil;
    if ([section isEqualToString:@"pinned"]) return 1;
    if ([section isEqualToString:@"tabs"]) return 0;
    return -1;
}

int STStripGroupState(NSView *row) {
    NSString *key = STStripKeyOfView(row);
    return [key hasPrefix:@"tab:"] ? (int)STGroupStateInOutline(STStripOutline(STStripOf(row)), [key substringFromIndex:4]) : -1;
}

int STStripSharedState(NSView *row) {
    STTopPlan *plan = STStripPlan(STStripOf(row));
    NSString *key = plan ? STStripKeyOfView(row) : nil;
    NSString *root = key ? (plan.rootOf[key] ?: key) : nil;
    if (!root || ![plan.roots containsObject:root]) return -1;
    return [plan.sharedRoots containsObject:root] ? 1 : 0;
}

NSString *STStripRootAt(NSView *hit) {
    STTopPlan *plan = STStripPlan(STStripOf(hit));
    NSString *key = plan ? STStripKeyOfView(hit) : nil;
    return key ? (plan.rootOf[key] ?: key) : nil;
}

NSArray<NSString *> *STStripPinnedRoots(NSWindow *window) {
    NSArray<NSString *> *roots = nil;
    NSView *strip = STStripIn(window);
    return strip && STParseOutline(STStripOutline(strip), &roots) ? roots : @[];
}

NSArray<NSString *> *STStripNormalRoots(NSWindow *window) {
    NSView *strip = STStripIn(window);
    return strip ? STOutlineRootsInSection(STStripOutline(strip), @"tabs") : @[];
}


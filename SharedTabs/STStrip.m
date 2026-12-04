// Tabs at the top: Dia's top tab bar (TabStrip.TabStripContainerView, one per space) follows the same rules as the
// sidebar's line (STLine.m).
// - Which tabs are pinned, their order and their groups come from the bar's outline, the same model the sidebar uses.
//   Tab and group views come from the bar's own maps (tabViews, tabGroupViews), keyed by the same IDs.
// - The line: Dia's separator between pinned and normal tabs is hidden, and the shared tabs move right into its space.
//   That leaves a gap with a 2 pt line between the last real pinned item and the first shared tab; normal tabs stay put.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>

NSSet<NSString *> *STTrackRoots(NSArray<NSString *> *previous, NSArray<NSString *> *roots, BOOL inUse, int (^pointerSide)(void));
NSUInteger STRealGeneration(void);

static const CGFloat STTopGap = 9;  // what the shared tabs move right by: the space Dia's separator had
static const CGFloat STTopLineWidth = 2, STTopLineHeight = 16;
static char STTopPlanKey, STTopOrderKey, STTopLedgerKey, STTopLineKey, STTopHiddenKey, STTopSignatureKey, STTopWantedKey;

@interface STTopPlan : NSObject
@property (nonatomic, copy) NSArray<NSString *> *roots;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *rootOf;
@property (nonatomic, copy) NSSet<NSString *> *sharedRoots;
@end
@implementation STTopPlan
@end

#pragma mark - The bar's data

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

NSString *STSweepCachedText(NSView *owner);
void STSweepCacheText(NSView *owner, NSString *text);

static NSString *STReadOutline(NSView *strip) {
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

static NSView *STPinnedSeparator(NSView *strip) {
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

static NSView *STViewInStrip(NSView *strip, NSString *key) {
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
    STTopPlan *plan = DPGet(STStripOf(row), &STTopPlanKey);
    NSString *key = plan ? STStripKeyOfView(row) : nil;
    NSString *root = key ? (plan.rootOf[key] ?: key) : nil;
    if (!root || ![plan.roots containsObject:root]) return -1;
    return [plan.sharedRoots containsObject:root] ? 1 : 0;
}

NSString *STStripRootAt(NSView *hit) {
    STTopPlan *plan = DPGet(STStripOf(hit), &STTopPlanKey);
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

#pragma mark - Plan and drawing

static NSView *STDirectChild(NSView *strip, NSView *view) {
    while (view && view.superview != strip) view = view.superview;
    return view;
}

// Dia's own frame for a direct subview: the ledger knows what Shared Tabs last wrote.
static NSRect STBaseFrame(NSMapTable *ledger, NSView *view) {
    NSArray *written = [ledger objectForKey:view];
    if (written && NSEqualRects(view.frame, [written[0] rectValue])) return NSOffsetRect(view.frame, -[written[1] doubleValue], 0);
    return view.frame;
}

static NSView *STTopLine(NSView *strip, BOOL create) {
    NSView *line = DPGet(strip, &STTopLineKey);
    if (!line && create) {
        line = [[NSView alloc] initWithFrame:NSZeroRect];
        line.wantsLayer = YES;
        line.layer.cornerRadius = STTopLineWidth / 2;
        DPSet(strip, &STTopLineKey, line);
    }
    if (line && create && line.superview != strip) [strip addSubview:line];
    return line;
}

static NSString *STStripSignature(NSView *strip, NSMapTable *ledger) {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (NSView *view in strip.subviews)
        if (view != DPGet(strip, &STTopLineKey)) [views addObject:view];
    [views sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        CGFloat xa = NSMinX(STBaseFrame(ledger, a)), xb = NSMinX(STBaseFrame(ledger, b));
        return xa < xb ? NSOrderedAscending : xa > xb ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableString *signature = [NSMutableString stringWithFormat:@"g%lu", (unsigned long)STRealGeneration()];
    for (NSView *view in views) [signature appendFormat:@",%p", view];
    return signature;
}

static STTopPlan *STMakeTopPlan(NSView *strip) {
    NSArray<NSString *> *roots = nil;
    NSDictionary *rootOf = STParseOutline(STReadOutline(strip), &roots);
    if (!rootOf) return nil;
    NSArray *previous = DPGet(strip, &STTopOrderKey);
    DPSet(strip, &STTopOrderKey, roots);
    NSSet *shared = STTrackRoots(previous, roots, strip.window.isKeyWindow, ^int {
        NSView *line = STTopLine(strip, NO);
        NSPoint pointer = [strip convertPoint:[strip.window convertPointFromScreen:NSEvent.mouseLocation] fromView:nil];
        if (!line || line.hidden || !NSPointInRect(pointer, strip.bounds)) return -1;
        return pointer.x < NSMidX(line.frame) ? 1 : 0;  // left of the line is the real side
    });
    STTopPlan *plan = [STTopPlan new];
    plan.roots = roots;
    plan.rootOf = rootOf;
    plan.sharedRoots = shared;
    return plan;
}

static void STApplyStrip(NSView *strip, STTopPlan *plan) {
    NSMapTable *ledger = DPGet(strip, &STTopLedgerKey);
    if (!ledger) DPSet(strip, &STTopLedgerKey, ledger = [NSMapTable weakToStrongObjectsMapTable]);
    NSHashTable *hidden = DPGet(strip, &STTopHiddenKey);
    if (!hidden) DPSet(strip, &STTopHiddenKey, hidden = [NSHashTable weakObjectsHashTable]);
    NSView *line = STTopLine(strip, plan != nil);

    // The first shared root's view, and Dia's pinned/normal separator: shared tabs sit between the two.
    NSView *first = nil;
    for (NSString *root in plan.roots)
        if ([plan.sharedRoots containsObject:root]) {
            first = STDirectChild(strip, STViewInStrip(strip, root));
            break;
        }
    NSView *separator = first ? STDirectChild(strip, STPinnedSeparator(strip)) : nil;
    CGFloat boundary = first ? NSMinX(STBaseFrame(ledger, first)) : NAN;
    CGFloat limit = separator ? NSMinX(STBaseFrame(ledger, separator)) : INFINITY;
    __block CGFloat before = -INFINITY;  // where the last item before the shared tabs ends

    DPWithoutAnimation(^{
        for (NSView *view in strip.subviews) {
            if (view == line) continue;
            NSRect base = STBaseFrame(ledger, view);
            BOOL shift = !isnan(boundary) && NSMinX(base) >= boundary - 0.5 && NSMinX(base) < limit - 0.5;
            if (!isnan(boundary) && NSMaxX(base) <= boundary + 0.5 && view != separator) before = MAX(before, NSMaxX(base));
            NSRect frame = NSOffsetRect(base, shift ? STTopGap : 0, 0);
            if (!NSEqualRects(view.frame, frame)) view.frame = frame;
            [ledger setObject:@[ [NSValue valueWithRect:frame], @(shift ? STTopGap : 0) ] forKey:view];
            BOOL hide = view == separator;
            if (hide && view.alphaValue != 0) {
                view.alphaValue = 0;
                [hidden addObject:view];
            } else if (!hide && [hidden containsObject:view]) {
                view.alphaValue = 1;
                [hidden removeObject:view];
            }
        }
        if (!line) return;
        if (isnan(boundary)) {
            line.hidden = YES;
            return;
        }
        NSRect anchor = separator ? STBaseFrame(ledger, separator) : STBaseFrame(ledger, first);
        CGFloat start = isinf(before) ? boundary : before;
        CGFloat x = round((start + boundary + STTopGap) / 2 - STTopLineWidth / 2);
        [strip.effectiveAppearance performAsCurrentDrawingAppearance:^{ line.layer.backgroundColor = NSColor.separatorColor.CGColor; }];
        line.frame = NSMakeRect(x, round(NSMidY(anchor) - STTopLineHeight / 2), STTopLineWidth, STTopLineHeight);
        line.hidden = NO;
    });
}

static BOOL STStripWanted(NSView *strip) {
    NSWindow *window = strip.window;
    if (!window || !STActive() || strip.isHiddenOrHasHiddenAncestor) return NO;
    if (DPGet(strip, &STTopWantedKey) == window) return YES;  // only a YES is remembered
    if (!STIsNormalBrowserWindow(window)) return NO;
    DPSet(strip, &STTopWantedKey, window);
    return YES;
}

static void STStrip_layout(NSView *self, SEL _cmd) {
    DPCallOriginal(STStrip_layout, self);
    if (!STStripWanted(self)) {
        if (DPGet(self, &STTopPlanKey) || DPGet(self, &STTopLedgerKey)) STApplyStrip(self, nil);  // switched off: put it back
        DPSet(self, &STTopPlanKey, nil);
        return;
    }
    NSMapTable *ledger = DPGet(self, &STTopLedgerKey);
    NSString *signature = STStripSignature(self, ledger);
    STTopPlan *plan = DPGet(self, &STTopPlanKey);
    if (!plan || ![signature isEqualToString:DPGet(self, &STTopSignatureKey)]) {
        STTopPlan *old = plan;
        plan = STMakeTopPlan(self);
        if (plan && (!old || ![old.sharedRoots isEqualToSet:plan.sharedRoots] || ![old.roots isEqualToArray:plan.roots]))
            STLog(@"top line in %@: %lu roots, %lu shared", self.window.title, (unsigned long)plan.roots.count, (unsigned long)plan.sharedRoots.count);
        DPSet(self, &STTopPlanKey, plan);
        DPSet(self, &STTopSignatureKey, signature);
    }
    STApplyStrip(self, plan);
}

void STScheduleStripUpdate(void) {
    for (NSView *strip in DPFindViews(DPDiaTabStripTabs)) strip.needsLayout = YES;
}

void STInstallStrip(void) {
    DPOnLaunch(^{
        Class cls = NSClassFromString(@DPDiaTabStripTabs) ?: objc_getClass("_TtC8TabStrip21TabStripContainerView");
        if (!cls) return STLog(@"top bar class not found: tabs at the top stay unshared");
        DPHookClass(cls, @selector(layout), (IMP)STStrip_layout);
    });
}

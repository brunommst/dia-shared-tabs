// The line with tabs at the top, with the same rules as the sidebar's (STLineState.m). Dia's separator between pinned
// and normal tabs is hidden and the shared tabs move right into its space, leaving a gap with a 2 pt line between the
// last real pinned item and the first shared tab; normal tabs stay put.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>

static const CGFloat STTopGap = 9;  // what the shared tabs move right by: the space Dia's separator had
static const CGFloat STTopLineWidth = 2, STTopLineHeight = 16;
static char STTopPlanKey, STTopOrderKey, STTopLedgerKey, STTopLineKey, STTopHiddenKey, STTopSignatureKey, STTopWantedKey;

@implementation STTopPlan
@end

STTopPlan *STStripPlan(NSView *strip) { return strip ? DPGet(strip, &STTopPlanKey) : nil; }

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
        line = [[STDividerView alloc] initWithFrame:NSZeroRect];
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

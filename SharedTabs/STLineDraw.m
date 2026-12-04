// The sidebar's gap and line: Dia's cached layout attributes are shifted in place (Dia reads them directly), Dia's
// pinned/normal separator is folded away, and a 2 pt line is drawn in the gap above the first shared item.
#import "STDia.h"
#import "STLog.h"
#import "STLineRules.h"
#import <objc/runtime.h>
#import <objc/message.h>

static char STLedgerKey, STHeightKey, STLineKey, STHiddenKey;

@implementation STDividerView
@end

typedef NSCollectionViewLayoutAttributes *(*STItemIMP)(id, SEL, NSIndexPath *);

NSCollectionViewLayoutAttributes *STCached(NSCollectionViewLayout *layout, NSInteger item, NSInteger section) {
    static STItemIMP imp;
    if (!imp) imp = (STItemIMP)DPDiaIMP(objc_getClass(DPDiaTabListLayout), @selector(layoutAttributesForItemAtIndexPath:));
    return imp ? imp(layout, @selector(layoutAttributesForItemAtIndexPath:), [NSIndexPath indexPathForItem:item inSection:section]) : nil;
}

NSMapTable *STLedger(NSCollectionViewLayout *layout) {
    NSMapTable *ledger = DPGet(layout, &STLedgerKey);
    if (!ledger) DPSet(layout, &STLedgerKey, ledger = [NSMapTable weakToStrongObjectsMapTable]);
    return ledger;
}

// Dia's own frame for a cached object, without the shift Shared Tabs wrote into it.
NSRect STDiaFrame(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes) {
    NSArray *entry = [STLedger(layout) objectForKey:attributes];
    NSRect frame = attributes.frame;
    if (entry && NSEqualRects(frame, [entry[0] rectValue])) frame.origin.y -= [entry[1] doubleValue];
    return frame;
}

NSView *STLineView(NSCollectionView *list, BOOL create) {
    NSView *line = DPGet(list, &STLineKey);
    if (!line && create) {
        line = [[STDividerView alloc] initWithFrame:NSZeroRect];
        line.wantsLayer = YES;
        DPSet(list, &STLineKey, line);
    }
    if (line && create && line.superview != list) [list addSubview:line];
    return line;
}

CGFloat STLineMidY(NSCollectionView *list) {
    NSView *line = STLineView(list, NO);
    return line && !line.hidden ? NSMidY(line.frame) : NAN;
}


static CGFloat STWant(STPlan *plan, NSIndexPath *path) {
    if (!plan || path.section < plan.section) return 0;
    if (path.section == plan.section) return path.item >= plan.lineItem ? STGap : 0;
    return STGap - plan.separatorHeight;  // Dia's separator is folded away, so normal tabs sit right under shared ones
}

// Shift Dia's cached attributes in place (Dia reads them directly). The ledger knows what Shared Tabs wrote, so a kept
// object is never shifted twice and a rebuilt one starts from Dia's frame.
void STApply(NSCollectionViewLayout *layout, STPlan *plan) {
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

BOOL STLayoutShifted(NSCollectionViewLayout *layout) { return DPGet(layout, &STHeightKey) != nil; }
void STLayoutForget(NSCollectionViewLayout *layout) { DPSet(layout, &STHeightKey, nil); }

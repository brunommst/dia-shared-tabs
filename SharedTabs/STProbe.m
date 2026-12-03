// Temporary probe for the tabs-at-the-top design (remove before release). With sharedTabsDebug on, each time a Dia
// window becomes key it logs that window's top tab strip once per layout change: every tab's frame, pinned state and
// title, the section separators, the favourites dock, and whether the sidebar list exists.
#import "STDia.h"
#import "STLog.h"

static NSMutableDictionary<NSNumber *, NSString *> *STLastDump;

static NSString *STTitleOf(NSView *row) {
    NSView *label = DPFindView(row, ^BOOL(NSView *view) { return [view isKindOfClass:NSTextField.class]; });
    NSString *text = [(NSTextField *)label stringValue];
    return text.length > 24 ? [text substringToIndex:24] : text ?: @"";
}

static void STProbeStrip(NSWindow *window) {
    if (![DPSettingsDefaults() boolForKey:@"sharedTabsDebug"] || !DPIsKind(window, DPDiaWindow)) return;
    NSView *strip = DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabStripTabs); });
    BOOL sidebar = DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaTabList); }) != nil;
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"strip %@ (hidden %d) frame %@, sidebar list %d", strip ? NSStringFromClass(strip.class) : @"none",
                                                strip.isHiddenOrHasHiddenAncestor, strip ? NSStringFromRect(strip.frame) : @"-", sidebar]];
    if (strip) {
        NSMutableArray<NSView *> *rows = [NSMutableArray array];
        for (NSView *row in DPFindViews(DPDiaTabView))
            if ([row isDescendantOf:strip]) [rows addObject:row];
        [rows sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
            CGFloat xa = [a convertRect:a.bounds toView:nil].origin.x, xb = [b convertRect:b.bounds toView:nil].origin.x;
            return xa < xb ? NSOrderedAscending : xa > xb ? NSOrderedDescending : NSOrderedSame;
        }];
        for (NSView *row in rows)
            [lines addObject:[NSString stringWithFormat:@"  tab x=%.0f w=%.0f pinned=%d hidden=%d selected=%d '%@'", [row convertRect:row.bounds toView:nil].origin.x,
                                                        NSWidth(row.frame), STPinnedStateOfRow(row), row.isHiddenOrHasHiddenAncestor,
                                                        DPStateSelected(DPTabState(row)), STTitleOf(row)]];
        for (NSView *sub in strip.subviews)
            if (!DPIsKind(sub, DPDiaTabView) && NSWidth(sub.frame) < 12)
                [lines addObject:[NSString stringWithFormat:@"  thin view %@ x=%.0f w=%.0f h=%.0f hidden=%d", NSStringFromClass(sub.class),
                                                            NSMinX(sub.frame), NSWidth(sub.frame), NSHeight(sub.frame), sub.hidden]];
        NSView *dock = DPFindView(strip, ^BOOL(NSView *view) { return [NSStringFromClass(view.class) containsString:@"TabDockView"]; });
        if (dock) [lines addObject:[NSString stringWithFormat:@"  favourites dock x=%.0f w=%.0f", NSMinX(dock.frame), NSWidth(dock.frame)]];
    }
    NSString *dump = [lines componentsJoinedByString:@"\n"];
    NSNumber *key = @(window.windowNumber);
    if ([STLastDump[key] isEqualToString:dump]) return;
    STLastDump[key] = dump;
    STLog(@"---- top strip probe in %@\n%@", window.title, dump);
}

void STInstallProbe(void) {
    STLastDump = [NSMutableDictionary dictionary];
    DPOnLaunch(^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            NSWindow *window = note.object;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ STProbeStrip(window); });
        }];
    });
}

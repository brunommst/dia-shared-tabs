// First run, install, and the pointer: the seed that splits real from shared on the very first run, the layout hooks,
// and the root under the last mouse-down (it breaks ties when two neighbours swap places).
#import "STDia.h"
#import "STLog.h"
#import <objc/runtime.h>

// First run only: roots above the first row Shared Tabs pinned are real; that row's root and everything after are shared.
static void STSeedFromCells(void) {
    if ([DPSettingsDefaults() boolForKey:@"sharedTabs.seeded"]) return;
    
    for (NSView *view in DPFindViews(DPDiaTabListCollection)) {
        NSCollectionView *list = (NSCollectionView *)view;
        STPlan *plan = STPlanOfList(list);
        if (!plan) continue;
        NSUInteger firstShared = NSNotFound;
        for (NSView *row in STRowsIn(list.window)) {
            if (![STSharedRegistry() containsTabID:STTabIDForRow(row) ?: @""]) continue;
            NSString *root = STRootOfRow(row, NULL);
            NSUInteger at = root ? [plan.roots indexOfObject:root] : NSNotFound;
            if (at != NSNotFound) firstShared = MIN(firstShared, at);
        }
        if (firstShared == NSNotFound) continue;
        for (NSUInteger i = firstShared; i < plan.roots.count; i++) [STRealRoots() removeObject:plan.roots[i]];
        STLog(@"seeded %@: %lu real, %lu shared", list.window.title, (unsigned long)firstShared, (unsigned long)(plan.roots.count - firstShared));
    }
    STSaveRootSets();
    [DPSettingsDefaults() setBool:YES forKey:@"sharedTabs.seeded"];
    STScheduleDividerUpdate();
}

void STInstallLine(void) {
    DPOnLaunch(^{
        STHookLineLayout();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ STSeedFromCells(); });
    });
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *event) {
        STSetPressedRoot(nil);
        NSView *hit = [event.window.contentView hitTest:[event.window.contentView convertPoint:event.locationInWindow fromView:nil]];
        NSCollectionView *list = hit ? STListOf(hit) : nil;
        STPlan *plan = list ? STPlanOfList(list) : nil;
        id impl = list ? STImpl(list) : nil;
        NSIndexPath *path = plan && impl ? [list indexPathForItemAtPoint:[list convertPoint:event.locationInWindow fromView:nil]] : nil;
        NSString *key = path && path.section == plan.section ? STItemKey(impl, path) : nil;
        STSetPressedRoot(key ? (plan.rootOf[key] ?: key) : (hit && !list ? STStripRootAt(hit) : nil));
        return event;
    }];
}

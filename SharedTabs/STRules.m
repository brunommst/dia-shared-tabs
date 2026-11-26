#import "STRules.h"

NSTimeInterval STCleanupThreshold(BOOL enabled, NSString *raw) {
    if (!enabled || !raw) return -1;
    // Dia's CleanTabs.CleanInactiveTabsThreshold cases (Dia 1.58.2).
    NSDictionary<NSString *, NSNumber *> *seconds = @{
        @"twentySeconds" : @20,
        @"eightHours" : @28800,
        @"twelveHours" : @43200,
        @"twentyFourHours" : @86400,
        @"threeDays" : @259200,
        @"sevenDays" : @604800,
    };
    NSNumber *value = seconds[raw];
    return value ? value.doubleValue : -1;
}

BOOL STCleanupDue(NSDate *lastRun, NSDate *now) {
    return !lastRun || [now timeIntervalSinceDate:lastRun] >= 3600;
}

STPlacement STPlacementFromChoice(NSString *choice) {
    if ([choice isEqualToString:@"top"]) return STPlacementTop;
    if ([choice isEqualToString:@"nextToCurrent"]) return STPlacementNextToCurrent;
    return STPlacementBottom;
}

NSInteger STTargetIndex(STPlacement placement, NSArray<NSString *> *sharedOrder, NSString *currentTabID, NSString *openerTabID) {
    NSInteger count = (NSInteger)sharedOrder.count;
    NSUInteger opener = openerTabID ? [sharedOrder indexOfObject:openerTabID] : NSNotFound;
    if (opener != NSNotFound) return (NSInteger)opener + 1;
    switch (placement) {
        case STPlacementTop: return 0;
        case STPlacementNextToCurrent: {
            NSUInteger current = currentTabID ? [sharedOrder indexOfObject:currentTabID] : NSNotFound;
            return current == NSNotFound ? count : (NSInteger)current + 1;
        }
        case STPlacementBottom: return count;
    }
    return count;
}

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

#import "TestMain.h"
#import "STRules.h"

ST_TEST(testThresholdValues) {
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"twentySeconds"), 20);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"eightHours"), 28800);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"twelveHours"), 43200);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"twentyFourHours"), 86400);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"threeDays"), 259200);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"sevenDays"), 604800);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(NO, @"sevenDays"), -1);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, @"fortnight"), -1);
    ST_ASSERT_EQ_NUM(STCleanupThreshold(YES, nil), -1);
}

ST_TEST(testCleanupDue) {
    NSDate *now = [NSDate dateWithTimeIntervalSinceReferenceDate:800000000];
    ST_ASSERT(STCleanupDue(nil, now));
    ST_ASSERT(!STCleanupDue([now dateByAddingTimeInterval:-3599], now));
    ST_ASSERT(STCleanupDue([now dateByAddingTimeInterval:-3600], now));
}

ST_TEST(testPlacementFromChoice) {
    ST_ASSERT_EQ_NUM(STPlacementFromChoice(@"bottom"), STPlacementBottom);
    ST_ASSERT_EQ_NUM(STPlacementFromChoice(@"top"), STPlacementTop);
    ST_ASSERT_EQ_NUM(STPlacementFromChoice(@"nextToCurrent"), STPlacementNextToCurrent);
    ST_ASSERT_EQ_NUM(STPlacementFromChoice(@"middle"), STPlacementBottom);
    ST_ASSERT_EQ_NUM(STPlacementFromChoice(nil), STPlacementBottom);
}

ST_TEST(testTargetIndex) {
    NSArray *order = @[ @"A", @"B", @"C" ];
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementBottom, order, nil, nil), 3);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementTop, order, nil, nil), 0);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementNextToCurrent, order, @"A", nil), 1);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementNextToCurrent, order, @"Z", nil), 3);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementTop, order, nil, @"B"), 2);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementTop, @[], nil, nil), 0);
    ST_ASSERT_EQ_NUM(STTargetIndex(STPlacementNextToCurrent, @[], @"A", @"B"), 0);
}

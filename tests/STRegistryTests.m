#import "TestMain.h"
#import "STRegistry.h"

// One test suite domain; run_tests.sh deletes it after the run.
static NSUserDefaults *STFreshDefaults(void) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"st.tests"];
    for (NSString *key in defaults.dictionaryRepresentation.allKeys) [defaults removeObjectForKey:key];
    return defaults;
}

static NSDate *STDay(double days) { return [NSDate dateWithTimeIntervalSinceReferenceDate:800000000 + days * 86400]; }

ST_TEST(testAddContainsRemove) {
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:STFreshDefaults() key:@"k"];
    [registry addTabID:@"A" at:STDay(0)];
    ST_ASSERT([registry containsTabID:@"A"]);
    [registry removeTabID:@"A"];
    ST_ASSERT(![registry containsTabID:@"A"]);
    ST_ASSERT_EQ([registry allTabIDs], @[]);
}

ST_TEST(testPersistsAcrossInstances) {
    NSUserDefaults *defaults = STFreshDefaults();
    STRegistry *first = [[STRegistry alloc] initWithDefaults:defaults key:@"k"];
    [first addTabID:@"A" at:STDay(0)];
    [first addTabID:@"B" at:STDay(1)];
    STRegistry *second = [[STRegistry alloc] initWithDefaults:defaults key:@"k"];
    ST_ASSERT_EQ([second allTabIDs], (@[ @"A", @"B" ]));
}

ST_TEST(testInactiveUsesSelectedThenAdded) {
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:STFreshDefaults() key:@"k"];
    [registry addTabID:@"A" at:STDay(0)];
    [registry addTabID:@"B" at:STDay(0)];
    [registry noteSelected:@"B" window:@"W1" at:STDay(10)];
    ST_ASSERT_EQ([registry tabIDsInactiveSince:STDay(7)], @[ @"A" ]);
}

ST_TEST(testLastWindowFallsBackToNil) {
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:STFreshDefaults() key:@"k"];
    [registry addTabID:@"A" at:STDay(0)];
    ST_ASSERT([registry lastWindowForTabID:@"A"] == nil);
    [registry noteSelected:@"A" window:@"W2" at:STDay(1)];
    ST_ASSERT_EQ([registry lastWindowForTabID:@"A"], @"W2");
}

ST_TEST(testRemoveThenReAdd) {
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:STFreshDefaults() key:@"k"];
    [registry addTabID:@"A" at:STDay(0)];
    [registry removeTabID:@"A"];
    [registry addTabID:@"A" at:STDay(5)];
    ST_ASSERT([registry containsTabID:@"A"]);
    ST_ASSERT_EQ([registry tabIDsInactiveSince:STDay(4)], @[]);
    ST_ASSERT_EQ([registry tabIDsInactiveSince:STDay(6)], @[ @"A" ]);
}

ST_TEST(testUnknownIDsAreSafe) {
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:STFreshDefaults() key:@"k"];
    [registry removeTabID:@"Z"];
    [registry noteSelected:@"Z" window:@"W1" at:STDay(0)];
    ST_ASSERT(![registry containsTabID:@"Z"]);
    ST_ASSERT_EQ([registry allTabIDs], @[]);
}

// Two Macs: cleanup only closes tabs this Mac shared itself, never ones that arrived by sync.
ST_TEST(testCleanupOnlyTabsSharedHere) {
    NSUserDefaults *defaults = STFreshDefaults();
    STRegistry *registry = [[STRegistry alloc] initWithDefaults:defaults key:@"k"];
    [registry addTabID:@"Mine" at:STDay(0) sharedHere:YES];
    [registry addTabID:@"Synced" at:STDay(0) sharedHere:NO];
    [registry addTabID:@"Old" at:STDay(0)];  // entries from before this rule count as not shared here
    ST_ASSERT_EQ([registry tabIDsSharedHereInactiveSince:STDay(7)], @[ @"Mine" ]);
    STRegistry *reloaded = [[STRegistry alloc] initWithDefaults:defaults key:@"k"];
    ST_ASSERT_EQ([reloaded tabIDsSharedHereInactiveSince:STDay(7)], @[ @"Mine" ]);
    ST_ASSERT_EQ_NUM([reloaded tabIDsInactiveSince:STDay(7)].count, 3);
}

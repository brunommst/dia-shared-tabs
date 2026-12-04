#import "TestMain.h"
#import "STLineRules.h"

static NSString *const A = @"AAAAAAAA-0000-0000-0000-000000000001";
static NSString *const B = @"BBBBBBBB-0000-0000-0000-000000000002";
static NSString *const C = @"CCCCCCCC-0000-0000-0000-000000000003";
static NSString *const G = @"99999999-0000-0000-0000-000000000009";

static NSString *STEntry(NSString *kind, NSString *uuid, NSString *section, int index, NSString *parent) {
    NSString *ancestry = parent ? [NSString stringWithFormat:@"TabSurface.TabSurfaceIndexPath.GroupComponent(groupID: %@, index: 0)", parent] : @"";
    return [NSString stringWithFormat:@"    \"TabModels.TabItem.ID.%@(%@)\" = \"TabSurface.TabSurfaceIndexPath(sectionID: TabModels.TabCollectionGroupedOutlineModel.SectionID.%@, ancestorIndexInSection: %d, groupAncestry: [%@])\";\n",
                                      kind, uuid, section, index, ancestry];
}

ST_TEST(testParseOutlineRootsInOrderAndChildren) {
    NSString *text = [@[ @"{\n", STEntry(@"tab", C, @"pinned", 2, nil), STEntry(@"group", G, @"pinned", 0, nil),
                         STEntry(@"tab", A, @"pinned", 0, G), STEntry(@"tab", B, @"pinned", 1, nil),
                         STEntry(@"tab", @"DDDDDDDD-0000-0000-0000-000000000004", @"favorites", 0, nil), @"}" ] componentsJoinedByString:@""];
    NSArray *roots = nil;
    NSDictionary *rootOf = STParseOutline(text, &roots);
    NSArray *expectedRoots = @[ [@"group:" stringByAppendingString:G], [@"tab:" stringByAppendingString:B], [@"tab:" stringByAppendingString:C] ];
    ST_ASSERT_EQ(roots, expectedRoots);
    ST_ASSERT_EQ(rootOf[[@"tab:" stringByAppendingString:A]], [@"group:" stringByAppendingString:G]);
    ST_ASSERT_EQ(rootOf[[@"tab:" stringByAppendingString:B]], [@"tab:" stringByAppendingString:B]);
    ST_ASSERT(rootOf[@"tab:DDDDDDDD-0000-0000-0000-000000000004"] == nil);  // favourites are not in the pinned list
}

ST_TEST(testParseOutlineEmpty) {
    NSArray *roots = nil;
    ST_ASSERT(STParseOutline(@"", &roots) == nil);
    ST_ASSERT(STParseOutline(nil, &roots) == nil);
}

ST_TEST(testMovedRootSingleMove) {
    ST_ASSERT_EQ(STMovedRoot(@[ @"a", @"b", @"c", @"d" ], @[ @"a", @"c", @"d", @"b" ], nil), @"b");
    ST_ASSERT_EQ(STMovedRoot(@[ @"a", @"b", @"c", @"d" ], @[ @"d", @"a", @"b", @"c" ], nil), @"d");
}

ST_TEST(testMovedRootSwapNeedsPressed) {
    ST_ASSERT(STMovedRoot(@[ @"a", @"b" ], @[ @"b", @"a" ], nil) == nil);
    ST_ASSERT_EQ(STMovedRoot(@[ @"a", @"b" ], @[ @"b", @"a" ], @"a"), @"a");
}

ST_TEST(testMovedRootIgnoresSameOrAddedOrRemoved) {
    ST_ASSERT(STMovedRoot(@[ @"a", @"b" ], @[ @"a", @"b" ], nil) == nil);
    ST_ASSERT(STMovedRoot(@[ @"a", @"b" ], @[ @"a", @"b", @"c" ], nil) == nil);
    ST_ASSERT(STMovedRoot(@[ @"a", @"b", @"c" ], @[ @"a", @"c" ], nil) == nil);
}

ST_TEST(testSideByNeighbours) {
    NSSet *real = [NSSet setWithArray:@[ @"r1", @"r2" ]];
    // Shared item directly above: shared.
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"r1", @"r2", @"s1", @"x" ], @"x", real), STSideShared);
    // Real item directly below: real.
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"x", @"r1", @"r2", @"s1" ], @"x", real), STSideReal);
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"r1", @"x", @"r2", @"s1" ], @"x", real), STSideReal);
    // Between the last real and the first shared item: the pointer decides.
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"r1", @"r2", @"x", @"s1" ], @"x", real), STSideAtLine);
    // Nothing real at all, dropped first: at the line.
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"x", @"s1" ], @"x", [NSSet set]), STSideAtLine);
    // The moved item's own old status never counts as a neighbour.
    ST_ASSERT_EQ_NUM(STSideByNeighbours(@[ @"r1", @"x", @"s1" ], @"x", [NSSet setWithArray:@[ @"r1", @"x" ]]), STSideAtLine);
}

// The line sits right below the last real root: anything above it counts as real, whatever its mark says.
ST_TEST(testSharedStartIndex) {
    NSSet *real = [NSSet setWithArray:@[ @"r1", @"r2" ]];
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[ @"r1", @"r2", @"s1", @"s2" ], real), 2);
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[ @"r1", @"r2" ], real), 2);
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[ @"r1", @"x", @"r2", @"s1" ], real), 3);
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[ @"s1", @"r1" ], real), 2);
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[ @"s1", @"s2" ], real), 0);
    ST_ASSERT_EQ_NUM(STSharedStartIndex(@[], real), 0);
}

ST_TEST(testGroupStateInOutline) {
    NSString *text = [@[ @"{\n", STEntry(@"group", G, @"tabs", 0, nil), STEntry(@"tab", A, @"tabs", 0, G),
                         STEntry(@"tab", B, @"tabs", 1, nil), @"}" ] componentsJoinedByString:@""];
    ST_ASSERT_EQ_NUM(STGroupStateInOutline(text, A), 1);
    ST_ASSERT_EQ_NUM(STGroupStateInOutline(text, B), 0);
    ST_ASSERT_EQ_NUM(STGroupStateInOutline(text, C), -1);
    ST_ASSERT_EQ_NUM(STGroupStateInOutline(nil, A), -1);
    ST_ASSERT_EQ_NUM(STGroupStateInOutline(text, G), -1);  // groups themselves are not tabs
}

// Safe side: a root that is not marked real but sits above a real one counts as real, so the line can only sit
// below every real pinned item and a real pinned tab never ends up on the shared side.
ST_TEST(testRootsToMakeReal) {
    NSSet *real = [NSSet setWithArray:@[ @"r1", @"r2" ]];
    ST_ASSERT_EQ(STRootsToMakeReal(@[ @"r1", @"x", @"r2", @"s1" ], real), (@[ @"x" ]));
    ST_ASSERT_EQ(STRootsToMakeReal(@[ @"x", @"y", @"r1", @"s1" ], real), (@[ @"x", @"y" ]));
    ST_ASSERT_EQ(STRootsToMakeReal(@[ @"r1", @"r2", @"s1", @"s2" ], real), (@[]));
    ST_ASSERT_EQ(STRootsToMakeReal(@[ @"s1", @"s2" ], [NSSet set]), (@[]));
    ST_ASSERT_EQ(STRootsToMakeReal(@[], real), (@[]));
}

// The top bar reads the same outline: which section a tab is in, and one section's roots in order.
ST_TEST(testOutlineSectionsForTopBar) {
    NSString *text = [@[ @"{\n", STEntry(@"tab", A, @"pinned", 0, nil), STEntry(@"group", G, @"tabs", 1, nil),
                         STEntry(@"tab", B, @"tabs", 0, nil), STEntry(@"tab", C, @"tabs", 0, G), @"}" ] componentsJoinedByString:@""];
    ST_ASSERT_EQ(STOutlineSectionOf(text, @"tab", A), @"pinned");
    ST_ASSERT_EQ(STOutlineSectionOf(text, @"tab", C), @"tabs");
    ST_ASSERT_EQ(STOutlineSectionOf(text, @"group", G), @"tabs");
    ST_ASSERT(STOutlineSectionOf(text, @"tab", G) == nil);
    ST_ASSERT(STOutlineSectionOf(nil, @"tab", A) == nil);
    NSArray *tabsRoots = @[ [@"tab:" stringByAppendingString:B], [@"group:" stringByAppendingString:G] ];
    ST_ASSERT_EQ(STOutlineRootsInSection(text, @"tabs"), tabsRoots);
    ST_ASSERT_EQ(STOutlineRootsInSection(text, @"pinned"), (@[ [@"tab:" stringByAppendingString:A] ]));
    ST_ASSERT_EQ(STOutlineRootsInSection(text, @"favorites"), (@[]));
}

// Rules for the line between real pinned items and shared items. Pure Foundation, tested by tests/run_tests.sh.
// Root keys are "tab:UUID" or "group:UUID": loose pinned tabs and whole groups, in the pinned list.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Parses Dia's TabListView.appliedOutlineModel.indexPaths description. Returns each pinned tab or group key -> its root
// key (a tab inside a group maps to the group), and the pinned roots in order through *roots. nil when nothing parses.
NSDictionary<NSString *, NSString *> *_Nullable STParseOutline(NSString *_Nullable text, NSArray<NSString *> *_Nonnull *_Nullable roots);

// The one root that moved, when the same roots came back in a new order. Two neighbours swapping places is ambiguous:
// then the pressed root (under the last mouse-down) wins if it is one of them.
NSString *_Nullable STMovedRoot(NSArray<NSString *> *before, NSArray<NSString *> *after, NSString *_Nullable pressed);

typedef NS_ENUM(NSInteger, STSide) { STSideReal, STSideShared, STSideAtLine };
// Which side a moved root landed on, from its new neighbours. STSideAtLine: between the last real and first shared item.
STSide STSideByNeighbours(NSArray<NSString *> *roots, NSString *moved, NSSet<NSString *> *real);

// Index right after the last real root (0 when none is real). The line sits above it; everything from there down is
// shared, and anything above it counts as real whatever its mark says (the safe side).
NSUInteger STSharedStartIndex(NSArray<NSString *> *roots, NSSet<NSString *> *real);

// Roots not marked real that sit above the last real root, in order. Shared Tabs makes them real (the safe side),
// so real roots always form a block at the top and the line sits right below it.
NSArray<NSString *> *STRootsToMakeReal(NSArray<NSString *> *roots, NSSet<NSString *> *real);

// Whether a tab (by its list UUID) sits inside a group, in any section: 1 inside, 0 loose, -1 not found.
NSInteger STGroupStateInOutline(NSString *_Nullable text, NSString *uuid);

// The section of a tab or group (kind "tab" or "group") in the outline text: "pinned", "tabs", "favorites"; nil if absent.
NSString *_Nullable STOutlineSectionOf(NSString *_Nullable text, NSString *kind, NSString *uuid);

// One section's roots in order (items with no group ancestry), as "tab:UUID" / "group:UUID" keys.
NSArray<NSString *> *STOutlineRootsInSection(NSString *_Nullable text, NSString *section);

NS_ASSUME_NONNULL_END

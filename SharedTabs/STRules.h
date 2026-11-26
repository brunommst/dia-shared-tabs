// Cleanup and new-tab placement rules. Pure Foundation, tested by tests/run_tests.sh.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Seconds for Dia's Clean Tabs threshold (defaults company.thebrowser.dia autoCleanInactiveTabsThreshold), or -1 = do not clean.
NSTimeInterval STCleanupThreshold(BOOL enabled, NSString *_Nullable raw);
// YES when cleanup never ran, or last ran at least an hour ago.
BOOL STCleanupDue(NSDate *_Nullable lastRun, NSDate *now);

typedef NS_ENUM(NSInteger, STPlacement) { STPlacementBottom, STPlacementTop, STPlacementNextToCurrent };
STPlacement STPlacementFromChoice(NSString *_Nullable choice);
// Index in sharedOrder (the shared section without the new tab) where the new tab goes. An opener in the list wins.
NSInteger STTargetIndex(STPlacement placement, NSArray<NSString *> *sharedOrder, NSString *_Nullable currentTabID,
                        NSString *_Nullable openerTabID);

NS_ASSUME_NONNULL_END

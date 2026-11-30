// Cleanup rules. Pure Foundation, tested by tests/run_tests.sh.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Seconds for Dia's Clean Tabs threshold (defaults company.thebrowser.dia autoCleanInactiveTabsThreshold), or -1 = do not clean.
NSTimeInterval STCleanupThreshold(BOOL enabled, NSString *_Nullable raw);
// YES when cleanup never ran, or last ran at least an hour ago.
BOOL STCleanupDue(NSDate *_Nullable lastRun, NSDate *now);

NS_ASSUME_NONNULL_END

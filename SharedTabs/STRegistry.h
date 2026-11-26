// Which tabs Shared Tabs pinned, when each was last selected, and in which window.
// Pure Foundation: no Dia or StdPatch imports, so tests/run_tests.sh can test it.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface STRegistry : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults key:(NSString *)key;
- (void)addTabID:(NSString *)tabID at:(NSDate *)date;
- (void)removeTabID:(NSString *)tabID;
- (BOOL)containsTabID:(NSString *)tabID;
- (NSArray<NSString *> *)allTabIDs;  // oldest first
- (void)noteSelected:(NSString *)tabID window:(NSString *)windowID at:(NSDate *)date;
- (nullable NSString *)lastWindowForTabID:(NSString *)tabID;
- (NSArray<NSString *> *)tabIDsInactiveSince:(NSDate *)cutoff;  // last selected, or added if never selected, before cutoff
@end

NS_ASSUME_NONNULL_END

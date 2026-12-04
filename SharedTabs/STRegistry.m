#import "STRegistry.h"

static NSString *const STAdded = @"added";
static NSString *const STSelected = @"selected";
static NSString *const STWindow = @"window";
static NSString *const STHere = @"sharedHere";

@implementation STRegistry {
    NSUserDefaults *_defaults;
    NSString *_key;
    NSMutableDictionary<NSString *, NSMutableDictionary *> *_entries;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults key:(NSString *)key {
    if (!(self = [super init])) return nil;
    _defaults = defaults;
    _key = [key copy];
    _entries = [NSMutableDictionary dictionary];
    NSDictionary *stored = [defaults dictionaryForKey:key];
    for (NSString *tabID in stored) {
        NSDictionary *entry = stored[tabID];
        if ([entry isKindOfClass:NSDictionary.class] && [entry[STAdded] isKindOfClass:NSDate.class])
            _entries[tabID] = [entry mutableCopy];
    }
    return self;
}

- (void)save {
    [_defaults setObject:_entries forKey:_key];
}

- (void)addTabID:(NSString *)tabID at:(NSDate *)date {
    [self addTabID:tabID at:date sharedHere:NO];
}

- (void)addTabID:(NSString *)tabID at:(NSDate *)date sharedHere:(BOOL)sharedHere {
    _entries[tabID] = [@{STAdded : date, STHere : @(sharedHere)} mutableCopy];
    [self save];
}

- (void)removeTabID:(NSString *)tabID {
    if (!_entries[tabID]) return;
    [_entries removeObjectForKey:tabID];
    [self save];
}

- (BOOL)containsTabID:(NSString *)tabID {
    return _entries[tabID] != nil;
}

- (NSArray<NSString *> *)allTabIDs {
    return [_entries keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[STAdded] compare:b[STAdded]];
    }];
}

- (void)noteSelected:(NSString *)tabID window:(NSString *)windowID at:(NSDate *)date {
    NSMutableDictionary *entry = _entries[tabID];
    if (!entry) return;
    entry[STSelected] = date;
    entry[STWindow] = windowID;
    [self save];
}

- (NSString *)lastWindowForTabID:(NSString *)tabID {
    return _entries[tabID][STWindow];
}

- (NSArray<NSString *> *)tabIDsInactiveSince:(NSDate *)cutoff {
    NSMutableArray<NSString *> *inactive = [NSMutableArray array];
    for (NSString *tabID in [self allTabIDs]) {
        NSDictionary *entry = _entries[tabID];
        NSDate *last = entry[STSelected] ?: entry[STAdded];
        if ([last compare:cutoff] == NSOrderedAscending) [inactive addObject:tabID];
    }
    return inactive;
}

- (NSArray<NSString *> *)tabIDsSharedHereInactiveSince:(NSDate *)cutoff {
    NSMutableArray<NSString *> *mine = [NSMutableArray array];
    for (NSString *tabID in [self tabIDsInactiveSince:cutoff])
        if ([_entries[tabID][STHere] boolValue]) [mine addObject:tabID];
    return mine;
}

@end

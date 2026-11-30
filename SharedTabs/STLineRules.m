#import "STLineRules.h"

NSDictionary<NSString *, NSString *> *STParseOutline(NSString *text, NSArray<NSString *> **roots) {
    if (!text.length) return nil;
    static NSRegularExpression *entry, *groupID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        entry = [NSRegularExpression regularExpressionWithPattern:
            @"ID\\.(tab|group)\\(([0-9A-F-]{36})\\)\" = \"TabSurface\\.TabSurfaceIndexPath\\(sectionID: [^,]*SectionID\\.pinned, ancestorIndexInSection: (\\d+), groupAncestry: \\[([^\\]]*)\\]"
            options:0 error:nil];
        groupID = [NSRegularExpression regularExpressionWithPattern:@"groupID: ([0-9A-F-]{36})" options:0 error:nil];
    });
    NSMutableDictionary *rootOf = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSString *> *byIndex = [NSMutableDictionary dictionary];
    for (NSTextCheckingResult *m in [entry matchesInString:text options:0 range:NSMakeRange(0, text.length)]) {
        NSString *key = [NSString stringWithFormat:@"%@:%@", [text substringWithRange:[m rangeAtIndex:1]], [text substringWithRange:[m rangeAtIndex:2]]];
        NSString *ancestry = [text substringWithRange:[m rangeAtIndex:4]];
        NSTextCheckingResult *parent = [groupID firstMatchInString:ancestry options:0 range:NSMakeRange(0, ancestry.length)];
        if (parent) {
            rootOf[key] = [@"group:" stringByAppendingString:[ancestry substringWithRange:[parent rangeAtIndex:1]]];
        } else {
            rootOf[key] = key;
            byIndex[@([[text substringWithRange:[m rangeAtIndex:3]] integerValue])] = key;
        }
    }
    if (!rootOf.count) return nil;
    NSMutableArray *ordered = [NSMutableArray array];
    for (NSNumber *index in [byIndex.allKeys sortedArrayUsingSelector:@selector(compare:)]) [ordered addObject:byIndex[index]];
    if (roots) *roots = ordered;
    return rootOf;
}

NSString *STMovedRoot(NSArray<NSString *> *before, NSArray<NSString *> *after, NSString *pressed) {
    if (before.count != after.count || [before isEqualToArray:after] || ![[NSSet setWithArray:before] isEqualToSet:[NSSet setWithArray:after]])
        return nil;
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    for (NSString *key in after) {
        NSMutableArray *a = [before mutableCopy], *b = [after mutableCopy];
        [a removeObject:key];
        [b removeObject:key];
        if ([a isEqualToArray:b]) [candidates addObject:key];
    }
    if (candidates.count == 1) return candidates[0];
    if (pressed && [candidates containsObject:pressed]) return pressed;
    return nil;
}

STSide STSideByNeighbours(NSArray<NSString *> *roots, NSString *moved, NSSet<NSString *> *real) {
    NSUInteger at = [roots indexOfObject:moved];
    if (at == NSNotFound) return STSideAtLine;
    NSString *above = at > 0 ? roots[at - 1] : nil, *below = at + 1 < roots.count ? roots[at + 1] : nil;
    if (above && ![real containsObject:above]) return STSideShared;
    if (below && [real containsObject:below]) return STSideReal;
    return STSideAtLine;
}

NSUInteger STFirstSharedIndex(NSArray<NSString *> *roots, NSSet<NSString *> *real) {
    for (NSUInteger i = 0; i < roots.count; i++)
        if (![real containsObject:roots[i]]) return i;
    return roots.count;
}

NSInteger STGroupStateInOutline(NSString *text, NSString *uuid) {
    if (!text.length || !uuid.length) return -1;
    NSRange entry = [text rangeOfString:[NSString stringWithFormat:@"ID.tab(%@)\" = \"", uuid]];
    if (entry.location == NSNotFound) return -1;
    NSUInteger from = NSMaxRange(entry);
    NSRange end = [text rangeOfString:@"\";" options:0 range:NSMakeRange(from, text.length - from)];
    if (end.location == NSNotFound) return -1;
    NSString *value = [text substringWithRange:NSMakeRange(from, end.location - from)];
    NSRange ancestry = [value rangeOfString:@"groupAncestry: ["];
    if (ancestry.location == NSNotFound || NSMaxRange(ancestry) >= value.length) return -1;
    return [value characterAtIndex:NSMaxRange(ancestry)] == ']' ? 0 : 1;
}

NSArray<NSString *> *STRootsToMakeReal(NSArray<NSString *> *roots, NSSet<NSString *> *real) {
    NSInteger last = -1;
    for (NSInteger i = 0; i < (NSInteger)roots.count; i++)
        if ([real containsObject:roots[i]]) last = i;
    NSMutableArray *add = [NSMutableArray array];
    for (NSInteger i = 0; i < last; i++)
        if (![real containsObject:roots[i]]) [add addObject:roots[i]];
    return add;
}

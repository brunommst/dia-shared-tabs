// Tiny assert runner for the pure Shared Tabs files. No XCTest in the Command Line Tools.
#import <Foundation/Foundation.h>
#import "TestMain.h"

static NSMutableArray<NSValue *> *STTests;
static NSMutableArray<NSString *> *STTestNames;
int STFailures;
static const char *STCurrent;

void STRegisterTest(const char *name, void (*fn)(void)) {
    if (!STTests) {
        STTests = [NSMutableArray array];
        STTestNames = [NSMutableArray array];
    }
    [STTests addObject:[NSValue valueWithPointer:(const void *)fn]];
    [STTestNames addObject:@(name)];
}

void STFail(const char *file, int line, NSString *message) {
    STFailures++;
    fprintf(stderr, "FAIL %s (%s:%d): %s\n", STCurrent, file, line, message.UTF8String);
}

int main(void) {
    @autoreleasepool {
        int failedTests = 0;
        for (NSUInteger i = 0; i < STTests.count; i++) {
            STCurrent = STTestNames[i].UTF8String;
            int before = STFailures;
            ((void (*)(void))STTests[i].pointerValue)();
            if (STFailures > before) failedTests++;
            else printf("ok   %s\n", STCurrent);
        }
        printf("%lu tests, %d failed\n", (unsigned long)STTests.count, failedTests);
        return failedTests ? 1 : 0;
    }
}

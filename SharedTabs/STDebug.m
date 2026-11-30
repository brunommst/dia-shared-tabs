// Temporary probe (removed in Task 10). Logs how Dia moves a live page between windows, so the automatic move on
// window focus can become a setting. Log only: every hooked call goes straight on to Dia's own code.
// - Every browser window that becomes key, with the time.
// - Every -[ArcBrowser takeOwnershipOfWebContents:] call: the window that takes the page, how long after that window
//   became key, the argument, and the calling modules.
// - Once at launch, ArcBrowser's methods whose names mention ownership, relinquish, transfer, reparent or adopt.
#import "STDia.h"
#import "STLog.h"
#import "Commands/GroupTabs/GroupTabs.h"
#import <objc/runtime.h>
#import <dlfcn.h>

static NSMapTable<NSWindow *, NSDate *> *STKeySince;
static Method STTakeMethod;

static NSString *STCallers(void) {
    NSMutableArray *parts = [NSMutableArray array];
    NSArray<NSNumber *> *addresses = NSThread.callStackReturnAddresses;
    for (NSUInteger i = 1; i < MIN(addresses.count, (NSUInteger)14); i++) {
        Dl_info info;
        void *address = (void *)addresses[i].unsignedLongValue;
        if (!dladdr(address, &info) || !info.dli_fname) continue;
        NSString *module = [@(info.dli_fname) lastPathComponent];
        NSString *symbol = info.dli_sname ? @(info.dli_sname)
                                          : [NSString stringWithFormat:@"+0x%lx", (unsigned long)((char *)address - (char *)info.dli_fbase)];
        [parts addObject:[NSString stringWithFormat:@"%@:%@", module, symbol.length > 60 ? [symbol substringToIndex:60] : symbol]];
    }
    return [parts componentsJoinedByString:@" < "];
}

static NSWindow *STWindowOfBrowser(id browser) {
    id windowID = [browser respondsToSelector:@selector(windowIdentifier)] ? DPMsg(browser, @selector(windowIdentifier)) : nil;
    return windowID ? STWindowForID([windowID description]) : nil;
}

static BOOL STArgIsObject(void) {
    char type[64] = {0};
    if (STTakeMethod) method_getArgumentType(STTakeMethod, 2, type, sizeof type);
    return type[0] == '@';
}

static void STBrowser_takeOwnership(id self, SEL _cmd, void *arg) {
    NSWindow *window = STWindowOfBrowser(self);
    NSDate *keySince = window ? [STKeySince objectForKey:window] : nil;
    NSString *what = @"nil";
    if (arg && STArgIsObject()) {
        id object = (__bridge id)arg;
        id url = [object respondsToSelector:@selector(url)] ? DPMsg(object, @selector(url)) : nil;
        what = [NSString stringWithFormat:@"%@ %@", NSStringFromClass([object class]), url];
    } else if (arg) {
        what = [NSString stringWithFormat:@"value %lld", (long long)(intptr_t)arg];
    }
    STLog(@"take page: window '%@' key=%d, %.0f ms after it became key; %@; callers: %@", window.title, window.isKeyWindow,
          keySince ? -keySince.timeIntervalSinceNow * 1000 : -1.0, what, STCallers());
    DPCallOriginal(STBrowser_takeOwnership, self, arg);
}

static void STLogOwnershipMethods(Class cls) {
    unsigned count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    NSMutableArray *names = [NSMutableArray array];
    for (unsigned i = 0; i < count; i++) {
        NSString *name = NSStringFromSelector(method_getName(methods[i]));
        NSString *lower = name.lowercaseString;
        for (NSString *word in @[ @"ownership", @"relinquish", @"transfer", @"reparent", @"adopt" ])
            if ([lower containsString:word]) {
                [names addObject:[NSString stringWithFormat:@"%@ %s", name, method_getTypeEncoding(methods[i])]];
                break;
            }
    }
    free(methods);
    STLog(@"%@ ownership methods: %@", NSStringFromClass(cls), names);
}

void STInstallDebug(void) {
    if (![DPSettingsDefaults() boolForKey:@"sharedTabsDebug"]) return;
    STKeySince = [NSMapTable weakToStrongObjectsMapTable];
    DPOnLaunch(^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            NSWindow *window = note.object;
            if (!STIsNormalBrowserWindow(window)) return;
            [STKeySince setObject:[NSDate date] forKey:window];
            STLog(@"key window: '%@'", window.title);
        }];
        Class browser = objc_getClass("ArcBrowser");
        SEL take = NSSelectorFromString(@"takeOwnershipOfWebContents:");
        STTakeMethod = browser ? class_getInstanceMethod(browser, take) : NULL;
        if (!STTakeMethod) return STLog(@"probe: ArcBrowser has no takeOwnershipOfWebContents:");
        STLog(@"probe: takeOwnershipOfWebContents: is %s", method_getTypeEncoding(STTakeMethod));
        STLogOwnershipMethods(browser);
        DPHookClass(browser, take, (IMP)STBrowser_takeOwnership);
    });
}

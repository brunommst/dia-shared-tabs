// THROWAWAY SPIKE. Not the Shared Tabs tweak.
// Question: can a tweak move one live page from window A to window B with Chromium-level calls,
// without a reload, and what does Dia do around it?
// It adds two items to Dia's Window menu and does nothing until one is clicked.
// Log: ~/Documents/Claude/Projects/Dia Tweak/spike/spike.log

#import "StdPatch/StdPatch.h"
#import <objc/message.h>

extern DPPatch DPLiveMoveSpike;

static NSHashTable *DPSpikePages;            // every ArcWebContents seen, weak
static NSMapTable *DPSpikeBrowserWindows;    // ArcBrowser -> NSWindow, weak to weak

// State of the one move, so it can be undone.
static __weak id DPSpikeMoved, DPSpikeBrowserA, DPSpikePageB;
static __weak NSView *DPSpikeHostA, *DPSpikeHostB;

static void DPSpikeLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void DPSpikeLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[LiveMoveSpike] %@", line);
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Claude/Projects/Dia Tweak/spike/spike.log"];
    NSString *stamped = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], line];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!file) {
        [stamped writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    [file seekToEndOfFile];
    [file writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
    [file closeFile];
}

static BOOL DPSpikeResponds(id object, const char *sel) { return object && [object respondsToSelector:sel_registerName(sel)]; }

static NSView *DPSpikeNativeView(id page) {
    if (!DPSpikeResponds(page, "nativeView")) return nil;
    NSView *view = ((NSView *(*)(id, SEL))objc_msgSend)(page, sel_registerName("nativeView"));
    return [view isKindOfClass:NSView.class] ? view : nil;
}

static BOOL DPSpikeBool(id object, const char *sel) {
    return DPSpikeResponds(object, sel) && ((BOOL (*)(id, SEL))objc_msgSend)(object, sel_registerName(sel));
}

static NSInteger DPSpikeVisibility(id page) {
    return DPSpikeResponds(page, "visibility") ? ((NSInteger (*)(id, SEL))objc_msgSend)(page, sel_registerName("visibility")) : -1;
}

static NSString *DPSpikeChain(NSView *view) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSView *up = view; up && names.count < 8; up = up.superview) [names addObject:NSStringFromClass(up.class)];
    return [names componentsJoinedByString:@" < "];
}

static NSString *DPSpikeDescribe(id page) {
    NSView *view = DPSpikeNativeView(page);
    return [NSString stringWithFormat:@"page %p url=%@ audible=%d visibility=%ld window=%@ chain=%@", page,
                                      DPValueForKey(page, @"url"), DPSpikeBool(page, "audible"), (long)DPSpikeVisibility(page),
                                      view.window.title, DPSpikeChain(view)];
}

static id DPSpikeBrowserFor(NSWindow *window) {
    for (id browser in DPSpikeBrowserWindows.keyEnumerator.allObjects)
        if ([DPSpikeBrowserWindows objectForKey:browser] == window) return browser;
    return nil;
}

static void DPSpikeSend(id object, const char *sel, id argument) {
    if (!DPSpikeResponds(object, sel)) {
        DPSpikeLog(@"MISSING %s on %@", sel, object);
        return;
    }
    ((void (*)(id, SEL, id))objc_msgSend)(object, sel_registerName(sel), argument);
    DPSpikeLog(@"called %s", sel);
}

static void DPSpikeReportLater(id page) {
    __weak id weakPage = page;
    for (int seconds = 1; seconds <= 3; seconds += 2) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            id live = weakPage;
            DPSpikeLog(@"after %ds: %@", seconds, live ? DPSpikeDescribe(live) : @"page is gone");
        });
    }
}

static void DPSpikeMove(void) {
    DPSpikeLog(@"---- move requested. pages=%lu browsers=%lu", (unsigned long)DPSpikePages.count, (unsigned long)DPSpikeBrowserWindows.count);
    // The page showing in the front window (the one you clicked before opening the menu).
    NSWindow *front = NSApp.mainWindow ?: NSApp.keyWindow;
    DPSpikeLog(@"front window: %@ responds audible=%d", front.title, DPSpikeResponds(DPSpikePages.anyObject, "audible"));
    id page = nil;
    for (id candidate in DPSpikePages.allObjects)
        if (DPSpikeNativeView(candidate).window == front && DPSpikeVisibility(candidate) == 2) { page = candidate; break; }
    if (!page) {
        for (id candidate in DPSpikePages.allObjects) DPSpikeLog(@"seen: %@", DPSpikeDescribe(candidate));
        return DPSpikeLog(@"no visible page in the front window.");
    }
    NSWindow *windowA = DPSpikeNativeView(page).window;
    NSView *hostA = DPSpikeNativeView(page).superview;

    NSWindow *windowB = nil;
    for (id browser in DPSpikeBrowserWindows.keyEnumerator.allObjects) {
        NSWindow *window = [DPSpikeBrowserWindows objectForKey:browser];
        if (window && window != windowA && window.isVisible) { windowB = window; break; }
    }
    if (!windowB) return DPSpikeLog(@"no second browser window found. Press Cmd-N first.");
    id browserA = DPSpikeBrowserFor(windowA), browserB = DPSpikeBrowserFor(windowB);

    id pageB = nil;
    for (id candidate in DPSpikePages.allObjects)
        if (candidate != page && DPSpikeNativeView(candidate).window == windowB && DPSpikeVisibility(candidate) == 2) { pageB = candidate; break; }
    NSView *hostB = DPSpikeNativeView(pageB).superview;
    if (!hostA || !hostB || !browserA || !browserB)
        return DPSpikeLog(@"missing piece: hostA=%@ hostB=%@ browserA=%@ browserB=%@", hostA, hostB, browserA, browserB);

    DPSpikeLog(@"A: %@", DPSpikeDescribe(page));
    DPSpikeLog(@"B: %@", DPSpikeDescribe(pageB));
    DPSpikeMoved = page;
    DPSpikeBrowserA = browserA;
    DPSpikePageB = pageB;
    DPSpikeHostA = hostA;
    DPSpikeHostB = hostB;

    DPSpikeSend(pageB, "detachFromPaneHostView:", hostB);
    DPSpikeSend(page, "detachFromPaneHostView:", hostA);
    DPSpikeSend(browserB, "takeOwnershipOfWebContents:", page);
    DPSpikeSend(page, "attachToPaneHostView:", hostB);
    DPSpikeLog(@"moved. now: %@", DPSpikeDescribe(page));
    DPSpikeReportLater(page);
}

static void DPSpikeMoveBack(void) {
    id page = DPSpikeMoved, browserA = DPSpikeBrowserA, pageB = DPSpikePageB;
    NSView *hostA = DPSpikeHostA, *hostB = DPSpikeHostB;
    DPSpikeLog(@"---- move back requested");
    if (!page || !browserA || !hostA || !hostB) return DPSpikeLog(@"nothing to move back (page=%@ hostA=%@ hostB=%@)", page, hostA, hostB);
    DPSpikeSend(page, "detachFromPaneHostView:", hostB);
    DPSpikeSend(browserA, "takeOwnershipOfWebContents:", page);
    DPSpikeSend(page, "attachToPaneHostView:", hostA);
    if (pageB) DPSpikeSend(pageB, "attachToPaneHostView:", hostB);
    DPSpikeLog(@"moved back. now: %@", DPSpikeDescribe(page));
    DPSpikeMoved = nil;
    DPSpikeReportLater(page);
}

static void DPSpikePage_setVisibility(id self, SEL _cmd, NSInteger visibility) {
    [DPSpikePages addObject:self];
    DPCallOriginal(DPSpikePage_setVisibility, self, visibility);
}

static void DPSpikeBrowser_setWindow(id self, SEL _cmd, NSWindow *window) {
    if (window) [DPSpikeBrowserWindows setObject:window forKey:self];
    DPCallOriginal(DPSpikeBrowser_setWindow, self, window);
}

static void DPInstallLiveMoveSpike(void) {
    DPSpikePages = [NSHashTable weakObjectsHashTable];
    DPSpikeBrowserWindows = [NSMapTable weakToWeakObjectsMapTable];
    DPHook(DPDiaWebContents, @selector(setVisibility:), (IMP)DPSpikePage_setVisibility);
    DPHook(DPDiaBrowser, @selector(setWindow:), (IMP)DPSpikeBrowser_setWindow);
    DPOnLaunch(^{
        DPAddMenuItem(@"Window", @"Spike: Move Playing Page to Other Window", ^{ if (DPLiveMoveSpike.on) DPSpikeMove(); });
        DPAddMenuItem(@"Window", @"Spike: Move It Back", ^{ if (DPLiveMoveSpike.on) DPSpikeMoveBack(); });
        DPSpikeLog(@"spike loaded");
    });
}

DP_PATCH(DPLiveMoveSpike) {
    .key = @"liveMoveSpike",
    .defaultOn = YES,
    .title = @"Live Move Spike (throwaway)",
    .detail = @"Test only. Adds two Window menu items that move a playing page between windows. Delete after the test.",
    .symbol = @"flask",
    .tint = @"systemPurpleColor",
    .section = @"Local",
    .install = DPInstallLiveMoveSpike,
};

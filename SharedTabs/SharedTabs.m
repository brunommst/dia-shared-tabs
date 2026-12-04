#import "STDia.h"
#import "STLog.h"

extern DPPatch DPSharedTabs;

static void STInstallSharedTabs(void) {
    STInstallDia();
    STInstallNewTabs();
    STInstallClose();
    STInstallLine();
    STInstallQuirks();
    STInstallOverlay();
    STInstallLifecycle();
    STInstallMiddleClick();
    STInstallStrip();
    DPOnLaunch(^{
        STLog(@"Shared Tabs loaded, on=%d", DPSharedTabs.on);
    });
}

static BOOL STShowsLine(NSWindow *window) {
    for (NSView *line in DPFindViews("STDividerView"))
        if (line.window == window && !line.isHiddenOrHasHiddenAncestor) return YES;
    return NO;
}

// Dia's views match the switch: on, every window with shared items shows the line and its tabs offer Pin as Tab or
// Unpin; off, no line is left on screen.
static NSString *STVerifySharedTabs(DPPatch *patch) {
    if (!patch->on) {
        for (NSWindow *window in NSApp.windows)
            if (window.isVisible && STShowsLine(window)) return @"the line is still shown";
        return nil;
    }
    BOOL rows = NO, pinItems = NO;
    for (NSWindow *window in STBrowserWindows()) {
        BOOL drawn = STListIn(window) ? STSidebarLineDrawn() : YES;
        if (drawn && STSharedRootKeys(window).count && !STShowsLine(window)) return [NSString stringWithFormat:@"no line in %@", window.title];
        for (NSView *row in STRowsIn(window)) {
            rows = YES;
            __attribute__((objc_precise_lifetime)) NSMenu *menu = pinItems ? nil : STInternalMenu(row);
            pinItems = pinItems || STShownItem(menu, STPinTitle) || STShownItem(menu, STUnpinTitle);
        }
    }
    if (rows && !pinItems) {
        STLog(@"verify: Pin as Tab not found");
        return @"Pin as Tab not found";
    }
    return nil;
}

// Switching on shares what is already open; switching off unshares every shared tab (spec 5.7).
static void STApplySharedTabs(DPPatch *patch) {
    STLifecycleSwitched(patch->on);
    if (patch->on) STScheduleSweep();
    STScheduleDividerUpdate();
    STRefreshOverlays();
}

DP_PATCH(DPSharedTabs) {
    .key = @"sharedTabs",
    .defaultOn = NO,
    .title = @"Shared Tabs",
    .detail = @"Show every tab in every window, like pinned tabs: one live page that moves to the window you pick it in.",
    .symbol = @"rectangle.on.rectangle",
    .tint = @"systemTealColor",
    .section = @"Sidebar & Tab Bar",
    .classes = DPClasses(DPDiaWindow, DPDiaTabView, DPDiaTabContentView, DPDiaTabList, DPDiaTabListCollection, DPDiaTabListLayout,
                         DPDiaTabStripTabs, DPDiaWebContents),
    .install = STInstallSharedTabs,
    .verify = STVerifySharedTabs,
    .apply = STApplySharedTabs,
};

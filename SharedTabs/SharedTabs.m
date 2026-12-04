#import "STDia.h"
#import "STLog.h"

extern DPPatch DPSharedTabs;
void STInstallNewTabs(void);
void STInstallClose(void);
void STInstallLine(void);
void STInstallQuirks(void);
void STInstallOverlay(void);
void STInstallLifecycle(void);
void STInstallProbe(void);
void STInstallMiddleClick(void);
void STInstallStrip(void);
void STLifecycleSwitched(BOOL on);
void STRefreshOverlays(void);
void STScheduleDividerUpdate(void);
void STScheduleSweep(void);

static void STInstallSharedTabs(void) {
    STInstallNewTabs();
    STInstallClose();
    STInstallLine();
    STInstallQuirks();
    STInstallOverlay();
    STInstallLifecycle();
    STInstallProbe();
    STInstallMiddleClick();
    STInstallStrip();
    DPOnLaunch(^{
        STLog(@"Shared Tabs loaded, on=%d", DPSharedTabs.on);
    });
}

static NSString *STVerifySharedTabs(DPPatch *patch) {
    if (!patch->on) return nil;
    BOOL any = NO;
    for (NSWindow *window in STBrowserWindows()) {
        for (NSView *row in STRowsIn(window)) {
            any = YES;
            __attribute__((objc_precise_lifetime)) NSMenu *menu = STInternalMenu(row);
            if (STShownItem(menu, STPinTitle) || STShownItem(menu, STUnpinTitle)) {
                STSetDiaHealthy(YES);
                return nil;
            }
        }
    }
    if (!any) return nil;
    STSetDiaHealthy(NO);
    STLog(@"verify: Pin as Tab not found");
    return @"Pin as Tab not found";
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
    .tint = @"systemBlueColor",
    .section = @"Sidebar & Tab Bar",
    .install = STInstallSharedTabs,
    .verify = STVerifySharedTabs,
    .apply = STApplySharedTabs,
};

#import "StdPatch/StdPatch.h"

DP_PATCH(DPSharedTabs) {
    .key = @"sharedTabs",
    .defaultOn = NO,
    .title = @"Shared Tabs",
    .detail = @"Show every tab in every window, like pinned tabs: one live page that moves to the window you pick it in.",
    .symbol = @"rectangle.on.rectangle",
    .tint = @"systemBlueColor",
    .section = @"Sidebar & Tab Bar",
};

// Task 8: Dia's still picture of a page that is live in another window says so, and a click brings the page back.
// When a window shows a tab whose page has moved to another window, Dia puts a still picture of the page where the page
// was (ContentPane.ContentPanePlaceholderViewController). Shared Tabs lays a small label on that picture and makes the
// whole picture clickable: a click moves the live page back to this window.
#import "STDia.h"
#import "STLog.h"

static const char *STPlaceholderClass = "_TtC11ContentPane36ContentPanePlaceholderViewController";
static char STOverlayKey;
static NSHashTable<NSViewController *> *STPlaceholders;  // placeholder controllers whose view is in a window

@interface STPlaceholderOverlay : NSView
@end

@implementation STPlaceholderOverlay

static NSTextField *STLabel(NSString *text, NSFont *font, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = font;
    label.textColor = color;
    label.alignment = NSTextAlignmentCenter;
    return label;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    NSVisualEffectView *pill = [NSVisualEffectView new];
    pill.material = NSVisualEffectMaterialPopover;
    pill.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    pill.state = NSVisualEffectStateActive;
    pill.wantsLayer = YES;
    pill.layer.cornerRadius = 12;
    pill.layer.masksToBounds = YES;
    pill.translatesAutoresizingMaskIntoConstraints = NO;

    NSStackView *stack = [NSStackView stackViewWithViews:@[
        STLabel(@"Open in another window", [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold], NSColor.labelColor),
        STLabel(@"Click to show it here", [NSFont systemFontOfSize:11], NSColor.secondaryLabelColor),
    ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.spacing = 2;
    stack.edgeInsets = NSEdgeInsetsMake(10, 16, 10, 16);
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    [pill addSubview:stack];
    [self addSubview:pill];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:pill.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor],
        [pill.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [pill.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    return self;
}

@end

static void STUpdateOverlay(NSViewController *placeholder) {
    STPlaceholderOverlay *overlay = DPGet(placeholder, &STOverlayKey);
    if (!overlay && STActive()) {
        overlay = [[STPlaceholderOverlay alloc] initWithFrame:placeholder.view.bounds];
        DPSet(placeholder, &STOverlayKey, overlay);
    }
    if (!overlay) return;
    overlay.hidden = !STActive();
    // Dia adds its picture view lazily, so keep the label on top.
    if (overlay.superview != placeholder.view || placeholder.view.subviews.lastObject != overlay)
        [placeholder.view addSubview:overlay positioned:NSWindowAbove relativeTo:nil];
}

static void STPlaceholder_viewDidAppear(NSViewController *self, SEL _cmd) {
    DPCallOriginal(STPlaceholder_viewDidAppear, self);
    [STPlaceholders addObject:self];
    STUpdateOverlay(self);
    STLog(@"still picture shown in %@", self.view.window.title);
}

static void STPlaceholder_viewDidDisappear(NSViewController *self, SEL _cmd) {
    DPCallOriginal(STPlaceholder_viewDidDisappear, self);
    [STPlaceholders removeObject:self];
}

static void STPlaceholder_viewDidLayout(NSViewController *self, SEL _cmd) {
    DPCallOriginal(STPlaceholder_viewDidLayout, self);
    STPlaceholderOverlay *overlay = DPGet(self, &STOverlayKey);
    if (overlay && self.view.subviews.lastObject != overlay) STUpdateOverlay(self);
}

// Called when the patch switches on or off.
void STRefreshOverlays(void) {
    for (NSViewController *placeholder in STPlaceholders.allObjects) STUpdateOverlay(placeholder);
}

void STInstallOverlay(void) {
    STPlaceholders = [NSHashTable weakObjectsHashTable];
    DPOnLaunch(^{
        DPHook(STPlaceholderClass, @selector(viewDidAppear), (IMP)STPlaceholder_viewDidAppear);
        DPHook(STPlaceholderClass, @selector(viewDidDisappear), (IMP)STPlaceholder_viewDidDisappear);
        DPHook(STPlaceholderClass, @selector(viewDidLayout), (IMP)STPlaceholder_viewDidLayout);
    });
}

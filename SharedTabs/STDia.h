// Everything Shared Tabs knows about Dia's views and menus. Other files ask here instead of poking Dia directly.
#import "StdPatch/StdPatch.h"
#import "STRegistry.h"

NS_ASSUME_NONNULL_BEGIN

extern DPPatch DPSharedTabs;

// Dia's menu item titles (Dia 1.58.2).
extern NSString *const STPinTitle;      // "Pin as Tab"
extern NSString *const STUnpinTitle;    // "Unpin"
extern NSString *const STReplaceTitle;  // "Replace Pinned URL with Current"

STRegistry *STSharedRegistry(void);
BOOL STDiaHealthy(void);  // NO after verify found a missing Dia piece; every action checks it first.
void STSetDiaHealthy(BOOL healthy);
BOOL STActive(void);      // patch on and Dia healthy

typedef NS_ENUM(NSInteger, STRowKind) { STRowUnknown, STRowNormal, STRowPinned, STRowFavorite };

BOOL STIsNormalBrowserWindow(NSWindow *window);
NSArray<NSWindow *> *STBrowserWindows(void);  // normal browser windows, front first
NSString *_Nullable STWindowID(NSWindow *window);
NSWindow *_Nullable STWindowForID(NSString *windowID);
NSArray<NSView *> *STRowsIn(NSWindow *window);  // sidebar rows, top to bottom
NSView *_Nullable STSelectedRow(NSWindow *window);
NSString *_Nullable STTabIDForRow(NSView *row);
NSView *_Nullable STRowForTabID(NSWindow *window, NSString *tabID);
STRowKind STKindOfRow(NSView *row);  // builds the context menu: use only on a tab event
// Cheap, no menu: 1 = pinned or favourite container, 0 = normal, -1 = unknown (no web page yet, e.g. New Tab page).
int STPinnedStateOfRow(NSView *row);
BOOL STRowInGroup(NSView *row);  // inside a tab group cell
NSView *STItemViewOf(NSView *row);  // the tab list item holding the row (a group cell for grouped rows)
NSMenuItem *_Nullable STShownItem(NSMenu *menu, NSString *title);  // searches submenus; nil if hidden, disabled or without a target
BOOL STRunMenuItem(NSView *row, NSString *title);
NSMenu *_Nullable STInternalMenu(NSView *row);  // a row's full menu for Shared Tabs' own use (nothing hidden)

NS_ASSUME_NONNULL_END

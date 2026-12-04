// What Shared Tabs' files ask of each other. Imported through STDia.h.
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// SharedTabs.m pieces, installed at launch.
void STInstallNewTabs(void);
void STInstallClose(void);
void STInstallLine(void);
void STInstallQuirks(void);
void STInstallOverlay(void);
void STInstallLifecycle(void);
void STInstallMiddleClick(void);
void STInstallStrip(void);
void STRefreshOverlays(void);

// The line's saved state (STLineState.m).
NSMutableSet<NSString *> *STRealRoots(void);
NSMutableSet<NSString *> *STKnownRoots(void);
void STSaveRootSets(void);
NSUInteger STRealGeneration(void);  // bumped whenever the real set changes, so cached plans are rebuilt
void STNoteOwnPin(NSString *_Nullable key);
void STSetPressedRoot(NSString *_Nullable root);
NSSet<NSString *> *STTrackRoots(NSArray<NSString *> *_Nullable previous, NSArray<NSString *> *roots, BOOL inUse,
                                int (^_Nullable pointerSide)(void));
void STMarkAllRootsReal(void);

// Dia's sidebar item list (STLineList.m).
id _Nullable STImpl(NSCollectionView *list);
NSString *_Nullable STKeyOfName(NSString *_Nullable name);
NSString *_Nullable STItemKey(id impl, NSIndexPath *path);
NSInteger STPinnedSection(NSCollectionView *list, id impl);
NSInteger STNormalSection(NSCollectionView *list, id impl);
NSView *_Nullable STTabListViewOf(NSView *view);
NSDictionary<NSString *, NSString *> *_Nullable STOutlineRoots(NSCollectionView *list, NSArray<NSString *> *_Nonnull *_Nullable roots);
NSCollectionView *_Nullable STListOf(NSView *view);
NSCollectionView *_Nullable STListIn(NSWindow *window);

// The sidebar's plan and drawing (STLinePlan.m, STLineDraw.m).
@interface STDividerView : NSView  // the line, in the sidebar and in the top bar
@end
@interface STPlan : NSObject
@property (nonatomic) NSInteger section, lineItem, separatorItem;  // lineItem: flat index the line sits above
@property (nonatomic, copy) NSArray<NSString *> *roots;            // root keys in order
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *rootOf;
@property (nonatomic, copy) NSSet<NSString *> *sharedRoots;
@property (nonatomic) CGFloat separatorHeight;
@end
#define STGap ((CGFloat)14)
#define STLineHeight ((CGFloat)2)
NSCollectionViewLayoutAttributes *_Nullable STCached(NSCollectionViewLayout *layout, NSInteger item, NSInteger section);
NSMapTable *STLedger(NSCollectionViewLayout *layout);
NSRect STDiaFrame(NSCollectionViewLayout *layout, NSCollectionViewLayoutAttributes *attributes);
NSView *_Nullable STLineView(NSCollectionView *list, BOOL create);
CGFloat STLineMidY(NSCollectionView *list);
void STApply(NSCollectionViewLayout *layout, STPlan *_Nullable plan);
BOOL STLayoutShifted(NSCollectionViewLayout *layout);  // Shared Tabs has moved this layout's items
void STLayoutForget(NSCollectionViewLayout *layout);
STPlan *_Nullable STPlanOfList(NSCollectionView *_Nullable list);
NSString *_Nullable STRootOfRow(NSView *row, STPlan *_Nullable *_Nullable planOut);
void STHookLineLayout(void);
BOOL STSidebarLineDrawn(void);  // NO while Collapse Pinned Tabs owns the sidebar rows
BOOL STRowIsShared(NSView *row);
int STRowSharedState(NSView *row);  // 1 below the line, 0 above it, -1 unknown
void STScheduleDividerUpdate(void);

// Lookups without the plan (STLineLookup.m); a window with tabs at the top answers from its top bar.
int STListPinnedStateOfRow(NSView *row);
NSArray<NSString *> *STSharedRootKeys(NSWindow *window);
NSArray<NSString *> *STNormalKeys(NSWindow *window, BOOL groupsOnly);
NSView *_Nullable STViewForKey(NSWindow *window, NSString *key, BOOL scroll);
int STRowGroupState(NSView *row);
NSString *_Nullable STKeyOfView(NSView *view);
void STBeginSweepCache(void);
void STEndSweepCache(void);
NSString *_Nullable STSweepCachedText(NSView *_Nullable owner);
void STSweepCacheText(NSView *_Nullable owner, NSString *_Nullable text);

// Tabs at the top (STStripData.m, STStripLine.m).
@interface STTopPlan : NSObject
@property (nonatomic, copy) NSArray<NSString *> *roots;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *rootOf;
@property (nonatomic, copy) NSSet<NSString *> *sharedRoots;
@end
STTopPlan *_Nullable STStripPlan(NSView *_Nullable strip);
NSView *_Nullable STViewInStrip(NSView *_Nullable strip, NSString *key);
NSView *_Nullable STPinnedSeparator(NSView *strip);
NSView *_Nullable STStripOf(NSView *_Nullable view);
NSView *_Nullable STStripIn(NSWindow *window);
NSString *_Nullable STStripOutline(NSView *_Nullable strip);  // fresh, or once per sweep
NSString *_Nullable STReadOutline(NSView *strip);           // always fresh
NSString *_Nullable STStripKeyOfView(NSView *view);
NSView *_Nullable STStripViewForKey(NSWindow *window, NSString *key);
int STStripPinnedState(NSView *row);
int STStripGroupState(NSView *row);
int STStripSharedState(NSView *row);
NSString *_Nullable STStripRootAt(NSView *hit);
NSArray<NSString *> *STStripPinnedRoots(NSWindow *window);
NSArray<NSString *> *STStripNormalRoots(NSWindow *window);
void STScheduleStripUpdate(void);

// Sharing one tab (STShare.m), the sweep (STSweep.m), closing (STClose.m).
void STShareRow(NSView *row, NSWindow *window, int tries);
BOOL STIsPinning(NSString *tabID);
void STRecheckHealth(NSWindow *window);
void STInstallShare(void);
void STScheduleSweep(void);
BOOL STIsClosing(NSString *tabID);
BOOL STCloseShared(NSView *row);

// Groups and kept-normal tabs (STGroups.m).
BOOL STKeptNormal(NSView *row);
NSMutableOrderedSet<NSString *> *STKeptSet(void);
void STSaveKept(void);
void STShareNormalGroups(NSWindow *window);
void STForgetGroups(void);
void STInstallGroups(void);
NSMenuItem *_Nullable STTopItem(NSMenu *_Nullable menu, BOOL (^match)(NSString *title));
NSString *STTitles(NSMenu *_Nullable menu);
BOOL STIsGroupUnpin(NSString *title);
NSMenu *_Nullable STGroupMenu(NSView *header);
BOOL STRun(NSMenuItem *_Nullable item);

// Switching on and off, Unshare All (STUnshare.m); cleanup (STCleanup.m).
void STLifecycleSwitched(BOOL on);
BOOL STLifecycleBusy(void);
NSWindow *_Nullable STFrontWindow(void);
void STInstallUnshare(void);

NS_ASSUME_NONNULL_END

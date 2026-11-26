# Shared Tabs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A DiaTweaks local tweak that quietly pins every new normal tab, so each tab shows in every Dia window as one live page, while it still looks and behaves like a normal tab.

**Architecture:** Two kinds of code. Pure Foundation logic (the shared-tab registry, cleanup rules, new-tab placement) lives in files with no Dia or StdPatch imports, so a plain clang test runner can test it. Dia integration lives in files that use StdPatch: Dia's own menu items ("Pin as Tab", "Unpin", "Replace Pinned URL with Current"), event monitors and Objective-C hooks on Dia's views. Everything is event-driven, with no polling.

**Tech Stack:** Objective-C with ARC, DiaTweaks StdPatch API (`~/DiaTweaks/src/dylib/StdPatch/StdPatch.h`), Foundation and AppKit, clang from the Command Line Tools. There is no XCTest, so tests use a small assert runner.

**Spec:** `docs/2026-11-26-shared-tabs-design.md` (rev 2). Background: `recon-notes.md`, `shared-tabs-handoff.md`.

## Global Constraints

- Target Dia 1.58.2 (91529) and DiaTweaks ef07709. The tweak installs into `~/Library/Application Support/DiaPatches/local/SharedTabs/` (a folder of `.m`/`.h` files).
- Patch: title "Shared Tabs", key `sharedTabs`, section "Sidebar & Tab Bar", `defaultOn = NO`.
- Hook only Objective-C methods, through `DPHook`/`DPCallOriginal`. Never patch machine code.
- Fail safe: if a Dia menu item, view or value is missing, do nothing for that action, log it, and report it from `.verify`. Never guess.
- Performance: no timer that fires more often than once an hour, no polling, no work while scrolling, typing, loading or redrawing. Build a context menu only on a tab event, never in a loop over all tabs. Extra work when a tab opens: under 100 ms, done after Dia shows the tab.
- Nothing may close or lose a tab except a close the owner asked for, or the cleanup rule in spec 5.6.
- Real pinned tabs and favourites keep Dia's behaviour, except for the overlay label (spec 5.3).
- Before the first install that pins tabs (Task 4), make a fresh backup: quit Dia, `ditto "$HOME/Library/Application Support/Dia" "$HOME/Documents/Dia Backups/Dia-<date>"`, then compare with `diff -rq`.
- The owner is not fluent in the terminal. The agent runs commands. The owner only relaunches Dia and clicks through the checklists.
- Logging goes to `~/Documents/Claude/Projects/Dia Tweak/logs/shared-tabs.log` through `STLog(fmt, ...)`. Logging is on only while the tweak's hidden default `sharedTabsDebug` is YES (turned off in Task 10).

## Review Focus

1. **Tabs opened in bulk** (restore after relaunch, "open all bookmarks", a session with 50+ tabs): each tab must be pinned once, in order, with no burst of visible jumps. Test: Task 4 checklist item "relaunch with 20 tabs".
2. **Closing the last shared tab in a window while another window shows it**: the tab must close everywhere, and neither window may end up behind the white overlay. Test: Task 5 checklist.
3. **Dragging a shared tab into or out of a shared folder, and across the divider**: the registry must follow, so ⌘W still closes for real below the line and does nothing above it. Test: Task 6 checklist and the registry test `testRemoveThenReAdd`.
4. **Pinning fails halfway** (the menu item is missing or the row is not ready yet): the tab must stay a normal tab and never be registered. Test: Task 4 retry path and the checklist item "verify reports missing Pin as Tab".
5. **Switching the tweak off with windows closed since a tab was last seen**: the tab must unpin into the front window, not vanish. Test: `testLastWindowFallsBackToNil` in Task 1 and the Task 9 checklist.

---

## File Structure

```
Dia Tweak/
  SharedTabs/                 # copied to the local tweaks folder; every file compiles into the tweak
    SharedTabs.m              # DP_PATCH, settings, install, verify (Task 3)
    STLog.h / STLog.m         # debug log (Task 3)
    STRegistry.h / .m         # pure: which tabs are shared, last selected, last window (Task 1)
    STRules.h / .m            # pure: cleanup threshold, cleanup due, new-tab placement (Task 2)
    STDia.h / STDia.m         # Dia adapter: rows, tab IDs, menu items, windows (Task 3)
    STNewTabs.m               # pin new tabs, placement (Tasks 4 and 7)
    STClose.m                 # ⌘W and X close for real (Task 5)
    STDivider.m               # divider line and drag rules (Task 6)
    STOverlay.m               # "Open in another window" label and click (Task 8)
    STQuirks.m                # context menu and link fixes (Task 8)
    STLifecycle.m             # switch on/off, Unshare All, cleanup (Task 9)
  tests/
    run_tests.sh              # compiles pure files + tests with clang, runs them
    TestMain.m                # tiny assert runner
    STRegistryTests.m
    STRulesTests.m
  scripts/
    install.sh                # copy SharedTabs/ into the local folder, `diatweaks local build`, print status
  logs/                       # gitignored
```

---

### Task 0: Repo, test runner, install script, manual gates

**Files:**
- Create: `.gitignore` (`logs/`, `spike/spike.log`, `.DS_Store`), `tests/run_tests.sh`, `tests/TestMain.m`, `scripts/install.sh`

**Interfaces:**
- Produces: `tests/run_tests.sh` compiles every `SharedTabs/ST{Registry,Rules}.m` and every `tests/*Tests.m` with `clang -fobjc-arc -framework Foundation` into a temp binary and runs it, exiting non-zero on any failure. `TestMain.m` provides `ST_ASSERT(cond)` and `ST_ASSERT_EQ(a, b)` macros and runs every function whose name starts with `test`, registered with `ST_TEST(name)`.
- Produces: `scripts/install.sh` runs `rsync -a --delete SharedTabs/ "$HOME/Library/Application Support/DiaPatches/local/SharedTabs/"`, then `diatweaks local build`, then `diatweaks local list`, and fails if the SharedTabs line does not say `ready` or `loaded`.

- [ ] **Step 1:** `git init` in the project folder, add `.gitignore`, and commit the existing docs, notes and spike as the first commit.
- [ ] **Step 2:** Write `TestMain.m` and `run_tests.sh` with one deliberate failing sample test. Run `tests/run_tests.sh`. Expected: exit 1 with the failing test's name. Delete the sample test.
- [ ] **Step 3:** Write `scripts/install.sh`. Run it with an empty `SharedTabs/` holding only a stub `SharedTabs.m` (the `DP_PATCH` block from the Global Constraints, no install). Expected: the `SharedTabs ... ready` line.
- [ ] **Step 4: Manual gates with the owner (spec section 6). Stop the plan if gate 1 or 2 fails.**
  1. A YouTube video is playing in window 1. Right-click its tab and choose **Pin as Tab**. Does the video keep playing with no restart?
  2. Open window 2 (⌘N) and click the pinned video there. Does it continue from the same spot?
  3. Right-click it, choose **Unpin**, then close it. Note whether it shows up in the normal section first, and whether it leaves both windows.
  4. Right-click a normal tab group's header. Is there a pin option for the whole group? If yes, use it: do the tabs reload?
  Record the answers in `docs/gates.md` and commit.
- [ ] **Step 5:** Commit: `chore: test runner, install script, gate results`.

### Task 1: STRegistry (pure)

**Files:**
- Create: `SharedTabs/STRegistry.h`, `SharedTabs/STRegistry.m`, `tests/STRegistryTests.m`

**Interfaces:**
- Produces:
  ```objc
  @interface STRegistry : NSObject
  - (instancetype)initWithDefaults:(NSUserDefaults *)defaults key:(NSString *)key;
  - (void)addTabID:(NSString *)tabID at:(NSDate *)date;
  - (void)removeTabID:(NSString *)tabID;
  - (BOOL)containsTabID:(NSString *)tabID;
  - (NSArray<NSString *> *)allTabIDs;                      // sorted by add date, oldest first
  - (void)noteSelected:(NSString *)tabID window:(NSString *)windowID at:(NSDate *)date;
  - (nullable NSString *)lastWindowForTabID:(NSString *)tabID;
  - (NSArray<NSString *> *)tabIDsInactiveSince:(NSDate *)cutoff;  // last selected (or added, if never selected) before cutoff
  @end
  ```
  Storage is one dictionary under `key`: `{ tabID: { @"added": NSDate, @"selected": NSDate?, @"window": NSString? } }`, written on every change. Keyed by Dia's tab UUID only: UUIDs are unique across profiles, so no profile key is needed (spec 5.7).

- [ ] **Step 1: Write failing tests** in `STRegistryTests.m`, each using a fresh `[[NSUserDefaults alloc] initWithSuiteName:@"st.tests.<uuid>"]`:
  - `testAddContainsRemove`: add "A" ⇒ contains "A"; remove "A" ⇒ not contains; `allTabIDs` is empty.
  - `testPersistsAcrossInstances`: add "A" and "B" in one instance; a second instance on the same defaults returns `@[@"A", @"B"]`.
  - `testInactiveUsesSelectedThenAdded`: add "A" at t0 and "B" at t0; select "B" at t0+10d; `tabIDsInactiveSince:t0+7d` == `@[@"A"]`.
  - `testLastWindowFallsBackToNil`: never selected ⇒ `lastWindowForTabID:` is nil; after `noteSelected:@"A" window:@"W2"` ⇒ "W2".
  - `testRemoveThenReAdd`: add, remove, re-add at t1 ⇒ contained, and its added date is t1.
  - `testUnknownIDsAreSafe`: remove or select an unknown ID ⇒ no crash, and nothing is added.
- [ ] **Step 2:** Run `tests/run_tests.sh`. Expected: FAIL (STRegistry is undefined).
- [ ] **Step 3:** Implement `STRegistry`.
- [ ] **Step 4:** Run `tests/run_tests.sh`. Expected: all pass.
- [ ] **Step 5:** Commit: `feat: shared tab registry`.

### Task 2: STRules (pure)

**Files:**
- Create: `SharedTabs/STRules.h`, `SharedTabs/STRules.m`, `tests/STRulesTests.m`

**Interfaces:**
- Produces:
  ```objc
  NSTimeInterval STCleanupThreshold(BOOL enabled, NSString *_Nullable raw);   // seconds, or -1 = do not clean
  BOOL STCleanupDue(NSDate *_Nullable lastRun, NSDate *now);                  // nil or >= 3600 s ago
  typedef NS_ENUM(NSInteger, STPlacement) { STPlacementBottom, STPlacementTop, STPlacementNextToCurrent };
  STPlacement STPlacementFromChoice(NSString *_Nullable choice);              // @"bottom" @"top" @"nextToCurrent"; anything else => Bottom
  NSInteger STTargetIndex(STPlacement placement, NSArray<NSString *> *sharedOrder,
                          NSString *_Nullable currentTabID, NSString *_Nullable openerTabID);
  ```
  Dia's raw threshold values (from `CleanTabs.CleanInactiveTabsThreshold`, read from defaults `company.thebrowser.dia` keys `autoCleanInactiveTabsEnabled` and `autoCleanInactiveTabsThreshold`): `twentySeconds`=20, `eightHours`=28800, `twelveHours`=43200, `twentyFourHours`=86400, `threeDays`=259200, `sevenDays`=604800. Any other value ⇒ -1 (fail safe: never clean on a value we don't know).
  `STTargetIndex` gives an index into `sharedOrder` (the shared section's top-level order without the new tab). An opener inside the list wins over the placement: return the opener's index + 1 (spec 5.2b, links from a tab land next to it). Otherwise Bottom ⇒ count, Top ⇒ 0, NextToCurrent ⇒ the current tab's index + 1, or count when the current tab is not in the list.

- [ ] **Step 1: Write failing tests:**
  - `testThresholdValues`: every value in the table above maps as listed; `STCleanupThreshold(NO, @"sevenDays") == -1`; `STCleanupThreshold(YES, @"fortnight") == -1`; `STCleanupThreshold(YES, nil) == -1`.
  - `testCleanupDue`: nil ⇒ YES; 3599 s ago ⇒ NO; 3600 s ago ⇒ YES.
  - `testPlacementFromChoice`: the three strings map; `@"middle"` and nil ⇒ Bottom.
  - `testTargetIndex`: with order `@[@"A", @"B", @"C"]`: Bottom ⇒ 3; Top ⇒ 0; NextToCurrent with current "A" ⇒ 1; NextToCurrent with current "Z" ⇒ 3; Top with opener "B" ⇒ 2; empty order with any placement ⇒ 0.
- [ ] **Step 2:** Run `tests/run_tests.sh`. Expected: FAIL.
- [ ] **Step 3:** Implement `STRules.m`.
- [ ] **Step 4:** Run `tests/run_tests.sh`. Expected: all pass.
- [ ] **Step 5:** Commit: `feat: cleanup and placement rules`.

### Task 3: Patch shell, log, Dia adapter

**Files:**
- Create: `SharedTabs/SharedTabs.m`, `SharedTabs/STLog.h`, `SharedTabs/STLog.m`, `SharedTabs/STDia.h`, `SharedTabs/STDia.m`

**Interfaces:**
- Consumes: StdPatch (`DPFindViews`, `DPTabState`, `DPTabContextMenu`, `DPUUIDsIn`, `DPSwiftValue`, `DPOnLaunch`, `DPAddMenuItem`), `STRegistry`.
- Produces:
  ```objc
  extern DPPatch DPSharedTabs;
  STRegistry *STSharedRegistry(void);                 // defaults [NSUserDefaults standardUserDefaults], key @"sharedTabs.registry"
  void STLog(NSString *format, ...);
  typedef NS_ENUM(NSInteger, STRowKind) { STRowUnknown, STRowNormal, STRowPinned, STRowFavorite };
  BOOL STIsNormalBrowserWindow(NSWindow *window);     // false for incognito, Little Dia, popups, settings
  NSString *_Nullable STWindowID(NSWindow *window);
  NSView *_Nullable STSelectedRow(NSWindow *window);
  NSString *_Nullable STTabIDForRow(NSView *row);     // Dia's TabModel UUID
  NSView *_Nullable STRowForTabID(NSWindow *window, NSString *tabID);
  STRowKind STKindOfRow(NSView *row);                 // from the row's context menu: "Unpin" shown => Pinned; "Pin as Tab" shown => Normal
  BOOL STRunMenuItem(NSView *row, NSString *title);   // searches submenus; refuses hidden, disabled or nil-target items; returns NO when not run
  ```
  `SharedTabs.m` holds the `DP_PATCH` from the Global Constraints, plus `.choice = @"sharedTabsNewTabPlacement"`, `.defaultChoice = @"bottom"`, `.choices` (a menu with "Bottom of shared tabs" / "Top of shared tabs" / "Next to current tab" and represented objects `bottom`/`top`/`nextToCurrent`), `.install`, `.verify`.

- [ ] **Step 1:** Implement the adapter. Build `STTabIDForRow` from `DPUUIDsIn([DPTabState(row) description])`, and use the same approach as `PinTabShortcut.m` and `Views.m` for rows and menus.
- [ ] **Step 2:** Add a temporary debug menu item, "Shared Tabs: Log Rows", under Window. It logs every row in the front window: tab ID, kind, selected. Install with `scripts/install.sh`.
- [ ] **Step 3: Checklist with the owner:** relaunch Dia, turn on Shared Tabs in Settings → Patches, and click "Log Rows" in a window with 2 pinned tabs, 3 normal tabs and 1 favourite. Expected in the log: 6 rows with distinct UUIDs and correct kinds; the same pinned UUIDs from window 2; the incognito window skipped.
- [ ] **Step 4:** `.verify` returns `@"Pin as Tab not found"` when no shown row's menu offers "Pin as Tab" or "Unpin", the way `DPVerifyPinTabShortcut` does. Otherwise nil. It also sets `BOOL STDiaHealthy(void)` (exported from `STDia.h`). Every later task checks it before acting, so a broken Dia makes the tweak stop acting without undoing anything (spec 5.9).
- [ ] **Step 5:** Commit: `feat: patch shell and Dia adapter`.

### Task 4: Pin every new tab

**Files:**
- Create: `SharedTabs/STNewTabs.m`

**Interfaces:**
- Consumes: `STDia.h`, `STSharedRegistry()`.
- Produces: `void STInstallNewTabs(void);` (called from `.install`), and `void STShareRow(NSView *row, NSWindow *window, int tries);`. It runs "Pin as Tab", then "Replace Pinned URL with Current" once the row shows "Unpin", then `addTabID:at:`. It retries every 50 ms for up to 20 tries while the row is not ready. If it gives up, the tab stays normal and is not registered.

- [ ] **Step 1:** Find the hooks that see every new tab. Start from `PinnedCmdClick.m`'s `webContents:didCreate...` hook for link tabs. Add whatever covers ⌘T, the new-tab button and restored tabs: candidates are the tab list's row creation, or `-[ArcWebContents setVisibility:]` on a page whose row is Normal. Log each hook's hits with the "Log Rows" format.
- [ ] **Step 2:** Implement `STShareRow`. Act only on Normal rows in normal windows, only while `DPSharedTabs.on` is true, and run after the current run loop turn so Dia shows the tab first. Track selection by hooking the same selection signal `DPTabShowing` uses, and call `noteSelected:window:at:`.
- [ ] **Step 3:** Make a fresh backup (Global Constraints), then run `scripts/install.sh`.
- [ ] **Step 4: Checklist with the owner:**
  - ⌘T, a ⌘-clicked link, the + button and a link with target=_blank each end up pinned, below your real pinned tabs, and show in window 2.
  - A playing video tab, once pinned, keeps playing.
  - Relaunch with 20 tabs open: each is pinned once, with no endless flicker. `allTabIDs` has 20 entries.
  - The incognito window is untouched.
  - Missing menu item: the agent temporarily changes the title constant to "Pin as TabX" and installs. Expected: tabs stay normal, the log says "Pin as Tab not found", and Settings shows the verify error. Then the agent changes it back.
- [ ] **Step 5:** Commit: `feat: pin new tabs`.

### Task 5: Close for real

**Files:**
- Create: `SharedTabs/STClose.m`

**Interfaces:**
- Consumes: `STDia.h`, registry.
- Produces: `void STInstallClose(void);` and `BOOL STCloseShared(NSView *row);`. If the row's tab ID is registered: run "Unpin" under `DPWithoutAnimation`, then Dia's normal close for that tab (the context menu "Close" item, or ⌘W on the now-normal selected row), then `removeTabID:`. Return NO and do nothing when the tab is not registered.

- [ ] **Step 1:** Add a ⌘W local key monitor, like `PinTabShortcut.m`. It swallows ⌘W only when the selected row is registered.
- [ ] **Step 2:** Hook `closeButtonClicked` on the tab content view (see `PinnedTabs.m` `DPCloseKeepingTab`). Registered rows go through `STCloseShared`; everything else calls the original.
- [ ] **Step 3:** Run `scripts/install.sh`.
- [ ] **Step 4: Checklist with the owner:**
  - ⌘W on a shared tab closes it in both windows, and ⌘⇧T brings it back (as a normal tab that gets pinned again).
  - The X on a shared tab does the same.
  - ⌘W on a real pinned tab still does nothing, and its X still unloads.
  - Close the shared tab that window 2 is showing, from window 1: window 2 must not be left behind the white overlay.
  - Note any flash into the normal section. If it's visible, hide the row for that moment, using the same `DPWithoutAnimation` pattern.
- [ ] **Step 5:** Commit: `feat: close shared tabs for real`.

### Task 6: Divider and drag rules

**Files:**
- Create: `SharedTabs/STDivider.m`

**Interfaces:**
- Consumes: `STDia.h`, registry.
- Produces: `void STInstallDivider(void);`. It draws a 1 px separator, in Dia's sidebar separator colour, above the first registered top-level row in each window's pinned list. It hides the separator when there are no shared tabs. It also reconciles drags: after Dia finishes a row move, a registered row now above the first shared row is removed from the registry, and an unregistered Pinned row now below it is added. Rows inside a folder below the line count as shared (spec 5.2a).

- [ ] **Step 1:** Hook the sidebar layout pass that `CollapsePinned.m` and `CompactTabRows` already hook. Position the line there, and add no extra layout passes.
- [ ] **Step 2:** Find Dia's drag-end signal. Use the same hook `CollapsePinned.m` uses for drops, and reconcile there only.
- [ ] **Step 3:** Run `scripts/install.sh`.
- [ ] **Step 4: Checklist with the owner,** with Narrower Sidebar and Close Button on Pinned Tabs on:
  - The line sits between your last real pinned folder and the first shared tab, in every window.
  - Drag a shared tab above the line: ⌘W now does nothing on it (real pinned).
  - Drag a real pinned tab below the line: ⌘W now closes it.
  - Make a folder below the line, put two shared tabs in it, and close one with ⌘W: it closes for real.
  - Scroll the sidebar quickly: no stutter.
- [ ] **Step 5:** Commit: `feat: divider and drag rules`.

### Task 7: New tab position setting

**Files:**
- Modify: `SharedTabs/STNewTabs.m`

**Interfaces:**
- Consumes: `STPlacementFromChoice(DPChoice(&DPSharedTabs))`, `STTargetIndex(...)`.
- Produces: after `STShareRow` registers a tab, the tab is moved to `STTargetIndex` within the shared section, unless the result is already the bottom.

- [ ] **Step 1:** Find a reliable way to move a pinned row to an index: a Dia menu item or a synthesized drag on the tab list. Write down the choice in a comment. If neither works reliably, keep the setting with only "Bottom of shared tabs" and tell the owner.
- [ ] **Step 2:** Implement the move, measure it with `CACurrentMediaTime`, and log the time. If a move takes more than 100 ms, leave the tab at the bottom and log it.
- [ ] **Step 3:** Run `scripts/install.sh`.
- [ ] **Step 4: Checklist with the owner:** each of the three settings, with ⌘T and a link from a tab inside a shared folder. The log shows every move under 100 ms.
- [ ] **Step 5:** Commit: `feat: new tab position setting`.

### Task 8: Overlay label and pinned quirks

**Files:**
- Create: `SharedTabs/STOverlay.m`, `SharedTabs/STQuirks.m`

**Interfaces:**
- Consumes: `STDia.h`, registry.
- Produces: `void STInstallOverlay(void);`. It adds an "Open in another window" label, centred, in Dia's secondary text style, on Dia's white overlay. Clicking anywhere on the overlay selects that tab in this window, through Dia's own selection, which brings the page back. It applies to every pinned row (spec 5.3).
- Produces: `void STInstallQuirks(void);`. It extends Dia's tab context menu (the same hook `DPTabContextMenu` reads) for registered rows: it hides "Unpin" and "Replace Pinned URL with Current", and adds "Pin Tab", which removes the tab from the registry. It also makes link clicks in registered rows behave like normal tabs (see `PinnedCmdClick.m`).

- [ ] **Step 1:** With a pinned tab open in window 2, log window 1's content-pane view tree (a temporary debug menu item) to find the overlay view's class. Hook its `viewDidMoveToWindow` or `layout`, and add the label and the click there.
- [ ] **Step 2:** Implement the context menu changes and the link behaviour. Check the list of pinned quirks from spec 5.5 in Dia, and add any new one found to `docs/gates.md`.
- [ ] **Step 3:** Run `scripts/install.sh`.
- [ ] **Step 4: Checklist with the owner:**
  - Window 1 shows the label. One click brings the video back, still playing.
  - A shared tab's menu has no Unpin and has Pin Tab.
  - A link click in a shared tab acts like it does in a normal tab.
  - A shared tab navigated to another site never jumps back to its first address.
- [ ] **Step 5:** Commit: `feat: overlay label and pinned quirk fixes`.

### Task 9: Switch on/off, Unshare All, cleanup

**Files:**
- Create: `SharedTabs/STLifecycle.m`
- Modify: `SharedTabs/SharedTabs.m` (`.apply`)

**Interfaces:**
- Consumes: registry, `STShareRow`, `STRunMenuItem`, `STCleanupThreshold`, `STCleanupDue`, `STCloseShared`.
- Produces:
  - `void STShareAllExisting(void);` On switch-on, it walks every normal window's Normal rows in order and shares them. Whole groups are shared as a folder if gate 4 found a group pin option; otherwise tab by tab, logging "groups not kept".
  - `void STUnshareAll(void);` For each registered tab, it selects the window from `lastWindowForTabID:` (or the front window when nil or gone), runs "Unpin" there, and removes the tab from the registry. It never closes anything. It also runs from a Window menu item, "Unshare All Tabs".
  - `void STRunCleanupIfDue(void);` It is triggered by `NSWindowDidBecomeKeyNotification` and once at launch. It reads Dia's two defaults and the stored last run, closes `tabIDsInactiveSince:` tabs through `STCloseShared`, and stores the run time. It does nothing when the threshold is -1.

- [ ] **Step 1:** Implement the three functions, and wire `.apply` so switching off calls `STUnshareAll` and switching on calls `STShareAllExisting`.
- [ ] **Step 2:** Run `scripts/install.sh`.
- [ ] **Step 3: Checklist with the owner,** after a fresh backup:
  - With 3 normal tabs in window 1, 2 in window 2 and one normal group, switch on: all of them are shared, the group becomes a folder (or the log says groups not kept), and nothing reloads.
  - Switch off: every tab goes back to a window as a normal tab, and none is lost (count before and after).
  - "Unshare All Tabs" does the same without switching off.
  - Set Dia's Clean Tabs threshold to 8 hours, set a shared tab's stored last-selected date back by 9 hours with the debug menu, then focus another window: that tab closes and is in recently closed. Put the threshold back to 7 days.
  - With Clean Tabs off in Dia, nothing is cleaned.
- [ ] **Step 4:** Commit: `feat: switch on/off, unshare all, cleanup`.

### Task 10: Cost check and release

**Files:**
- Modify: `SharedTabs/*.m` (remove the debug menu items, default `sharedTabsDebug` to NO)

- [ ] **Step 1:** Remove the debug menu items. Keep `STLog`, but have it check `sharedTabsDebug` first.
- [ ] **Step 2:** Run `tests/run_tests.sh`. Expected: all pass. Run `scripts/install.sh`, then `diatweaks local doctor`. Expected: SharedTabs `loaded`.
- [ ] **Step 3: Cost check with the owner:**
  - Dia idle for 2 minutes with 30 shared tabs. Run `sample Dia 10 -file /tmp/dia.sample` and check that no SharedTabs function appears in the hot paths.
  - Activity Monitor: Dia's CPU when idle matches the tweak switched off (within 1 %).
- [ ] **Step 4:** Update `recon-notes.md` with anything learned about Dia, and commit: `chore: release Shared Tabs 1.0`.

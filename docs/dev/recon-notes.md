# Shared Tabs: recon notes (Dia 1.58.2 build 91529, DiaTweaks ef07709)

Read-only. Nothing in Dia.app, DiaTweaks or Dia's data was changed.

## Verified (seen directly in the binary or headers)

- DiaTweaks is installed and healthy. `diatweaks local doctor` is clean. No local tweaks yet.
- Dia's tab model is Swift, module `TabModels`. Every tab list hangs off a container:
  `TabContainerID = .window(SpaceID, WindowID) | .favorites(SpaceID) | .pinned(SpaceID)`.
  Pinned and favourites are keyed by space only, so every window sees them.
  Normal tabs are keyed by space plus window, so each window has its own.
  The sync layer has the same split: `Sync_DiaTabContainer = favorites | pinned | window`.
- Each window gets its container set from a closure: `WindowTabUtilities._tabContainerIDsForBrowserContext`.
  Selection is per window (`WindowTabUtilities._tabSelectionState`, `_selectTab`).
- One browser context per profile owns one browser per window (`BrowserContextController.browserControllers: [WindowID: BrowserController]`).
  A live page can move between windows: `BrowserContextUtilities.transferWebContent(id:from:to:)`.
- Chromium side, ObjC and public in ArcCore headers:
  `-[ArcBrowser takeOwnershipOfWebContents:]`, `-[ArcWebContents attachToPaneHostView:]`, `-[ArcWebContents detachFromPaneHostView:]`.
- The Swift controllers that decide containers and selection expose zero ObjC methods:
  `TabStoreController`, `TabPersistenceController`, `TabListController`, `SidebarController`,
  `ContentTabBindingController`, `WindowBrowserContextController`, `TabPresentationController`.
  The "utilities" are structs of Swift closures (dependency-injection style), not methods.
- DiaTweaks hooks only ObjC methods (`DPHook` = method swizzling). It has no Swift function hooking.
- The main binary is stripped (about 9k symbols for a 151 MB binary).
- `tabs.db` in each profile folder is not readable as plain SQLite (probably encrypted).
- No user-facing string for a "this tab is open in another window" placeholder was found.

## Inferred (not verified)

- Pinned tabs move between windows by `transferWebContent`, which most likely calls
  `takeOwnershipOfWebContents:` and then detaches and re-attaches the pane host view.
- Sharing is per space, not strictly per profile. If Dia keeps one space per profile, that is the same thing.

## Unknown

- What the source window shows after a pinned page moves away (a blank pane, a snapshot, or another tab).
- Whether Dia has more than one space per profile in this build.

## Learned while building (Dia 1.58.2, 2026-11-26 to 2026-11-30)

- **Page moves:** Dia's Swift code calls `-[ArcBrowser takeOwnershipOfWebContents:]` (`v24@0:8@16`, argument an
  `ArcWebContents`) about 20 ms after a window becomes key, for ⌘` and clicks alike. It is the only Objective-C
  hand-over point (no relinquish call is visible). The old window then shows `ContentPane.ContentPanePlaceholderViewController`:
  a still picture of the page (`snapshot` image + `backgroundColor`), with no text or click action of its own.
- **Sidebar list:** `TabList.TabListView.CollectionView`; `dataSource._impl` answers `itemIdentifierForIndexPath:` and
  `sectionIdentifiers` (sections `tabSection(...SectionID.pinned)`, `tabSection(...SectionID.tabs)`, `newTab`).
  `TabListView.appliedOutlineModel.indexPaths` gives every tab's section, root index and `groupAncestry`, for normal tabs too.
- **IDs:** sidebar cell row IDs (first UUID of the row state) differ from the list's item UUIDs and from Dia's
  scripting tab IDs. Do not mix them.
- **Groups:** a pinned folder's header is a `TabGroupView` `HeaderView`; a normal group's header is a `TabGroupCellView`
  item, and each child tab is its own list item. No view up a normal group header's chain answers `menuForEvent:`, so
  Dia builds the group menu another way (not found).
- **Moving pinned tabs:** the grouping delegate (`ADK.ChromiumBrowser`) only moves groups
  (`browser:moveTabGroupWithId:toNewIndex:completion:`) and refuses to make a group from a pinned tab, so a pinned
  tab cannot be placed at a chosen index.
- **Menus:** short titles such as "Pin", "Unpin", "Pin as Tab" are Swift small strings, not findable with `strings`.
  Normal rows offer "Pin" and "Pin as Tab"; pinned rows "Unpin" and "Edit Pinned Page" → "Replace Pinned URL with Current".
- **Clean Tabs:** `company.thebrowser.dia` `autoCleanInactiveTabsEnabled` (bool) and `autoCleanInactiveTabsThreshold`
  (`twelveHours`, `twentyFourHours`, `threeDays`, `sevenDays`; the UI minimum is 12 hours).
- **DiaTweaks:** `.verify` runs only in its test harness and `.apply` is not called at launch, only on toggles.

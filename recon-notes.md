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

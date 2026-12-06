# Notes for Claude

Read this first. It replaces the history of the sessions that built Shared Tabs, which stayed on the Mac they ran on.

## What this is

Shared Tabs is a DiaTweaks local tweak for the Dia browser. It brings back Arc's shared tabs: every tab shows in every window. It quietly pins each new tab with Dia's own **Pin as Tab**, and draws a line between the user's own pinned tabs and the shared ones. It works with tabs in the sidebar and with tabs at the top. The README explains the behaviour for users.

State on 2026-12-06: release v1.1.0 is public at https://github.com/brunommst/dia-shared-tabs. It was tested on Dia 1.60.1, macOS 27.2, in both layouts, alone and with other tweaks. DiaTweaks' `make check` and `make test` passed for it.

## Working with the user

- The user is not a developer and is not fluent in the terminal. Run commands for them. When they must run something themselves (anything needing admin rights), give the exact command, one step at a time, and say what it does.
- Give click-through checklists for checks in Dia. Batch checks into one Dia restart where possible. Long test loops wear their patience.
- Read the debug log yourself instead of asking the user to describe what happened.
- Before anything risky to their tabs, back up Dia's data: quit Dia, then `ditto ~/Library/Application\ Support/Dia ~/Documents/Dia\ Backups/Dia-<date>`. Confirm the folder with the user first.
- Ask before switching to a fallback approach.
- GitHub: push only from the personal account `brunommst`. If `gh auth status` shows another account active, run `gh auth switch -u brunommst` before pushing and switch back afterwards. Ask before creating anything on GitHub.
- Keep the user's email and work details out of this public repo.

## Layout

- `SharedTabs/` is the tweak. `SharedTabs.m` holds the `DP_PATCH`. `STInternal.h` lists what the files ask of each other.
- `tests/` has unit tests for the pure rules (registry, cleanup, the line).
- `scripts/install.sh` copies `SharedTabs/` into `~/Library/Application Support/DiaPatches/local/SharedTabs/` and runs `diatweaks local build`.
- `docs/dev/` has the design docs, the plan, and `recon-notes.md` with what was learnt about Dia's internals. Read `recon-notes.md` before touching Dia's classes.

## Build, install, test

```sh
zsh tests/run_tests.sh      # unit tests, 19 should pass
zsh scripts/install.sh      # build and install into DiaTweaks
```

Then quit Dia (⌘Q) and reopen it. Turn the tweak on with `diatweaks enable sharedTabs`.

Debug log: `defaults write com.diapatches sharedTabsDebug -bool YES`, then read `~/Library/Application Support/DiaPatches/shared-tabs.log`. Turn it off with `-bool NO`.

Check the Dia version first when a bug shows on one Mac only (`defaults read /Applications/Dia.app/Contents/Info.plist CFBundleShortVersionString`). Dia 1.60 changed how pinned tabs are detected, and the tweak targets 1.60.1. `diatweaks update-dia` updates Dia; it needs admin rights, which the user gets from the Privileges app and uses in a newly opened Terminal.

## DiaTweaks rules the code follows

The tweak is meant to become an optional tweak in JaceThings/DiaTweaks, so keep to their CONTRIBUTING.md:

- Import only `"StdPatch/StdPatch.h"` from DiaTweaks.
- Files around 100 lines; the largest is about 178.
- `.classes` lists the Dia classes used; `.verify` checks real views; the log goes under `DPAppSupport`; tint is `systemTealColor`.
- `.apply` runs only on toggles, not at launch. `DPSavedOn()` tells a pause from a switch-off.

## Dia pitfalls learnt the hard way

- Three different ID kinds: sidebar cell row IDs, list item UUIDs (`tab:UUID`, `group:UUID`), and scripting tab IDs. Don't mix them.
- For the sidebar, start from Dia's item list (`dataSource._impl`, `appliedOutlineModel.indexPaths`), never from cells during layout.
- Dia 1.60 removed `isInFavoritesOrPinnedContainer`. Pinned state comes from the list section (sidebar) or the top-bar section.
- The top bar is `TabStrip.TabStripContainerView`. Its `appliedLayoutAttributes.model.outline` is the same outline model as the sidebar's.
- A normal group header is `TabGroupCellView`; a pinned folder header is the `TabGroupView` header view.
- Pinning grouped tabs one by one dissolves the group, so a row inside a group is never shared.
- Dia saves each window's layout (sidebar or tabs at the top) only on a normal quit, not when the process is killed.
- Dia can't move pinned tabs, so new shared tabs go at the end.
- Collapse Pinned Tabs moves the same sidebar rows, so the sidebar line isn't drawn while it's on.

## Known limits (accepted by the user)

- Normal tab groups stay normal; Dia's group pin item can't be reached.
- Shared tabs are pinned tabs, so they sync to other Macs. Cleanup only closes tabs shared on the same Mac.

## Next steps

1. Fix bugs the user finds on their second Mac. Start with its Dia version and the debug log.
2. The user records a preview and posts in DiaTweaks' Discussions → Local Tweaks, in their own words.
3. Later, an optional-tweak PR to JaceThings/DiaTweaks from a `brunommst` fork: `tweaks/SharedTabs/`, a "Shared Tabs" option in `.github/ISSUE_TEMPLATE/bug.yml`, regenerated `tweaks/index.json`. One fresh commit without any Co-authored-by trailer, and PR text in the user's own words.

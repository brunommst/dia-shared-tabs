# Shared Tabs with tabs at the top — design

Status: draft for approval. Date: 2026-12-04. Dia 1.60.1, DiaTweaks 0edb086.

## What we know (probe, Dia's own code, the owner's screenshot)

- With tabs at the top there is no sidebar list in the window. Shared Tabs only acts in windows that have one, so today it does nothing there: tabs are not shared and no line is drawn. That is the "doesn't work" in the screenshot.
- The top bar is `TabStrip.TabStripContainerView`, one per space, only the current one visible. It is laid out by Dia's own code, not a collection view. It keeps:
  - `tabViews`: each tab's ID → its view. The views are the same `TabUI.TabView` rows as in the sidebar, with the same right-click menu ("Pin as Tab", "Unpin"), close button and middle-click.
  - `separatorViews`: one thin line per section. Dia already draws one between pinned and normal tabs (seen by the probe: a 1 px wide, 16 px tall line).
  - `appliedLayoutAttributes.model.outline`: the same kind of outline model as the sidebar (sections, groups, order).
- Order at the top, left to right: favourites (icons), pinned tabs and pinned folders, Dia's separator, normal tabs, New Tab button.
- Pinned tabs at the top are narrower than normal tabs (probe: 56 pt against 172 pt when there is room). Since shared tabs are pinned tabs, they would get the narrow width.

## Design

1. **Turn on at the top.** A normal browser window counts when it has a visible top bar, not only a sidebar list.
2. **Read tabs from the top bar.** Which tabs are pinned, which are shared, and their order come from the top bar's outline and `tabViews`, the same rules as the sidebar: real pinned items stay one block on the left, everything to their right is shared.
3. **The line at the top.** A short vertical line (2 pt wide, the same colour as in the sidebar) with a small gap on each side, between the last real pinned item and the first shared tab. Dia's own pinned/normal separator is hidden, so shared tabs run straight into normal tabs, as in the sidebar.
4. **Dragging.** A tab or folder dragged left of the line becomes real; dragged right of it, shared. The same rules as the sidebar's line.
5. **Closing, middle-click, cleanup, switch-off, Unshare All** work on top-bar tabs too: they find the tab's view through `tabViews` instead of the sidebar list.
6. **Width of shared tabs** — owner's choice:
   - **A. Keep Dia's pinned width** (narrow, title cut short). Simple and low risk.
   - **B. Give shared tabs normal width**, so they look like normal tabs. Shared Tabs re-spaces the top bar after Dia lays it out. More work, and more to break when Dia changes.
7. **Switching layouts** while Dia is open: the line moves to whichever tab list is showing; nothing is re-shared or unpinned.

## Risks

- The top bar is laid out by Dia's own code on every hover and animation; re-spacing it (design 3, and 6B) must not fight those animations or cost CPU.
- Each space has its own top bar; only the visible one is read and drawn on.

## Test plan (owner, both layouts)

New tab shared and shown in both windows; ⌘W, X and middle-click close it; the line sits between real pinned and shared tabs; dragging across the line changes sides; switching between sidebar and top keeps everything; a playing video keeps playing when its tab moves windows.

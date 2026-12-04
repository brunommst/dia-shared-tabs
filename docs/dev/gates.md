# Gate results (2026-11-26, Dia 1.58.2)

Owner ran these with Dia's own menus.

1. Pin as Tab on a playing YouTube tab: keeps playing, no reload. PASS.
2. Selecting that pinned tab in window 2: continues from the same spot. PASS.
3. Unpin then close: the tab jumps into the normal section before closing. Tweak must hide the row during the close (Task 5).
4. Pinning a whole normal tab group: Dia offers it, and the tabs move with no reload. Shared folders from groups are feasible (Task 9).

## Log Rows findings (Task 3)
- Row tab ID: the first UUID in the row state. A second UUID, shared by every row, is the space ID.
- "Pin as Tab" target is `ARCUI.CallbackMenuItem` (not nil), so the nil-target refusal in STShownItem is safe.
- A New Tab page row has "Pin as Tab" disabled until a page loads: kind reads Unknown. Task 4 must pin once a URL loads.
- Window IDs read from `ArcBrowser.windowIdentifier`. Two normal windows found.
- Pinned rows were not seen in that test window (profile "Personal"); to be re-checked in Task 4.

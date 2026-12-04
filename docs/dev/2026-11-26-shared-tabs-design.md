# Shared Tabs: design

Status: draft for approval, revision 2 (groups, sync, new-tab setting, test results). Date: 2026-11-26.
Target: Dia 1.58.2 (91529), DiaTweaks ef07709 (1.2.0), as a DiaTweaks local tweak.
Background: `../shared-tabs-handoff.md` (the brief) and `../recon-notes.md` (what is inside Dia).

## 1. Intent

Dia shares only pinned tabs across windows. The owner wants every tab shared the same way: each tab shows in every Dia window of the profile, and it is one live page. Selecting a tab in a window moves that live page into the window with no reload, so a playing video keeps its position and a half-filled form keeps its text. That is how pinned tabs already behave in Dia, and how Arc always worked.

A browser extension that mirrors tabs was tried and rejected because mirroring reloads the page.

## 2. Goals, non-goals, anti-goals

Goals
- Every normal tab shows in every normal window of the same profile, in the same order.
- The owner can group shared tabs. Groups are Dia's pinned-style folders, not normal tab groups (see 5.2 and the limits in section 2a).
- Selecting a tab in a window brings its live page there, with no reload and no lost state.
- The window the page left stays where it was. It does not jump to another tab.
- Closing a tab closes it everywhere.
- The tweak costs nothing noticeable in speed, memory or battery.

Non-goals
- Sharing across profiles, or with incognito or Little Dia windows.
- Showing one page in two windows at the same time. A page is drawn in one window at a time, and the owner accepts this.
- Changing how the owner's real pinned tabs and favourites behave.

Anti-goals (any one of these is a failure, even if the rest works)
- Any reload when a tab is selected in another window.
- Lost page state.
- Two copies of the same page.
- Tabs going missing, including when the tweak is switched off or Dia updates.
- Background work that makes Dia slower or drains the battery.

## 2a. Limits the owner accepted

The owner chose this approach knowing these limits ("Pinned, with limits"):
- **Sync to other devices.** Dia Sync stores "bookmarks, pinned tabs, and profiles" across devices (Dia's own wording, found in the binary). The owner uses Dia on another Mac, so every shared tab also shows up there as a plain pinned tab. If that gets annoying, the owner can turn Dia Sync off on this Mac. The tweak does not try to stop sync.
- **Groups become folders.** Pinned tabs can only be grouped in pinned folders. Normal tab groups, Dia's automatic grouping (such as the "Google" search group) and Tidy Tabs do not apply to shared tabs.
- **The other Mac does not know which tabs are shared.** The list of shared tabs is stored on this Mac only. If the tweak also runs on the other Mac, synced shared tabs count there as real pinned tabs, above the divider.

## 3. Constraints

- It is a DiaTweaks local tweak: Objective-C, compiled against the headers in the installed `DiaPatches.dylib`, placed in `~/Library/Application Support/DiaPatches/local/`. A broken local tweak never stops Dia from opening.
- DiaTweaks can hook only Objective-C methods (`DPHook`). Dia's tab model, container choice and page moves are Swift code with no Objective-C entry point (see recon notes). So the tweak can only work through Dia's views, Dia's own menu items, and readable Swift values (`DPSwiftValue`, `DPIvar`).
- Dia updates often. Hooks must fail safe: if a menu item or view is not found, do nothing and report the problem through DiaTweaks' verify mechanism. Never guess.
- Performance budget:
  - No timers that fire more often than once an hour, and no polling.
  - No work during scrolling, typing, page loads or redraws.
  - Context menus are costly to build (Views.m notes this), so build one only on a tab event (open, close, drag), never in a loop over all tabs.
  - Opening a tab must not feel slower. Target under 100 ms of extra work, done after Dia has shown the tab.
- The owner is not fluent in the terminal. Any step the owner must run is given as one exact command with an explanation.

## 4. Approaches considered

1. **Turn on Dia's own sharing for normal tabs.** Make normal tabs use the shared container that pinned tabs use. Rejected after recon. Dia keys normal tabs to `(space, window)` and pinned tabs to `space`, and that choice happens inside Swift closures (`WindowTabUtilities._tabContainerIDsForBrowserContext`). A tweak cannot reach them without patching machine code in a stripped binary, which would break on every Dia update and risk lost tabs.
2. **Quietly pin every tab (chosen).** Every new normal tab is pinned behind the scenes, so Dia's own sharing and its own no-reload page move do the hard part. The tweak then undoes the pinned-tab quirks for these tabs, and keeps them visibly apart from the owner's real pinned tabs. Small, event-driven, and built on Dia's tested code. The cost is a list of quirks to undo, and a risk that a future Dia changes pinned behaviour.
3. **Build it ourselves.** Draw other windows' tabs into each sidebar and move pages with Chromium-side calls (`-[ArcBrowser takeOwnershipOfWebContents:]`, `-[ArcWebContents attachToPaneHostView:]`). Rejected for now. Dia would still believe each tab belongs to its first window, so the address bar, back button, tab switcher, ⌘W and restore after relaunch would act on the wrong window. That leads straight to the anti-goals.

4. **Use Dia's own "Move to window", with stand-in rows.** Tabs stay normal, so groups and sync stay as they are. Clicking a stand-in would move the real tab with Dia's own move. Rejected after a test: the owner moved a playing YouTube tab this way and it restarted, so Dia's move reloads the page.

Test of approach 3 (2026-11-26, throwaway tweak, profile backed up first): the Chromium calls did move the live YouTube page into window B. But Dia lost track of it, as predicted. Window B had no row for it. ⌘W in window B closed the Google tab that Dia still thought was showing. Window A stayed behind Dia's white overlay with no way back. Making approach 3 work would mean the tweak takes over the row, ⌘W, address bar, back and forward and the overlay for every moved tab. That is rebuilding a large part of Dia, and it would break on most Dia updates.

The owner first chose approach 2, then tested approaches 4 and 3 after learning that groups and sync matter. After both failed, the owner chose approach 2 with the limits in section 2a.

## 5. Behaviour

Terms used below:
- A **shared tab** is a tab the tweak pinned. The tweak remembers it.
- A **real pinned tab** is one the owner pinned. Dia behaves as usual for it.

### 5.1 Opening
- Any new normal tab in a normal window becomes a shared tab right away. This covers ⌘T, links that open a new tab, ⌘-click, tabs opened by other tweaks, and restored tabs.
- Pinning uses Dia's own **Pin as Tab** menu item, then **Replace Pinned URL with Current**, the same way the built-in Pin Tab Shortcut tweak does.
- The tab stays selected in the window where it opened, with no visible jump.

### 5.2 Where shared tabs sit (owner said "I trust you"; the call is mine)
- One list. Shared tabs sit in Dia's pinned list, below a thin divider line the tweak draws under the last real pinned tab or folder.
- Reason: it keeps Dia's own list intact, so it is lighter and survives Dia updates better than moving shared tabs down into the normal section.
- Order is Dia's own pinned order, so it is the same in every window.
- Dragging a shared tab above the divider makes it a real pinned tab: the tweak forgets it. Dragging a real pinned tab below the divider makes it a shared tab. (My call.)

### 5.2a Groups (owner: "I do need groups")
- Shared tabs are grouped with Dia's pinned folders, placed below the divider. A folder below the divider is a **shared folder**. Every tab inside it is a shared tab.
- The owner makes and manages these folders with Dia's own folder tools (new folder, drag in, rename). The tweak does not reinvent grouping.
- Shared folders follow the same rules as shared tabs: closing a tab inside one closes it for real (5.4), and dragging a folder above the divider makes it a real pinned folder.
- On switch-on (5.7), a normal tab group becomes a shared folder with the same name and tabs, if Dia's menus allow pinning a whole group. If not, its tabs are pinned one by one in the same order, and the builder reports that groups were not kept. The builder checks which is possible.

### 5.2b Where new tabs appear (owner asked for a setting)
- A setting in the tweak's row in Dia → Settings → Patches, with three choices:
  - **Bottom of shared tabs** (default). Dia's Pin as Tab already puts tabs there, so it costs nothing.
  - **Top of shared tabs**, just under the divider.
  - **Next to the current tab.**
- Top and next-to-current need one row move after pinning, done the way Dia moves rows (driving a drag or a menu, whichever is reliable). That move happens after the tab is shown and must stay inside the 100 ms budget. If the move fails, the tab stays at the bottom. It is never lost.
- A link opened from a tab inside a shared folder lands in the same folder, next to that tab, whatever the setting. (My call: it matches how Dia keeps link tabs with their source.)

### 5.3 Selecting a tab that is open in another window
- Dia already moves the live page with no reload, and the window it left shows a static white overlay. The owner observed this.
- The tweak adds a small label on that overlay, "Open in another window". Clicking the overlay brings the page back into this window, using Dia's own tab selection.
- This applies to shared tabs and real pinned tabs, because it is the same Dia state. (My call: the same look for the same thing.)

### 5.4 Closing
- ⌘W on a selected shared tab, or its X button, closes the tab for real. The tweak runs Dia's own **Unpin** and then Dia's normal close, with no animation in between. Because it is one tab, it leaves every window at once.
- It lands in Dia's recently closed list, so ⌘⇧T brings it back.
- Real pinned tabs keep Dia's behaviour: ⌘W does nothing, and X unloads the page and keeps the row.

### 5.5 Pinned-tab quirks to undo for shared tabs
- The pinned home address: the tab must never jump back to its first address. Keep its pinned address equal to the current page, or hide any "back to pinned address" control on shared tabs.
- Link handling: Dia treats clicks in pinned tabs differently (see the built-in Pinned Cmd-Click tweak). Shared tabs should open links the way normal tabs do.
- Context menu: on shared tabs, hide pinned-only items such as **Unpin** and **Replace Pinned URL with Current**, and add **Pin Tab**, which turns the tab into a real pinned tab.
- The builder confirms this list in Dia and adds any quirk found on the way.

### 5.6 Cleanup (keeps memory in check)
- Dia's Clean Tabs feature (`autoCleanInactiveTabsEnabled` is on, with a 7-day threshold) skips pinned tabs, so shared tabs would pile up forever.
- The tweak redoes that rule for shared tabs: a shared tab not selected for longer than Dia's threshold is closed the normal way, so it can be recovered. When the owner turns Clean Tabs off in Dia, the tweak stops too.
- The check runs when Dia launches and then at most once an hour, triggered by an existing event such as a window becoming active. Never on a running timer.
- The tweak records when each shared tab was last selected, because it cannot rely on Dia's Swift `lastActiveDate`.

### 5.7 Switching the tweak on and off
- On: existing normal tabs in every normal window become shared tabs, so all windows end up with one combined list. (My call: that is what "every tab in every window" means.)
- Off: every shared tab is unpinned into the window where it was last shown, or into the front window if that window is gone. A shared folder becomes a normal tab group again if Dia allows, otherwise its tabs come out one by one in order. Nothing is closed.
- The list of shared tabs survives relaunch and Dia updates. Store it per profile in the tweak's own small file or defaults, keyed by Dia's tab identifier.

### 5.8 Closing a window
- Closing a window closes none of its tabs. They stay in the other windows, as pinned tabs do today and as tabs did in Arc. (Follows from "every tab behaves like a pinned tab". It is not a separate decision.)
- When the last normal window closes, Dia's own restore brings the pinned list back with the next window.

### 5.9 When the tweak stops without being switched off
- This covers a launch crash that turns off local tweaks, DiaTweaks being removed, or the verify hook finding a Dia menu item missing.
- Shared tabs then stay as ordinary pinned tabs in every window, with no divider. Nothing is lost, but the pinned list is long.
- A failed verify check makes the tweak stop acting (no new pins, no special close). It does not undo the sharing on its own. (My call: undoing hundreds of tabs while Dia is in an unknown state is riskier than leaving them.)
- Recovery: switch the tweak back on and off once it works again, which runs the cleanup in 5.7. The tweak also offers an **Unshare All Tabs** command for the same cleanup without switching off.

### 5.10 Spaces
- Dia keys pinned tabs to a space, not a profile. The owner sees the same pinned tabs in every window today, so sharing per space gives "every window of the profile" in practice. If Dia later adds several spaces per profile, shared tabs follow the space, exactly as pinned tabs do.

## 6. Before building: gate tests

These run first, as small throwaway checks, on a backed-up profile (see section 8). If a gate fails, stop and report to the owner before going further.
1. **No reload on pin.** Pin a tab with a playing video through Dia's menu. The video must keep playing with no reload.
2. **No reload on move.** Select that pinned tab in a second window. The video must continue from the same position. (The owner has seen this work.)
3. **Clean close.** Unpin and close a pinned tab. Check whether it flashes into the normal section, and whether it disappears from every window.
4. **Groups.** Check whether Dia can pin a whole normal tab group into a pinned folder without reloading its tabs. The answer decides how 5.2a and 5.7 handle groups. It does not stop the build.

Sync is settled: Dia syncs pinned tabs, and the owner accepted that (section 2a).

## 7. Left to the builder

- Which hooks detect a new tab reliably (the Pinned Cmd-Click tweak's `didCreate` hook is a starting point, but ⌘T and restored tabs may need others).
- How to draw the divider and the overlay label so they follow Dia's layout without fighting other tweaks (Collapse Pinned Tabs, Compact Tab Rows, Narrower Sidebar). The owner has Narrower Sidebar and Close Button on Pinned Tabs on.
- The exact wording and look of the label and the divider, matched to Dia's sidebar style.
- Tweak key and Settings section. Suggested: title "Shared Tabs", key `sharedTabs`, section "Sidebar & Tab Bar". The owner may rename it.
- How the verify hook reports a broken Dia (for example, "Pin as Tab not found").

## 8. Safety

- A full backup of Dia's data folder exists: `~/Documents/Dia Backups/Dia-2026-11-26`, made 2026-11-26 with Dia closed, checked file for file. Both profile folders (16 and 17) are in it, because Chromium names both "Personal". Before the first build that pins tabs, make a fresh backup the same way (quit Dia, copy `~/Library/Application Support/Dia`, compare).
- The tweak ships off by default (`defaultOn = NO`).

## 9. Known risks

- A Dia update could change pinned-tab behaviour, the menu item titles, or the overlay. The verify hook should catch the first two and switch the tweak's behaviour off safely.
- Pinned-only quirks not yet known may show up in daily use.
- If gate 1 or 2 fails, approach 2 is dead and the owner decides what comes next.

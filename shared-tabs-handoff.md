I want to build my own DiaTweaks **local tweak** that shares every tab across all my Dia windows, the way Dia already shares pinned tabs. This picks up from a cloud session where we agreed what it should do and how to approach it. The next step is a read-only look inside Dia on this Mac to confirm the approach works, then a design doc for my approval, then a plan. Don't build anything before I approve the design doc.

## What I want and why

Today only pinned tabs are shared across Dia windows, and that's annoying. I tried a browser extension that mirrors tabs between windows, but mirroring reloads the page. If a YouTube video is playing in window A and I click it in window B, it starts over. I want **an actual view of the same thing**: one live page per tab, with no reload and no lost state. That's exactly how pinned tabs work in Dia now, and how Arc has always worked.

**Agreed behaviour:**
- Every tab behaves like a pinned tab does today: it appears in every window.
- Each tab is one live page. Selecting it in a window moves that live page into that window, with no reload, keeping the video position and form state.
- A live page can only be drawn in one window at a time, and I'm fine with that.
- The window the page left shows a **placeholder** (something like "Open in the other window"), and one click brings the page back. Window A stays where I left it and doesn't jump to another tab.

**Assumptions from the last session (not confirmed by me, so check with me):** sharing is per profile, like pinned tabs. Order, groups, opening and closing all match across windows, and closing a tab closes it everywhere.

**Anti-goals, which count as failure even if it otherwise works:** any reload when switching windows, lost page state, two copies of the same page, or tabs going missing.

## Chosen approach: turn on Dia's own sharing for normal tabs

Find where Dia decides the pinned section is shared across windows and the rest isn't, and make normal tabs take the shared path. If that can't be done, the fallbacks in order are:
2. **Quietly pin every tab** behind the scenes and make the pinned section look and behave like normal tabs. The catch is that pinned tabs have quirks (a home address with "Replace Pinned URL with Current", and links from pinned rows behave differently), and each one would need undoing.
3. **Build it ourselves:** inject other windows' tabs into each sidebar, and move the live page across on click. This is the most code and the most fragile.

Ask me before switching to a fallback.

## What's known about DiaTweaks (read in the cloud session)

- Repo: https://github.com/JaceThings/DiaTweaks. The guide is `docs/local-tweaks.md`. If I installed with the README's command, a clone is at `~/DiaTweaks`.
- Local tweaks live in `~/Library/Application Support/DiaPatches/local/`. A `MyTweak.m` file or a `MyTweak/` folder of `.m`/`.h` files compiles against the headers inside the installed `DiaPatches.dylib` and gets a switch in Dia → Settings → Patches. Useful commands: `diatweaks local build`, `diatweaks local doctor`. A broken local tweak never stops Dia opening, and a crash at launch turns off only the local tweaks. Building needs `xcode-select --install`.
- A minimal tweak:
  ```objc
  #import "StdPatch/StdPatch.h"
  DP_PATCH(MyTweak) { .key = @"myTweak", .defaultOn = NO, .title = @"My Tweak", .detail = @"…", .symbol = @"hammer", .tint = @"systemOrangeColor", .section = @"Local" };
  ```
- The tweak API is in `src/dylib/StdPatch/StdPatch.h`: `DPHook`/`DPCallOriginal` for swizzling, `DPSwiftValue`, `DPIvar`, `DPValueForKey`, `DPFindViews`, `DPTabState`, `DPTabContextMenu`, `DPOnLaunch`, and more. Dia's class names are in `src/dylib/StdPatch/Dia.h`. The Swift modules include `TabSidebar`, `TabList`, `TabUI`, `Window`, `ADK`, and Chromium-side `ArcBrowser` and `ArcWebContents`.
- **No existing tweak changes Dia's tab data model.** They all hook views, drive Dia's own menu items ("Pin as Tab", "Unpin", "Move to Profile") or read Dia's AppleScript model (`appleScriptWindows` → `appleScriptTabs`, with `isPinned` and `URL`). Approach 1 goes deeper than anything in the repo, so it's genuinely unproven.
- Leads worth following:
  - `src/dylib/Patches/PinnedTabCloseButton/PinnedTabs.m` reads an ivar `isInFavoritesOrPinnedContainer` on `TabUI.TabWebContentAttributesController`. That suggests Dia models tabs as living in containers (favourites/pinned vs the rest), and the sharing rule may hang off the container type.
  - `src/dylib/StdPatch/Views.m` has `DPFindTabIn`, `DPPageID`, `DPTabShowing(window, pageID, anyWindow)` and `DPPageInPinnedRow`.
  - `src/dylib/Patches/PinnedCmdClick/PinnedCmdClick.m` has a comment about "another window's copy" of a pinned page. I've seen pinned tabs move one live page between windows, so my observation should win, but confirm how it really works.
  - `src/dylib/Patches/PinTabShortcut/PinTabShortcut.m` pins a tab by running Dia's own context-menu item. This is relevant to fallback 2.

## Step 1: read-only recon inside Dia

Nothing gets modified in `/Applications/Dia.app`, DiaTweaks or Dia's data during this step.
1. Check DiaTweaks is installed and healthy (`diatweaks status`, `diatweaks local doctor`).
2. Look inside Dia's binaries (`nm`, `strings`, `otool`, `swift demangle`, class dumps, whatever works) to find:
   - how tab containers are modelled (pinned/favourites vs unpinned), and what makes the pinned one shared across windows (profile-scoped vs window-scoped storage, a flag, a protocol, a type check)
   - how a pinned tab's live page moves to another window when selected there, and what the source window shows afterwards (Dia may already have its own placeholder we can reuse)
   - whether any of that is reachable from an Objective-C tweak (ObjC-visible classes, selectors, ivars, or Swift entry points we can hook safely)
3. Report back in plain words: is approach 1 feasible, what exactly would change, how fragile it would be across Dia updates, and what's still unknown. Say "I don't know" where you don't, and keep what you verified separate from what you're inferring.

## After that

- Write the design doc (intent, goals/non-goals/anti-goals, constraints, approaches with the one I chose, the parts I've decided, and what's left to the builder). Put it outside the local tweaks folder so the build doesn't pick it up, and tell me where. Get my approval, then write the implementation plan.
- Before running anything that touches tabs, help me back up Dia's profile and session data so lost tabs can be recovered, and confirm the exact folder first.
- My working name for the tweak is "Shared Tabs" (key `sharedTabs`, section "Sidebar & Tab Bar"). That's a suggestion, open to change.

I'm not fluent in the terminal. When I need to run something myself, give me the exact command, one step at a time, and say what it does.

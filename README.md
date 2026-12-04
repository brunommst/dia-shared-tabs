# Shared Tabs

A [DiaTweaks](https://github.com/JaceThings/DiaTweaks) local tweak that brings back one of Arc's best features to Dia: every tab shows in every window. In Arc, all your windows shared the same tabs; Dia only does that for pinned tabs. With Shared Tabs, every tab is one live page that moves to the window you click it in, without reloading. A playing video keeps playing.

## How it works

Shared Tabs pins each new tab with Dia's own **Pin as Tab**. A thin line separates your own pinned tabs from the shared ones:

- **Sidebar:** your pinned tabs above the line, shared tabs below it, then normal tabs.
- **Tabs at the top:** your pinned tabs left of the line, shared tabs right of it.

Shared tabs behave like normal tabs:

- ⌘W, the X button and a middle-click close them.
- Drag a tab across the line to make it one of your pinned tabs, or to share it again.
- A middle-click on one of your own pinned tabs unloads its page and keeps the tab (needs DiaTweaks' **Unload Tabs**).
- When a page is open in another window, the still picture Dia leaves behind says so.
- **Window → Unshare All Tabs** turns every shared tab back into a normal tab. New tabs are shared again.
- If Dia's **Clean Tabs** is on, shared tabs you haven't opened for that long are closed, at most once an hour. They are in your recently closed tabs.

## Requirements

- Dia, tested on 1.60.1.
- [DiaTweaks](https://github.com/JaceThings/DiaTweaks), 1.2.1 or newer.
- Apple's developer tools, to build local tweaks: `xcode-select --install`

## Works with other tweaks

Tested with these DiaTweaks tweaks on at the same time: Hide Toolbar, Sidebar Grain, Narrower Sidebar, Translucent Sidebar, Tidy Tabs, Open New Tabs Next to Current, Close Button on Pinned Tabs, Unload Tabs, Compact Tab Rows, Collapse Pinned Tabs, Compact Sidebar Header and Minus Button on Open Pinned Tabs. If something misbehaves when Shared Tabs is combined with another tweak, please [open an issue](../../issues).

## Install

1. Download `SharedTabs.zip` from the [latest release](../../releases/latest).
2. Add it to DiaTweaks:

   ```sh
   diatweaks local add ~/Downloads/SharedTabs.zip
   ```

3. Turn it on:

   ```sh
   diatweaks enable sharedTabs
   ```

4. Quit and reopen Dia. Shared Tabs is in **Dia → Settings → Patches → Sidebar & Tab Bar**.

It's a good idea to back up Dia's data before the first run. Quit Dia and copy `~/Library/Application Support/Dia` somewhere safe.

## Uninstall

Switch Shared Tabs **off** first, in Settings or with `diatweaks disable sharedTabs`. That turns every shared tab back into a normal tab. Then remove it:

```sh
diatweaks local remove SharedTabs
```

Removing it while it's on leaves every shared tab pinned.

## Good to know

- **Shared tabs are pinned tabs.** If Dia syncs your pinned tabs to another Mac, your shared tabs go there too.
- **Two Macs with Shared Tabs:** each Mac's cleanup only closes tabs that Mac shared itself, never ones that arrived by sync. A tab you opened on one Mac but only use on the other can still be closed by the first; if that bothers you, keep Clean Tabs off on that Mac.
- **Switching on** shares every tab that's already open, in every window, straight away. The pinned tabs you already have stay yours, above the line. Tabs inside a normal group stay where they are.
- **Switching off** turns every shared tab back into a normal tab, in the window where you last used it. Nothing is closed.
- **Pausing DiaTweaks** leaves your shared tabs pinned.
- **Tab groups:** a normal group stays a normal group, so its tabs aren't shared. To share a group, make it a pinned folder below the line.
- **New tabs** go at the end of the shared tabs. Dia can't place a pinned tab anywhere else.
- **Tabs at the top:** shared tabs get Dia's narrower pinned-tab width.
- **Collapse Pinned Tabs:** both tweaks move the same sidebar rows, so while Collapse Pinned Tabs is on, Shared Tabs draws no line in the sidebar. Sharing keeps working.

## Debugging

Turn on the log, reproduce the problem, and attach `~/Library/Application Support/DiaPatches/shared-tabs.log` to an issue:

```sh
defaults write com.diapatches sharedTabsDebug -bool YES
```

Turn it off again with `-bool NO`.

## Developing

- `SharedTabs/` is the tweak. `STInternal.h` lists what its files ask of each other.
- `zsh tests/run_tests.sh` runs the unit tests for the pure rules (registry, cleanup, the line).
- `zsh scripts/install.sh` copies the tweak into DiaTweaks' local folder and builds it.
- `docs/dev/` has the design notes and what was learnt about Dia's internals.

## About

Shared tabs were one of the Arc features I relied on most, and the one I missed most in Dia, so I made this. I'm not a developer: I built it with Claude, and tested every step myself in Dia. If you have ideas for improvements, or something you'd like to see changed, please [open an issue](../../issues). I'm happy to include them.

## License

[MIT](LICENSE)

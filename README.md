# Rice

Everything that makes this Mac mine, in one small menu bar app. It started as Rooms, which only named the desktops.

Gives each macOS desktop a name and a wallpaper: Home, Browse, Claude, Build and Studio.

The current name is in the menu bar. Tap **Globe** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**.

The names are part of the wallpapers, so they move with the desktop. Home keeps its plain picture.

## Names in Mission Control

macOS can't rename desktops, so Rice covers the words "Desktop 1" to "Desktop 5" and writes your names there. It fills in the background live and fades the names in once the bar stops moving. Apple's labels show while the bar opens, expands or closes. This works in Dark Mode and needs the Accessibility permission. It relies on private parts of macOS 27, so an update could break it.

## Window shortcuts

These work in every app. Turn them off with **Window Shortcuts** in the menu.

| Keys | What they do |
|---|---|
| Command D | Fill the screen, and again to go back |
| Command F | Full screen, and again to leave |
| Control Command P | Pin the window on top, and again to unpin |
| Control Command F | What Command F did before (Find) |
| Control Command D | What Command D did before |
| Control Command S | What Command Shift S did before |

To do this, Rice checks each key press against this list. It never saves or sends any.

macOS doesn't let an app hold another app's window on top. While you're in another app, Rice shows a live picture of the pinned window in the same place. Click it to get the real window. The picture stays on the desktop where the window is. Pinning needs the Screen Recording permission.

## Speed

macOS has no speed setting for its slides. Rice keeps them and shortens them: **Option 1 to 5** and the Globe key play a quick swipe, and your own trackpad swipes land sooner after you let go. Jumps past several desktops use Apple's own switch. Turn it off with **Fast Desktop Switching** in the menu. It relies on private parts of macOS 27, so an update could break it.

The rest of the Mac follows a few settings outside Rice. To put one back, use `defaults delete` with the same names, then `killall Dock`.

```bash
defaults write com.apple.dock genie-speed -float 0.27              # minimise and restore
defaults write com.apple.dock autohide-time-modifier -float 0.17   # Dock sliding in
defaults write -g NSWindowResizeTime -float 0.08                   # zoom and resize
defaults write -g com.apple.springing.delay -float 0.28            # folders opening while you drag
defaults write -g NSInitialToolTipDelay -int 550                   # help tags
```

## Dragging the menu bar

Press on empty space in the menu bar and drag, as in GNOME: left for the next desktop, right for the previous one. The desktops follow the pointer. Menus and icons work as usual. Turn it off with **Drag the Menu Bar to Switch Desktops** in the menu.

## Freezing idle apps

Rice freezes any app you haven't used for 20 minutes. When macOS says memory is tight that becomes 10, and 5 when it is critical. A frozen app stays open as you left it but does nothing, so its memory can move to the SSD and stay there. Click it and it wakes. Everything also wakes while the display is off, because Chrome can come back blank if it misses the display turning on.

It never freezes the app in front, pinned windows, Safari, chat and mail apps, Terminal, Crate, LocalSend, iPhone Mirroring, or anything playing, downloading, using the processor or running a command. The list is in `Saver.swift`. While frozen, an app can't get messages or finish background work.

If Rice stops for any reason, a small guardian process wakes everything. Turn it off with **Freeze Idle Apps** in the menu.

## Running servers

The small arrow in the menu bar lists every server you have running, with its project, type, port and memory. From there you can open it, show its folder or stop it. The number is how many are running. macOS's own services and installed apps are left out. iOS simulators and Android emulators are included.

## Closing from Mission Control

Click a window with three fingers on the trackpad to close it. You can also middle click it, or point at it and press **Q**. Closing an app's last window quits the app. Apps can still ask about unsaved work.

## The Dock's space

macOS sometimes keeps the space of a hidden Dock reserved, so windows stop short of the edge. Rice notices, gives it back within a few seconds and stretches the window in front to fill the gap. If you keep the Dock visible, nothing changes.

## Change it

To rename a desktop, edit `tools/name-wallpapers.swift` and `Sources/Rice/Rice.swift`. Then run `swift tools/name-wallpapers.swift` and `./build.sh`. You need Xcode and macOS 15 or later.

## Licence

[MIT](LICENSE). Parts adapted from other projects are listed in [THIRD-PARTY.md](THIRD-PARTY.md).

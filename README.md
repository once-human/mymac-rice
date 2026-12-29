# Rooms

Gives each macOS desktop a name and a wallpaper: Home, Browse, Claude, Build and Studio.

The current name is in the menu bar. Tap **Globe** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**.

The names are part of the wallpapers, so they move with the desktop. Home keeps its plain picture.

## Names in Mission Control

macOS can't rename desktops, so Rooms covers the words "Desktop 1" to "Desktop 5" and writes your names there. It fills in the background live and fades the names in once the bar stops moving. Apple's labels show while the bar opens, expands or closes. This works in Dark Mode and needs the Accessibility permission. It relies on private parts of macOS 27, so an update could break it.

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

To do this, Rooms checks each key press against this list. It never saves or sends any.

macOS doesn't let an app hold another app's window on top. While you're in another app, Rooms shows a live picture of the pinned window in the same place. Click it to get the real window. Pinning needs the Screen Recording permission.

## Control Centre

Rooms adds six buttons you can put in Control Centre: Current Desktop, Claude, Claude Onkar, ChatGPT, Telegram and Google Drive. Open Control Centre, click **Edit Controls** and search for Rooms. Rooms has to be running for them to work. This needs macOS 26 or later. The list of apps is in `Host.swift` and `Controls/Sources/Controls.swift`.

If you hide the Rooms icon, turn it on again in **System Settings > Menu Bar > Menu Bar Controls** to reach its menu.

## Change it

To rename a desktop, edit `tools/name-wallpapers.swift` and `Sources/Rooms/Room.swift`. Then run `swift tools/name-wallpapers.swift` and `./build.sh`. You need Xcode and macOS 15 or later.

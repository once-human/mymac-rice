# Rooms

Gives each macOS desktop a name and a wallpaper: Home, Browse, Claude, Build and Studio.

The current name is in the menu bar. Tap **Globe** or **Option** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**. Rooms notices only that a key was pressed, never which one.

The names are part of the wallpapers, so they move with the desktop. Home keeps its plain picture.

## Names in Mission Control

macOS can't rename desktops, so Rooms covers the words "Desktop 1" to "Desktop 5" and writes your names there. It fills in the background live and follows the thumbnails as they move. Apple's labels can show for a few frames as Mission Control opens or closes. This works in Dark Mode and needs the Accessibility permission. It relies on private parts of macOS 27, so an update could break it.

## Change it

To rename a desktop, edit `tools/name-wallpapers.swift` and `Sources/Rooms/Rooms.swift`. Then run `swift tools/name-wallpapers.swift` and `./build.sh`. You need Xcode and macOS 15 or later.

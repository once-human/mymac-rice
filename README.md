# Rooms

Gives each macOS desktop a name and a wallpaper: Home, Browse, Claude, Build and Studio.

The current name is in the menu bar. Tap **Globe** or **Option** on its own to open Mission Control. This needs permission in **System Settings > Privacy & Security > Accessibility**. Rooms notices only that a key was pressed, never which one.

The names are part of the wallpapers, so they move with the desktop. Home keeps its plain picture.

## Change it

To rename a desktop, edit `tools/name-wallpapers.swift` and `Sources/Rooms/Rooms.swift`. Then run `swift tools/name-wallpapers.swift` and `./build.sh`. You need Xcode and macOS 15 or later.
